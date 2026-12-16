import 'dart:async';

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
import '../widgets/map_form.dart';
import '../widgets/records_screen.dart' show SelectionBar;
import '../widgets/soft.dart';
import 'groups_screen.dart';
import 'user_detail_screen.dart';
import 'user_form_screen.dart';
import 'user_tools.dart';

enum UserFilter { all, online, active, disabled, expired, limited }

class UsersTab extends StatefulWidget {
  const UsersTab(
      {super.key, required this.api, this.active = true, this.initialFilter = UserFilter.all});

  final PanelApi api;

  /// Polls only while this tab is on screen.
  final bool active;
  final UserFilter initialFilter;

  @override
  State<UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<UsersTab> {
  List<PanelUser>? _users;
  Object? _error;
  final _tracker = SpeedTracker();
  Map<String, Speed> _speeds = {};
  Timer? _timer;
  bool _polling = false;
  Set<String> _picked = {};

  /// Extra filters: groups, inbounds, protocols, renew, tg, note.
  FMap _more = {};
  Map<int, String> _inboundNames = {};

  @override
  void initState() {
    super.initState();
    _load();
    // Live speed: poll traffic counters while this page is on screen.
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && widget.active && !_polling && (ModalRoute.of(context)?.isCurrent ?? true)) {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    _polling = true;
    try {
      final users = await widget.api.users();
      if (_inboundNames.isEmpty && !widget.api.isMarzban) {
        _inboundNames = {
          for (final i in await widget.api.inbounds())
            if (i.id != null) i.id!: i.title,
        };
      }
      if (!mounted) return;
      final keys = {for (final u in users) u.key};
      setState(() {
        _users = users;
        _speeds = _tracker.update(users, DateTime.now());
        _picked = _picked.intersection(keys);
        _error = null;
      });
    } catch (e) {
      if (!mounted || silent) return;
      if (_users != null) showSnack(context, '$e', error: true);
      setState(() => _error = e);
    } finally {
      _polling = false;
    }
  }

  static String? _group(PanelUser u) {
    final g = asStr(u.raw['group']) ?? '';
    return g.isEmpty ? null : g;
  }

  static bool _expiring(PanelUser u) {
    final e = u.expiry;
    if (u.status != UserStatus.active) return false;
    if (e != null && e.difference(DateTime.now()).inDays < 3) return true;
    return (u.usage ?? 0) >= 0.9;
  }

  DateTime? _created(PanelUser u) {
    final v = u.raw['createdAt'] ?? u.raw['created_at'];
    if (v is String) return DateTime.tryParse(v);
    final ms = asInt(v) ?? 0;
    return ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  Set<int> _inboundsOf(PanelUser u) => {
        if (u.inboundId != null) u.inboundId!,
        ...asList(u.raw['inboundIds']).map(asInt).whereType<int>(),
      };

  bool _passes(PanelUser u) {
    final groups = asList(_more['groups']);
    final inbounds = asList(_more['inbounds']);
    final protocols = asList(_more['protocols']);
    return (groups.isEmpty || groups.contains(_group(u) ?? '')) &&
        (inbounds.isEmpty || _inboundsOf(u).any(inbounds.contains)) &&
        (protocols.isEmpty ||
            (u.protocol ?? '').split(', ').any((p) => protocols.contains(p))) &&
        (_more['renew'] != true ||
            ['reset', 'resetDay', 'resetWeekday'].any((k) => (asInt(u.raw[k]) ?? 0) > 0)) &&
        (_more['tg'] != true || (asInt(u.raw['tgId']) ?? 0) != 0) &&
        (_more['note'] != true || (u.note ?? '').isNotEmpty);
  }

  int get _moreCount => _more.values.where((v) => !isBlank(v)).length;

  Future<void> _filterSheet() async {
    final s = S.of(context);
    final users = _users ?? const [];
    final draft = {..._more};
    final groups = {for (final u in users) if (_group(u) != null) _group(u)!}.toList()..sort();
    final protocols = {
      for (final u in users)
        for (final p in (u.protocol ?? '').split(', ')) if (p.isNotEmpty) p,
    }.toList()
      ..sort();
    final apply = await showGlassSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.p('More filters', 'فیلترهای بیشتر'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              MapFields(map: draft, fields: [
                if (groups.isNotEmpty)
                  FF('groups', 'Group', 'گروه', kind: FK.multi, options: groups),
                if (_inboundNames.isNotEmpty)
                  FF('inbounds', 'Inbound', 'اینباند',
                      kind: FK.multi,
                      options: _inboundNames.keys.toList(),
                      optionLabel: (s, v) => _inboundNames[v] ?? '$v'),
                if (protocols.length > 1)
                  FF('protocols', 'Protocol', 'پروتکل', kind: FK.multi, options: protocols),
                if (widget.api.isV3) ...const [
                  FF('renew', 'Renews by itself', 'تمدید خودکار دارد', kind: FK.toggle),
                  FF('tg', 'Has a Telegram ID', 'شناسهٔ تلگرام دارد', kind: FK.toggle),
                ],
                const FF('note', 'Has a note', 'یادداشت دارد', kind: FK.toggle),
              ]),
              Row(
                children: [
                  TextButton(
                    onPressed: () {
                      draft.clear();
                      Navigator.pop(ctx, true);
                    },
                    child: Text(s.p('Clear', 'پاک کردن')),
                  ),
                  const Spacer(),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('apply'))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (apply == true && mounted) setState(() => _more = draft);
  }

  Future<void> _open(PanelUser u) async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => UserDetailScreen(api: widget.api, user: u)));
    _load();
  }

  Future<void> _add() async {
    final ok = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => UserFormScreen(api: widget.api)));
    if (ok == true) _load();
  }

  Future<void> _addMany() async {
    final api = widget.api;
    var inbounds = <InboundInfo>[];
    var groups = <String>[];
    final ok = await runBusy(context, () async {
      inbounds = (await api.inbounds()).where((i) => i.id != null && api.acceptsClients(i)).toList();
      groups = await api.groups();
    }, quiet: true);
    if (!ok || !mounted) return;
    await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => BulkCreateScreen(api: api, inbounds: inbounds, groups: groups)));
    _load();
  }

  void _menu() {
    final s = S.of(context);
    final api = widget.api;
    Future<void> danger(String title, String message, String path, String key) async {
      if (await confirmDialog(context,
              title: title, message: message, action: s.p('Do it', 'انجام بده'), danger: true) &&
          mounted &&
          await runBulk(context, () => api.post('/panel/api/clients/$path'), key)) {
        _load();
      }
    }

    showActions(context, s.t('users'), [
      Act(Icons.person_add_alt_1_rounded, s.t('add_user'), _add),
      if (api.isV3) ...[
        Act(Icons.group_add_outlined, s.p('Add many users', 'افزودن گروهی'), _addMany),
        Act(
            Icons.folder_outlined,
            s.p('Groups', 'گروه‌ها'),
            () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => GroupsScreen(api: api)))
                .then((_) => _load())),
        Act(Icons.download_rounded, s.p('Export users', 'خروجی کاربران'),
            () => exportClients(context, api)),
        Act(Icons.upload_file_rounded, s.p('Import users', 'وارد کردن کاربران'),
            () => importClients(context, api, _load)),
        Act(
            Icons.restart_alt_rounded,
            s.p('Reset everyone’s traffic', 'صفر کردن مصرف همه'),
            () => danger(
                s.p('Reset everyone’s traffic?', 'مصرف همه صفر شود؟'),
                s.p('Limits and expiry stay.', 'سقف و تاریخ انقضا می‌مانند.'),
                'resetAllTraffics',
                'affected'),
            danger: true),
        Act(
            Icons.auto_delete_outlined,
            s.p('Delete finished users', 'حذف تمام‌شده‌ها'),
            () => danger(
                s.p('Delete finished users?', 'کاربران تمام‌شده حذف شوند؟'),
                s.p('Everyone who is expired or out of data. This cannot be undone.',
                    'هر کس منقضی شده یا حجمش تمام شده. برگشت ندارد.'),
                'delDepleted',
                'deleted'),
            danger: true),
        Act(
            Icons.person_off_outlined,
            s.p('Delete users without an inbound', 'حذف کاربران بدون اینباند'),
            () => danger(
                s.p('Delete users without an inbound?', 'کاربران بدون اینباند حذف شوند؟'),
                s.p('This cannot be undone.', 'برگشت ندارد.'),
                'delOrphans',
                'deleted'),
            danger: true),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final users = _users;
    final online = users?.where((u) => u.online).length ?? 0;
    final header = PageHeader(
      title: s.t('users'),
      subtitle: users == null
          ? null
          : s.p('${users.length} users · $online online', '${users.length} کاربر · $online آنلاین'),
      actions: [
        Badge(
          isLabelVisible: _moreCount > 0,
          label: Text('$_moreCount'),
          child: GlassIconButton(
              tooltip: s.p('More filters', 'فیلترهای بیشتر'),
              icon: Icons.filter_list_rounded,
              onPressed: _filterSheet),
        ),
        GlassIconButton(
            tooltip: s.p('More', 'بیشتر'), icon: Icons.more_horiz_rounded, onPressed: _menu),
        GlassIconButton(
            tooltip: s.t('add_user'),
            icon: Icons.person_add_alt_1_rounded,
            color: Theme.of(context).colorScheme.primary,
            onPressed: _add),
      ],
    );
    if (users == null) {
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
    final rows = users.where(_passes).toList();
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
                child: _table(s, rows),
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
              onActions: () {
                final sel = [for (final u in users) if (_picked.contains(u.key)) u];
                showActions(
                    context,
                    s.p('${sel.length} users', '${sel.length} کاربر'),
                    userBulkActs(context, widget.api, sel, () {
                      setState(() => _picked = {});
                      _load();
                    }));
              },
            ),
          ),
      ],
    );
  }

  Widget _table(S s, List<PanelUser> rows) {
    final hasDates = rows.any((u) => _created(u) != null);
    TFilter<PanelUser> status(UserFilter f, Color? color, bool Function(PanelUser u) test) =>
        TFilter(f.name, s.t('filter_${f.name}'), test, color: color);
    return GlassTable<PanelUser>(
      rows: rows,
      id: (u) => u.key,
      search: (u) => '${u.name} ${u.note ?? ''} ${_group(u) ?? ''} ${u.inboundName ?? ''} '
          '${u.raw['subId'] ?? ''} ${u.raw['tgId'] ?? ''}',
      searchHint: s.t('search_users'),
      initialFilter: widget.initialFilter == UserFilter.all ? null : widget.initialFilter.name,
      dateOf: hasDates ? _created : null,
      emptyIcon: Icons.person_search_outlined,
      emptyTitle: s.t('no_users'),
      onTap: _open,
      selected: _picked,
      onSelect: (v) => setState(() => _picked = v),
      dim: (u) => !u.enabled,
      total: (l) => '${s.p('used', 'مصرف')} ${fmtBytes(l.fold<int>(0, (a, u) => a + u.used), decimals: 1)}',
      filters: [
        status(UserFilter.online, okColor, (u) => u.online),
        status(UserFilter.active, null, (u) => u.status == UserStatus.active),
        TFilter('expiring', s.p('Ending soon', 'رو به پایان'), _expiring, color: warnColor),
        status(UserFilter.expired, badColor, (u) => u.status == UserStatus.expired),
        status(UserFilter.limited, warnColor, (u) => u.status == UserStatus.limited),
        status(UserFilter.disabled, SoftColors.of(context).muted,
            (u) => u.status == UserStatus.disabled),
      ],
      cols: [
        TCol(s.p('User', 'کاربر'), (c, u) {
          final sp = _speeds[u.key] ?? Speed.zero;
          return Cell2(
            u.name,
            bottom: sp.active
                ? ltr('↓ ${fmtSpeed(sp.down)}')
                : _group(u) ?? u.inboundName ?? u.note ?? '',
            color: sp.active ? okColor : null,
            leading: Dot(u.online ? okColor : statusColor(u.status).withValues(alpha: 0.55),
                glow: u.online),
          );
        }, sort: (u) => u.name.toLowerCase(), flex: 5),
        TCol(
            s.p('Expiry', 'انقضا'),
            (c, u) => Text(
                  u.status == UserStatus.disabled ? s.status(u.status) : fmtExpiry(u, s),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: u.status == UserStatus.expired
                          ? badColor
                          : _expiring(u)
                              ? warnColor
                              : null),
                ),
            sort: (u) => u.expiry,
            flex: 3),
        TCol(s.p('Inbound', 'اینباند'),
            (c, u) => Text(u.inboundName ?? '-', maxLines: 1, overflow: TextOverflow.ellipsis),
            sort: (u) => u.inboundName, flex: 3, wide: true),
        TCol(s.p('Last online', 'آخرین اتصال'), (c, u) => Text(fmtDate(u.lastOnline)),
            sort: (u) => u.lastOnline, flex: 3, wide: true),
        TCol(s.p('Usage', 'مصرف'), (c, u) => UsageCell(used: u.used, total: u.total),
            sort: (u) => u.used, flex: 4),
      ],
    );
  }
}

/// Live upload/download speed tag.
class SpeedChip extends StatelessWidget {
  const SpeedChip({super.key, required this.speed});

  final Speed speed;

  @override
  Widget build(BuildContext context) =>
      Pill('↑ ${fmtSpeed(speed.up)}   ↓ ${fmtSpeed(speed.down)}', color: const Color(0xFF3B82F6), ltr: true);
}
