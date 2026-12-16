import 'package:flutter/material.dart';

import '../api/panel_api.dart';
import '../l10n.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/map_form.dart';
import '../widgets/records_screen.dart';
import 'outbound_form.dart';

const _h = '/panel/api/hosts';

/// A new host rule, as the panel's own form starts it.
const newHost = <String, dynamic>{
  'inboundIds': <int>[],
  'hosts': <String>[],
  'sortOrder': 0,
  'remark': '',
  'serverDescription': '',
  'isDisabled': false,
  'isHidden': false,
  'tags': <String>[],
  'port': 0,
  'security': 'same',
  'sni': '',
  'snis': <String>[],
  'sniSharedRandom': false,
  'hostHeader': '',
  'path': '',
  'alpn': <String>[],
  'fingerprint': '',
  'cipherSuites': '',
  'overrideSniFromAddress': false,
  'keepSniBlank': false,
  'pinnedPeerCertSha256': <String>[],
  'verifyPeerCertByName': '',
  'allowInsecure': false,
  'echConfigList': '',
  'muxParams': '',
  'sockoptParams': '',
  'finalMask': '',
  'vlessRoute': '',
  'excludeFromSubTypes': <String>[],
  'nodeGuids': <String>[],
  'mihomoIpVersion': 'dual',
  'mihomoX25519': false,
  'shuffleHost': false,
  'randomCount': 1,
};

/// The host as it is sent: the single SNI field follows the list, and names
/// are cleaned the way the panel wants them.
Rec hostPayload(Rec m) {
  final snis = [for (final x in asList(m['snis'])) '$x'.trim()]..removeWhere((x) => x.isEmpty);
  final out = deepCopy(m)
    ..remove('groupId')
    ..['remark'] = '${m['remark'] ?? ''}'.trim()
    ..['snis'] = snis
    ..['sni'] = snis.isEmpty ? '' : snis.first
    ..['sniSharedRandom'] = snis.length > 1 && m['sniSharedRandom'] == true
    ..['tags'] = [
      for (final t in asList(m['tags']))
        if ('$t'.trim().isNotEmpty) '$t'.trim().toUpperCase()
    ];
  if ((asInt(out['randomCount']) ?? 0) < 1) out['randomCount'] = 1;
  return out;
}

String? checkHost(S s, Rec m) {
  if (asList(m['inboundIds']).isEmpty) {
    return s.p('Choose at least one inbound.', 'حداقل یک اینباند انتخاب کنید.');
  }
  final tags = asList(m['tags']);
  if (tags.length > 10 || tags.any((t) => !RegExp(r'^[A-Za-z0-9_:]{1,36}$').hasMatch('$t'.trim()))) {
    return s.p('Tags: up to 10, only letters, digits, _ and : (36 characters).',
        'برچسب‌ها: حداکثر ۱۰ تا، فقط حرف انگلیسی، عدد، _ و : (تا ۳۶ نویسه).');
  }
  return null;
}

List<FGroup> hostGroups(List<InboundInfo> inbounds, Map<String, String> nodes) {
  bool own(FMap m) => m['security'] != 'same' && m['security'] != 'none';
  return [
    FGroup('General', 'عمومی', Icons.dns_outlined, [
      const FF('remark', 'Name', 'نام',
          required: true,
          help: (
            'Shown to users. Placeholders like {{EMAIL}} work.',
            'به کاربر نشان داده می‌شود. متغیرهایی مثل {{EMAIL}} هم کار می‌کند.'
          )),
      const FF('serverDescription', 'Description', 'توضیح', help: ('Up to 64 characters.', 'تا ۶۴ نویسه.')),
      FF('inboundIds', 'Inbounds', 'اینباندها',
          kind: FK.multi,
          options: [for (final i in inbounds) i.id],
          optionLabel: (s, v) {
            final i = inbounds.where((e) => '${e.id}' == '$v').firstOrNull;
            return i == null ? '#$v' : '${i.title} · ${i.protocol}';
          }),
      const FF('hosts', 'Addresses', 'آدرس‌ها',
          kind: FK.lines,
          hint: 'cdn.example.com',
          maxLines: 4,
          help: (
            'One per line. Empty keeps the inbound’s own address.',
            'هر خط یکی. خالی یعنی همان آدرس اینباند.'
          )),
      FF('randomCount', 'How many random addresses', 'چند آدرس تصادفی',
          kind: FK.number,
          def: 1,
          showIf: (m) => asList(m['hosts']).length > 1,
          help: const (
            'How many of the addresses each user gets.',
            'هر کاربر چند تا از آدرس‌ها را بگیرد.'
          )),
      const FF('port', 'Port', 'پورت',
          kind: FK.number, help: ('0 keeps the inbound’s port.', '۰ یعنی همان پورت اینباند.')),
      const FF('tags', 'Tags', 'برچسب‌ها', kind: FK.lines, hint: 'CDN', maxLines: 3),
      if (nodes.isNotEmpty)
        FF('nodeGuids', 'Shown for nodes', 'مخصوص نودها',
            kind: FK.multi,
            options: nodes.keys.toList(),
            optionLabel: (s, v) => nodes['$v'] ?? '$v'),
      const FF('isDisabled', 'Disabled', 'غیرفعال', kind: FK.toggle),
      const FF('isHidden', 'Hidden from subscriptions', 'پنهان در اشتراک', kind: FK.toggle),
    ]),
    FGroup('Security', 'امنیت', Icons.lock_outline_rounded, [
      FF('security', 'Security', 'نوع امنیت',
          kind: FK.select,
          options: const ['same', 'tls', 'none', 'reality'],
          optionLabel: (s, v) => v == 'same' ? s.p('Same as the inbound', 'مثل اینباند') : '$v'),
      FF('snis', 'Server names (SNI)', 'نام سرور (SNI)',
          kind: FK.lines, maxLines: 4, showIf: own, help: const ('One per line.', 'هر خط یکی.')),
      FF('sniSharedRandom', 'Same random SNI for all configs', 'یک SNI تصادفی برای همهٔ کانفیگ‌ها',
          kind: FK.toggle, showIf: (m) => own(m) && asList(m['snis']).length > 1),
      FF('overrideSniFromAddress', 'Use the address as SNI', 'آدرس به‌جای SNI',
          kind: FK.toggle, showIf: own),
      FF('keepSniBlank', 'Leave SNI empty', 'SNI خالی بماند', kind: FK.toggle, showIf: own),
      FF('fingerprint', 'Fingerprint (uTLS)', 'اثر انگشت (uTLS)',
          kind: FK.select, options: utlsFingerprints, showIf: own),
      FF('alpn', 'ALPN', 'ALPN',
          kind: FK.multi, options: const ['h3', 'h2', 'http/1.1'], showIf: own),
      FF('cipherSuites', 'Cipher suites', 'مجموعهٔ رمز', showIf: own),
      FF('pinnedPeerCertSha256', 'Pinned certificate (SHA-256)', 'گواهی پین‌شده (SHA-256)',
          kind: FK.lines, maxLines: 3, showIf: own),
      FF('verifyPeerCertByName', 'Verify certificate by name', 'بررسی گواهی با نام', showIf: own),
      FF('allowInsecure', 'Accept any certificate', 'پذیرش هر گواهی', kind: FK.toggle, showIf: own),
      FF('echConfigList', 'ECH config', 'کانفیگ ECH', maxLines: 3, showIf: own),
      FF('note', 'TLS details follow the inbound here.', 'جزئیات TLS اینجا از خود اینباند می‌آید.',
          kind: FK.note, showIf: (m) => !own(m)),
    ]),
    FGroup('Advanced', 'پیشرفته', Icons.tune_rounded, [
      const FF('hostHeader', 'Host header', 'هدر Host'),
      const FF('path', 'Path', 'مسیر (Path)'),
      const FF('vlessRoute', 'VLESS route', 'مسیر VLESS', hint: '0-65535'),
      FF('excludeFromSubTypes', 'Leave out of', 'نیاید در',
          kind: FK.multi,
          options: const ['raw', 'json', 'clash'],
          optionLabel: (s, v) => switch (v) {
                'raw' => s.p('Normal subscription', 'اشتراک معمولی'),
                'json' => 'JSON',
                _ => 'Clash'
              }),
      const FF('muxParams', 'Mux', 'Mux', kind: FK.json, asString: true),
      const FF('sockoptParams', 'Socket options', 'تنظیمات سوکت', kind: FK.json, asString: true),
      const FF('finalMask', 'Masks (FinalMask)', 'ماسک‌ها (FinalMask)', kind: FK.json, asString: true),
    ]),
    FGroup('Clash and order', 'کلش و ترتیب', Icons.swap_vert_rounded, [
      FF('mihomoIpVersion', 'IP version in Clash (Mihomo)', 'نسخهٔ IP در کلش (Mihomo)',
          kind: FK.select,
          options: const ['dual', 'ipv4', 'ipv6', 'ipv4-prefer', 'ipv6-prefer'],
          optionLabel: (s, v) => '$v'),
      const FF('mihomoX25519', 'X25519MLKEM768 for Reality in Clash', 'X25519MLKEM768 برای Reality در کلش',
          kind: FK.toggle),
      const FF('shuffleHost', 'Shuffle the order', 'ترتیب تصادفی', kind: FK.toggle),
      const FF('sortOrder', 'Position', 'جایگاه', kind: FK.number),
    ]),
  ];
}

/// Host rules: the address, port and TLS users get instead of the inbound's.
class HostsScreen extends StatelessWidget {
  const HostsScreen({super.key, required this.api});

  final PanelApi api;

  Future<void> _form(BuildContext context, VoidCallback reload, [Rec? old, bool copy = false]) async {
    final s = S.of(context);
    var inbounds = <InboundInfo>[];
    final nodes = <String, String>{};
    if (!await runBusy(context, () async {
      inbounds = await api.inbounds();
      try {
        for (final n in asList(await api.get('/panel/api/nodes/list')).map(asMap)) {
          if ('${n['guid'] ?? ''}'.isNotEmpty) nodes['${n['guid']}'] = '${n['name']}';
        }
      } catch (_) {
        // A panel without nodes: the field stays hidden.
      }
    }, quiet: true)) {
      return;
    }
    if (!context.mounted) return;
    final initial = {...newHost, ...?old};
    if (asList(initial['snis']).isEmpty && '${initial['sni'] ?? ''}'.isNotEmpty) {
      initial['snis'] = ['${initial['sni']}'];
    }
    if (copy) initial['remark'] = '${old!['remark']} (2)';
    final edit = old != null && !copy;
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MapFormScreen(
          title: edit ? s.p('Edit host', 'ویرایش هاست') : s.p('New host', 'هاست جدید'),
          initial: initial,
          groups: hostGroups(inbounds, nodes),
          validate: checkHost,
          json: true,
          onSave: (m) =>
              api.post(edit ? '$_h/update/${old['groupId']}' : '$_h/add', json: hostPayload(m)),
        ),
      ),
    );
    if (ok == true) reload();
  }

  Future<void> _reorder(BuildContext context, List<Rec> rows, VoidCallback reload) async {
    final s = S.of(context);
    final ids = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => ReorderScreen(
          title: s.p('Order of hosts', 'ترتیب هاست‌ها'),
          items: [for (final r in rows) ('${r['groupId']}', '${r['remark']}')],
        ),
      ),
    );
    if (ids == null || !context.mounted) return;
    if (await runBusy(context, () => api.post('$_h/reorder', json: {'ids': ids}))) reload();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final names = <String, String>{};
    String inboundsOf(Rec r) =>
        asList(r['inboundIds']).map((i) => names['$i'] ?? '#$i').join(s.p(', ', '، '));
    return RecordsScreen(
      title: s.p('Hosts', 'هاست‌ها'),
      load: () async {
        final rows = [for (final r in asList(await api.get('$_h/list'))) asMap(r)];
        try {
          for (final i in await api.inbounds()) {
            names['${i.id}'] = i.title;
          }
        } catch (_) {}
        return rows;
      },
      id: (r) => '${r['groupId']}',
      name: (r) => '${r['remark']}',
      search: (r) => '${r['remark']} ${asList(r['hosts']).join(' ')} ${asList(r['tags']).join(' ')} '
          '${asList(r['snis']).join(' ')} ${inboundsOf(r)}',
      dim: (r) => r['isDisabled'] == true,
      emptyIcon: Icons.dns_outlined,
      emptyTitle: s.p('No host yet. Users get the inbound’s own address.',
          'هنوز هاستی نیست. کاربر همان آدرس اینباند را می‌گیرد.'),
      onAdd: _form,
      addLabel: s.p('New host', 'هاست جدید'),
      filters: [
        TFilter('on', s.p('Active', 'فعال'), (r) => r['isDisabled'] != true, color: okColor),
        TFilter('off', s.p('Disabled', 'غیرفعال'), (r) => r['isDisabled'] == true, color: badColor),
        TFilter('hidden', s.p('Hidden', 'پنهان'), (r) => r['isHidden'] == true),
      ],
      cols: [
        TCol(s.p('Host', 'هاست'), (c, r) {
          final l = asList(r['hosts']);
          final port = asInt(r['port']) ?? 0;
          final where = [
            if (l.isNotEmpty) '${l.first}${l.length > 1 ? ' +${l.length - 1}' : ''}',
            if (port > 0) ':$port',
          ].join();
          return Cell2('${r['remark']}',
              bottom: where.isEmpty ? s.p('The inbound’s address', 'آدرس خود اینباند') : ltr(where),
              leading: Dot(r['isDisabled'] == true ? badColor : okColor));
        }, sort: (r) => '${r['remark']}'.toLowerCase(), flex: 5),
        TCol(s.t('inbounds'),
            (c, r) => Text(inboundsOf(r), maxLines: 2, overflow: TextOverflow.ellipsis),
            sort: inboundsOf, flex: 3),
        TCol(s.p('Security', 'امنیت'),
            (c, r) => Text(r['security'] == 'same' || '${r['security'] ?? ''}'.isEmpty
                ? s.p('Same', 'همان')
                : '${r['security']}'),
            sort: (r) => '${r['security']}', flex: 2, end: true),
      ],
      menu: (context, rows, reload) => [
        Act(Icons.swap_vert_rounded, s.p('Change the order', 'تغییر ترتیب'),
            () => _reorder(context, rows, reload)),
      ],
      actions: (context, r, reload) {
        final id = '${r['groupId']}', off = r['isDisabled'] == true;
        return [
          Act(Icons.edit_outlined, s.t('edit'), () => _form(context, reload, r)),
          Act(Icons.copy_all_outlined, s.p('Duplicate', 'ساخت کپی'),
              () => _form(context, reload, r, true)),
          Act(off ? Icons.play_circle_outline_rounded : Icons.pause_circle_outline_rounded,
              off ? s.p('Enable', 'فعال کردن') : s.p('Disable', 'غیرفعال کردن'), () async {
            if (await runBusy(context, () => api.post('$_h/setEnable/$id', json: {'enable': off}))) {
              reload();
            }
          }),
          Act(Icons.delete_outline_rounded, s.t('delete'), () async {
            if (await confirmDialog(context,
                    title: s.p('Delete "${r['remark']}"?', '«${r['remark']}» حذف شود؟'),
                    action: s.t('delete'),
                    danger: true) &&
                context.mounted &&
                await runBusy(context, () => api.post('$_h/del/$id'))) {
              reload();
            }
          }, danger: true),
        ];
      },
      bulk: (context, rows, reload) {
        final ids = [for (final r in rows) '${r['groupId']}'];
        Future<void> enable(bool on) async {
          if (await runBusy(
              context, () => api.post('$_h/bulk/setEnable', json: {'ids': ids, 'enable': on}))) {
            reload();
          }
        }

        return [
          Act(Icons.play_circle_outline_rounded, s.p('Enable', 'فعال کردن'), () => enable(true)),
          Act(Icons.pause_circle_outline_rounded, s.p('Disable', 'غیرفعال کردن'), () => enable(false)),
          Act(Icons.delete_outline_rounded, s.t('delete'), () async {
            if (await confirmDialog(context,
                    title: s.p('Delete ${ids.length} hosts?', '${ids.length} هاست حذف شود؟'),
                    action: s.t('delete'),
                    danger: true) &&
                context.mounted &&
                await runBusy(context, () => api.post('$_h/bulk/del', json: {'ids': ids}))) {
              reload();
            }
          }, danger: true),
        ];
      },
    );
  }
}

/// Drag a list of (id, name) into a new order; pops the ids when saved.
class ReorderScreen extends StatefulWidget {
  const ReorderScreen({super.key, required this.title, required this.items});

  final String title;
  final List<(String, String)> items;

  @override
  State<ReorderScreen> createState() => _ReorderScreenState();
}

class _ReorderScreenState extends State<ReorderScreen> {
  late final _items = [...widget.items];

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final g = SoftColors.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ReorderableListView.builder(
        padding: pagePad(context),
        buildDefaultDragHandles: false,
        itemCount: _items.length,
        onReorderItem: (a, b) => setState(() => _items.insert(b, _items.removeAt(a))),
        itemBuilder: (_, i) => Padding(
          key: ValueKey(_items[i].$1),
          padding: const EdgeInsets.only(bottom: 8),
          child: ReorderableDragStartListener(
            index: i,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                  color: g.tile,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: g.tileBorder)),
              child: Row(children: [
                Text(ltr('${i + 1}'), style: TextStyle(color: g.muted)),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(_items[i].$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700))),
                Icon(Icons.drag_indicator_rounded, color: g.muted),
              ]),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SaveBar(
          busy: false,
          label: s.t('save'),
          onSave: () => Navigator.pop(context, [for (final i in _items) i.$1])),
    );
  }
}
