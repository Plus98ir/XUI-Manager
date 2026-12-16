import 'package:flutter/material.dart';

import '../api/panel_api.dart';
import '../l10n.dart';
import '../models/models.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/map_form.dart';
import '../widgets/records_screen.dart';
import 'user_tools.dart';

/// User groups: members, traffic, bound host rules and group-wide actions.
class GroupsScreen extends StatelessWidget {
  const GroupsScreen({super.key, required this.api});

  final PanelApi api;

  static const _g = '/panel/api/clients/groups';

  static int _used(Rec r) =>
      asInt(r['trafficUsed']) ?? (asInt(r['up']) ?? 0) + (asInt(r['down']) ?? 0);

  Future<void> _form(BuildContext context, VoidCallback reload, [Rec? old]) async {
    final s = S.of(context);
    var hosts = <Rec>[];
    final ok = await runBusy(context,
        () async => hosts = [for (final h in asList(await api.get('/panel/api/hosts/list'))) asMap(h)],
        quiet: true);
    if (!ok || !context.mounted) return;
    final names = {for (final h in hosts) '${h['groupId']}': '${h['remark']}'};
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MapFormScreen(
          title: old == null ? s.p('New group', 'گروه جدید') : s.p('Edit group', 'ویرایش گروه'),
          initial: {
            'name': '${old?['name'] ?? ''}',
            'hostGroupIds': [...asList(old?['hostGroupIds'])],
          },
          groups: [
            FGroup('Group', 'گروه', Icons.folder_outlined, [
              const FF('name', 'Name', 'نام', required: true),
              FF('hostGroupIds', 'Host rules', 'هاست‌ها',
                  kind: FK.multi,
                  options: names.keys.toList(),
                  optionLabel: (s, v) => names[v] ?? '$v'),
              const FF(
                  'note',
                  'Members get these hosts in their subscription instead of the inbound’s own.',
                  'اعضا در اشتراکشان به‌جای هاست‌های خود اینباند، این‌ها را می‌گیرند.',
                  kind: FK.note),
            ]),
          ],
          onSave: (m) {
            final name = '${m['name']}'.trim();
            return old == null
                ? api.post('$_g/create', json: {'name': name, 'hostGroupIds': m['hostGroupIds']})
                : api.post('$_g/rename', json: {
                    'oldName': old['name'],
                    'newName': name,
                    'hostGroupIds': m['hostGroupIds'],
                  });
          },
        ),
      ),
    );
    if (saved == true) reload();
  }

  Future<void> _addUsers(BuildContext context, String group, VoidCallback reload) async {
    final s = S.of(context);
    var users = <PanelUser>[];
    if (!await runBusy(context, () async => users = await api.users(), quiet: true)) return;
    if (!context.mounted) return;
    final free = users.where((u) => u.raw['group'] != group).toList();
    final picked = await showGlassSheet<List<String>>(
        context: context, builder: (_) => UserPickerSheet(users: free, action: s.p('Add', 'افزودن')));
    if (picked == null || picked.isEmpty || !context.mounted) return;
    if (await runBulk(context,
        () => api.post('$_g/bulkAdd', json: {'group': group, 'emails': picked}), 'affected')) {
      reload();
    }
  }

  Future<void> _members(BuildContext context, String group, VoidCallback reload) async {
    final s = S.of(context);
    var users = <PanelUser>[];
    if (!await runBusy(
        context,
        () async => users = (await api.users()).where((u) => u.raw['group'] == group).toList(),
        quiet: true)) {
      return;
    }
    if (!context.mounted) return;
    if (users.isEmpty) {
      showSnack(context, s.p('This group is empty.', 'این گروه خالی است.'));
      return;
    }
    await showActions(context, s.p('$group · ${users.length} users', '$group · ${users.length} کاربر'),
        userBulkActs(context, api, users, reload));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return RecordsScreen(
      title: s.p('Groups', 'گروه‌ها'),
      load: () async => [for (final g in asList(await api.get(_g))) asMap(g)],
      id: (r) => '${r['name']}',
      search: (r) => '${r['name']}',
      emptyIcon: Icons.folder_outlined,
      emptyTitle: s.p('No group yet', 'هنوز گروهی نیست'),
      onAdd: _form,
      addLabel: s.p('New group', 'گروه جدید'),
      total: (l) => fmtBytes(l.fold<int>(0, (a, r) => a + _used(r)), decimals: 1),
      filters: [
        TFilter('empty', s.p('Empty', 'خالی'), (r) => (asInt(r['clientCount']) ?? 0) == 0),
      ],
      cols: [
        TCol(s.p('Group', 'گروه'), (c, r) {
          final n = asList(r['hostGroupIds']).length;
          return Cell2('${r['name']}',
              bottom: n == 0 ? null : s.p('$n host rules', '$n هاست'),
              leading: Icon(Icons.folder_rounded, size: 20, color: Theme.of(c).colorScheme.primary));
        }, sort: (r) => '${r['name']}'.toLowerCase(), flex: 5),
        TCol(s.t('users'), (c, r) => Text(ltr('${asInt(r['clientCount']) ?? 0}')),
            sort: (r) => asInt(r['clientCount']) ?? 0, flex: 2),
        TCol(s.p('Usage', 'مصرف'), (c, r) => Text(fmtBytes(_used(r), decimals: 1)),
            sort: _used, flex: 3, end: true),
      ],
      actions: (context, r, reload) {
        final name = '${r['name']}';
        return [
          Act(Icons.groups_outlined, s.p('Actions on its users', 'کار روی اعضا'),
              () => _members(context, name, reload),
              hint: s.p('Extend, reset, enable, links, delete…', 'تمدید، صفر کردن، فعال‌سازی، لینک‌ها، حذف…')),
          Act(Icons.person_add_alt_1_outlined, s.p('Add users', 'افزودن کاربر'),
              () => _addUsers(context, name, reload)),
          Act(Icons.edit_outlined, s.p('Name and host rules', 'نام و هاست‌ها'),
              () => _form(context, reload, r)),
          Act(Icons.restart_alt_rounded, s.p('Reset the group’s counter', 'صفر کردن شمارندهٔ گروه'),
              () async {
            if (await runBusy(context, () => api.post('$_g/resetTraffic', json: {'name': name}))) {
              reload();
            }
          }, hint: s.p('Users’ own counters stay', 'شمارندهٔ خود کاربران می‌ماند')),
          Act(Icons.delete_outline_rounded, s.p('Delete the group', 'حذف گروه'), () async {
            if (await confirmDialog(context,
                    title: s.p('Delete "$name"?', '«$name» حذف شود؟'),
                    message: s.p('Its users are kept.', 'کاربرانش می‌مانند.'),
                    action: s.t('delete'),
                    danger: true) &&
                context.mounted &&
                await runBusy(context, () => api.post('$_g/delete', json: {'name': name}))) {
              reload();
            }
          }, danger: true),
        ];
      },
    );
  }
}
