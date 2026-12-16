import 'dart:convert';

import 'package:flutter/material.dart';

import '../api/panel_api.dart';
import '../l10n.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../utils/xray_edit.dart';
import '../utils/xray_template.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/loader.dart';
import '../widgets/map_form.dart';
import '../widgets/records_screen.dart';
import '../theme.dart';
import 'xray_common.dart';
import 'xray_pages.dart';

const _x = '/panel/api/xray';

/// WARP and NordVPN answers are JSON inside a string.
Object? _decode(Object? v) {
  if (v is! String) return v;
  if (v.trim().isEmpty) return null;
  try {
    return jsonDecode(v);
  } on FormatException {
    return null;
  }
}

/// Adds [o] to the template, or replaces the outbound with the same tag.
Future<bool> _putOutbound(BuildContext context, PanelApi api, Map<String, dynamic> o) async {
  final s = S.of(context);
  final ok = await runBusy(
      context,
      () => saveTemplateEdit(api, (t) {
            final i = t.outbounds.indexWhere((x) => x['tag'] == o['tag']);
            i < 0 ? t.outbounds.add(o) : t.outbounds[i] = o;
          }),
      quiet: true);
  if (ok && context.mounted) showRestartSnack(context, api, s.t('saved_restart'));
  return ok;
}

Future<void> _dropOutbound(BuildContext context, PanelApi api, String tag, VoidCallback reload) async {
  final s = S.of(context);
  if (!await confirmDialog(context,
      title: s.t('delete_outbound_q'),
      message: s.p('$tag\n\nRules that only used it go too.',
          '$tag\n\nقانون‌هایی که فقط به آن می‌رفت هم حذف می‌شود.'),
      action: s.t('delete'),
      danger: true)) {
    return;
  }
  if (context.mounted && await editTemplate(context, api, (t) => t.removeOutbounds({tag}))) reload();
}

// ------------------------------------------------------------------ WARP

List<String> _warpAddresses(Map<String, dynamic> cfg) {
  final a = asMap(asMap(cfg['interface'])['addresses']);
  return [
    if (!isBlank(a['v4'])) '${a['v4']}/32',
    if (!isBlank(a['v6'])) '${a['v6']}/128',
  ];
}

/// The WireGuard outbound for a WARP account. Keeps what was changed by hand
/// in [old]; null when Cloudflare sent no peer.
Map<String, dynamic>? warpOutbound(Map<String, dynamic> data, Map<String, dynamic> config,
    [Map<String, dynamic>? old]) {
  final cfg = asMap(config['config']);
  final peer = asMap(asList(cfg['peers']).firstOrNull);
  if (peer.isEmpty) return null;
  final id = asStr(cfg['client_id'] ?? data['client_id']) ?? '';
  final o = deepCopy(old ??
      {
        'tag': 'warp',
        'protocol': 'wireguard',
        // A half-working IPv6 on the server would lose the handshake.
        'streamSettings': {
          'sockopt': {'domainStrategy': 'ForceIPv4v6'}
        },
        'targetStrategy': 'ForceIPv4v6',
        'settings': {'mtu': 1420, 'noKernelTun': true},
      });
  final st = asMap(o['settings']);
  final peers = [...asList(st['peers'])];
  final first = {
    ...asMap(peers.firstOrNull),
    'publicKey': peer['public_key'],
    'endpoint': asMap(peer['endpoint'])['host'],
  };
  peers.isEmpty ? peers.add(first) : peers[0] = first;
  o['settings'] = {
    ...st,
    'secretKey': data['private_key'],
    'address': _warpAddresses(cfg),
    'reserved': id.isEmpty ? <int>[] : base64.decode(base64.normalize(id)),
    'peers': peers,
  };
  return o;
}

Map<String, dynamic> warpMasqueOutbound(Map<String, dynamic> reg) => {
      'tag': 'warp-masque',
      'protocol': 'masque',
      'settings': {'address': reg['endpoint'], 'port': 443},
      'streamSettings': {
        'network': 'masque',
        'security': 'tls',
        'tlsSettings': {
          'serverName': 'consumer-masque.cloudflareclient.com',
          'alpn': ['h3'],
        },
        'masqueSettings': {
          'warp': {
            'privateKey': reg['privateKey'],
            'publicKey': reg['publicKey'],
            'address': reg['address'],
          },
        },
      },
    };

class _Warp {
  Map<String, dynamic> data = {}, config = {};
  XrayTemplate? tpl;
  int interval = 0;
  Object? configError;

  Map<String, dynamic>? outbound(String tag) =>
      tpl!.outbounds.where((o) => o['tag'] == tag).firstOrNull;
}

/// Cloudflare WARP: account, licence, IP change and its outbounds.
class WarpScreen extends StatelessWidget {
  const WarpScreen({super.key, required this.api});

  final PanelApi api;

  Future<Object?> _call(String action, [Map<String, Object>? form]) async => _decode(
      await api.post('$_x/warp/$action', form: form ?? const {}, timeout: const Duration(seconds: 60)));

  Future<_Warp> _load() async {
    final w = _Warp()
      ..data = asMap(await _call('data'))
      ..tpl = await loadXray(api);
    if (w.data.isEmpty) return w;
    w.interval = asInt((await api.panelSettings())['warpUpdateInterval']) ?? 0;
    try {
      w.config = asMap(await _call('config'));
    } catch (e) {
      w.configError = e;
    }
    return w;
  }

  Future<void> _register() async {
    final (priv, pub) = await api.newRealityKeys();
    // Same X25519 keys, in WireGuard's base64.
    String std(String k) => base64.encode(base64Url.decode(base64Url.normalize(k)));
    await _call('reg', {'privateKey': std(priv), 'publicKey': std(pub)});
  }

  Future<void> _changeIp(_Warp old) async {
    await _call('changeIp');
    final w = await _load();
    final o = warpOutbound(w.data, w.config, old.outbound('warp'));
    if (old.outbound('warp') == null || o == null) return;
    await saveTemplateEdit(api, (t) {
      final i = t.outbounds.indexWhere((x) => x['tag'] == 'warp');
      if (i >= 0) t.outbounds[i] = o;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Cloudflare WARP')),
      body: Loader<_Warp>(
        load: _load,
        builder: (context, w, reload) {
          if (w.data.isEmpty) {
            return ListView(
              padding: pagePad(context),
              children: [
                Note(s.p(
                    'WARP gives the server a second, Cloudflare IP. Use it for sites that block the server’s own IP.',
                    'وارپ یک آی‌پی دوم از کلودفلر به سرور می‌دهد؛ برای سایت‌هایی که آی‌پی خود سرور را بسته‌اند.')),
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.add_rounded),
                  label: Text(s.p('Create a WARP account', 'ساخت حساب WARP')),
                  onPressed: () async {
                    if (await runBusy(context, _register)) reload();
                  },
                ),
              ],
            );
          }
          final acc = asMap(w.config['account']);
          final plain = w.outbound('warp'), masque = w.outbound('warp-masque');
          final fresh = warpOutbound(w.data, w.config, plain);
          return ListView(
            padding: pagePad(context),
            children: [
              GlassCard(
                title: s.p('Account', 'حساب'),
                icon: Icons.cloud_outlined,
                trailing: IconButton(
                    tooltip: s.t('refresh'),
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: reload),
                children: [
                  if (w.configError != null) Note('${w.configError}', color: badColor),
                  KV(s.p('Device', 'دستگاه'), '${w.config['name'] ?? w.data['device_id'] ?? '-'}',
                      ltr: true),
                  if (acc['account_type'] != null)
                    KV(s.p('Type', 'نوع'), '${acc['account_type']}', ltr: true),
                  if (acc['role'] != null) KV(s.p('Role', 'نقش'), '${acc['role']}', ltr: true),
                  if (acc['premium_data'] != null)
                    KV(s.p('WARP+ data', 'حجم WARP+'), fmtBytes(asInt(acc['premium_data']))),
                  if (acc['quota'] != null)
                    KV(s.p('Quota', 'سهمیه'), fmtBytes(asInt(acc['quota']))),
                  if (acc['usage'] != null)
                    KV(s.p('Used', 'مصرف'), fmtBytes(asInt(acc['usage']))),
                  KV(s.p('Device key', 'کلید دستگاه'), s.t('copy'),
                      onTap: () => copyText(context, '${w.data['private_key']}')),
                ],
              ),
              MenuRow(
                icon: Icons.call_split_rounded,
                title: plain == null
                    ? s.p('Add the WARP outbound', 'افزودن خروجی WARP')
                    : s.p('Update the WARP outbound', 'به‌روزرسانی خروجی WARP'),
                subtitle: s.p('Tag: warp (WireGuard)', 'تگ: warp (وایرگارد)'),
                onTap: fresh == null
                    ? null
                    : () async {
                        if (await _putOutbound(context, api, fresh)) reload();
                      },
              ),
              MenuRow(
                icon: Icons.masks_outlined,
                title: masque == null
                    ? s.p('Add WARP over MASQUE', 'افزودن WARP با MASQUE')
                    : s.p('Renew WARP over MASQUE', 'نوسازی WARP با MASQUE'),
                subtitle: s.p('HTTP/3, when WireGuard is blocked. Tag: warp-masque',
                    'HTTP/3، وقتی وایرگارد بسته است. تگ: warp-masque'),
                onTap: () async {
                  Map<String, dynamic> reg = {};
                  if (await runBusy(context, () async => reg = asMap(await _call('regMasque')),
                          quiet: true) &&
                      context.mounted &&
                      await _putOutbound(context, api, warpMasqueOutbound(reg))) {
                    reload();
                  }
                },
              ),
              MenuRow(
                icon: Icons.shuffle_rounded,
                title: s.p('Get a new IP', 'گرفتن آی‌پی جدید'),
                subtitle: s.p('Updates the outbound too', 'خروجی هم به‌روز می‌شود'),
                onTap: () async {
                  if (await runBusy(context, () => _changeIp(w))) reload();
                },
              ),
              MenuRow(
                icon: Icons.schedule_rounded,
                title: s.p('New IP automatically', 'آی‌پی جدید خودکار'),
                subtitle: w.interval <= 0
                    ? s.p('Off', 'خاموش')
                    : s.p('Every ${w.interval} days', 'هر ${w.interval} روز'),
                onTap: () async {
                  final v = await askText(context, s.p('Every how many days? (0 = off)', 'هر چند روز؟ (۰ = خاموش)'),
                      initial: '${w.interval}', type: TextInputType.number);
                  final n = int.tryParse(v ?? '');
                  if (n == null || n < 0 || !context.mounted) return;
                  if (await runBusy(context, () => _call('interval', {'interval': '$n'}))) reload();
                },
              ),
              MenuRow(
                icon: Icons.key_rounded,
                title: s.p('WARP+ licence key', 'کلید لایسنس WARP+'),
                subtitle: isBlank(w.data['license_key']) ? null : s.p('Set', 'ثبت شده'),
                onTap: () async {
                  final v = await askText(context, s.p('WARP+ licence key', 'کلید لایسنس WARP+'),
                      hint: 'xxxxxxxx-xxxxxxxx-xxxxxxxx');
                  if (v == null || v.isEmpty || !context.mounted) return;
                  if (v.length < 26) {
                    showSnack(context, s.p('The key is at least 26 characters.', 'کلید حداقل ۲۶ نویسه است.'),
                        error: true);
                    return;
                  }
                  if (await runBusy(context, () => _call('license', {'license': v}))) reload();
                },
              ),
              if (plain != null)
                MenuRow(
                  icon: Icons.link_off_rounded,
                  title: s.p('Remove the WARP outbound', 'حذف خروجی WARP'),
                  onTap: () => _dropOutbound(context, api, 'warp', reload),
                ),
              if (masque != null)
                MenuRow(
                  icon: Icons.link_off_rounded,
                  title: s.p('Remove the MASQUE outbound', 'حذف خروجی MASQUE'),
                  onTap: () => _dropOutbound(context, api, 'warp-masque', reload),
                ),
              MenuRow(
                icon: Icons.delete_outline_rounded,
                title: s.p('Delete the WARP account', 'حذف حساب WARP'),
                danger: true,
                onTap: () async {
                  if (await confirmDialog(context,
                          title: s.p('Delete the WARP account?', 'حساب WARP حذف شود؟'),
                          message: s.p('Its outbounds and the rules that only used them go too.',
                              'خروجی‌های آن و قانون‌هایی که فقط به آن‌ها می‌رفت هم حذف می‌شود.'),
                          action: s.t('delete'),
                          danger: true) &&
                      context.mounted &&
                      await runBusy(context, () async {
                        await saveTemplateEdit(
                            api, (t) => t.removeOutbounds({'warp', 'warp-masque'}));
                        await _call('del');
                      })) {
                    reload();
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

// --------------------------------------------------------------- NordVPN

/// The NordLynx outbound for [server]; null without its public key.
Map<String, dynamic>? nordOutbound(Map<String, dynamic> server, String? privateKey) {
  Object? key;
  for (final t in asList(server['technologies'])) {
    for (final m in asList(asMap(t)['metadata'])) {
      if (asMap(m)['name'] == 'public_key') key ??= asMap(m)['value'];
    }
  }
  if (isBlank(key)) return null;
  return {
    'tag': 'nord-${server['hostname']}',
    'protocol': 'wireguard',
    'settings': {
      'secretKey': privateKey,
      'address': ['10.5.0.2/32'],
      'peers': [
        {'publicKey': key, 'endpoint': '${server['station']}:51820'}
      ],
      'noKernelTun': true,
    },
  };
}

/// A country, then its servers. Shared by NordVPN and PIA.
class _ServerPicker extends StatefulWidget {
  const _ServerPicker({
    required this.title,
    required this.countries,
    required this.servers,
    required this.onPick,
    this.load,
  });

  final String title;

  /// (id, name) pairs.
  final List<(String, String)> countries;

  /// Rows with id, name, place and, when known, load (percent).
  final Future<List<Rec>> Function(String country) servers;
  final Future<void> Function(BuildContext context, Rec server) onPick;
  final int Function(Rec r)? load;

  @override
  State<_ServerPicker> createState() => _ServerPickerState();
}

class _ServerPickerState extends State<_ServerPicker> {
  String? _country;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final country = _country;
    return PopScope(
      canPop: country == null,
      onPopInvokedWithResult: (did, _) {
        if (!did) setState(() => _country = null);
      },
      child: country == null
          ? RecordsScreen(
              key: const ValueKey('countries'),
              title: widget.title,
              load: () async => [
                for (final (id, name) in widget.countries) {'id': id, 'name': name}
              ],
              id: (r) => '${r['id']}',
              search: (r) => '${r['name']} ${r['id']}',
              emptyIcon: Icons.public_rounded,
              cols: [
                TCol(s.p('Country', 'کشور'), (c, r) => Text('${r['name']}'),
                    sort: (r) => '${r['name']}'),
              ],
              onTap: (_, r, __) => setState(() => _country = '${r['id']}'),
            )
          : RecordsScreen(
              key: ValueKey(country),
              title: widget.countries.firstWhere((c) => c.$1 == country).$2,
              load: () => widget.servers(country),
              id: (r) => '${r['id']}',
              search: (r) => '${r['name']} ${r['place']}',
              emptyIcon: Icons.dns_outlined,
              emptyTitle: s.p('No server here', 'سروری در اینجا نیست'),
              cols: [
                TCol(s.p('Server', 'سرور'),
                    (c, r) => Cell2('${r['name']}', bottom: '${r['place'] ?? ''}'),
                    sort: (r) => '${r['name']}', flex: 6),
                if (widget.load != null)
                  TCol(s.p('Load', 'بار'), (c, r) {
                    final v = widget.load!(r);
                    return Pill('$v%',
                        ltr: true, color: v > 70 ? badColor : v > 40 ? warnColor : okColor);
                  }, sort: widget.load, flex: 3, end: true),
              ],
              onTap: (c, r, _) => widget.onPick(c, r),
            ),
    );
  }
}

class NordScreen extends StatelessWidget {
  const NordScreen({super.key, required this.api});

  final PanelApi api;

  Future<Object?> _call(String action, [Map<String, Object>? form]) async => _decode(
      await api.post('$_x/nord/$action', form: form ?? const {}, timeout: const Duration(seconds: 60)));

  Future<List<Rec>> _servers(String country) async {
    final d = asMap(await _call('servers', {'countryId': country}));
    final cities = <Object?, Object?>{
      for (final l in asList(d['locations']).map(asMap))
        l['id']: asMap(asMap(l['country'])['city'])['name'],
    };
    final rows = [
      for (final r in asList(d['servers']).map(asMap))
        {
          ...r,
          'name': r['hostname'],
          'place': '${cities[asList(r['location_ids']).firstOrNull] ?? ''}',
        }
    ];
    return rows..sort((a, b) => (asInt(a['load']) ?? 0).compareTo(asInt(b['load']) ?? 0));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('NordVPN')),
      body: Loader<(Rec, XrayTemplate)>(
        load: () async => (asMap(await _call('data')), await loadXray(api)),
        builder: (context, d, reload) {
          final (acc, t) = d;
          Future<void> signIn(String action, String field, String title) async {
            final v = await askText(context, title);
            if (v == null || v.isEmpty || !context.mounted) return;
            if (await runBusy(context, () => _call(action, {field: v}))) reload();
          }

          if (acc.isEmpty) {
            return ListView(
              padding: pagePad(context),
              children: [
                Note(s.p('You need a NordVPN plan. The access token is on the Nord Account site, under NordVPN.',
                    'اشتراک NordVPN لازم است. توکن دسترسی در سایت Nord Account، بخش NordVPN است.')),
                const SizedBox(height: 12),
                MenuRow(
                    icon: Icons.key_rounded,
                    title: s.p('Sign in with an access token', 'ورود با توکن دسترسی'),
                    onTap: () =>
                        signIn('reg', 'token', s.p('Access token', 'توکن دسترسی'))),
                MenuRow(
                    icon: Icons.vpn_key_outlined,
                    title: s.p('Use a NordLynx private key', 'استفاده از کلید خصوصی NordLynx'),
                    onTap: () =>
                        signIn('setKey', 'key', s.p('Private key', 'کلید خصوصی'))),
              ],
            );
          }
          final mine = t.outbounds.where((o) => '${o['tag']}'.startsWith('nord-')).toList();
          return ListView(
            padding: pagePad(context),
            children: [
              MenuRow(
                icon: Icons.add_location_alt_outlined,
                title: s.p('Add a server', 'افزودن سرور'),
                subtitle: s.p('Pick a country, then a server', 'کشور را انتخاب کنید، بعد سرور را'),
                onTap: () async {
                  var list = <(String, String)>[];
                  if (!await runBusy(context, () async {
                    list = [
                      for (final c in asList(await _call('countries')).map(asMap))
                        ('${c['id']}', '${c['name']}')
                    ];
                  }, quiet: true)) {
                    return;
                  }
                  if (!context.mounted) return;
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _ServerPicker(
                        title: 'NordVPN',
                        countries: list,
                        servers: _servers,
                        load: (r) => asInt(r['load']) ?? 0,
                        onPick: (context, r) async {
                          final o = nordOutbound(r, asStr(acc['private_key']));
                          if (o == null) {
                            showSnack(context,
                                s.p('This server has no WireGuard key.', 'این سرور کلید وایرگارد ندارد.'),
                                error: true);
                            return;
                          }
                          await _putOutbound(context, api, o);
                        },
                      ),
                    ),
                  );
                  reload();
                },
              ),
              for (final o in mine)
                MenuRow(
                  icon: Icons.shield_outlined,
                  title: '${o['tag']}',
                  subtitle: outboundTarget(o),
                  onTap: () => showActions(context, '${o['tag']}', [
                    Act(Icons.key_rounded, s.p('Use the current key', 'استفاده از کلید فعلی'), () async {
                      o['settings'] = {...asMap(o['settings']), 'secretKey': acc['private_key']};
                      if (await _putOutbound(context, api, o)) reload();
                    }),
                    Act(Icons.delete_outline_rounded, s.t('delete'),
                        () => _dropOutbound(context, api, '${o['tag']}', reload),
                        danger: true),
                  ]),
                ),
              MenuRow(
                icon: Icons.logout_rounded,
                title: s.p('Sign out of NordVPN', 'خروج از NordVPN'),
                subtitle: s.p('Servers already added keep working',
                    'سرورهای اضافه‌شده همچنان کار می‌کنند'),
                danger: true,
                onTap: () async {
                  if (await confirmDialog(context,
                          title: s.p('Sign out of NordVPN?', 'از NordVPN خارج می‌شوید؟'),
                          action: s.p('Sign out', 'خروج'),
                          danger: true) &&
                      context.mounted &&
                      await runBusy(context, () => _call('del'))) {
                    reload();
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------- PIA

Map<String, dynamic> piaOutbound(Map<String, dynamic> key) => {
      'tag': key['tag'],
      'piaHostname': key['hostname'],
      'protocol': 'wireguard',
      'settings': {
        'secretKey': key['secretKey'],
        'address': [key['address']],
        'mtu': 1420,
        'noKernelTun': true,
        'peers': [
          {
            'publicKey': key['publicKey'],
            'endpoint': key['endpoint'],
            'allowedIPs': ['0.0.0.0/0'],
            'keepAlive': 25,
          }
        ],
      },
    };

class PiaScreen extends StatelessWidget {
  const PiaScreen({super.key, required this.api});

  final PanelApi api;

  Future<Object?> _call(String action, [Map<String, Object>? form]) async => _decode(
      await api.post('$_x/pia/$action', form: form ?? const {}, timeout: const Duration(seconds: 60)));

  /// Gets fresh keys for [hostname] and stores its outbound.
  Future<bool> _add(BuildContext context, String hostname, {String? tag}) async {
    Map<String, dynamic> key = {};
    if (!await runBusy(context, () async => key = asMap(await _call('addKey', {'hostname': hostname})),
        quiet: true)) {
      return false;
    }
    if (!context.mounted) return false;
    if (['secretKey', 'publicKey', 'endpoint', 'address'].any((k) => isBlank(key[k]))) {
      showSnack(context, S.of(context).p('PIA gave no key for this server.', 'PIA برای این سرور کلیدی نداد.'),
          error: true);
      return false;
    }
    final o = piaOutbound(key);
    if (tag != null) o['tag'] = tag;
    return _putOutbound(context, api, o);
  }

  Future<void> _signIn(BuildContext context, VoidCallback reload) async {
    final s = S.of(context);
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MapFormScreen(
          title: 'Private Internet Access',
          saveLabel: s.p('Sign in', 'ورود'),
          initial: const {'username': '', 'password': '', 'autoRenew': false},
          groups: const [
            FGroup('Account', 'حساب', Icons.person_outline_rounded, [
              FF('username', 'Username', 'نام کاربری', required: true, hint: 'p1234567'),
              FF('password', 'Password', 'رمز', kind: FK.secret, required: true),
              FF('autoRenew', 'Renew keys automatically', 'تمدید خودکار کلیدها',
                  kind: FK.toggle,
                  help: (
                    'The panel keeps the password (encrypted) to renew keys',
                    'پنل رمز را (رمزنگاری‌شده) برای تمدید کلیدها نگه می‌دارد'
                  )),
            ]),
          ],
          onSave: (m) => _call('reg', {
            'username': '${m['username']}'.trim(),
            'password': '${m['password']}',
            'autoRenew': '${m['autoRenew']}',
          }),
        ),
      ),
    );
    if (ok == true) reload();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Private Internet Access')),
      body: Loader<(Rec, XrayTemplate)>(
        load: () async => (asMap(await _call('data')), await loadXray(api)),
        builder: (context, d, reload) {
          final (acc, t) = d;
          if (acc.isEmpty) {
            return ListView(padding: pagePad(context), children: [
              MenuRow(
                  icon: Icons.login_rounded,
                  title: s.p('Sign in with a PIA account', 'ورود با حساب PIA'),
                  onTap: () => _signIn(context, reload)),
            ]);
          }
          final mine = t.outbounds
              .where((o) => !isBlank(o['piaHostname']) || '${o['tag']}'.startsWith('pia-'))
              .toList();
          return ListView(
            padding: pagePad(context),
            children: [
              GlassCard(title: s.p('Account', 'حساب'), icon: Icons.person_outline_rounded, children: [
                KV(s.p('User', 'کاربر'), '${acc['accountHint'] ?? acc['username'] ?? '-'}', ltr: true),
                KV(s.p('Automatic renewal', 'تمدید خودکار'),
                    acc['autoRenew'] == true ? s.p('On', 'روشن') : s.p('Off', 'خاموش')),
              ]),
              MenuRow(
                icon: Icons.add_location_alt_outlined,
                title: s.p('Add a server', 'افزودن سرور'),
                subtitle: s.p('Pick a country, then a server', 'کشور را انتخاب کنید، بعد سرور را'),
                onTap: () async {
                  var list = <(String, String)>[];
                  if (!await runBusy(context, () async {
                    list = [
                      for (final c in asList(await _call('countries')).map(asMap))
                        ('${c['code']}', _flagName('${c['code']}', c['name']))
                    ];
                  }, quiet: true)) {
                    return;
                  }
                  if (!context.mounted) return;
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _ServerPicker(
                        title: 'PIA',
                        countries: list,
                        servers: (c) async => [
                          for (final r in asList(
                                  asMap(await _call('servers', {'countryCode': c}))['servers'])
                              .map(asMap))
                            {
                              ...r,
                              'id': r['hostname'],
                              'name': r['hostname'],
                              'place': r['regionName'],
                            }
                        ],
                        onPick: (context, r) => _add(context, '${r['hostname']}'),
                      ),
                    ),
                  );
                  reload();
                },
              ),
              for (final o in mine)
                MenuRow(
                  icon: Icons.vpn_lock_outlined,
                  title: '${o['tag']}',
                  subtitle: outboundTarget(o),
                  onTap: () => showActions(context, '${o['tag']}', [
                    if (!isBlank(o['piaHostname']))
                      Act(Icons.autorenew_rounded, s.p('Renew its key', 'تمدید کلید'), () async {
                        if (await _add(context, '${o['piaHostname']}', tag: '${o['tag']}')) reload();
                      }),
                    Act(Icons.delete_outline_rounded, s.t('delete'),
                        () => _dropOutbound(context, api, '${o['tag']}', reload),
                        danger: true),
                  ]),
                ),
              if (acc['autoRenew'] == true)
                MenuRow(
                  icon: Icons.event_busy_outlined,
                  title: s.p('Turn off automatic renewal', 'خاموش کردن تمدید خودکار'),
                  subtitle: s.p('The panel forgets the password', 'پنل رمز را فراموش می‌کند'),
                  onTap: () async {
                    if (await runBusy(context, () => _call('disableRenewal'))) reload();
                  },
                )
              else
                MenuRow(
                    icon: Icons.login_rounded,
                    title: s.p('Sign in again', 'ورود دوباره'),
                    onTap: () => _signIn(context, reload)),
              MenuRow(
                icon: Icons.logout_rounded,
                title: s.p('Sign out of PIA', 'خروج از PIA'),
                subtitle: s.p('Servers already added keep working',
                    'سرورهای اضافه‌شده همچنان کار می‌کنند'),
                danger: true,
                onTap: () async {
                  if (await confirmDialog(context,
                          title: s.p('Sign out of PIA?', 'از PIA خارج می‌شوید؟'),
                          action: s.p('Sign out', 'خروج'),
                          danger: true) &&
                      context.mounted &&
                      await runBusy(context, () => _call('del'))) {
                    reload();
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

/// PIA countries often come as a bare code: show its flag next to it.
String _flagName(String code, Object? name) {
  final c = code.trim().toUpperCase();
  final flag = RegExp(r'^[A-Z]{2}$').hasMatch(c)
      ? String.fromCharCodes(c.codeUnits.map((u) => 0x1F1E6 + u - 65))
      : '';
  final n = '${name ?? ''}'.trim();
  return [flag, n.isEmpty || n == code ? c : n].where((e) => e.isNotEmpty).join(' ');
}
