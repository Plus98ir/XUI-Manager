import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/panel_api.dart';
import '../l10n.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../utils/random.dart';
import '../utils/totp.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/loader.dart';
import '../widgets/map_form.dart';
import '../widgets/records_screen.dart';

String _settingBase(PanelApi api) => api.isV3 ? '/panel/api/setting' : '/panel/setting';

/// Panel time stamps come in seconds or milliseconds.
DateTime? _when(Object? v) {
  final n = asInt(v) ?? 0;
  if (n <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(n < 100000000000 ? n * 1000 : n);
}

/// Saves a changed copy of the panel's entry in the app.
Future<void> _updatePanel(BuildContext context, PanelConfig cfg, Map<String, Object> changes) =>
    context.read<AppState>().upsert(PanelConfig.fromJson({...cfg.toJson(), ...changes}));

/// The current two-factor code: made from the secret the app keeps, or asked.
Future<String?> _code(BuildContext context, PanelConfig cfg) async {
  final own = totpCode(cfg.totpSecret);
  if (own != null) return own;
  return askTwoFactorCode(context);
}

/// The panel's sign-in: username and password, two-factor sign-in and API
/// tokens (the panel's Settings › Security).
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key, required this.api, required this.panel});

  final PanelApi api;
  final PanelConfig panel;

  Future<void> _changeLogin(BuildContext context, bool twoFactor) async {
    final s = S.of(context);
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MapFormScreen(
          title: s.p('Username and password', 'نام کاربری و رمز'),
          initial: {
            'oldUsername': panel.username,
            'oldPassword': panel.password,
            'newUsername': panel.username,
            'newPassword': '',
          },
          groups: [
            FGroup('Sign-in', 'ورود', Icons.key_rounded, [
              const FF('oldUsername', 'Current username', 'نام کاربری فعلی', required: true),
              const FF('oldPassword', 'Current password', 'رمز فعلی', kind: FK.secret, required: true),
              const FF('newUsername', 'New username', 'نام کاربری جدید', required: true),
              FF('newPassword', 'New password', 'رمز جدید',
                  kind: FK.secret,
                  required: true,
                  suffix: (Icons.casino_outlined, (_, __) async => randomString(16))),
              const FF(
                  'note',
                  'The app saves the new login for this panel by itself.',
                  'برنامه ورود جدید این پنل را خودش ذخیره می‌کند.',
                  kind: FK.note),
            ]),
          ],
          validate: (s, m) => '${m['newPassword']}'.length < 4
              ? s.p('The new password is too short.', 'رمز جدید خیلی کوتاه است.')
              : null,
          onSave: (m) async {
            String code = '';
            if (twoFactor) {
              final c = await _code(context, panel);
              if (c == null || c.isEmpty) throw Exception(s.p('A code is needed.', 'کد لازم است.'));
              code = c;
            }
            await api.post('${_settingBase(api)}/updateUser', json: {
              'oldUsername': '${m['oldUsername']}'.trim(),
              'oldPassword': '${m['oldPassword']}',
              'newUsername': '${m['newUsername']}'.trim(),
              'newPassword': '${m['newPassword']}',
              'twoFactorCode': code,
            });
            if (panel.username.isNotEmpty && context.mounted) {
              await _updatePanel(context, panel, {
                'username': '${m['newUsername']}'.trim(),
                'password': '${m['newPassword']}',
              });
            }
          },
        ),
      ),
    );
    if (saved == true && context.mounted) Navigator.pop(context);
  }

  Future<void> _twoFactorOn(BuildContext context) async {
    final s = S.of(context);
    final secret = randomString(32, chars: 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567');
    final ok = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => TwoFactorSetupScreen(secret: secret)));
    if (ok != true || !context.mounted) return;
    final done = await runBusy(context, () async {
      final all = Map<String, dynamic>.from(await api.panelSettings())
        ..removeWhere((k, _) => k.startsWith('has'));
      all['twoFactorEnable'] = true;
      all['twoFactorToken'] = secret;
      await api.savePanelSettings(all);
    }, done: s.p('Two-factor sign-in is on.', 'ورود دومرحله‌ای روشن شد.'));
    if (done && context.mounted) {
      await _updatePanel(context, panel, {'totpSecret': secret});
      if (context.mounted) Navigator.pop(context);
    }
  }

  Future<void> _twoFactorOff(BuildContext context) async {
    final s = S.of(context);
    if (!await confirmDialog(context,
            title: s.p('Turn off two-factor sign-in?', 'ورود دومرحله‌ای خاموش شود؟'),
            message: s.p('Signing in will need only the password again.',
                'ورود دوباره فقط با رمز انجام می‌شود.'),
            action: s.p('Turn off', 'خاموش کن'),
            danger: true) ||
        !context.mounted) {
      return;
    }
    final code = await _code(context, panel);
    if (code == null || code.isEmpty || !context.mounted) return;
    final done = await runBusy(context, () async {
      final all = Map<String, dynamic>.from(await api.panelSettings())
        ..removeWhere((k, _) => k.startsWith('has'));
      all['twoFactorEnable'] = false;
      all['twoFactorToken'] = '';
      all['twoFactorCode'] = code;
      await api.savePanelSettings(all);
    }, done: s.p('Two-factor sign-in is off.', 'ورود دومرحله‌ای خاموش شد.'));
    if (done && context.mounted) {
      await _updatePanel(context, panel, {'totpSecret': ''});
      if (context.mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final title = s.p('Account and security', 'حساب و امنیت');
    return LoadPage<Map<String, dynamic>>(
      title: title,
      load: api.panelSettings,
      builder: (context, st) {
        final tfa = st['twoFactorEnable'] == true;
        return Scaffold(
          appBar: AppBar(title: Text(title)),
          body: ListView(
            padding: pagePad(context),
            children: [
              GlassCard(
                title: s.p('Sign-in', 'ورود'),
                icon: Icons.key_rounded,
                children: [
                  KV(s.p('Username', 'نام کاربری'),
                      panel.username.isEmpty ? '-' : panel.username,
                      ltr: true),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => _changeLogin(context, tfa),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(s.p('Change username or password', 'تغییر نام کاربری یا رمز')),
                  ),
                ],
              ),
              GlassCard(
                title: s.p('Two-factor sign-in', 'ورود دومرحله‌ای'),
                icon: Icons.verified_user_outlined,
                trailing: Switch(
                  value: tfa,
                  onChanged: (v) => v ? _twoFactorOn(context) : _twoFactorOff(context),
                ),
                children: [
                  Text(
                    tfa
                        ? s.p('On: signing in needs a 6-digit code from an authenticator app.',
                            'روشن: ورود به کد ۶ رقمی برنامهٔ احراز هویت نیاز دارد.')
                        : s.p('Off: the password alone signs in.', 'خاموش: فقط رمز برای ورود کافی است.'),
                    style: TextStyle(fontSize: 12.5, color: SoftColors.of(context).muted),
                  ),
                  if (tfa) ...[
                    const SizedBox(height: 6),
                    Text(
                      panel.totpSecret.isNotEmpty
                          ? s.p('This app keeps the secret and makes the codes itself.',
                              'این برنامه کلید را دارد و کدها را خودش می‌سازد.')
                          : s.p('The app asks you for a code when it signs in.',
                              'برنامه موقع ورود کد را از شما می‌پرسد.'),
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ],
                ],
              ),
              if (api.isV3)
                MenuRow(
                  icon: Icons.vpn_key_outlined,
                  title: s.p('API tokens', 'توکن‌های API'),
                  subtitle: s.p('Keys for scripts, bots and nodes', 'کلید برای اسکریپت، ربات و نودها'),
                  onTap: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => ApiTokensScreen(api: api))),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Shows the new secret as a QR code and checks one code from the
/// authenticator app before it is turned on. Pops `true` when the code fits.
class TwoFactorSetupScreen extends StatefulWidget {
  const TwoFactorSetupScreen({super.key, required this.secret});

  final String secret;

  @override
  State<TwoFactorSetupScreen> createState() => _TwoFactorSetupScreenState();
}

class _TwoFactorSetupScreenState extends State<TwoFactorSetupScreen> {
  final _code = TextEditingController();
  String? _error;

  String get _uri => Uri(
        scheme: 'otpauth',
        host: 'totp',
        path: '/3x-ui:Administrator',
        queryParameters: {
          'issuer': '3x-ui',
          'secret': widget.secret,
          'algorithm': 'SHA1',
          'digits': '6',
          'period': '30',
        },
      ).toString();

  /// Accepts the code of the previous, current or next 30 s step.
  bool _fits(String code) {
    final now = DateTime.now();
    return [-30, 0, 30].any(
        (d) => totpCode(widget.secret, now: now.add(Duration(seconds: d))) == code.trim());
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _check() {
    final s = S.of(context);
    if (_fits(_code.text)) {
      Navigator.pop(context, true);
    } else {
      setState(() => _error = s.p('This code does not fit. Check the phone’s clock.',
          'این کد درست نیست. ساعت گوشی را چک کنید.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.p('Turn on two-factor sign-in', 'روشن کردن ورود دومرحله‌ای'))),
      body: ListView(
        padding: pagePad(context),
        children: [
          Note(s.p(
              '1. Scan this code with an authenticator app (Google Authenticator, Aegis…).\n'
                  '2. Type the 6-digit code it shows.',
              '۱. این کد را با یک برنامهٔ احراز هویت مثل ${ltr('Google Authenticator')} یا ${ltr('Aegis')} اسکن کنید.\n'
                  '۲. کد ۶ رقمی‌ای که نشان می‌دهد را وارد کنید.')),
          GlassCard(children: [
            QrBox(data: _uri),
            KV(s.p('Secret', 'کلید'), widget.secret,
                ltr: true, onTap: () => copyText(context, widget.secret)),
          ]),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            maxLength: 6,
            decoration: InputDecoration(
              labelText: s.p('Code from the app', 'کد برنامه'),
              hintText: '123456',
              errorText: _error,
            ),
            onSubmitted: (_) => _check(),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _check,
            icon: const Icon(Icons.check_rounded),
            label: Text(s.p('Check and turn on', 'بررسی و روشن کردن')),
          ),
        ],
      ),
    );
  }
}

const _scopes = ['admin', 'monitor', 'node-admin', 'node-sync'];

String _scopeLabel(S s, Object? v) => switch (v) {
      'admin' => s.p('Admin: everything', 'مدیر: همه چیز'),
      'monitor' => s.p('Monitor: read only', 'ناظر: فقط خواندن'),
      'node-admin' => s.p('Node admin: manage this panel as a node', 'مدیر نود: مدیریت این پنل به‌عنوان نود'),
      'node-sync' => s.p('Node sync: for a master panel', 'همگام‌سازی نود: برای پنل اصلی'),
      _ => '$v',
    };

String _scopeShort(S s, Object? v) => switch (v) {
      'admin' => s.p('Admin', 'مدیر'),
      'monitor' => s.p('Monitor', 'ناظر'),
      'node-admin' => s.p('Node', 'نود'),
      'node-sync' => s.p('Sync', 'همگام'),
      _ => '$v',
    };

Color _scopeColor(Object? v) => switch (v) {
      'admin' => badColor,
      'monitor' => Colors.blue,
      'node-admin' => Colors.purple,
      _ => Colors.amber.shade700,
    };

/// The panel's API tokens. A new token is shown only once.
class ApiTokensScreen extends StatelessWidget {
  const ApiTokensScreen({super.key, required this.api});

  final PanelApi api;

  static const _t = '/panel/api/setting/apiTokens';

  static bool _expired(Rec r) {
    final e = _when(r['expiresAt']);
    return e != null && e.isBefore(DateTime.now());
  }

  Future<void> _add(BuildContext context, VoidCallback reload) async {
    final s = S.of(context);
    String? token;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MapFormScreen(
          title: s.p('New API token', 'توکن API جدید'),
          initial: {'name': '', 'scope': 'admin', 'expiresAt': 0},
          groups: [
            FGroup('Token', 'توکن', Icons.vpn_key_outlined, [
              const FF('name', 'Name', 'نام', required: true, hint: 'bot'),
              const FF('scope', 'Access', 'دسترسی',
                  kind: FK.select, options: _scopes, optionLabel: _scopeLabel),
              const FF('expiresAt', 'Expires', 'انقضا',
                  kind: FK.date, help: ('Empty: never.', 'خالی: هیچ‌وقت.')),
              const FF(
                  'note',
                  'The token is shown only once, right after it is made. Keep it somewhere safe.',
                  'توکن فقط یک بار، همین بعد از ساخت، نشان داده می‌شود. جای امنی نگهش دارید.',
                  kind: FK.note),
            ]),
          ],
          onSave: (m) async {
            final res = asMap(await api.post('$_t/create', json: {
              'name': '${m['name']}'.trim(),
              'scope': m['scope'],
              'expiresAt': asInt(m['expiresAt']) ?? 0,
            }));
            token = asStr(res['token']);
          },
        ),
      ),
    );
    if (saved != true || !context.mounted) return;
    reload();
    if (token != null && token!.isNotEmpty) await showSecretOnce(context, token!);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return RecordsScreen(
      title: s.p('API tokens', 'توکن‌های API'),
      load: () async => [for (final r in asList(await api.get(_t))) asMap(r)],
      id: (r) => '${r['id']}',
      name: (r) => '${r['name']}',
      search: (r) => '${r['name']} ${r['scope']}',
      emptyIcon: Icons.vpn_key_outlined,
      emptyTitle: s.p('No token yet', 'هنوز توکنی نیست'),
      onAdd: _add,
      addLabel: s.p('New token', 'توکن جدید'),
      dateOf: (r) => _when(r['createdAt']),
      dim: (r) => r['enabled'] != true || _expired(r),
      filters: [
        TFilter('on', s.p('Active', 'فعال'), (r) => r['enabled'] == true && !_expired(r),
            color: okColor),
        TFilter('off', s.p('Off', 'خاموش'), (r) => r['enabled'] != true),
        TFilter('expired', s.p('Expired', 'منقضی'), _expired, color: badColor),
      ],
      cols: [
        TCol(s.p('Name', 'نام'), (c, r) {
          final on = r['enabled'] == true && !_expired(r);
          return Cell2('${r['name']}',
              bottom: fmtDate(_when(r['createdAt'])),
              leading: Dot(on ? okColor : SoftColors.of(c).muted, glow: on));
        }, sort: (r) => '${r['name']}'.toLowerCase(), flex: 5),
        TCol(s.p('Access', 'دسترسی'),
            (c, r) => Pill(_scopeShort(s, r['scope']), color: _scopeColor(r['scope'])),
            sort: (r) => '${r['scope']}', flex: 3),
        TCol(s.p('Expires', 'انقضا'), (c, r) {
          final e = _when(r['expiresAt']);
          return Text(e == null ? s.p('Never', 'هرگز') : fmtDate(e),
              style: TextStyle(fontSize: 12, color: _expired(r) ? badColor : null));
        }, sort: (r) => asInt(r['expiresAt']) ?? 0, flex: 4, end: true),
      ],
      actions: (context, r, reload) => [
        Act(r['enabled'] == true ? Icons.toggle_off_outlined : Icons.toggle_on_outlined,
            r['enabled'] == true ? s.p('Turn off', 'خاموش کن') : s.p('Turn on', 'روشن کن'), () async {
          if (await runBusy(
              context,
              () => api.post('$_t/setEnabled/${r['id']}',
                  json: {'enabled': r['enabled'] != true, 'expectedScope': r['scope']}))) {
            reload();
          }
        }),
        Act(Icons.delete_outline_rounded, s.t('delete'), () async {
          if (await confirmDialog(context,
                  title: s.p('Delete "${r['name']}"?', '«${r['name']}» حذف شود؟'),
                  message: s.p('Anything using this token stops working at once.',
                      'هر چیزی که از این توکن استفاده می‌کند فوراً از کار می‌افتد.'),
                  action: s.t('delete'),
                  danger: true) &&
              context.mounted &&
              await runBusy(context,
                  () => api.post('$_t/delete/${r['id']}', json: {'expectedScope': r['scope']}))) {
            reload();
          }
        }, danger: true),
      ],
    );
  }
}

/// Dialog with a secret that cannot be shown again.
Future<void> showSecretOnce(BuildContext context, String secret) {
  final s = S.of(context);
  return showGlassDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(s.p('Copy it now', 'همین حالا کپی کنید')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s.p('It will not be shown again.', 'دیگر نشان داده نمی‌شود.')),
          const SizedBox(height: 10),
          SelectableText(secret,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
        ],
      ),
      actions: [
        TextButton.icon(
            onPressed: () => copyText(ctx, secret),
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: Text(s.t('copy'))),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('done'))),
      ],
    ),
  );
}

const _strategies = ['random', 'roundRobin', 'leastPing', 'leastLoad'];

String _strategyLabel(S s, Object? v) => switch (v) {
      'random' => s.p('Random', 'تصادفی'),
      'roundRobin' => s.p('Round robin (in turn)', 'نوبتی'),
      'leastPing' => s.p('Lowest ping', 'کمترین پینگ'),
      'leastLoad' => s.p('Least load (weights)', 'کمترین بار (وزن‌دار)'),
      _ => '$v',
    };

String _problemText(S s, Rec p) {
  final ids = asList(p['inboundIds']).join(', ');
  final d = '${p['detail'] ?? ''}';
  return switch (p['code']) {
    'unknown_inbound' => s.p('Inbounds that no longer exist: $ids', 'اینباندهایی که دیگر نیستند: $ids'),
    'disabled_inbound' => s.p('Disabled inbounds: $ids', 'اینباندهای خاموش: $ids'),
    'json_incapable_protocol' => s.p('Not usable in JSON subscriptions ($d): $ids',
        'در اشتراک JSON قابل استفاده نیست ($d): $ids'),
    'no_members' => s.p('No inbound picked.', 'هیچ اینباندی انتخاب نشده.'),
    'inbound_without_clients' => s.p('Inbounds with no users: $ids', 'اینباندهای بدون کاربر: $ids'),
    'hosts_excluded_from_json' =>
      s.p('Their hosts are left out of JSON subscriptions: $ids', 'هاست‌هایشان در اشتراک JSON نمی‌آید: $ids'),
    _ => '${p['code']} $ids $d'.trim(),
  };
}

/// Balancers the panel puts into users' JSON subscriptions: the client
/// picks among the chosen inbounds by itself.
class SubBalancersScreen extends StatelessWidget {
  const SubBalancersScreen({super.key, required this.api});

  final PanelApi api;

  static const _b = '/panel/api/sub-balancers';

  static Map<String, Object> _form(FMap m, {bool? enabled}) {
    final weights = <String, double>{
      for (final e in asMap(m['memberWeights']).entries)
        if (double.tryParse('${e.value}') != null && int.tryParse(e.key.trim()) != null)
          e.key.trim(): double.parse('${e.value}'),
    };
    return {
      'remark': '${m['remark'] ?? ''}'.trim(),
      'strategy': '${m['strategy'] ?? 'random'}',
      'inboundIds': [for (final i in asList(m['inboundIds'])) '$i'],
      'sortOrder': '${math.max(1, asInt(m['sortOrder']) ?? 1)}',
      'enabled': '${enabled ?? m['enabled'] != false}',
      if (m['strategy'] == 'leastLoad' && weights.isNotEmpty) 'memberWeights': jsonEncode(weights),
    };
  }

  Future<void> _edit(BuildContext context, VoidCallback reload, [Rec? old]) async {
    final s = S.of(context);
    var inbounds = <InboundInfo>[];
    if (!await runBusy(context, () async => inbounds = await api.inbounds(), quiet: true) ||
        !context.mounted) {
      return;
    }
    final names = {for (final i in inbounds) if (i.id != null) i.id!: '${i.remark} · ${i.protocol}'};
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MapFormScreen(
          title: old == null
              ? s.p('New subscription balancer', 'بالانسر اشتراک جدید')
              : s.p('Edit balancer', 'ویرایش بالانسر'),
          initial: {
            'remark': old?['remark'] ?? '',
            'strategy': old?['strategy'] ?? 'random',
            'inboundIds': [...asList(old?['inboundIds']).map((e) => asInt(e))],
            'memberWeights': asMap(old?['memberWeights']),
            'sortOrder': asInt(old?['sortOrder']) ?? 1,
            'enabled': old?['enabled'] ?? true,
          },
          groups: [
            FGroup('Balancer', 'بالانسر', Icons.balance_rounded, [
              const FF('remark', 'Name', 'نام', required: true, hint: 'auto-fastest'),
              const FF('strategy', 'How to pick', 'روش انتخاب',
                  kind: FK.select, options: _strategies, optionLabel: _strategyLabel),
              FF('inboundIds', 'Inbounds', 'اینباندها',
                  kind: FK.multi,
                  options: names.keys.toList(),
                  optionLabel: (s, v) => names[asInt(v)] ?? '$v'),
              const FF('memberWeights', 'Weights', 'وزن‌ها',
                  kind: FK.pairs,
                  hint: '3: 0.5',
                  help: ('One "inbound id: weight" per line; missing ones count as 1.',
                      'هر خط «شناسهٔ اینباند: وزن»؛ نبودن یعنی ۱.'),
                  showIf: _leastLoad),
              const FF('sortOrder', 'Order', 'ترتیب', kind: FK.number, def: 1),
              const FF('enabled', 'On', 'روشن', kind: FK.toggle),
              const FF(
                  'note',
                  'Users’ JSON subscriptions get one balancer over these inbounds; the app on the phone picks the server.',
                  'اشتراک JSON کاربران یک بالانسر روی این اینباندها می‌گیرد؛ برنامهٔ گوشی سرور را انتخاب می‌کند.',
                  kind: FK.note),
            ]),
          ],
          onSave: (m) =>
              api.post(old == null ? _b : '$_b/${old['id']}', form: _form(m)),
        ),
      ),
    );
    if (saved == true) reload();
  }

  static bool _leastLoad(FMap m) => m['strategy'] == 'leastLoad';

  static Rec _flat(Object? v) {
    final r = asMap(v);
    final inner = r['subBalancer'] ?? r['SubBalancer'];
    return inner is Map ? {...asMap(inner), 'problems': r['problems']} : r;
  }

  void _open(BuildContext context, Rec r, VoidCallback reload) {
    final s = S.of(context);
    final problems = [for (final p in asList(r['problems'])) asMap(p)];
    showActions(
      context,
      '${r['remark']}',
      [
        Act(Icons.edit_outlined, s.t('edit'), () => _edit(context, reload, r)),
        Act(r['enabled'] == true ? Icons.toggle_off_outlined : Icons.toggle_on_outlined,
            r['enabled'] == true ? s.p('Turn off', 'خاموش کن') : s.p('Turn on', 'روشن کن'), () async {
          if (await runBusy(context,
              () => api.post('$_b/${r['id']}', form: _form(r, enabled: r['enabled'] != true)))) {
            reload();
          }
        }),
        Act(Icons.delete_outline_rounded, s.t('delete'), () async {
          if (await confirmDialog(context,
                  title: s.p('Delete "${r['remark']}"?', '«${r['remark']}» حذف شود؟'),
                  action: s.t('delete'),
                  danger: true) &&
              context.mounted &&
              await runBusy(context, () => api.post('$_b/${r['id']}/del'))) {
            reload();
          }
        }, danger: true),
      ],
      top: problems.isEmpty
          ? null
          : Column(children: [
              for (final p in problems)
                Note(_problemText(s, p), color: Colors.orange, icon: Icons.warning_amber_rounded),
            ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return RecordsScreen(
      title: s.p('Subscription balancers', 'بالانسرهای اشتراک'),
      load: () async => [for (final r in asList(await api.get(_b))) _flat(r)],
      id: (r) => '${r['id']}',
      search: (r) => '${r['remark']} ${r['strategy']}',
      emptyIcon: Icons.balance_rounded,
      emptyTitle: s.p('No balancer yet', 'هنوز بالانسری نیست'),
      onAdd: _edit,
      addLabel: s.p('New balancer', 'بالانسر جدید'),
      onTap: _open,
      dim: (r) => r['enabled'] != true,
      filters: [
        TFilter('problems', s.p('With warnings', 'با هشدار'), (r) => asList(r['problems']).isNotEmpty,
            color: Colors.orange),
        TFilter('off', s.p('Off', 'خاموش'), (r) => r['enabled'] != true),
      ],
      cols: [
        TCol(s.p('Balancer', 'بالانسر'), (c, r) {
          final warn = asList(r['problems']).isNotEmpty;
          return Cell2('${r['remark']}',
              bottom: _strategyLabel(s, r['strategy']),
              leading: warn
                  ? const Icon(Icons.warning_amber_rounded, size: 18, color: Colors.orange)
                  : Dot(r['enabled'] == true ? okColor : SoftColors.of(c).muted));
        }, sort: (r) => '${r['remark']}'.toLowerCase(), flex: 5),
        TCol(s.t('inbounds'), (c, r) => Text(ltr('${asList(r['inboundIds']).length}')),
            sort: (r) => asList(r['inboundIds']).length, flex: 2, end: true),
        TCol(s.p('Order', 'ترتیب'), (c, r) => Text(ltr('${r['sortOrder'] ?? ''}')),
            sort: (r) => asInt(r['sortOrder']) ?? 0, flex: 2, end: true),
      ],
    );
  }
}
