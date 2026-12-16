import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../api/outbound_links.dart';
import '../api/panel_api.dart';
import '../l10n.dart';
import '../theme.dart';
import '../utils/files.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../utils/xray_edit.dart';
import '../utils/xray_template.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/records_screen.dart';
import 'json_editor_screen.dart';
import 'outbound_form.dart';
import 'server_screens.dart';
import 'vpn_screens.dart';
import 'xray_common.dart';
import 'xray_pages.dart';

/// The outbounds of the panel's Xray template, with their traffic and
/// connection tests. Outbounds from subscriptions are listed read-only.
class OutboundsScreen extends StatefulWidget {
  const OutboundsScreen({super.key, required this.api});

  final PanelApi api;

  @override
  State<OutboundsScreen> createState() => _OutboundsScreenState();
}

class _Row {
  _Row(this.out, this.index, {this.sub = false});

  final Map<String, dynamic> out;
  final int index;
  final bool sub;

  String get tag => asStr(out['tag']) ?? '';
  String get protocol => asStr(out['protocol']) ?? '?';
}

class _OutboundsScreenState extends State<OutboundsScreen> with XrayTemplateEditor {
  @override
  PanelApi get api => widget.api;

  Map<String, Rec> _traffic = {};
  final Map<String, Rec> _tests = {};
  final Set<String> _testing = {};
  Set<String> _picked = {};

  @override
  void initState() {
    super.initState();
    loadTemplate();
  }

  @override
  Future<void> onTemplateLoaded() async {
    if (!api.isV3) return;
    try {
      final rows = asList(await api.get('/panel/api/xray/getOutboundsTraffic'));
      if (mounted) {
        setState(() => _traffic = {for (final r in rows) '${asMap(r)['tag']}': asMap(r)});
      }
    } catch (_) {
      // The list works without traffic.
    }
  }

  List<_Row> get _rows => [
        for (final (i, o) in tpl!.outbounds.indexed)
          // Loopbacks the panel makes for balancer fallbacks stay hidden.
          if (!'${o['tag']}'.startsWith('_bl_')) _Row(o, i),
        for (final o in asList(api.xrayExtras['subscriptionOutbounds']))
          _Row(asMap(o), -1, sub: true),
      ];

  int _used(_Row r) => asInt(_traffic[r.tag]?['total']) ?? 0;

  Map<String, dynamic>? _ovpn(String tag) {
    final v = asMap(api.xrayExtras['openvpnStatuses'])[tag];
    return v is Map ? asMap(v) : null;
  }

  // ------------------------------------------------------------------- edit

  Future<void> _edit(int? index, Map<String, dynamic> initial) async {
    final t = tpl!;
    final oldTag = index == null ? null : asStr(t.outbounds[index]['tag']);
    final o = await editOutbound(
      context,
      initial: initial,
      isNew: index == null,
      takenTags: {...t.outboundTags, ...api.extraOutboundTags}..remove(oldTag),
      dialers: [...t.outboundTags, ...api.extraOutboundTags],
      inboundTags: {
        ...t.inboundTags,
        for (final x in asList(api.xrayExtras['inboundTags'])) '$x',
      }.toList(),
      openvpn: api.xrayExtras['openvpnEnabled'] == true || initial['protocol'] == 'openvpn',
    );
    if (o == null) return;
    change(() {
      if (index == null) {
        t.outbounds.add(o);
      } else {
        t.outbounds[index] = o;
        t.renameOutbound(oldTag ?? '', '${o['tag']}');
      }
    });
  }

  void _add() {
    final s = S.of(context);
    showActions(context, s.t('add_outbound'), [
      Act(Icons.link_rounded, s.t('out_from_link'), _fromLink, hint: s.t('out_from_link_hint')),
      Act(Icons.tune_rounded, s.p('Fill in a form', 'پر کردن فرم'),
          () => _edit(null, newOutbound('vless')),
          hint: s.p('Every protocol the panel has', 'همهٔ پروتکل‌های پنل')),
      Act(Icons.rss_feed_rounded, s.p('From a subscription', 'از لینک اشتراک'),
          () => _open(OutboundSubsScreen(api: api))),
      if (api.isV3) ...[
        Act(Icons.cloud_outlined, 'Cloudflare WARP', () => _open(WarpScreen(api: api))),
        Act(Icons.shield_outlined, 'NordVPN', () => _open(NordScreen(api: api))),
        Act(Icons.vpn_lock_outlined, 'Private Internet Access (PIA)',
            () => _open(PiaScreen(api: api))),
      ],
      Act(Icons.data_object_rounded, s.p('From JSON', 'از JSON'), _fromJson,
          hint: s.p('One outbound or a whole list', 'یک خروجی یا یک لیست کامل')),
    ]);
  }

  /// Those pages change the template on the panel, so it is read again.
  Future<void> _open(Widget page) async {
    final s = S.of(context);
    if (dirty) {
      showSnack(context, s.p('Save your changes first.', 'اول تغییرها را ذخیره کنید.'), error: true);
      return;
    }
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) loadTemplate();
  }

  Future<void> _fromLink() async {
    final s = S.of(context);
    final text = await askText(context, s.t('out_from_link'),
        hint: s.t('out_from_link_hint'), multiline: true);
    if (text == null || text.isEmpty || !mounted) return;
    final links = text.split(RegExp(r'\s+')).where((l) => l.contains('://')).toList();
    try {
      if (links.length <= 1) {
        await _edit(null, outboundFromLink(text));
        return;
      }
      final made = [for (final l in links) outboundFromLink(l)];
      change(() {
        for (final o in made) {
          o['tag'] = tpl!.uniqueTag(asStr(o['tag']) ?? '');
          tpl!.outbounds.add(o);
        }
      });
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    }
  }

  Future<void> _fromJson() async {
    final s = S.of(context);
    final v = await Navigator.push<Object?>(
        context,
        MaterialPageRoute(
            builder: (_) => JsonEditorScreen(title: s.p('From JSON', 'از JSON'), initial: '[]')));
    if (v == null || !mounted) return;
    _import(v);
  }

  void _import(Object? v) {
    final s = S.of(context);
    final list = v is List
        ? v
        : v is Map && v['outbounds'] is List
            ? v['outbounds'] as List
            : [v];
    final good = [
      for (final o in list)
        if (asMap(o)['protocol'] is String) asMap(o)
    ];
    if (good.isEmpty) {
      showSnack(context, s.p('No outbound found in this JSON.', 'خروجی‌ای در این JSON نیست.'),
          error: true);
      return;
    }
    change(() {
      for (final o in good) {
        o['tag'] = tpl!.uniqueTag(asStr(o['tag']) ?? '');
        tpl!.outbounds.add(o);
      }
    });
    showSnack(context, s.p('${good.length} added. Save to apply.', '${good.length} تا اضافه شد. برای اعمال ذخیره کنید.'));
  }

  Future<void> _delete(Set<String> tags) async {
    final s = S.of(context);
    final t = tpl!;
    final lost = tags.fold<int>(0, (a, tag) => a + t.rulesLosing(tag));
    final ok = await confirmDialog(context,
        title: tags.length == 1
            ? s.t('delete_outbound_q')
            : s.p('Delete ${tags.length} outbounds?', '${tags.length} خروجی حذف شود؟'),
        message: [
          tags.take(5).join('\n'),
          if (lost > 0)
            s.p('$lost routing rules that only used them go too.',
                '$lost قانون مسیریابی که فقط به این‌ها می‌رفت هم حذف می‌شود.'),
        ].join('\n\n'),
        action: s.t('delete'),
        danger: true);
    if (!ok) return;
    change(() {
      t.removeOutbounds(tags);
      _picked = {};
    });
  }

  // ------------------------------------------------------------------- test

  Future<void> _test(List<_Row> rows, String mode) async {
    final all = jsonEncode([for (final r in _rows) r.out]);
    final list = rows
        .where((r) => !const {'blackhole', 'loopback', 'dns'}.contains(r.protocol))
        .toList();
    setState(() => _testing.addAll(list.map((r) => r.tag)));
    try {
      // The panel takes 50 at a time; smaller parts show results sooner.
      for (var i = 0; i < list.length; i += 10) {
        final part = list.sublist(i, min(i + 10, list.length));
        final res = asList(await api.post('/panel/api/xray/testOutbounds',
            form: {
              'outbounds': jsonEncode([for (final r in part) r.out]),
              'allOutbounds': all,
              'mode': mode,
            },
            timeout: const Duration(seconds: 90)));
        if (!mounted) return;
        setState(() {
          for (final (n, r) in res.indexed) {
            final m = asMap(r);
            _tests[asStr(m['tag']) ?? part[n].tag] = m;
          }
          _testing.removeAll(part.map((r) => r.tag));
        });
      }
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(_testing.clear);
    }
  }

  void _testInfo(_Row r) {
    final s = S.of(context);
    final t = _tests[r.tag]!;
    final eg = asMap(t['egress']);
    String? ms(String k) => (asInt(t[k]) ?? 0) > 0 ? ltr('${t[k]} ms') : null;
    final rows = [
      (s.p('Result', 'نتیجه'), t['success'] == true ? s.p('Works', 'کار می‌کند') : '${t['error'] ?? s.p('Failed', 'ناموفق')}'),
      (s.p('Delay', 'تأخیر'), ms('delay')),
      (s.p('Connect', 'اتصال'), ms('connectMs')),
      ('TLS', ms('tlsMs')),
      (s.p('First byte', 'اولین بایت'), ms('ttfbMs')),
      ('HTTP', (asInt(t['httpStatus']) ?? 0) > 0 ? '${t['httpStatus']}' : null),
      (s.p('Exit IPv4', 'IPv4 خروجی'), asStr(eg['ipv4'])),
      (s.p('Exit IPv6', 'IPv6 خروجی'), asStr(eg['ipv6'])),
      (s.p('Country', 'کشور'), asStr(eg['country'])),
      ('WARP', asStr(eg['warp'])),
    ];
    showActions(context, r.tag, _acts(r),
        top: Column(children: [
          for (final (k, v) in rows)
            if (v != null && v.isNotEmpty) KV(k, v),
          for (final e in asList(t['endpoints']))
            KV('${asMap(e)['address'] ?? ''}',
                asMap(e)['success'] == true
                    ? ltr('${asMap(e)['delay'] ?? ''} ms')
                    : '${asMap(e)['error'] ?? '-'}',
                ltr: true),
        ]));
  }

  // ---------------------------------------------------------------- actions

  List<Act> _acts(_Row r) {
    final s = S.of(context);
    final t = tpl!;
    final n = t.outbounds.length;
    final i = r.index;
    void move(int to) => change(() => t.outbounds.insert(to, t.outbounds.removeAt(i)));
    return [
      if (!r.sub) Act(Icons.edit_outlined, s.t('edit'), () => _edit(i, r.out)),
      if (r.sub)
        Act(Icons.rss_feed_rounded, s.p('Comes from a subscription', 'از لینک اشتراک آمده'),
            () => _open(OutboundSubsScreen(api: api)),
            hint: s.p('Edit it there', 'از همان‌جا ویرایش می‌شود')),
      if (api.isV3) ...[
        Act(Icons.speed_rounded, s.p('Test', 'تست'), () => _test([r], ''),
            hint: s.p('Real request through it, with its exit IP',
                'یک درخواست واقعی از آن، همراه آی‌پی خروجی')),
        Act(Icons.bolt_rounded, s.p('Quick TCP test', 'تست سریع TCP'), () => _test([r], 'tcp')),
        Act(Icons.restart_alt_rounded, s.p('Reset its traffic', 'صفر کردن مصرف'), () async {
          if (await runBusy(context, () => _resetTraffic(r.tag))) onTemplateLoaded();
        }),
        if (r.protocol == 'openvpn')
          Act(Icons.sync_rounded, s.p('Reconnect OpenVPN', 'اتصال دوبارهٔ OpenVPN'), () async {
            if (await runBusy(
                context,
                () => api.post('/panel/api/xray/reconnectOpenVPN', form: {'tag': r.tag}))) {
              loadTemplate();
            }
          }),
      ],
      Act(Icons.copy_rounded, s.p('Copy JSON', 'کپی JSON'),
          () => copyText(context, JsonEditorScreen.pretty(r.out))),
      if (!r.sub) ...[
        Act(Icons.copy_all_rounded, s.p('Duplicate', 'ساخت کپی'), () {
          final o = deepCopy(r.out);
          o['tag'] = t.uniqueTag('${r.tag}-copy');
          _edit(null, o);
        }),
        if (i > 0) Act(Icons.star_outline_rounded, s.t('make_default'), () => move(0)),
        if (i > 0) Act(Icons.arrow_upward_rounded, s.t('move_up'), () => move(i - 1)),
        if (i < n - 1) Act(Icons.arrow_downward_rounded, s.t('move_down'), () => move(i + 1)),
        Act(Icons.delete_outline_rounded, s.t('delete'), () => _delete({r.tag}), danger: true),
      ],
    ];
  }

  Future<void> _resetTraffic(String tag) =>
      api.post('/panel/api/xray/resetOutboundsTraffic', form: {'tag': tag});

  void _menu() {
    final s = S.of(context);
    showActions(context, s.t('outbounds'), [
      if (api.isV3) ...[
        Act(Icons.speed_rounded, s.p('Test all', 'تست همه'), () => _test(_rows, '')),
        Act(Icons.bolt_rounded, s.p('Quick TCP test of all', 'تست سریع TCP همه'),
            () => _test(_rows, 'tcp')),
        Act(Icons.rss_feed_rounded, s.p('Outbound subscriptions', 'اشتراک‌های خروجی'),
            () => _open(OutboundSubsScreen(api: api))),
        Act(Icons.restart_alt_rounded, s.p('Reset all traffic', 'صفر کردن مصرف همه'), () async {
          if (await confirmDialog(context,
                  title: s.p('Reset the traffic of all outbounds?', 'مصرف همهٔ خروجی‌ها صفر شود؟'),
                  action: s.p('Reset', 'صفر کردن'),
                  danger: true) &&
              mounted &&
              await runBusy(context, () => _resetTraffic('-alltags-'))) {
            onTemplateLoaded();
          }
        }),
      ],
      Act(Icons.upload_file_rounded, s.p('Import from a file', 'ورود از فایل'), () async {
        final text = await AppFiles.openText();
        if (text == null || !mounted) return;
        try {
          _import(jsonDecode(text));
        } on FormatException {
          if (mounted) showSnack(context, s.p('This is not JSON.', 'این فایل JSON نیست.'), error: true);
        }
      }),
      Act(
          Icons.download_rounded,
          s.p('Export to a file', 'خروجی گرفتن در فایل'),
          () => saveTextFile(
              context, 'outbounds.json', JsonEditorScreen.pretty(tpl!.outbounds))),
    ]);
  }

  // ------------------------------------------------------------------ build

  Widget _testCell(BuildContext context, _Row r) {
    final s = S.of(context);
    final g = SoftColors.of(context);
    if (_testing.contains(r.tag)) {
      return const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2));
    }
    final t = _tests[r.tag];
    if (t == null) {
      final o = _ovpn(r.tag);
      return Text(o == null ? '—' : '${o['state']}',
          style: TextStyle(color: g.muted, fontSize: 12));
    }
    final ok = t['success'] == true;
    final c = !ok ? badColor : (asInt(t['delay']) ?? 0) > 800 ? warnColor : okColor;
    return Pill(ok ? '${t['delay']} ms' : s.p('Failed', 'خطا'), color: c, ltr: ok);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final t = tpl;
    final rows = t == null ? const <_Row>[] : _rows;
    final picked = _picked.intersection({for (final r in rows) if (!r.sub) r.tag});
    final body = loadingBody() ??
        ListView(
          padding: pagePad(context),
          children: [
            GlassTable<_Row>(
              rows: rows,
              id: (r) => r.tag,
              search: (r) => '${r.tag} ${r.protocol} ${outboundTarget(r.out) ?? ''}',
              emptyIcon: Icons.call_split_rounded,
              emptyTitle: s.t('no_outbounds'),
              total: api.isV3
                  ? (l) => fmtBytes(l.fold<int>(0, (a, r) => a + _used(r)), decimals: 1)
                  : null,
              filters: [
                TFilter('sub', s.p('Subscription', 'اشتراکی'), (r) => r.sub),
                TFilter('used', s.p('In a rule', 'در قانون'), (r) => t!.rulesUsing(r.tag) > 0),
                TFilter('bad', s.p('Failed test', 'تست ناموفق'),
                    (r) => _tests[r.tag] != null && _tests[r.tag]!['success'] != true,
                    color: badColor),
              ],
              selected: picked,
              onSelect: (v) => setState(() => _picked = v),
              onTap: (r) => _tests[r.tag] != null
                  ? _testInfo(r)
                  : showActions(context, r.tag, _acts(r)),
              cols: [
                TCol(s.p('Outbound', 'خروجی'), (c, r) {
                  final rules = t!.rulesUsing(r.tag);
                  return Cell2(
                    r.tag,
                    leading: Icon(protocolIcon(r.protocol),
                        size: 20, color: Theme.of(c).colorScheme.primary),
                    bottom: [
                      if (r.index == 0) s.t('default_out'),
                      if (r.sub) s.p('subscription', 'اشتراکی'),
                      ltr(_kind(r.out)),
                      if (rules > 0) s.p('$rules rules', '$rules قانون'),
                    ].join(' · '),
                  );
                }, sort: (r) => r.tag.toLowerCase(), flex: 6),
                TCol(s.p('Address', 'آدرس'),
                    (c, r) => Text(outboundTarget(r.out) ?? '—',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: TextDirection.ltr),
                    sort: (r) => outboundTarget(r.out) ?? '',
                    wide: true,
                    flex: 4),
                if (api.isV3) ...[
                  TCol(s.p('Usage', 'مصرف'), (c, r) => Text(fmtBytes(_used(r), decimals: 1)),
                      sort: _used, flex: 3),
                  TCol(s.p('Test', 'تست'), _testCell,
                      sort: (r) => _tests[r.tag]?['success'] == true
                          ? asInt(_tests[r.tag]!['delay']) ?? 0
                          : 1 << 30,
                      flex: 3,
                      end: true),
                ],
              ],
            ),
          ],
        );
    return editorPage(
      title: s.t('outbounds'),
      actions: [
        IconButton(
            tooltip: s.p('More', 'بیشتر'),
            icon: const Icon(Icons.more_horiz_rounded),
            onPressed: _menu),
        IconButton(
            tooltip: s.t('add_outbound'), icon: const Icon(Icons.add_rounded), onPressed: _add),
      ],
      body: body,
      bar: picked.isEmpty
          ? null
          : SelectionBar(
              count: picked.length,
              onClear: () => setState(() => _picked = {}),
              onActions: () => showActions(
                  context, s.p('${picked.length} selected', '${picked.length} مورد انتخاب شده'), [
                if (api.isV3)
                  Act(Icons.speed_rounded, s.p('Test', 'تست'),
                      () => _test([for (final r in rows) if (picked.contains(r.tag)) r], '')),
                Act(Icons.delete_outline_rounded, s.t('delete'), () => _delete(picked),
                    danger: true),
              ]),
            ),
    );
  }

  static String _kind(Map<String, dynamic> o) {
    final ss = asMap(o['streamSettings']);
    final net = asStr(ss['network']) ?? '', sec = asStr(ss['security']) ?? '';
    return [
      '${o['protocol']}',
      if (net.isNotEmpty && net != 'tcp' && net != o['protocol']) net,
      if (sec.isNotEmpty && sec != 'none') sec,
    ].join('/');
  }
}
