import 'package:flutter/material.dart';

import '../api/http.dart';
import '../api/panel_api.dart';
import '../l10n.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/live_chart.dart';
import '../widgets/loader.dart';
import '../widgets/map_form.dart';
import '../widgets/records_screen.dart';
import 'server_screens.dart';

const _n = '/panel/api/nodes';

/// What a new node starts with.
const newNode = <String, dynamic>{
  'name': '',
  'remark': '',
  'scheme': 'https',
  'address': '',
  'port': 2053,
  'basePath': '/',
  'apiToken': '',
  'enable': true,
  'allowPrivateAddress': false,
  'tlsVerifyMode': 'verify',
  'pinnedCertSha256': '',
  'inboundSyncMode': 'all',
  'inboundTags': <String>[],
  'outboundTag': '',
};

/// The fields the panel takes for a node. A blank token on an existing node
/// is left out, so the stored one stays.
Rec nodePayload(Rec m, {int? id}) {
  final out = <String, dynamic>{for (final k in newNode.keys) k: m[k] ?? newNode[k], 'id': id ?? 0};
  final token = '${m['apiToken'] ?? ''}'.trim();
  if (token.isEmpty) {
    out.remove('apiToken');
    if (m['clearApiToken'] == true) out['clearApiToken'] = true;
  } else {
    out['apiToken'] = token;
  }
  for (final k in ['name', 'address']) {
    out[k] = '${out[k]}'.trim();
  }
  var path = '${out['basePath']}'.trim();
  if (!path.startsWith('/')) path = '/$path';
  out['basePath'] = path.endsWith('/') ? path : '$path/';
  if (out['inboundSyncMode'] != 'selected') out['inboundTags'] = <String>[];
  if (out['tlsVerifyMode'] != 'pin') out['pinnedCertSha256'] = '';
  return out;
}

/// Servers this panel controls (master and nodes).
class NodesScreen extends StatelessWidget {
  const NodesScreen({super.key, required this.api});

  final PanelApi api;

  static (Color, String) _state(S s, Rec r) {
    if (r['enable'] == false) return (Colors.grey, s.p('Off', 'خاموش'));
    if (r['status'] != 'online') {
      return r['status'] == 'offline'
          ? (badColor, s.p('Offline', 'قطع'))
          : (warnColor, s.p('Not checked', 'بررسی نشده'));
    }
    return '${r['xrayState'] ?? ''}' == 'error'
        ? (warnColor, s.p('Xray error', 'خطای Xray'))
        : (okColor, s.p('Online', 'وصل'));
  }

  Future<void> _form(BuildContext context, VoidCallback reload, [Rec? old]) async {
    final s = S.of(context);
    var outbounds = <String>[];
    if (!await runBusy(context, () async {
      try {
        await api.xrayConfig();
        outbounds = api.extraOutboundTags;
      } catch (_) {}
    }, quiet: true)) {
      return;
    }
    if (!context.mounted) return;
    final id = asInt(old?['id']);
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MapFormScreen(
          title: old == null ? s.p('New node', 'نود جدید') : s.p('Edit node', 'ویرایش نود'),
          initial: {
            for (final k in newNode.keys) k: old?[k] ?? newNode[k],
            'apiToken': '',
            if (old != null) 'hasApiToken': old['hasApiToken'] == true,
            'availableTags': [...asList(old?['inboundTags'])],
          },
          groups: const [],
          groupsOf: (m) => _groups(context, m, outbounds, id),
          onSave: (m) async {
            final body = nodePayload(m, id: id);
            if (body['enable'] == true) {
              final t = asMap(await api.post('$_n/test', json: body));
              if (t['status'] != 'online') {
                throw ApiException(s.p('The node does not answer: ', 'نود جواب نمی‌دهد: ') +
                    ltr('${t['error'] ?? ''}'));
              }
            }
            await api.post(id == null ? '$_n/add' : '$_n/update/$id', json: body);
          },
        ),
      ),
    );
    if (ok == true) reload();
  }

  List<FGroup> _groups(BuildContext context, FMap m, List<String> outbounds, int? id) => [
        FGroup('Connection', 'اتصال', Icons.lan_outlined, [
          const FF('name', 'Name', 'نام', required: true),
          const FF('remark', 'Note', 'یادداشت'),
          const FF('scheme', 'Protocol', 'پروتکل', kind: FK.select, options: ['https', 'http']),
          const FF('address', 'Address', 'آدرس', required: true, hint: 'node1.example.com'),
          const FF('port', 'Panel port', 'پورت پنل', kind: FK.number),
          const FF('basePath', 'Panel path', 'مسیر پنل', hint: '/'),
          FF('apiToken', 'API token', 'توکن API',
              kind: FK.secret,
              hint: m['hasApiToken'] == true ? '••••••' : null,
              help: m['hasApiToken'] == true
                  ? const ('Leave empty to keep the saved token.', 'خالی بگذارید تا توکن ذخیره‌شده بماند.')
                  : const (
                      'Make one in the node’s own panel: Settings › API tokens, scope Node admin.',
                      'در پنل خود نود بسازید: تنظیمات › توکن‌های API، دسترسی مدیر نود.'
                    )),
          if (m['hasApiToken'] == true)
            const FF('clearApiToken', 'Remove the saved token', 'پاک کردن توکن ذخیره‌شده',
                kind: FK.toggle, omitEmpty: true),
          const FF('enable', 'Active', 'فعال', kind: FK.toggle),
          FF('test', 'Test the connection', 'تست اتصال',
              kind: FK.button,
              icon: Icons.network_check_rounded,
              action: (context, m) => _test(context, nodePayload(m, id: id))),
        ]),
        FGroup('Certificate', 'گواهی', Icons.verified_user_outlined, [
          FF('tlsVerifyMode', 'How to check the certificate', 'روش بررسی گواهی',
              kind: FK.select,
              options: const ['verify', 'skip', 'pin', 'mtls'],
              optionLabel: (s, v) => switch (v) {
                    'verify' => s.p('Normal (trusted certificate)', 'معمولی (گواهی معتبر)'),
                    'skip' => s.p('Do not check', 'بررسی نشود'),
                    'pin' => s.p('Only this exact certificate', 'فقط همین گواهی'),
                    _ => s.p('Both sides (mTLS)', 'دوطرفه (mTLS)'),
                  }),
          FF('pinnedCertSha256', 'Certificate SHA-256', 'SHA-256 گواهی',
              showIf: (m) => m['tlsVerifyMode'] == 'pin'),
          FF('fetch', 'Read it from the node', 'گرفتن از خود نود',
              kind: FK.button,
              icon: Icons.download_rounded,
              showIf: (m) => m['tlsVerifyMode'] == 'pin', action: (context, m) async {
            Object? fp;
            if (await runBusy(
                context,
                () async =>
                    fp = await api.post('$_n/certFingerprint', json: nodePayload(m, id: id)),
                quiet: true)) {
              m['pinnedCertSha256'] = '$fp';
            }
          }),
          const FF('allowPrivateAddress', 'Allow a private address', 'اجازهٔ آدرس داخلی',
              kind: FK.toggle),
        ], showIf: (m) => m['scheme'] == 'https'),
        FGroup('Sync', 'همگام‌سازی', Icons.sync_rounded, [
          FF('inboundSyncMode', 'Inbounds', 'اینباندها',
              kind: FK.select,
              options: const ['all', 'selected'],
              optionLabel: (s, v) =>
                  v == 'all' ? s.p('All of them', 'همه') : s.p('Only the chosen ones', 'فقط انتخاب‌شده‌ها')),
          FF('loadTags', 'Read the node’s inbounds', 'خواندن اینباندهای نود',
              kind: FK.button,
              icon: Icons.refresh_rounded,
              showIf: (m) => m['inboundSyncMode'] == 'selected', action: (context, m) async {
            await runBusy(context, () async {
              final l = asList(await api.post('$_n/inbounds', json: nodePayload(m, id: id)));
              m['availableTags'] = [for (final i in l.map(asMap)) '${i['tag']}'];
            }, quiet: true);
          }),
          if (m['inboundSyncMode'] == 'selected')
            FF('inboundTags', 'Chosen inbounds', 'اینباندهای انتخابی',
                kind: FK.multi,
                options: {...asList(m['availableTags']), ...asList(m['inboundTags'])}.toList()),
          FF('outboundTag', 'Reach the node through', 'اتصال به نود از طریق',
              kind: FK.select,
              options: ['', ...outbounds],
              optionLabel: (s, v) => v == null || v == '' ? s.p('Directly', 'مستقیم') : '$v'),
        ]),
      ];

  Future<void> _test(BuildContext context, Rec body) async {
    Rec r = {};
    if (!await runBusy(context, () async => r = asMap(await api.post('$_n/test', json: body)),
        quiet: true)) {
      return;
    }
    if (context.mounted) _showProbe(context, r);
  }

  static void _showProbe(BuildContext context, Rec r) {
    final s = S.of(context);
    final ok = r['status'] == 'online';
    showSnack(
        context,
        ok
            ? s.p('Connected · ', 'وصل شد · ') +
                ltr('${asInt(r['latencyMs'])} ms · ${r['panelVersion']} · Xray ${r['xrayVersion']}')
            : s.p('No answer: ', 'جواب نداد: ') + ltr('${r['error'] ?? ''}'),
        error: !ok);
  }

  Future<void> _update(BuildContext context, List<Rec> rows, bool dev, VoidCallback reload) async {
    final s = S.of(context);
    if (!await confirmDialog(context,
        title: s.p('Update the panel on ${rows.length} nodes?', 'پنل ${rows.length} نود به‌روز شود؟'),
        message: s.p('Each node downloads the new version and restarts its panel.',
            'هر نود نسخهٔ جدید را می‌گیرد و پنلش ری‌استارت می‌شود.'),
        action: s.p('Update', 'به‌روزرسانی'))) {
      return;
    }
    if (!context.mounted) return;
    var out = <Rec>[];
    if (!await runBusy(
        context,
        () async => out = [
              for (final r in asList(await api.post('$_n/updatePanel', json: {
                'ids': [for (final r in rows) asInt(r['id'])],
                'dev': dev,
              })))
                asMap(r)
            ],
        quiet: true)) {
      return;
    }
    if (!context.mounted) return;
    final bad = out.where((r) => r['ok'] != true).toList();
    showSnack(
        context,
        bad.isEmpty
            ? s.p('Update started.', 'به‌روزرسانی شروع شد.')
            : bad.map((r) => '${r['name']}: ${r['error']}').join('\n'),
        error: bad.isNotEmpty);
    reload();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    Rec fleet = {}, master = {};
    return RecordsScreen(
      title: s.p('Nodes', 'نودها'),
      load: () async {
        final o = await api.nodesOverview();
        fleet = asMap(o['fleet']);
        master = asMap(o['master']);
        return [for (final r in asList(o['nodes'])) asMap(r)];
      },
      id: (r) => '${r['guid'] ?? ''}#${r['id']}',
      name: (r) => '${r['name']}',
      search: (r) => '${r['name']} ${r['remark']} ${r['address']}',
      dim: (r) => r['enable'] == false,
      emptyIcon: Icons.lan_outlined,
      emptyTitle: s.p('No node. This panel works on its own.', 'نودی نیست. این پنل تنها کار می‌کند.'),
      onAdd: _form,
      addLabel: s.p('New node', 'نود جدید'),
      filters: [
        TFilter('on', s.p('Online', 'وصل'), (r) => r['status'] == 'online', color: okColor),
        TFilter('off', s.p('Offline', 'قطع'), (r) => r['status'] != 'online', color: badColor),
      ],
      top: (context, rows, reload) => [
        if (rows.isNotEmpty) _Fleet(rows: rows, fleet: fleet, master: master),
      ],
      menu: (context, rows, reload) => [
        Act(Icons.verified_user_outlined, s.p('Two-sided certificates (mTLS)', 'گواهی دوطرفه (mTLS)'),
            () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => MtlsScreen(api: api)))),
        if (rows.any((r) => r['transitive'] != true)) ...[
          Act(Icons.system_update_alt_rounded, s.p('Update every node’s panel', 'به‌روزرسانی پنل همهٔ نودها'),
              () => _update(context, rows.where((r) => r['transitive'] != true).toList(), false, reload)),
        ],
      ],
      cols: [
        TCol(s.p('Node', 'نود'), (c, r) {
          final (color, label) = _state(s, r);
          return Cell2('${r['name']}',
              bottom: r['status'] == 'online' ? ltr('${r['address']}') : label,
              leading: Dot(color, glow: r['status'] == 'online'));
        }, sort: (r) => '${r['name']}'.toLowerCase(), flex: 5),
        TCol(s.p('Load', 'بار'), (c, r) {
          final cpu = asDouble(r['cpuPct']) ?? 0, mem = asDouble(r['memPct']) ?? 0;
          return Cell2(ltr('CPU ${cpu.round()}%'), bottom: ltr('RAM ${mem.round()}%'));
        }, sort: (r) => asDouble(r['cpuPct']) ?? 0, flex: 3),
        TCol(
            s.t('users'),
            (c, r) => Cell2(ltr('${asInt(r['onlineCount']) ?? 0} / ${asInt(r['clientCount']) ?? 0}'),
                bottom: r['status'] == 'online' ? ltr('${asInt(r['latencyMs']) ?? 0} ms') : null),
            sort: (r) => asInt(r['onlineCount']) ?? 0,
            flex: 3,
            end: true),
      ],
      actions: (context, r, reload) {
        final id = asInt(r['id']) ?? 0;
        // A node of a node can only be looked at from here.
        final own = r['transitive'] != true && id > 0;
        final on = r['enable'] != false;
        Future<void> act(String path, String title, String msg) async {
          if (await confirmDialog(context, title: title, message: msg, action: s.p('Restart', 'ری‌استارت')) &&
              context.mounted &&
              await runBusy(context, () => api.post(path))) {
            reload();
          }
        }

        return [
          Act(Icons.info_outline_rounded, s.p('Details and charts', 'جزئیات و نمودارها'), () {
            Navigator.push(
                context, MaterialPageRoute(builder: (_) => NodeDetailScreen(api: api, node: r)));
          }),
          if (own) ...[
            Act(Icons.edit_outlined, s.t('edit'), () async {
              var full = r;
              if (await runBusy(context, () async => full = asMap(await api.get('$_n/get/$id')),
                      quiet: true) &&
                  context.mounted) {
                await _form(context, reload, {...r, ...full});
              }
            }),
            Act(Icons.network_check_rounded, s.p('Check now', 'بررسی همین حالا'), () async {
              Rec p = {};
              if (await runBusy(context, () async => p = asMap(await api.post('$_n/probe/$id')),
                  quiet: true)) {
                if (context.mounted) _showProbe(context, p);
                reload();
              }
            }),
            Act(on ? Icons.pause_circle_outline_rounded : Icons.play_circle_outline_rounded,
                on ? s.p('Turn off', 'خاموش کردن') : s.p('Turn on', 'روشن کردن'), () async {
              if (await runBusy(
                  context, () => api.post('$_n/setEnable/$id', json: {'enable': !on}))) {
                reload();
              }
            }),
            Act(
                Icons.restart_alt_rounded,
                s.p('Restart its Xray', 'ری‌استارت Xray نود'),
                () => act(
                    '$_n/restartXray/$id',
                    s.p('Restart Xray on "${r['name']}"?', 'Xray روی «${r['name']}» ری‌استارت شود؟'),
                    s.p('Its users are cut off for a few seconds.', 'کاربرانش چند ثانیه قطع می‌شوند.'))),
            Act(
                Icons.power_settings_new_rounded,
                s.p('Restart its panel', 'ری‌استارت پنل نود'),
                () => act(
                    '$_n/restartPanel/$id',
                    s.p('Restart the panel on "${r['name']}"?', 'پنل «${r['name']}» ری‌استارت شود؟'),
                    s.p('Connections stay up.', 'اتصال کاربران قطع نمی‌شود.'))),
            Act(Icons.system_update_alt_rounded, s.p('Update its panel', 'به‌روزرسانی پنل نود'),
                () => _update(context, [r], false, reload)),
            Act(Icons.science_outlined, s.p('Update to the development build', 'به‌روزرسانی به نسخهٔ آزمایشی'),
                () => _update(context, [r], true, reload)),
            Act(Icons.delete_outline_rounded, s.t('delete'), () async {
              if (await confirmDialog(context,
                      title: s.p('Delete node "${r['name']}"?', 'نود «${r['name']}» حذف شود؟'),
                      message: s.p('Its inbounds leave this panel too.',
                          'اینباندهایش هم از این پنل برداشته می‌شود.'),
                      action: s.t('delete'),
                      danger: true) &&
                  context.mounted &&
                  await runBusy(context, () => api.post('$_n/del/$id'))) {
                reload();
              }
            }, danger: true),
          ],
        ];
      },
      bulk: (context, rows, reload) => [
        Act(Icons.system_update_alt_rounded, s.p('Update their panels', 'به‌روزرسانی پنل آن‌ها'),
            () => _update(context, rows.where((r) => r['transitive'] != true).toList(), false, reload)),
      ],
    );
  }
}

class _Fleet extends StatelessWidget {
  const _Fleet({required this.rows, required this.fleet, required this.master});

  final List<Rec> rows;
  final Rec fleet, master;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final up = rows.where((r) => r['status'] == 'online').length;
    int sum(String k) => rows.fold(0, (a, r) => a + (asInt(r[k]) ?? 0));
    final mc = asMap(master['counts']);
    return GlassCard(
      title: s.p('All servers', 'همهٔ سرورها'),
      icon: Icons.hub_outlined,
      children: [
        KV(s.p('Nodes online', 'نودهای وصل'), ltr('$up / ${rows.length}'),
            color: up == rows.length ? okColor : warnColor),
        // Panels up to 3x-ui v3.12 have no fleet summary: add up the nodes.
        if (fleet.isNotEmpty)
          KV(s.p('Users online', 'کاربران آنلاین'),
              ltr('${asInt(fleet['onlineCount']) ?? 0} / ${asInt(fleet['clientCount']) ?? 0}'))
        else
          KV(s.p('Users online on nodes', 'کاربران آنلاین روی نودها'),
              ltr('${sum('onlineCount')} / ${sum('clientCount')}')),
        if (mc.isNotEmpty)
          KV(s.p('On this server', 'روی همین سرور'),
              ltr('${asInt(mc['onlineCount']) ?? 0} / ${asInt(mc['clientCount']) ?? 0}')),
        KV(s.p('Nodes’ speed', 'سرعت نودها'), '↓ ${fmtSpeed(sum('netDown'))}  ↑ ${fmtSpeed(sum('netUp'))}', ltr: true),
      ],
    );
  }
}

/// One node: what its last check reported, and its recorded history.
class NodeDetailScreen extends StatefulWidget {
  const NodeDetailScreen({super.key, required this.api, required this.node});

  final PanelApi api;
  final Rec node;

  @override
  State<NodeDetailScreen> createState() => _NodeDetailScreenState();
}

class _NodeDetailScreenState extends State<NodeDetailScreen> {
  static const _buckets = {
    2: ('2 minutes', '۲ دقیقه'),
    30: ('30 minutes', '۳۰ دقیقه'),
    60: ('1 hour', '۱ ساعت'),
    120: ('2 hours', '۲ ساعت'),
    180: ('3 hours', '۳ ساعت'),
    300: ('5 hours', '۵ ساعت'),
  };
  int _bucket = 60;

  Future<List<double>> _points(String metric) async => [
        for (final p in asList(await widget.api
            .get('$_n/history/${asInt(widget.node['id'])}/$metric/$_bucket')))
          asDouble(asMap(p)['v']) ?? 0,
      ];

  Widget _chart(String title, List<String> metrics, double? max, String Function(double v) fmt) {
    final s = S.of(context);
    final g = SoftColors.of(context);
    return Loader<List<List<double>>>(
      key: ValueKey('$title$_bucket'),
      load: () => Future.wait(metrics.map(_points)),
      every: const Duration(seconds: 15),
      builder: (context, lines, _) => GlassCard(
        title: title,
        trailing: lines.any((l) => l.isEmpty)
            ? null
            : Text([for (final l in lines) fmt(l.last)].join('  '),
                style: const TextStyle(fontWeight: FontWeight.w800)),
        children: [
          if (lines.every((l) => l.isEmpty))
            Text(s.p('No samples yet', 'هنوز نمونه‌ای نیست'),
                style: TextStyle(fontSize: 12, color: g.muted))
          else
            LiveChart(
              height: 92,
              maxY: max,
              capacity: lines.first.length < 2 ? 2 : lines.first.length,
              lines: [
                for (final (i, l) in lines.indexed)
                  ChartLine(l, i == 0 ? g.accent.last : g.second, fill: i == 0),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final r = widget.node;
    final t = asMap(r['telemetry']);
    final (color, label) = NodesScreen._state(s, r);
    final beat = asInt(r['lastHeartbeat']) ?? 0;
    String n(String k) => ltr('${asInt(r[k]) ?? 0}');
    final errors = [
      for (final k in ['lastError', 'xrayError'])
        if ('${r[k] ?? ''}'.isNotEmpty) '${r[k]}'
    ];
    return Scaffold(
      appBar: AppBar(title: Text('${r['name']}')),
      body: ListView(
        padding: pagePad(context),
        children: [
          for (final e in errors) Note(ltr(e), color: badColor, icon: Icons.error_outline_rounded),
          GlassCard(
            title: s.p('State', 'وضعیت'),
            icon: Icons.monitor_heart_outlined,
            trailing: Pill(label, color: color),
            children: [
              KV(s.p('Address', 'آدرس'), '${r['scheme']}://${r['address']}:${r['port']}${r['basePath'] ?? ''}',
                  ltr: true),
              KV(s.p('Last check', 'آخرین بررسی'),
                  fmtDate(beat <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(beat * 1000))),
              KV(s.p('Delay', 'تأخیر'), ltr('${asInt(r['latencyMs']) ?? 0} ms')),
              KV(s.p('Uptime', 'روشن بودن'), fmtUptime(asInt(r['uptimeSecs']), s)),
              KV(s.p('Panel', 'پنل'), '${r['panelVersion'] ?? '-'}', ltr: true),
              KV('Xray', '${r['xrayVersion'] ?? '-'}', ltr: true),
              if (asInt(t['logicalCores']) != null)
                KV(s.p('CPU cores', 'هسته‌های پردازنده'), ltr('${asInt(t['logicalCores'])}')),
              if (asInt(t['memTotalBytes']) != null)
                KV(s.p('Memory', 'رم'),
                    '${fmtBytes(asInt(t['memUsedBytes']), decimals: 1)} / ${fmtBytes(asInt(t['memTotalBytes']), decimals: 1)}'),
              if (asInt(t['tcpCount']) != null)
                KV('TCP / UDP', ltr('${asInt(t['tcpCount'])} / ${asInt(t['udpCount']) ?? 0}')),
              if (asDouble(t['load1']) != null)
                KV(s.p('System load', 'بار سیستم'),
                    ltr('${asDouble(t['load1'])} · ${asDouble(t['load5'])} · ${asDouble(t['load15'])}')),
            ],
          ),
          GlassCard(
            title: s.t('users'),
            icon: Icons.people_alt_outlined,
            children: [
              KV(s.t('inbounds'), n('inboundCount')),
              KV(s.p('All users', 'همهٔ کاربران'), n('clientCount')),
              KV(s.p('Online', 'آنلاین'), n('onlineCount'), color: okColor),
              KV(s.p('Active', 'فعال'), n('activeCount')),
              KV(s.p('Finished', 'تمام‌شده'), n('depletedCount')),
              KV(s.p('Disabled', 'غیرفعال'), n('disabledCount')),
            ],
          ),
          if ((asInt(r['id']) ?? 0) > 0) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: PickPill<int>(
                value: _bucket,
                options: _buckets.keys.toList(),
                label: (b) => s.p(_buckets[b]!.$1, _buckets[b]!.$2),
                onPick: (b) => setState(() => _bucket = b),
              ),
            ),
            const SizedBox(height: 12),
            _chart('CPU', const ['cpu'], 100, (v) => ltr('${v.toStringAsFixed(1)}%')),
            _chart(s.p('Memory', 'رم'), const ['mem'], 100, (v) => ltr('${v.toStringAsFixed(1)}%')),
            _chart(s.p('Bandwidth ↓ ↑', 'پهنای باند ↓ ↑'), const ['netDown', 'netUp'], null,
                (v) => fmtSpeed(v.round())),
          ],
        ],
      ),
    );
  }
}

/// Certificates for nodes that check who is calling (mTLS).
class MtlsScreen extends StatelessWidget {
  const MtlsScreen({super.key, required this.api});

  final PanelApi api;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.p('Two-sided certificates', 'گواهی دوطرفه'))),
      body: ListView(
        padding: pagePad(context),
        children: [
          Note(s.p(
              'With mTLS a node trusts this panel by its certificate, without an API token. '
                  'Copy this panel’s CA, then paste it into the node’s panel.',
              'با mTLS نود این پنل را از روی گواهی‌اش می‌شناسد و توکن API لازم نیست. '
                  'گواهی CA این پنل را کپی کنید و در پنل نود وارد کنید.')),
          MenuRow(
            icon: Icons.copy_rounded,
            title: s.p('Copy this panel’s CA', 'کپی CA این پنل'),
            subtitle: s.p('Paste it into each node', 'در هر نود وارد می‌شود'),
            onTap: () async {
              String? ca;
              if (await runBusy(
                      context, () async => ca = '${asMap(await api.post('$_n/mtls/ca'))['caCert']}',
                      quiet: true) &&
                  context.mounted) {
                await copyText(context, ca!);
              }
            },
          ),
          MenuRow(
            icon: Icons.verified_outlined,
            title: s.p('Trust another panel’s CA', 'اعتماد به CA پنل دیگر'),
            subtitle: s.p('When this panel is the node. Empty removes it. Restart the panel after.',
                'وقتی همین پنل نود است. خالی یعنی حذف. بعدش پنل را ری‌استارت کنید.'),
            onTap: () async {
              final ca = await askText(context, s.p('CA certificate (PEM)', 'گواهی CA (PEM)'),
                  hint: '-----BEGIN CERTIFICATE-----', multiline: true, action: s.t('save'));
              if (ca == null || !context.mounted) return;
              await runBusy(context, () => api.post('$_n/mtls/trustCA', json: {'caCert': ca}));
            },
          ),
          MenuRow(
            icon: Icons.refresh_rounded,
            title: s.p('Reload this panel’s client certificate', 'بارگذاری دوبارهٔ گواهی این پنل'),
            onTap: () => runBusy(context, () => api.post('$_n/mtls/reloadClient')),
          ),
        ],
      ),
    );
  }
}
