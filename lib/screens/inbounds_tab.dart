import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/panel_api.dart';
import '../l10n.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../utils/speed_tracker.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/records_screen.dart' show Rec, SelectionBar;
import '../widgets/soft.dart';
import 'hosts_screen.dart' show ReorderScreen;
import 'inbound_form_screen.dart';
import 'inbound_tools.dart';
import 'server_screens.dart' show saveTextFile;
import 'user_tools.dart' show UserPickerSheet, runBulk;

const _ib = '/panel/api/inbounds';

/// The panel's inbounds in the shared table, with every action the panel
/// offers on them. Counters refresh every 5 s while the tab is on screen.
class InboundsTab extends StatefulWidget {
  const InboundsTab({super.key, required this.api, required this.active});

  final PanelApi api;
  final bool active;

  @override
  State<InboundsTab> createState() => _InboundsTabState();
}

class _InboundsTabState extends State<InboundsTab> {
  List<InboundInfo>? _list;
  Object? _error;
  bool _started = false;
  final _tracker = SpeedTracker();
  Map<String, Speed> _speeds = {};
  Timer? _timer;
  bool _polling = false;
  Set<String> _picked = {};

  /// Node id -> name (3.x with nodes).
  Map<int, String> _nodes = {};
  List<Rec> _nodeRows = [];
  // Moving an inbound between servers came after 3x-ui v3.12.
  bool _canMove = false;

  PanelApi get api => widget.api;

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static String _key(InboundInfo ib) => '${ib.id ?? ib.tag}';

  @override
  void didUpdateWidget(InboundsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_started) _start();
  }

  void _start() {
    _started = true;
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && widget.active && !_polling && (ModalRoute.of(context)?.isCurrent ?? true)) {
        _load(silent: true);
      }
    });
  }

  Future<void> _load({bool silent = false}) async {
    _polling = true;
    try {
      await api.prepare();
      final list = await api.inbounds();
      if (api.isV3 && !silent) {
        try {
          _nodeRows = [for (final r in asList((await api.nodesOverview())['nodes'])) asMap(r)];
          _nodes = {for (final r in _nodeRows) if (asInt(r['id']) != null) asInt(r['id'])!: '${r['name']}'};
          if (_nodeRows.isNotEmpty) _canMove = await api.hasRoute('/panel/api/inbounds/move/1/status');
        } catch (_) {
          // Nodes are optional.
        }
      }
      if (!mounted) return;
      final keys = {for (final ib in list) _key(ib)};
      setState(() {
        _list = list;
        _speeds = _tracker.updateCounters(
            [for (final ib in list) if (ib.up != null) (_key(ib), ib.up!, ib.down ?? 0)],
            DateTime.now());
        _picked = _picked.intersection(keys);
        _error = null;
      });
    } catch (e) {
      if (!mounted || silent) return;
      if (_list != null) showSnack(context, '$e', error: true);
      setState(() => _error = e);
    } finally {
      _polling = false;
    }
  }

  Future<void> _do(Future<void> Function() op, {String? done}) async {
    if (await runBusy(context, op, done: done)) _load();
  }

  Future<bool> _sure(String title, String message, {String? action, bool danger = true}) =>
      confirmDialog(context,
          title: title,
          message: message,
          action: action ?? S.of(context).p('Do it', 'انجام بده'),
          danger: danger);

  Future<void> _openForm([InboundInfo? ib]) async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => InboundFormScreen(api: api, inboundId: ib?.id)),
    );
    if (ok == true) _load();
  }

  int? _nodeOf(InboundInfo ib) {
    final n = asInt(ib.raw['nodeId']);
    return n == null || n == 0 ? null : n;
  }

  // ---- one inbound ----

  Future<void> _clone(InboundInfo ib) async {
    final s = S.of(context);
    int? target = _nodeOf(ib);
    if (_nodes.isNotEmpty) {
      final picked = await showGlassSheet<int>(
        context: context,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(s.p('Copy to', 'کپی روی'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: Text(s.p('This panel', 'همین پنل')),
                  onTap: () => Navigator.pop(ctx, 0)),
              for (final r in _nodeRows)
                if (r['enable'] != false)
                  ListTile(
                    leading: Dot(r['status'] == 'online' ? okColor : badColor),
                    title: Text('${r['name']}'),
                    subtitle: r['status'] == 'online' ? null : Text('${r['status'] ?? 'offline'}'),
                    enabled: r['status'] == 'online',
                    onTap: () => Navigator.pop(ctx, asInt(r['id'])),
                  ),
            ],
          ),
        ),
      );
      if (picked == null) return;
      target = picked == 0 ? null : picked;
    } else if (!await _sure(s.p('Copy "${ib.title}"?', 'از «${ib.title}» کپی ساخته شود؟'),
        s.p('The copy gets a new port, no users and starts turned off.',
            'کپی پورت تازه و بدون کاربر می‌گیرد و خاموش شروع می‌شود.'),
        action: s.p('Copy', 'کپی'),
        danger: false)) {
      return;
    }
    if (!mounted) return;
    final used = {
      for (final i in _list ?? const <InboundInfo>[])
        if (_nodeOf(i) == target && i.port != null) i.port!
    };
    await _do(() async {
      final src = await api.rawInbound(ib.id!);
      final rnd = math.Random();
      var port = 10000 + rnd.nextInt(50000);
      for (var n = 0; n < 50 && used.contains(port); n++) {
        port = 10000 + rnd.nextInt(50000);
      }
      await api.saveInbound({
        'up': 0,
        'down': 0,
        'total': 0,
        'remark': '${src['remark'] ?? ''} (clone)',
        'enable': false,
        'expiryTime': 0,
        'listen': '',
        'port': port,
        'protocol': src['protocol'],
        'settings': {...asMap(src['settings']), 'clients': []},
        'streamSettings': src['streamSettings'],
        'sniffing': src['sniffing'],
        if (src.containsKey('shareAddrStrategy')) 'shareAddrStrategy': src['shareAddrStrategy'],
        if (src.containsKey('shareAddr')) 'shareAddr': src['shareAddr'],
        if (target != null) 'nodeId': target,
      });
    }, done: s.p('Copy made, turned off.', 'کپی ساخته شد (خاموش).'));
  }

  Future<void> _export(InboundInfo ib) async {
    final s = S.of(context);
    final text = const JsonEncoder.withIndent('  ').convert(ib.raw);
    await showActions(context, s.p('Export "${ib.title}"', 'خروجی «${ib.title}»'), [
      Act(Icons.copy_rounded, s.p('Copy JSON', 'کپی JSON'), () => copyText(context, text)),
      Act(Icons.save_alt_rounded, s.p('Save as a file', 'ذخیره در فایل'),
          () => saveTextFile(context, 'inbound-${ib.id}.json', text)),
    ]);
  }

  Future<void> _attach(InboundInfo ib, List<String> emails) async {
    final s = S.of(context);
    int n = 0;
    if (await runBusy(context, () async => n = await api.attachClients(ib.id!, emails), quiet: true) &&
        mounted) {
      showSnack(context, n == 0 ? s.t('already_all') : s.n('attached_n', n));
      _load();
    }
  }

  Future<void> _attachGroup(InboundInfo ib) async {
    final s = S.of(context);
    var groups = <String>[];
    if (!await runBusy(context, () async => groups = await api.groups(), quiet: true) || !mounted) {
      return;
    }
    if (groups.isEmpty) return showSnack(context, s.t('no_groups'));
    String? group;
    await showActions(context, s.t('choose_group'),
        [for (final g in groups) Act(Icons.folder_outlined, g, () => group = g)]);
    if (group == null || !mounted) return;
    if (!await _sure(s.t('attach_group'), '${ib.title}\n${s.n('attach_group_q', group!)}',
            action: s.t('attach'), danger: false) ||
        !mounted) {
      return;
    }
    var emails = <String>[];
    if (await runBusy(context, () async => emails = await api.groupEmails(group!), quiet: true) &&
        mounted) {
      await _attach(ib, emails);
    }
  }

  Future<void> _attachUsers(InboundInfo ib) async {
    final s = S.of(context);
    var users = <PanelUser>[];
    if (!await runBusy(context, () async => users = await api.users(), quiet: true) || !mounted) {
      return;
    }
    final free =
        users.where((u) => !asList(u.raw['inboundIds']).map(asInt).contains(ib.id)).toList();
    if (free.isEmpty) return showSnack(context, s.t('already_all'));
    final picked =
        await showGlassSheet<List<String>>(context: context, builder: (_) => UserPickerSheet(users: free));
    if (picked != null && picked.isNotEmpty && mounted) await _attach(ib, picked);
  }

  void _actions(InboundInfo ib) {
    final s = S.of(context);
    final id = ib.id;
    final manage = api.canManageInbounds && id != null;
    final v3 = api.isV3;
    final sp = _speeds[_key(ib)] ?? Speed.zero;
    final reality = ib.security == 'reality';
    showActions(
      context,
      ib.title,
      top: Wrap(spacing: 6, runSpacing: 6, children: [
        Pill(ib.protocol.toUpperCase()),
        if (ib.port != null) Pill('${s.t('port')} ${ltr('${ib.port}')}'),
        if ((ib.network ?? '').isNotEmpty) Pill(ib.network!.toUpperCase()),
        if ((ib.security ?? '').isNotEmpty && ib.security != 'none')
          Pill(ib.security!.toUpperCase(), color: reality ? Colors.purple : null),
        if (_nodeOf(ib) != null) Pill(_nodes[_nodeOf(ib)] ?? '#${_nodeOf(ib)}', color: Colors.teal),
        if (sp.active) Pill('↑ ${fmtSpeed(sp.up)}  ↓ ${fmtSpeed(sp.down)}', color: okColor, ltr: true),
      ]),
      [
        if (manage) ...[
          Act(Icons.edit_outlined, s.t('edit'), () => _openForm(ib)),
          Act(ib.enabled ? Icons.toggle_off_outlined : Icons.toggle_on_outlined,
              ib.enabled ? s.p('Turn off', 'خاموش کن') : s.p('Turn on', 'روشن کن'),
              () => _do(() => api.setInboundEnabled(id, !ib.enabled))),
          if (api.canAttachClients && api.acceptsClients(ib)) ...[
            Act(Icons.person_add_alt_1_outlined, s.t('attach_clients'), () => _attachUsers(ib)),
            Act(Icons.folder_shared_outlined, s.t('attach_group'), () => _attachGroup(ib)),
          ],
          Act(Icons.copy_all_rounded, s.p('Make a copy', 'ساخت کپی'), () => _clone(ib),
              hint: s.p('New port, no users, turned off', 'پورت تازه، بدون کاربر، خاموش')),
          Act(Icons.ios_share_rounded, s.p('Export', 'خروجی'), () => _export(ib)),
          if (v3 && reality)
            Act(Icons.radar_rounded, s.p('Reality target watch', 'پایش مقصد Reality'),
                () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => RealityWatchScreen(api: api, only: id)))),
          if (v3 && _nodes.isNotEmpty && _canMove)
            Act(Icons.drive_file_move_outline, s.p('Move to another server', 'انتقال به سرور دیگر'),
                () async {
              await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => MoveInboundScreen(
                          api: api, inbound: ib, nodes: _nodeRows, source: _nodeOf(ib) ?? 0)));
              _load();
            }),
          Act(Icons.restart_alt_rounded, s.t('reset_traffic'), () async {
            if (await _sure(s.t('reset_traffic'), '${ib.title}\n${s.t('reset_inbound_traffic_q')}',
                    action: s.t('reset_traffic'), danger: false) &&
                mounted) {
              await _do(() => api.resetInboundTraffic(id));
            }
          }, hint: s.p('Users’ own counters stay', 'شمارندهٔ کاربران می‌ماند')),
          if (v3 && (ib.clientCount ?? 0) > 0)
            Act(Icons.group_remove_outlined, s.p('Delete all its users', 'حذف همهٔ کاربرانش'), () async {
              if (await _sure(s.p('Delete all ${ib.clientCount} users?', 'همهٔ ${ib.clientCount} کاربر حذف شوند؟'),
                      s.p('The inbound stays. This cannot be undone.', 'اینباند می‌ماند. برگشت ندارد.')) &&
                  mounted &&
                  await runBulk(context, () => api.post('$_ib/$id/delAllClients'), 'deleted')) {
                _load();
              }
            }, danger: true),
          Act(Icons.delete_outline_rounded, s.t('delete'), () async {
            if (await _sure(s.t('delete_inbound_q'), '${ib.title}\n${s.t('delete_inbound_msg')}',
                    action: s.t('delete')) &&
                mounted) {
              await _do(() => api.deleteInbound(id));
            }
          }, danger: true),
        ] else
          Act(Icons.info_outline_rounded, s.p('This panel lets you only view inbounds.', 'این پنل فقط دیدن اینباندها را اجازه می‌دهد.'),
              () {}),
      ],
    );
  }

  // ---- page and bulk ----

  Future<void> _import() async {
    final s = S.of(context);
    final text = await askText(context, s.p('Import an inbound', 'وارد کردن اینباند'),
        hint: '{ "remark": … }', multiline: true, action: s.p('Import', 'وارد کن'));
    if (text == null || text.isEmpty || !mounted) return;
    try {
      jsonDecode(text);
    } catch (_) {
      return showSnack(context, s.p('This is not valid JSON.', 'این JSON معتبر نیست.'), error: true);
    }
    await _do(() => api.post('$_ib/import', form: {'data': text}));
  }

  Future<void> _allLinks() async {
    final s = S.of(context);
    var links = <String>[];
    if (!await runBusy(context,
            () async => links = [for (final l in asList(await api.get('$_ib/allLinks'))) '$l'],
            quiet: true) ||
        !mounted) {
      return;
    }
    if (links.isEmpty) return showSnack(context, s.p('No links.', 'لینکی نیست.'));
    final all = links.join('\n');
    await showActions(context, s.p('${links.length} links', '${links.length} لینک'), [
      Act(Icons.copy_rounded, s.p('Copy all', 'کپی همه'), () => copyText(context, all)),
      Act(Icons.save_alt_rounded, s.p('Save as a file', 'ذخیره در فایل'),
          () => saveTextFile(context, 'links.txt', all)),
    ]);
  }

  Future<void> _subOrder() async {
    final s = S.of(context);
    final list = [...?_list?.where((i) => i.id != null)]..sort((a, b) =>
        (asInt(a.raw['subSortIndex']) ?? 0).compareTo(asInt(b.raw['subSortIndex']) ?? 0));
    final ids = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => ReorderScreen(
          title: s.p('Order in subscriptions', 'ترتیب در اشتراک'),
          items: [for (final i in list) ('${i.id}', i.title)],
        ),
      ),
    );
    if (ids == null || !mounted) return;
    await _do(() async {
      for (final (n, id) in ids.indexed) {
        final cur = list.firstWhere((i) => '${i.id}' == id);
        if (asInt(cur.raw['subSortIndex']) != n + 1) {
          await api.post('$_ib/$id/subSortIndex', json: {'subSortIndex': n + 1});
        }
      }
    });
  }

  void _menu() {
    final s = S.of(context);
    final v3 = api.isV3;
    showActions(context, s.t('inbounds'), [
      if (api.canManageInbounds) Act(Icons.add_rounded, s.t('add_inbound'), () => _openForm()),
      if (v3) ...[
        Act(Icons.file_download_outlined, s.p('Import an inbound', 'وارد کردن اینباند'), _import,
            hint: s.p('From exported JSON', 'از JSON خروجی گرفته‌شده')),
        Act(Icons.link_rounded, s.p('All links', 'همهٔ لینک‌ها'), _allLinks,
            hint: s.p('Every user of every inbound', 'همهٔ کاربران همهٔ اینباندها')),
        Act(Icons.low_priority_rounded, s.p('Order in subscriptions', 'ترتیب در اشتراک'), _subOrder),
        Act(Icons.radar_rounded, s.p('Reality target watch', 'پایش مقصد Reality'),
            () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => RealityWatchScreen(api: api)))),
        Act(Icons.travel_explore_rounded, s.p('Find Reality targets', 'یافتن مقصد Reality'),
            () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => RealityScanScreen(api: api)))),
        Act(Icons.restart_alt_rounded, s.p('Reset all inbounds’ traffic', 'صفر کردن مصرف همهٔ اینباندها'),
            () async {
          if (await _sure(s.p('Reset all inbounds’ traffic?', 'مصرف همهٔ اینباندها صفر شود؟'),
                  s.p('The history is lost.', 'سابقه از بین می‌رود.')) &&
              mounted) {
            await _do(() => api.post('$_ib/resetAllTraffics'));
          }
        }, danger: true),
      ],
    ]);
  }

  void _bulk(List<InboundInfo> sel) {
    final s = S.of(context);
    final ids = [for (final i in sel) i.id!];
    void clear() => setState(() => _picked = {});
    Future<void> each(Future<void> Function(int id) op) async {
      await _do(() async {
        for (final id in ids) {
          await op(id);
        }
      });
      clear();
    }

    showActions(context, s.p('${sel.length} inbounds', '${sel.length} اینباند'), [
      Act(Icons.toggle_on_outlined, s.p('Turn on', 'روشن کن'),
          () => each((id) => api.setInboundEnabled(id, true))),
      Act(Icons.toggle_off_outlined, s.p('Turn off', 'خاموش کن'),
          () => each((id) => api.setInboundEnabled(id, false))),
      Act(Icons.restart_alt_rounded, s.t('reset_traffic'), () => each(api.resetInboundTraffic)),
      Act(Icons.delete_outline_rounded, s.t('delete'), () async {
        if (!await _sure(s.p('Delete ${ids.length} inbounds?', '${ids.length} اینباند حذف شود؟'),
                s.t('delete_inbound_msg'),
                action: s.t('delete')) ||
            !mounted) {
          return;
        }
        if (api.isV3) {
          if (await runBulk(context, () => api.post('$_ib/bulkDel', json: {'ids': ids}), 'deleted')) {
            clear();
            _load();
          }
        } else {
          await each(api.deleteInbound);
        }
      }, danger: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final list = _list;
    final manage = api.canManageInbounds;
    final down = _speeds.values.fold<double>(0, (a, v) => a + v.down);
    final up = _speeds.values.fold<double>(0, (a, v) => a + v.up);
    final header = PageHeader(
      title: s.t('inbounds'),
      subtitle: list == null
          ? null
          : '${s.p('${list.length} inbounds', '${list.length} اینباند')}'
              '${up + down > 0 ? ' · ${ltr('↑ ${fmtSpeed(up)}  ↓ ${fmtSpeed(down)}')}' : ''}',
      actions: [
        if (manage || api.isV3)
          GlassIconButton(
              tooltip: s.p('More', 'بیشتر'), icon: Icons.more_horiz_rounded, onPressed: _menu),
        if (manage)
          GlassIconButton(
              tooltip: s.t('add_inbound'),
              icon: Icons.add_rounded,
              color: Theme.of(context).colorScheme.primary,
              onPressed: () => _openForm()),
      ],
    );
    if (list == null) {
      return Column(children: [
        header,
        Expanded(
          child: _error != null
              ? ErrorView(
                  message: '$_error',
                  onRetry: () {
                    setState(() => _error = null);
                    _load();
                  })
              : const Center(child: CircularProgressIndicator()),
        ),
      ]);
    }
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: EdgeInsets.only(bottom: pagePad(context).bottom + (_picked.isEmpty ? 0 : 70)),
            children: [
              header,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _table(s, list, manage),
              ),
            ],
          ),
        ),
        if (_picked.isNotEmpty)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SelectionBar(
              count: _picked.length,
              onClear: () => setState(() => _picked = {}),
              onActions: () => _bulk([for (final i in list) if (_picked.contains(_key(i))) i]),
            ),
          ),
      ],
    );
  }

  Widget _table(S s, List<InboundInfo> list, bool manage) {
    final g = SoftColors.of(context);
    int used(InboundInfo i) => (i.up ?? 0) + (i.down ?? 0);
    bool depleted(InboundInfo i) => (i.total ?? 0) > 0 && used(i) >= i.total!;
    bool expired(InboundInfo i) => i.expiry != null && i.expiry!.isBefore(DateTime.now());
    final protocols = {for (final i in list) i.protocol}.toList()..sort();
    return GlassTable<InboundInfo>(
      rows: list,
      id: _key,
      search: (i) => '${i.title} ${i.tag} ${i.protocol} ${i.port ?? ''} ${i.network ?? ''} '
          '${i.security ?? ''} ${_nodes[_nodeOf(i)] ?? ''}',
      emptyIcon: Icons.lan_outlined,
      emptyTitle: s.t('no_inbounds_list'),
      onTap: _actions,
      selected: manage ? _picked : null,
      onSelect: manage ? (v) => setState(() => _picked = v) : null,
      dim: (i) => !i.enabled,
      total: (l) =>
          '${s.p('used', 'مصرف')} ${fmtBytes(l.fold<int>(0, (a, i) => a + used(i)), decimals: 1)}',
      filters: [
        TFilter('on', s.p('On', 'روشن'), (i) => i.enabled, color: okColor),
        TFilter('off', s.p('Off', 'خاموش'), (i) => !i.enabled, color: g.muted),
        TFilter('reality', 'Reality', (i) => i.security == 'reality', color: Colors.purple),
        TFilter('ended', s.p('Ended', 'تمام‌شده'), (i) => depleted(i) || expired(i), color: badColor),
        if (protocols.length > 1)
          for (final p in protocols) TFilter('p:$p', p.toUpperCase(), (i) => i.protocol == p),
        if (_nodes.isNotEmpty) ...[
          TFilter('local', s.p('This server', 'همین سرور'), (i) => _nodeOf(i) == null),
          for (final e in _nodes.entries) TFilter('n:${e.key}', e.value, (i) => _nodeOf(i) == e.key),
        ],
      ],
      cols: [
        TCol(s.p('Inbound', 'اینباند'), (c, i) {
          final sp = _speeds[_key(i)] ?? Speed.zero;
          final bits = [
            i.protocol.toUpperCase(),
            if ((i.network ?? '').isNotEmpty) i.network!,
            if ((i.security ?? '').isNotEmpty && i.security != 'none') i.security!,
          ].join(' · ');
          return Cell2(i.title,
              bottom: sp.active ? ltr('↓ ${fmtSpeed(sp.down)}  ↑ ${fmtSpeed(sp.up)}') : bits,
              color: sp.active ? okColor : null,
              leading: Dot(i.enabled ? (sp.active ? okColor : okColor.withValues(alpha: 0.55)) : g.muted,
                  glow: sp.active));
        }, sort: (i) => i.title.toLowerCase(), flex: 5),
        TCol(s.t('port'), (c, i) => Text(ltr('${i.port ?? '-'}')), sort: (i) => i.port, flex: 2),
        TCol(s.t('users'), (c, i) => Text(ltr('${i.clientCount ?? '-'}')),
            sort: (i) => i.clientCount ?? 0, flex: 2),
        if (_nodes.isNotEmpty)
          TCol(s.p('Server', 'سرور'),
              (c, i) => Text(_nodes[_nodeOf(i)] ?? s.p('This one', 'همین'),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              sort: (i) => _nodes[_nodeOf(i)] ?? '',
              flex: 3,
              wide: true),
        TCol(s.p('Expiry', 'انقضا'),
            (c, i) => Text(i.expiry == null ? '∞' : fmtDate(i.expiry),
                style: TextStyle(fontSize: 12, color: expired(i) ? badColor : null)),
            sort: (i) => i.expiry,
            flex: 3,
            wide: true),
        TCol(s.p('Usage', 'مصرف'), (c, i) => UsageCell(used: used(i), total: i.total ?? 0),
            sort: used, flex: 4),
      ],
    );
  }
}
