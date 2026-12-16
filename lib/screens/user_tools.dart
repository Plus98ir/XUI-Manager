import 'dart:convert';

import 'package:flutter/material.dart';

import '../api/http.dart';
import '../api/panel_api.dart';
import '../l10n.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/files.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../utils/random.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/inbound_picker.dart';
import '../widgets/loader.dart';
import '../widgets/map_form.dart';
import '../widgets/records_screen.dart';
import 'server_screens.dart' show saveTextFile;

const _c = '/panel/api/clients';
const _flows = ['xtls-rprx-vision', 'xtls-rprx-vision-udp443'];
const trafficResetNames = {
  'never': ('Never', 'هیچ‌وقت'),
  'hourly': ('Hourly', 'ساعتی'),
  'daily': ('Daily', 'روزانه'),
  'weekly': ('Weekly', 'هفتگی'),
  'monthly': ('Monthly', 'ماهانه'),
};
const weekdayNames = [
  ('Off', 'خاموش'),
  ('Monday', 'دوشنبه'),
  ('Tuesday', 'سه‌شنبه'),
  ('Wednesday', 'چهارشنبه'),
  ('Thursday', 'پنجشنبه'),
  ('Friday', 'جمعه'),
  ('Saturday', 'شنبه'),
  ('Sunday', 'یکشنبه'),
];

String _enc(String v) => Uri.encodeComponent(v);

DateTime? _ms(dynamic v) {
  final n = asInt(v) ?? 0;
  return n <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(n);
}

/// "3 done, 1 skipped: reason" from a bulk answer.
String bulkSummary(S s, dynamic answer, String countKey) {
  final m = asMap(answer);
  final raw = m[countKey];
  final n = raw is List ? raw.length : asInt(raw) ?? 0;
  final skipped = [...asList(m['skipped']), ...asList(m['errors'])];
  final count = asInt(m['skippedCount']) ?? skipped.length;
  final first = skipped.firstOrNull;
  final why = first is Map ? '${first['email'] ?? ''}: ${first['reason'] ?? ''}' : '${first ?? ''}';
  return [
    s.p('$n done', '$n مورد انجام شد'),
    if (count > 0) s.p('$count skipped', '$count مورد رد شد'),
    if (count > 0 && why.trim().length > 1) ltr(why),
  ].join(' · ');
}

/// Runs a bulk request behind a spinner and shows what it did.
Future<bool> runBulk(BuildContext context, Future<dynamic> Function() op, String countKey) async {
  final s = S.of(context);
  String? text;
  final ok = await runBusy(context, () async => text = bulkSummary(s, await op(), countKey), quiet: true);
  if (ok && context.mounted) showSnack(context, text!);
  return ok;
}

// ---------------------------------------------------------------- pickers

Future<Set<int>?> pickInbounds(BuildContext context, PanelApi api, String title) async {
  List<InboundInfo>? list;
  final ok = await runBusy(context, () async => list = await api.inbounds(), quiet: true);
  if (!ok || !context.mounted) return null;
  final usable = list!.where((i) => i.id != null && api.acceptsClients(i)).toList();
  return showInboundSheet(context, usable, title: title);
}

Future<String?> pickGroup(BuildContext context, PanelApi api) async {
  final s = S.of(context);
  var groups = <String>[];
  final ok = await runBusy(context, () async => groups = await api.groups(), quiet: true);
  if (!ok || !context.mounted) return null;
  String? picked;
  var create = false;
  await showActions(context, s.t('choose_group'), [
    for (final g in groups) Act(Icons.folder_outlined, g, () => picked = g),
    Act(Icons.create_new_folder_outlined, s.p('New group…', 'گروه جدید…'), () => create = true),
  ]);
  if (create && context.mounted) {
    final name = await askText(context, s.p('Group name', 'نام گروه'));
    picked = (name ?? '').isEmpty ? null : name;
  }
  return picked;
}

// ------------------------------------------------------------ bulk actions

/// Everything that can be done to the picked users. [done] runs after a
/// change.
List<Act> userBulkActs(
    BuildContext context, PanelApi api, List<PanelUser> users, VoidCallback done) {
  final s = S.of(context);
  final v3 = api.isV3;
  final emails = [for (final u in users) u.name];
  final n = users.length;

  Future<void> each(Future<void> Function(PanelUser u) op) async {
    if (await runBusy(context, () async {
      for (final u in users) {
        await op(u);
      }
    })) {
      done();
    }
  }

  Future<void> bulk(String path, String key, [Rec extra = const {}]) async {
    if (await runBulk(context, () => api.post('$_c/$path', json: {'emails': emails, ...extra}), key)) {
      done();
    }
  }

  Future<void> enable(bool on) =>
      v3 ? bulk(on ? 'bulkEnable' : 'bulkDisable', 'changed') : each((u) => api.setEnabled(u, on));

  return [
    Act(Icons.play_circle_outline_rounded, s.t('enable'), () => enable(true)),
    Act(Icons.pause_circle_outline_rounded, s.t('disable'), () => enable(false)),
    if (v3)
      Act(Icons.tune_rounded, s.p('Add days, data or limits', 'افزودن روز، حجم یا محدودیت'), () async {
        final ok = await Navigator.push<bool>(context,
            MaterialPageRoute(builder: (_) => BulkAdjustScreen(api: api, emails: emails)));
        if (ok == true) done();
      }),
    if (v3)
      Act(Icons.add_link_rounded, s.p('Add an external link', 'افزودن لینک بیرونی'), () async {
        final ok = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => externalLinkForm(
              context,
              title: s.p('External link for $n users', 'لینک بیرونی برای $n کاربر'),
              onSave: (row) => api.post('$_c/bulkAdjust', json: {
                'emails': emails,
                'externalLinks': [row],
              }),
            ),
          ),
        );
        if (ok == true) done();
      }),
    Act(Icons.restart_alt_rounded, s.t('reset_traffic'), () async {
      if (!await confirmDialog(context,
          title: s.p('Reset traffic of $n users?', 'مصرف $n کاربر صفر شود؟'),
          action: s.t('reset_traffic'))) {
        return;
      }
      if (!context.mounted) return;
      v3 ? await bulk('bulkResetTraffic', 'affected') : await each(api.resetTraffic);
    }),
    if (v3) ...[
      Act(Icons.link_rounded, s.p('Attach to inbounds', 'افزودن به اینباند'), () async {
        final ids = await pickInbounds(context, api, s.p('Attach to', 'افزودن به'));
        if (ids == null || ids.isEmpty || !context.mounted) return;
        await bulk('bulkAttach', 'attached', {'inboundIds': ids.toList()});
      }),
      Act(Icons.link_off_rounded, s.p('Detach from inbounds', 'جدا کردن از اینباند'), () async {
        final ids = await pickInbounds(context, api, s.p('Detach from', 'جدا کردن از'));
        if (ids == null || ids.isEmpty || !context.mounted) return;
        await bulk('bulkDetach', 'detached', {'inboundIds': ids.toList()});
      }),
      Act(Icons.folder_outlined, s.p('Move to a group', 'بردن به گروه'), () async {
        final g = await pickGroup(context, api);
        if (g == null || !context.mounted) return;
        await bulk('groups/bulkAdd', 'affected', {'group': g});
      }),
      Act(Icons.folder_off_outlined, s.p('Remove from their group', 'بیرون آوردن از گروه'),
          () => bulk('groups/bulkRemove', 'affected')),
    ],
    Act(Icons.rss_feed_rounded, s.p('Subscription links', 'لینک‌های اشتراک'), () {
      final rows = [for (final u in users) if (u.subUrl != null) '${u.name}\t${u.subUrl}'];
      if (rows.isEmpty) {
        showSnack(context, s.p('No subscription links.', 'لینک اشتراکی نیست.'), error: true);
        return;
      }
      final text = rows.join('\n');
      showActions(context, s.p('${rows.length} links', '${rows.length} لینک'), [
        Act(Icons.copy_rounded, s.t('copy'), () => copyText(context, text)),
        Act(Icons.download_rounded, s.p('Save to a file', 'ذخیره در فایل'),
            () => saveTextFile(context, 'sub-links.txt', text)),
      ]);
    }),
    Act(Icons.delete_outline_rounded, s.t('delete'), () async {
      var keep = false;
      final ok = await showGlassDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
            title: Text(s.p('Delete $n users?', '$n کاربر حذف شوند؟')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(emails.take(5).join('، ') + (n > 5 ? ' …' : '')),
                const SizedBox(height: 6),
                Text(s.p('This cannot be undone.', 'برگشت ندارد.')),
                if (v3)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.p('Keep their traffic counters', 'آمار مصرفشان بماند')),
                    value: keep,
                    onChanged: (v) => set(() => keep = v == true),
                  ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('cancel'))),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: badColor),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(s.t('delete')),
              ),
            ],
          ),
        ),
      );
      if (ok != true || !context.mounted) return;
      v3 ? await bulk('bulkDel', 'deleted', {'keepTraffic': keep}) : await each(api.deleteUser);
    }, danger: true),
  ];
}

/// Shift expiry / quota and set limits for many users at once.
class BulkAdjustScreen extends StatelessWidget {
  const BulkAdjustScreen({super.key, required this.api, required this.emails});

  final PanelApi api;
  final List<String> emails;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return MapFormScreen(
      title: s.p('Change ${emails.length} users', 'تغییر ${emails.length} کاربر'),
      initial: const {'addDays': 0, 'addGB': 0, 'flow': '', 'limitHwid': '', 'adTag': ''},
      groups: [
        FGroup('Change', 'تغییر', Icons.tune_rounded, [
          const FF('note', 'Negative numbers take away. Users without an expiry or data limit stay unlimited.',
              'عدد منفی کم می‌کند. کاربران بدون تاریخ یا سقف حجم، نامحدود می‌مانند.',
              kind: FK.note),
          const FF('addDays', 'Add days', 'افزودن روز', kind: FK.number),
          const FF('addGB', 'Add data (GB)', 'افزودن حجم (گیگابایت)', kind: FK.decimal),
          FF('flow', 'VLESS flow', 'فلو VLESS',
              kind: FK.select,
              options: const ['', 'none', ..._flows],
              optionLabel: (s, v) => v == ''
                  ? s.p('No change', 'بدون تغییر')
                  : v == 'none'
                      ? s.p('Remove', 'حذف')
                      : '$v'),
          const FF('limitHwid', 'Device limit (HWID)', 'سقف دستگاه (HWID)',
              kind: FK.number, asString: true, help: ('Empty = no change, 0 = unlimited', 'خالی = بدون تغییر، ۰ = نامحدود')),
          const FF('adTag', 'MTProto ad tag', 'تگ تبلیغ MTProto',
              help: ('Empty = no change, none = remove', 'خالی = بدون تغییر، none = حذف')),
        ]),
      ],
      validate: (s, m) => isBlank(m['addDays']) &&
              isBlank(m['addGB']) &&
              isBlank(m['flow']) &&
              isBlank(m['limitHwid']) &&
              '${m['adTag']}'.trim().isEmpty
          ? s.p('Nothing to change.', 'چیزی برای تغییر نیست.')
          : null,
      onSave: (m) => api.post('$_c/bulkAdjust', json: {
        'emails': emails,
        'addDays': asInt(m['addDays']) ?? 0,
        'addBytes': ((asDouble(m['addGB']) ?? 0) * 1073741824).round(),
        'flow': m['flow'],
        if ('${m['limitHwid']}'.isNotEmpty) 'limitHwid': asInt(m['limitHwid']),
        'adTag': '${m['adTag']}'.trim(),
      }),
    );
  }
}

// ------------------------------------------------------------ create many

class BulkCreateScreen extends StatelessWidget {
  const BulkCreateScreen({super.key, required this.api, required this.inbounds, required this.groups});

  final PanelApi api;
  final List<InboundInfo> inbounds;
  final List<String> groups;

  /// Names in the panel's five styles.
  static List<String> names(Map<String, dynamic> m) {
    final method = asInt(m['method']) ?? 0;
    final prefix = method > 0 ? '${m['prefix']}'.trim() : '';
    final postfix = method > 2 ? '${m['postfix']}'.trim() : '';
    final numbered = method > 1;
    final start = numbered ? asInt(m['first']) ?? 1 : 0;
    final end = numbered ? (asInt(m['last']) ?? 1) + 1 : asInt(m['quantity']) ?? 1;
    return [
      for (var i = start; i < end; i++)
        '${method == 4 ? '' : randomString(10)}$prefix${numbered ? i : ''}$postfix',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    bool numbered(FMap m) => (asInt(m['method']) ?? 0) > 1;
    final byId = {for (final i in inbounds) i.id: i};
    return MapFormScreen(
      title: s.p('Add many users', 'افزودن گروهی کاربر'),
      saveLabel: s.p('Create', 'ساختن'),
      initial: {
        'method': 4,
        'first': 1,
        'last': 10,
        'quantity': 10,
        'prefix': 'user',
        'postfix': '',
        'inboundIds': [if (inbounds.isNotEmpty) inbounds.first.id],
        'totalGB': 0,
        'days': 30,
        'firstUse': false,
        'limitIp': 0,
        'limitHwid': 0,
        'reset': 0,
        'resetDay': 0,
        'resetWeekday': 0,
        'resetMax': 0,
        'trafficReset': 'never',
        'trafficResetDay': 1,
        'flow': '',
        'group': '',
        'comment': '',
        'subIdPrefix': '',
      },
      groups: [
        FGroup('Names', 'نام‌ها', Icons.badge_outlined, [
          FF('method', 'Name style', 'شکل نام',
              kind: FK.select,
              options: const [0, 1, 2, 3, 4],
              optionLabel: (s, v) => switch (v) {
                    0 => s.p('Random', 'تصادفی'),
                    1 => s.p('Random + prefix', 'تصادفی + پیشوند'),
                    2 => s.p('Random + prefix + number', 'تصادفی + پیشوند + شماره'),
                    3 => s.p('Random + prefix + number + suffix', 'تصادفی + پیشوند + شماره + پسوند'),
                    _ => s.p('Prefix + number + suffix', 'پیشوند + شماره + پسوند'),
                  }),
          FF('prefix', 'Prefix', 'پیشوند', showIf: (m) => (asInt(m['method']) ?? 0) > 0),
          FF('first', 'First number', 'شمارهٔ اول', kind: FK.number, showIf: numbered),
          FF('last', 'Last number', 'شمارهٔ آخر', kind: FK.number, showIf: numbered),
          FF('postfix', 'Suffix', 'پسوند', showIf: (m) => (asInt(m['method']) ?? 0) > 2),
          FF('quantity', 'How many', 'تعداد', kind: FK.number, showIf: (m) => !numbered(m)),
        ]),
        FGroup('Plan', 'بسته', Icons.inventory_2_outlined, [
          FF('inboundIds', 'Inbounds', 'اینباندها',
              kind: FK.multi,
              options: [for (final i in inbounds) i.id],
              optionLabel: (s, v) => byId[v] == null ? '$v' : InboundPickerField.describe(byId[v]!)),
          const FF('totalGB', 'Data limit (GB)', 'سقف حجم (گیگابایت)',
              kind: FK.decimal, help: ('0 = unlimited', '۰ = نامحدود')),
          const FF('days', 'Days', 'روز', kind: FK.number, help: ('0 = unlimited', '۰ = نامحدود')),
          const FF('firstUse', 'Start on first use', 'شروع از اولین استفاده', kind: FK.toggle),
          const FF('limitIp', 'IP limit', 'سقف IP', kind: FK.number),
          const FF('limitHwid', 'Device limit (HWID)', 'سقف دستگاه (HWID)', kind: FK.number),
          FF('flow', 'VLESS flow', 'فلو VLESS',
              kind: FK.select,
              options: const ['', ..._flows],
              optionLabel: (s, v) => v == '' ? s.p('From the inbound', 'از اینباند') : '$v'),
        ]),
        FGroup('Renewal', 'تمدید', Icons.autorenew_rounded, renewalFields),
        FGroup('More', 'بیشتر', Icons.notes_rounded, [
          FF('group', 'Group', 'گروه', kind: FK.select, options: ['', ...groups]),
          const FF('comment', 'Note', 'یادداشت'),
          const FF('subIdPrefix', 'Subscription ID prefix', 'پیشوند شناسهٔ اشتراک',
              help: ('Each user gets its own random ending', 'هر کاربر پایان تصادفی خودش را دارد')),
        ]),
      ],
      validate: (s, m) {
        if (asList(m['inboundIds']).isEmpty) return s.t('select_inbounds');
        final n = names(m).length;
        if (n < 1) return s.p('Check the numbers.', 'شماره‌ها را درست کنید.');
        return n > 500 ? s.p('At most 500 at a time.', 'حداکثر ۵۰۰ تا در هر بار.') : null;
      },
      onSave: (m) async {
        final days = asInt(m['days']) ?? 0;
        final ms = days * 86400000;
        final expiry = days <= 0
            ? 0
            : m['firstUse'] == true
                ? -ms
                : DateTime.now().millisecondsSinceEpoch + ms;
        final prefix = '${m['subIdPrefix']}'.trim();
        final answer = await api.post('$_c/bulkCreate',
            json: [
              for (final email in names(m))
                {
                  if (prefix.isNotEmpty) 'subIdPrefix': prefix,
                  'client': {
                    'email': email,
                    'subId': prefix.isEmpty ? randomString(16) : '',
                    'id': uuidV4(),
                    'password': randomString(16),
                    'auth': randomString(16),
                    'flow': m['flow'],
                    'totalGB': ((asDouble(m['totalGB']) ?? 0) * 1073741824).round(),
                    'expiryTime': expiry,
                    for (final k in const [
                      'limitIp', 'limitHwid', 'reset', 'resetDay', 'resetWeekday', 'resetMax', //
                      'trafficReset', 'trafficResetDay', 'group', 'comment',
                    ])
                      k: m[k],
                    'enable': true,
                  },
                  'inboundIds': m['inboundIds'],
                },
            ],
            timeout: const Duration(minutes: 3));
        final skipped = asList(asMap(answer)['skipped']);
        if (skipped.isNotEmpty) throw ApiException(bulkSummary(s, answer, 'created'));
      },
    );
  }
}

/// Auto-renewal and periodic reset fields, shared by the user forms.
final renewalFields = <FF>[
  const FF('reset', 'Renew every … days', 'تمدید هر … روز',
      kind: FK.number, help: ('0 = off', '۰ = خاموش')),
  const FF('resetDay', 'Renew on day of month', 'تمدید در روزِ ماه',
      kind: FK.number, help: ('1–31, 0 = off', '۱ تا ۳۱، ۰ = خاموش')),
  FF('resetWeekday', 'Renew on weekday', 'تمدید در روزِ هفته',
      kind: FK.select,
      options: const [0, 1, 2, 3, 4, 5, 6, 7],
      optionLabel: (s, v) => s.p(weekdayNames[asInt(v) ?? 0].$1, weekdayNames[asInt(v) ?? 0].$2)),
  const FF('resetMax', 'Renew at most … times', 'حداکثر دفعات تمدید',
      kind: FK.number, help: ('0 = no limit', '۰ = بی‌نهایت')),
  FF('trafficReset', 'Reset traffic', 'صفر کردن مصرف',
      kind: FK.select,
      options: trafficResetNames.keys.toList(),
      optionLabel: (s, v) =>
          trafficResetNames[v] == null ? '$v' : s.p(trafficResetNames[v]!.$1, trafficResetNames[v]!.$2)),
  FF('trafficResetDay', 'Reset on day of month', 'روزِ ماه برای صفر شدن',
      kind: FK.number, showIf: (m) => m['trafficReset'] == 'monthly'),
];

// ----------------------------------------------------------- export/import

Future<void> exportClients(BuildContext context, PanelApi api) async {
  dynamic data;
  if (!await runBusy(context, () async => data = await api.get('$_c/export'), quiet: true)) return;
  if (!context.mounted) return;
  await saveTextFile(
      context, 'clients.json', const JsonEncoder.withIndent('  ').convert(asList(data)));
}

Future<void> importClients(BuildContext context, PanelApi api, VoidCallback done) async {
  final s = S.of(context);
  String? text;
  try {
    text = await AppFiles.openText();
  } catch (e) {
    if (context.mounted) showSnack(context, '$e', error: true);
  }
  if (text == null || !context.mounted) return;
  List<dynamic> rows;
  try {
    rows = asList(jsonDecode(text));
  } on FormatException {
    rows = const [];
  }
  if (rows.isEmpty) {
    showSnack(context, s.p('This is not an exported user list.', 'این فایل خروجی کاربران نیست.'),
        error: true);
    return;
  }
  final ok = await confirmDialog(context,
      title: s.p('Import ${rows.length} users?', '${rows.length} کاربر وارد شوند؟'),
      message: s.p('Users that already exist are left as they are.', 'کاربرانی که از قبل هستند دست نمی‌خورند.'),
      action: s.p('Import', 'وارد کردن'));
  if (!ok || !context.mounted) return;
  if (await runBulk(
      context,
      () => api.post('$_c/import', json: {'data': jsonEncode(rows)}, timeout: const Duration(minutes: 3)),
      'created')) {
    done();
  }
}

// ---------------------------------------------------------- one user's data

/// Source addresses a user connected from.
class UserIpsScreen extends StatelessWidget {
  const UserIpsScreen({super.key, required this.api, required this.email});

  final PanelApi api;
  final String email;

  /// New panels send {ip, time, node}; older ones "ip (time)" or plain ips.
  static List<Rec> parse(dynamic obj) {
    var list = obj;
    if (obj is String) {
      try {
        list = jsonDecode(obj);
      } on FormatException {
        list = const <dynamic>[]; // "No IP Record"
      }
    }
    return [
      for (final e in asList(list))
        if (e is Map)
          asMap(e)
        else
          {
            'ip': '$e'.split(' ').first,
            'time': RegExp(r'\((.*)\)').firstMatch('$e')?[1] ?? '',
            'node': '',
          },
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final base = api.isV3 ? _c : '/panel/api/inbounds';
    return RecordsScreen(
      title: s.p('IP log · $email', 'لاگ IP · $email'),
      load: () async => parse(
          await api.post(api.isV3 ? '$base/ips/${_enc(email)}' : '$base/clientIps/${_enc(email)}')),
      id: (r) => '${r['ip']}|${r['node']}',
      name: (r) => '${r['ip']}',
      search: (r) => '${r['ip']} ${r['node']}',
      emptyIcon: Icons.location_off_outlined,
      emptyTitle: s.p('No address recorded', 'هیچ IP ثبت نشده'),
      cols: [
        TCol('IP', (c, r) => Cell2(ltr('${r['ip']}'), bottom: '${r['node'] ?? ''}'),
            sort: (r) => '${r['ip']}', flex: 5),
        TCol(s.p('Time', 'زمان'), (c, r) => Text(ltr('${r['time'] ?? ''}'), style: const TextStyle(fontSize: 12)),
            sort: (r) => '${r['time']}', flex: 4, end: true),
      ],
      actions: (context, r, _) => [
        Act(Icons.copy_rounded, s.t('copy'), () => copyText(context, '${r['ip']}')),
      ],
      menu: (context, rows, reload) => [
        Act(Icons.delete_sweep_outlined, s.p('Clear the log', 'پاک کردن لاگ'), () async {
          if (await runBusy(
              context,
              () => api.post(
                  api.isV3 ? '$base/clearIps/${_enc(email)}' : '$base/clearClientIps/${_enc(email)}'))) {
            reload();
          }
        }, danger: true),
      ],
    );
  }
}

/// Devices registered for a user's subscription.
class UserDevicesScreen extends StatelessWidget {
  const UserDevicesScreen({super.key, required this.api, required this.email});

  final PanelApi api;
  final String email;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final path = '$_c/hwids/${_enc(email)}';
    String name(Rec r) {
      final model = '${r['deviceModel'] ?? ''}';
      return model.isNotEmpty ? model : '${r['userAgent'] ?? r['fingerprint'] ?? ''}';
    }

    return RecordsScreen(
      title: s.p('Devices · $email', 'دستگاه‌ها · $email'),
      load: () async => [for (final e in asList(await api.post(path))) asMap(e)],
      id: (r) => '${r['id']}',
      name: name,
      search: (r) => r.values.join(' '),
      dateOf: (r) => _ms(r['lastSeen']),
      emptyIcon: Icons.devices_other_rounded,
      emptyTitle: s.p('No device registered', 'دستگاهی ثبت نشده'),
      dim: (r) => r['blocked'] == true,
      filters: [
        TFilter('blocked', s.p('Blocked', 'مسدود'), (r) => r['blocked'] == true, color: badColor),
      ],
      cols: [
        TCol(s.p('Device', 'دستگاه'),
            (c, r) => Cell2(name(r),
                bottom: '${r['deviceOs'] ?? ''} ${r['osVersion'] ?? ''} · ${r['fingerprint'] ?? ''}',
                leading: Dot(r['blocked'] == true ? badColor : okColor)),
            sort: name, flex: 5),
        TCol(s.p('Last seen', 'آخرین بار'),
            (c, r) => Text(fmtDate(_ms(r['lastSeen'])), style: const TextStyle(fontSize: 12)),
            sort: (r) => asInt(r['lastSeen']), flex: 4, end: true),
      ],
      actions: (context, r, reload) => [
        Act(
            r['blocked'] == true ? Icons.lock_open_rounded : Icons.block_rounded,
            r['blocked'] == true ? s.p('Unblock', 'رفع مسدودی') : s.p('Block', 'مسدود کردن'),
            () async {
          if (await runBusy(context,
              () => api.post('$path/${r['id']}/block', json: {'blocked': r['blocked'] != true}))) {
            reload();
          }
        }),
        if (r['blocked'] != true)
          Act(Icons.delete_outline_rounded, s.t('delete'), () async {
            if (await runBusy(context, () => api.raw('DELETE', '$path/${r['id']}'))) reload();
          }, danger: true),
      ],
      menu: (context, rows, reload) => [
        Act(Icons.delete_sweep_outlined,
            s.p('Remove all that are not blocked', 'حذف همهٔ غیرمسدودها'), () async {
          if (await confirmDialog(context,
                  title: s.p('Remove all devices?', 'همهٔ دستگاه‌ها حذف شوند؟'),
                  message: s.p('They can register again.', 'دوباره می‌توانند ثبت شوند.'),
                  action: s.t('delete'),
                  danger: true) &&
              context.mounted &&
              await runBusy(context, () => api.raw('DELETE', path))) {
            reload();
          }
        }, danger: true),
      ],
    );
  }
}

/// WireGuard devices of a user: one key pair and address per device.
class WireguardDevicesScreen extends StatelessWidget {
  const WireguardDevicesScreen({super.key, required this.api, required this.email});

  final PanelApi api;
  final String email;

  Future<dynamic> _call(String method, String path, [Object? json]) =>
      api.raw(method, '$_c/wireguardDevices$path', query: {'email': email}, json: json);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    var limit = 0;
    return RecordsScreen(
      title: s.p('WireGuard devices · $email', 'دستگاه‌های WireGuard · $email'),
      load: () async {
        final m = asMap(await _call('GET', ''));
        limit = asInt(m['limit']) ?? 0;
        // The same device exists on every WireGuard inbound: one row each,
        // with all its addresses.
        final rows = <String, Rec>{};
        for (final ib in asList(m['inbounds']).map(asMap)) {
          for (final d in asList(ib['devices']).map(asMap)) {
            final r = rows.putIfAbsent('${d['id']}', () => {...d, 'ips': <String>[]});
            (r['ips'] as List<String>).addAll(asList(d['allowedIPs']).map((e) => '$e'));
          }
        }
        return rows.values.toList();
      },
      id: (r) => '${r['id']}',
      name: (r) => '${r['name']}'.isEmpty ? s.p('Main device', 'دستگاه اصلی') : '${r['name']}',
      search: (r) => '${r['name']} ${(r['ips'] as List).join(' ')}',
      dim: (r) => r['enable'] == false,
      emptyTitle: s.p('No device', 'دستگاهی نیست'),
      top: (context, rows, reload) => [
        MenuRow(
          icon: Icons.devices_rounded,
          title: s.p('Device limit', 'سقف دستگاه'),
          subtitle: limit == 0 ? s.t('unlimited') : '$limit',
          onTap: () async {
            final v = await askText(context, s.p('Device limit', 'سقف دستگاه'),
                initial: '$limit', type: TextInputType.number);
            if (v == null || !context.mounted) return;
            if (await runBusy(context, () => _call('PUT', '/limit', {'limit': int.tryParse(v) ?? 0}))) {
              reload();
            }
          },
        ),
      ],
      onAdd: (context, reload) async {
        final v = await askText(context, s.p('Device name', 'نام دستگاه'), hint: 'Phone');
        if (v == null || v.isEmpty || !context.mounted) return;
        if (await runBusy(context, () => _call('POST', '', {'name': v}))) reload();
      },
      cols: [
        TCol(s.p('Device', 'دستگاه'),
            (c, r) => Cell2('${r['name']}'.isEmpty ? s.p('Main device', 'دستگاه اصلی') : '${r['name']}',
                bottom: ltr((r['ips'] as List).join(', ')),
                leading: Dot(r['enable'] == false ? SoftColors.of(c).muted : okColor)),
            sort: (r) => '${r['name']}'),
      ],
      actions: (context, r, reload) => [
        Act(Icons.copy_rounded, s.p('Copy public key', 'کپی کلید عمومی'),
            () => copyText(context, '${r['publicKey'] ?? ''}')),
        Act(Icons.key_rounded, s.p('Copy private key', 'کپی کلید خصوصی'),
            () => copyText(context, '${r['privateKey'] ?? ''}')),
        Act(Icons.edit_outlined, s.p('Rename', 'تغییر نام'), () async {
          final v = await askText(context, s.p('Device name', 'نام دستگاه'), initial: '${r['name']}');
          if (v == null || !context.mounted) return;
          if (await runBusy(context,
              () => _call('PATCH', '/${r['id']}', {'name': v, 'enable': r['enable'] != false}))) {
            reload();
          }
        }),
        Act(r['enable'] == false ? Icons.play_circle_outline_rounded : Icons.pause_circle_outline_rounded,
            r['enable'] == false ? s.t('enable') : s.t('disable'), () async {
          if (await runBusy(
              context,
              () => _call('PATCH', '/${r['id']}',
                  {'name': '${r['name']}', 'enable': r['enable'] == false}))) {
            reload();
          }
        }),
        if (r['id'] != 'primary')
          Act(Icons.delete_outline_rounded, s.t('delete'), () async {
            if (await confirmDialog(context,
                    title: s.p('Delete this device?', 'این دستگاه حذف شود؟'),
                    action: s.t('delete'),
                    danger: true) &&
                context.mounted &&
                await runBusy(context, () => _call('DELETE', '/${r['id']}'))) {
              reload();
            }
          }, danger: true),
      ],
    );
  }
}

/// Lifetime usage, closed periods, per-node traffic and edits of a user.
class UsageHistoryScreen extends StatelessWidget {
  const UsageHistoryScreen({super.key, required this.api, required this.email});

  final PanelApi api;
  final String email;

  static const _fields = {
    'dataLimit': ('Data limit', 'سقف حجم'),
    'expiry': ('Expiry', 'انقضا'),
    'expiryTime': ('Expiry', 'انقضا'),
    'ipLimit': ('IP limit', 'سقف IP'),
    'limitIp': ('IP limit', 'سقف IP'),
    'enable': ('Enabled', 'فعال'),
  };

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    String reason(Rec r) => switch ('${r['reason']}') {
          'reset' => s.p('Reset', 'صفر شد'),
          'renew' => s.p('Renewed', 'تمدید شد'),
          'earlier' => s.p('Earlier', 'قدیمی‌تر'),
          final v => v,
        };
    String value(Rec r, String key) {
      final v = '${r[key] ?? ''}';
      final n = int.tryParse(v);
      final field = '${r['field']}'.toLowerCase();
      if (n == null || n == 0) return v.isEmpty || n == 0 ? (n == 0 ? '0' : '-') : v;
      if (field.contains('data') || field.contains('total')) return fmtBytes(n);
      if (field.contains('expir') && n > 1e11) return fmtDate(_ms(n));
      return v;
    }

    int sum(Rec r) => (asInt(r['up']) ?? 0) + (asInt(r['down']) ?? 0);
    Widget title(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
          child: Text(t, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        );
    return Scaffold(
      appBar: AppBar(title: Text(s.p('Usage history · $email', 'تاریخچهٔ مصرف · $email'))),
      body: Loader<Rec>(
        load: () async => asMap(await api.get('$_c/usageHistory/${_enc(email)}')),
        builder: (context, m, reload) {
          List<Rec> list(String k) =>
              [for (final (i, e) in asList(m[k]).indexed) {...asMap(e), '#': i}];
          final nodes = list('nodes');
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView(
              padding: pagePad(context),
              children: [
                GlassCard(children: [
                  KV(s.p('This period ↓', 'این دوره ↓'), fmtBytes(asInt(m['currentDown']) ?? 0)),
                  KV(s.p('This period ↑', 'این دوره ↑'), fmtBytes(asInt(m['currentUp']) ?? 0)),
                  KV(s.p('All time ↓', 'از اول ↓'), fmtBytes(asInt(m['lifetimeDown']) ?? 0)),
                  KV(s.p('All time ↑', 'از اول ↑'), fmtBytes(asInt(m['lifetimeUp']) ?? 0)),
                ]),
                title(s.p('Past periods', 'دوره‌های قبل')),
                GlassTable<Rec>(
                  rows: list('windows'),
                  id: (r) => '${r['#']}',
                  search: (r) => '${reason(r)} ${fmtDate(_ms(r['at']))}',
                  dateOf: (r) => _ms(r['at']),
                  emptyTitle: s.p('No closed period yet', 'هنوز دوره‌ای بسته نشده'),
                  total: (l) => fmtBytes(l.fold<int>(0, (a, r) => a + sum(r))),
                  cols: [
                    TCol(s.p('Ended', 'پایان'),
                        (c, r) => Cell2(fmtDate(_ms(r['at'])), bottom: reason(r)),
                        sort: (r) => asInt(r['at']), flex: 5),
                    TCol(s.p('Used', 'مصرف'),
                        (c, r) => Text(fmtBytes(sum(r)), style: const TextStyle(fontWeight: FontWeight.w700)),
                        sort: sum, flex: 3, end: true),
                  ],
                ),
                if (nodes.isNotEmpty) ...[
                  title(s.p('By node', 'به تفکیک نود')),
                  GlassTable<Rec>(
                    rows: nodes,
                    id: (r) => '${r['#']}',
                    search: (r) => '${r['nodeName']}',
                    total: (l) => fmtBytes(l.fold<int>(0, (a, r) => a + sum(r))),
                    cols: [
                      TCol(s.p('Node', 'نود'), (c, r) => Text('${r['nodeName'] ?? r['nodeId']}'),
                          sort: (r) => '${r['nodeName']}', flex: 5),
                      TCol(s.p('Used', 'مصرف'), (c, r) => Text(fmtBytes(sum(r))),
                          sort: sum, flex: 3, end: true),
                    ],
                  ),
                ],
                title(s.p('Changes', 'تغییرها')),
                GlassTable<Rec>(
                  rows: list('changes'),
                  id: (r) => '${r['#']}',
                  search: (r) => '${r['field']} ${r['source']} ${r['newValue']}',
                  dateOf: (r) => _ms(r['at']),
                  emptyTitle: s.p('No change recorded', 'تغییری ثبت نشده'),
                  cols: [
                    TCol(s.p('What', 'چه چیزی'), (c, r) {
                      final f = _fields['${r['field']}'];
                      return Cell2(f == null ? '${r['field']}' : s.p(f.$1, f.$2),
                          bottom: '${value(r, 'oldValue')} ← ${value(r, 'newValue')}');
                    }, sort: (r) => '${r['field']}', flex: 5),
                    TCol(s.p('When', 'کی'),
                        (c, r) => Text(fmtDate(_ms(r['at'])), style: const TextStyle(fontSize: 12)),
                        sort: (r) => asInt(r['at']), flex: 4, end: true),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ----------------------------------------------------------- external links

Widget externalLinkForm(BuildContext context,
    {required String title, Rec? initial, required Future<void> Function(Rec row) onSave}) {
  bool sub(FMap m) => m['kind'] == 'subscription';
  return MapFormScreen(
    title: title,
    initial: {
      'kind': 'link',
      'value': '',
      'remark': '',
      'enable': true,
      'expiryTime': 0,
      'namePrefix': '',
      ...?initial,
    },
    groups: [
      FGroup('Link', 'لینک', Icons.link_rounded, [
        FF('kind', 'Type', 'نوع',
            kind: FK.select,
            options: const ['link', 'subscription'],
            optionLabel: (s, v) =>
                v == 'link' ? s.p('Config link', 'لینک کانفیگ') : s.p('Subscription', 'اشتراک')),
        const FF('value', 'Address', 'نشانی',
            required: true, hint: 'vless://… / https://…', maxLines: 4),
        const FF('remark', 'Name', 'نام'),
        FF('namePrefix', 'Prefix for its config names', 'پیشوند نام کانفیگ‌ها', showIf: sub),
        const FF('expiryTime', 'Stops on', 'تا تاریخ', kind: FK.date),
        const FF('enable', 'Enabled', 'فعال', kind: FK.toggle),
      ]),
    ],
    validate: (s, m) {
      final v = '${m['value']}'.trim();
      m['value'] = v;
      final ok = sub(m) ? v.startsWith(RegExp('https?://')) : v.contains('://');
      return ok ? null : s.p('This address does not look right.', 'این نشانی درست به نظر نمی‌رسد.');
    },
    onSave: onSave,
  );
}

/// Links from other providers that go into a user's subscription.
class ExternalLinksScreen extends StatelessWidget {
  const ExternalLinksScreen({super.key, required this.api, required this.email});

  final PanelApi api;
  final String email;

  static const _keep = ['kind', 'value', 'remark', 'enable', 'expiryTime', 'namePrefix'];

  Future<List<Rec>> _load() async {
    final m = asMap(await api.get('$_c/get/${_enc(email)}'));
    return [
      for (final (i, e) in asList(m['externalLinks']).indexed) {...asMap(e), '#': i},
    ];
  }

  /// The panel takes the whole set at once.
  Future<void> _save(List<Rec> rows) => api.post('$_c/${_enc(email)}/externalLinks', json: {
        'externalLinks': [
          for (final r in rows)
            {for (final k in _keep) if (r[k] != null) k: r[k]},
        ],
      });

  Future<void> _edit(BuildContext context, VoidCallback reload, [Rec? old]) async {
    final s = S.of(context);
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (c) => externalLinkForm(
          c,
          title: old == null ? s.p('New link', 'لینک جدید') : s.p('Edit link', 'ویرایش لینک'),
          initial: old,
          onSave: (row) async {
            final rows = await _load();
            final i = asInt(old?['#']) ?? -1;
            i < 0 || i >= rows.length ? rows.add(row) : rows[i] = row;
            await _save(rows);
          },
        ),
      ),
    );
    if (ok == true) reload();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return RecordsScreen(
      title: s.p('External links · $email', 'لینک‌های بیرونی · $email'),
      load: _load,
      id: (r) => '${r['#']}',
      name: (r) => '${r['remark']}'.isEmpty ? '${r['value']}' : '${r['remark']}',
      search: (r) => '${r['remark']} ${r['value']}',
      dim: (r) => r['enable'] == false,
      emptyIcon: Icons.add_link_rounded,
      emptyTitle: s.p('No external link', 'لینک بیرونی نیست'),
      onAdd: _edit,
      cols: [
        TCol(
            s.p('Link', 'لینک'),
            (c, r) => Cell2('${r['remark']}'.isEmpty ? ltr('${r['value']}') : '${r['remark']}',
                bottom: ltr('${r['value']}')),
            sort: (r) => '${r['remark']}',
            flex: 5),
        TCol(s.p('Type', 'نوع'), (c, r) {
          final err = '${r['lastFetchError'] ?? ''}';
          return Pill(
              r['kind'] == 'subscription' ? s.p('Subscription', 'اشتراک') : s.p('Config', 'کانفیگ'),
              color: err.isEmpty ? null : badColor);
        }, sort: (r) => '${r['kind']}', flex: 2, end: true),
      ],
      actions: (context, r, reload) => [
        Act(Icons.edit_outlined, s.t('edit'), () => _edit(context, reload, r),
            hint: '${r['lastFetchError'] ?? ''}'.isEmpty ? null : '${r['lastFetchError']}'),
        Act(Icons.copy_rounded, s.t('copy'), () => copyText(context, '${r['value']}')),
        Act(Icons.delete_outline_rounded, s.t('delete'), () async {
          if (await runBusy(context, () async {
            final rows = await _load();
            rows.removeWhere((x) => x['value'] == r['value'] && x['#'] == r['#']);
            await _save(rows);
          })) {
            reload();
          }
        }, danger: true),
      ],
    );
  }
}

/// Sets a user's upload and download counters by hand.
Future<void> editTraffic(
    BuildContext context, PanelApi api, PanelUser u, VoidCallback done) async {
  final s = S.of(context);
  final ok = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (_) => MapFormScreen(
        title: s.p('Set traffic counters', 'تنظیم شمارندهٔ مصرف'),
        initial: {'upload': u.up, 'download': u.down},
        groups: const [
          FGroup('Traffic', 'مصرف', Icons.swap_vert_rounded, [
            FF('download', 'Download (GB)', 'دانلود (گیگابایت)', kind: FK.gb),
            FF('upload', 'Upload (GB)', 'آپلود (گیگابایت)', kind: FK.gb),
          ]),
        ],
        onSave: (m) => api.post('$_c/updateTraffic/${_enc(u.name)}', json: m),
      ),
    ),
  );
  if (ok == true) done();
}

/// Encrypted happ:// link of a user's subscription.
Future<void> copyHappLink(BuildContext context, PanelApi api, PanelUser u) async {
  String? link;
  final ok = await runBusy(context, () async {
    link = asStr(asMap(await api.post('$_c/happLink/${u.raw['id']}'))['encryptedLink']);
  }, quiet: true);
  if (ok && link != null && context.mounted) await copyText(context, link!);
}

/// Multi-select sheet of users with search.
class UserPickerSheet extends StatefulWidget {
  const UserPickerSheet({super.key, required this.users, this.action});

  final String? action;

  final List<PanelUser> users;

  @override
  State<UserPickerSheet> createState() => _UserPickerSheetState();
}

class _UserPickerSheetState extends State<UserPickerSheet> {
  final _sel = <String>{};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final list = widget.users
        .where((u) => _q.isEmpty || u.name.toLowerCase().contains(_q))
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  hintText: s.t('search_users'),
                ),
                onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final u = list[i];
                  return CheckboxListTile(
                    value: _sel.contains(u.name),
                    title: Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(s.status(u.status),
                        style: TextStyle(color: statusColor(u.status))),
                    onChanged: (v) =>
                        setState(() => v == true ? _sel.add(u.name) : _sel.remove(u.name)),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                onPressed: _sel.isEmpty ? null : () => Navigator.pop(context, _sel.toList()),
                icon: const Icon(Icons.link_rounded),
                label: Text('${widget.action ?? s.t('attach')} (${ltr('${_sel.length}')})'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
