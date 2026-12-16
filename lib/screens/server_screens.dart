import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../api/http.dart';
import '../api/panel_api.dart';
import '../l10n.dart';
import '../theme.dart';
import '../utils/files.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../utils/xray_template.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/live_chart.dart';
import '../widgets/loader.dart';
import '../widgets/map_form.dart';
import '../widgets/records_screen.dart';
import 'json_editor_screen.dart';
import 'xray_common.dart';

const _srv = '/panel/api/server';

/// Saves text to a file the user picks and says so.
Future<void> saveTextFile(BuildContext context, String name, String text) async {
  final s = S.of(context);
  try {
    if (await AppFiles.saveText(name, text) && context.mounted) {
      showSnack(context, s.p('File saved.', 'فایل ذخیره شد.'));
    }
  } catch (e) {
    if (context.mounted) showSnack(context, '$e', error: true);
  }
}

/// Small dropdown for page options.
class PickPill<T> extends StatelessWidget {
  const PickPill(
      {super.key, required this.value, required this.options, required this.label, required this.onPick});

  final T value;
  final List<T> options;
  final String Function(T v) label;
  final ValueChanged<T> onPick;

  @override
  Widget build(BuildContext context) {
    final g = SoftColors.of(context);
    return PopupMenuButton<T>(
      initialValue: value,
      onSelected: onPick,
      itemBuilder: (_) => [
        for (final o in options) PopupMenuItem(value: o, child: Text(label(o))),
      ],
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 8, 8),
        decoration: BoxDecoration(
          color: g.tile,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: g.tileBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label(value), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(width: 2),
            Icon(Icons.expand_more_rounded, size: 18, color: g.muted),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ logs

final _logLine = RegExp(
    r'^(\d{4}[/-]\d\d[/-]\d\d[ T]\d\d:\d\d:\d\d)\S*\s+\[?(DEBUG|INFO|NOTICE|WARNING|WARN|ERROR|ERR|CRITICAL)\]?\s*-?\s*(.*)$',
    caseSensitive: false);

/// "2025/01/01 12:00:00 [INFO] text" → time, level, text. Syslog lines keep
/// their whole text.
Rec parseLogLine(int i, String line) {
  final m = _logLine.firstMatch(line.trim());
  if (m == null) return {'i': i, 'raw': line, 'text': line.trim(), 'level': '', 'time': ''};
  final level = m[2]!.toUpperCase();
  return {
    'i': i,
    'raw': line,
    'time': m[1]!,
    'level': level.startsWith('WARN') ? 'WARNING' : (level.startsWith('ERR') ? 'ERROR' : level),
    'text': m[3]!,
  };
}

Color? _levelColor(String level) => switch (level) {
      'ERROR' || 'CRITICAL' => badColor,
      'WARNING' => warnColor,
      'NOTICE' => const Color(0xFF60A5FA),
      'INFO' => okColor,
      _ => null,
    };

/// Panel log, Xray access log and AmneziaWG activity.
class LogsScreen extends StatefulWidget {
  const LogsScreen({super.key, required this.api, this.tab = 0});

  final PanelApi api;
  final int tab;

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  late int _tab = widget.tab;
  int _rows = 100;
  String _level = 'info';
  bool _syslog = false;
  bool _auto = false;
  String _grep = '';
  final _show = {'Direct': true, 'Blocked': true, 'Proxy': true};
  String _text = '';

  Future<List<Rec>> _panelLog() async {
    final l = asList(await widget.api
        .post('$_srv/logs/$_rows', form: {'level': _level, 'syslog': '$_syslog'}));
    final lines = l.map((e) => '$e').where((e) => e.trim().isNotEmpty).toList();
    _text = lines.join('\n');
    return [for (final (i, e) in lines.indexed) parseLogLine(i, e)];
  }

  Future<List<Rec>> _accessLog() async {
    final l = asList(await widget.api.post('$_srv/xraylogs/$_rows', form: {
      'filter': _grep,
      for (final e in _show.entries) 'show${e.key}': '${e.value}',
    }));
    final out = [for (final (i, e) in l.indexed) {...asMap(e), 'i': i}];
    _text = out
        .map((e) => [
              e['DateTime'], e['FromAddress'], e['ToAddress'], //
              e['Inbound'], e['Outbound'], e['Email'],
            ].join('  '))
        .join('\n');
    return out;
  }

  Future<Rec> _awgLog() async {
    final m = asMap(await widget.api.post('$_srv/amneziawglogs/$_rows', form: {'filter': _grep}));
    _text = const JsonEncoder.withIndent('  ').convert(m);
    return m;
  }

  void _detail(String title, String text, List<(String, String)> rows) => showGlassSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                for (final (k, v) in rows)
                  if (v.isNotEmpty) KV(k, v, ltr: true),
                if (text.isNotEmpty)
                  SelectableText(text,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 12.5, height: 1.6)),
                const SizedBox(height: 14),
                FilledButton.icon(
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: Text(S.of(ctx).t('copy')),
                  onPressed: () {
                    Navigator.pop(ctx);
                    copyText(context, text.isEmpty ? rows.map((e) => e.$2).join('  ') : text);
                  },
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final chip = Theme.of(context).chipTheme.labelStyle;
    final key = ValueKey('$_tab|$_rows|$_level|$_syslog|$_grep|${_show.values.join()}');
    final every = _auto ? const Duration(seconds: 5) : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.p('Logs', 'لاگ‌ها')),
        actions: [
          IconButton(
            tooltip: s.p('Save to a file', 'ذخیره در فایل'),
            icon: const Icon(Icons.download_rounded),
            onPressed: () => saveTextFile(context, 'x-ui-log.txt', _text),
          ),
        ],
      ),
      body: ListView(
        padding: pagePad(context),
        children: [
          Segments(
            labels: [s.p('Panel', 'پنل'), s.p('Access', 'دسترسی'), 'AmneziaWG'],
            index: _tab,
            onTap: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PickPill<int>(
                value: _rows,
                options: const [20, 50, 100, 500, 1000],
                label: (v) => s.p('$v lines', '$v خط'),
                onPick: (v) => setState(() => _rows = v),
              ),
              if (_tab == 0)
                PickPill<String>(
                  value: _level,
                  options: const ['debug', 'info', 'notice', 'warning', 'err'],
                  label: (v) => v == 'err' ? 'error' : v,
                  onPick: (v) => setState(() => _level = v),
                ),
              if (_tab == 0)
                FilterChip(
                  label: Text('syslog', style: chip),
                  selected: _syslog,
                  onSelected: (v) => setState(() => _syslog = v),
                ),
              if (_tab == 1)
                for (final (k, fa) in const [
                  ('Direct', 'مستقیم'),
                  ('Blocked', 'مسدود'),
                  ('Proxy', 'پروکسی')
                ])
                  FilterChip(
                    label: Text(s.p(k, fa), style: chip),
                    selected: _show[k]!,
                    onSelected: (v) => setState(() => _show[k] = v),
                  ),
              if (_tab > 0)
                InputChip(
                  avatar: const Icon(Icons.manage_search_rounded, size: 18),
                  label: Text(
                      _grep.isEmpty ? s.p('Search whole log', 'جستجو در کل لاگ') : ltr(_grep),
                      style: chip),
                  onDeleted: _grep.isEmpty ? null : () => setState(() => _grep = ''),
                  onPressed: () async {
                    final v = await askText(context, s.p('Text to look for', 'متن مورد نظر'),
                        initial: _grep, hint: 'example.com');
                    if (v != null && mounted) setState(() => _grep = v);
                  },
                ),
              FilterChip(
                label: Text(s.p('Auto update', 'به‌روزرسانی خودکار'), style: chip),
                selected: _auto,
                onSelected: (v) => setState(() => _auto = v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          switch (_tab) {
            0 => Loader<List<Rec>>(
                key: key, load: _panelLog, every: every, builder: (c, r, _) => _panelTable(s, r)),
            1 => Loader<List<Rec>>(
                key: key, load: _accessLog, every: every, builder: (c, r, _) => _accessTable(s, r)),
            _ => Loader<Rec>(
                key: key, load: _awgLog, every: every, builder: (c, r, _) => _awg(s, r)),
          },
        ],
      ),
    );
  }

  Widget _panelTable(S s, List<Rec> rows) => GlassTable<Rec>(
        rows: rows,
        id: (r) => '${r['i']}',
        search: (r) => '${r['raw']}',
        emptyTitle: s.p('The log is empty', 'لاگ خالی است'),
        filters: [
          for (final l in const ['ERROR', 'WARNING', 'INFO'])
            if (rows.any((r) => r['level'] == l))
              TFilter(l, l.toLowerCase(), (r) => r['level'] == l, color: _levelColor(l)),
        ],
        cols: [
          TCol(s.p('Message', 'پیام'),
              (c, r) => Text('${r['text']}',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 12, height: 1.45)),
              flex: 7),
          TCol(
            s.p('Time', 'زمان'),
            (c, r) {
              final t = '${r['time']}';
              if (t.isEmpty) return const SizedBox();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(ltr(t.substring(t.length - 8)),
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  Text('${r['level']}'.toLowerCase(),
                      style: TextStyle(fontSize: 11, color: _levelColor('${r['level']}'))),
                ],
              );
            },
            sort: (r) => '${r['time']}',
            flex: 2,
            end: true,
          ),
        ],
        onTap: (r) => _detail('${r['level']} ${r['time']}'.trim(), '${r['raw']}', const []),
      );

  Widget _accessTable(S s, List<Rec> rows) {
    String event(Rec r) => switch (asInt(r['Event'])) {
          1 => s.p('Blocked', 'مسدود'),
          2 => s.p('Proxy', 'پروکسی'),
          _ => s.p('Direct', 'مستقیم'),
        };
    Color? color(Rec r) =>
        switch (asInt(r['Event'])) { 1 => badColor, 2 => SoftColors.of(context).second, _ => okColor };
    DateTime? time(Rec r) => DateTime.tryParse('${r['DateTime']}')?.toLocal();
    return GlassTable<Rec>(
      rows: rows,
      id: (r) => '${r['i']}',
      search: (r) => '${r['Email']} ${r['FromAddress']} ${r['ToAddress']} ${r['Inbound']} ${r['Outbound']}',
      emptyIcon: Icons.receipt_long_outlined,
      emptyTitle: s.p('No access log. Turn it on in Xray › Basics.',
          'لاگ دسترسی نیست. از Xray › پایه روشنش کنید.'),
      cols: [
        TCol(s.p('Destination', 'مقصد'),
            (c, r) => Cell2(ltr('${r['ToAddress']}'), bottom: '${r['Email'] ?? ''}'),
            sort: (r) => '${r['ToAddress']}', flex: 6),
        TCol(s.p('From', 'از'), (c, r) => Text(ltr('${r['FromAddress']}')),
            sort: (r) => '${r['FromAddress']}', flex: 4, wide: true),
        TCol(s.p('Route', 'مسیر'), (c, r) => Text(ltr('${r['Inbound']} → ${r['Outbound']}')),
            flex: 4, wide: true),
        TCol(s.p('Time', 'زمان'), (c, r) {
          final d = time(r);
          final hms = d == null ? '' : d.toIso8601String().substring(11, 19);
          return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(ltr(hms), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            Text(event(r), style: TextStyle(fontSize: 11, color: color(r))),
          ]);
        }, sort: time, flex: 3, end: true),
      ],
      onTap: (r) => _detail(event(r), '', [
        (s.p('Time', 'زمان'), fmtDate(time(r))),
        (s.p('User', 'کاربر'), '${r['Email'] ?? ''}'),
        (s.p('From', 'از'), '${r['FromAddress'] ?? ''}'),
        (s.p('Destination', 'مقصد'), '${r['ToAddress'] ?? ''}'),
        (s.p('Inbound', 'اینباند'), '${r['Inbound'] ?? ''}'),
        (s.p('Outbound', 'اوتباند'), '${r['Outbound'] ?? ''}'),
      ]),
    );
  }

  Widget _awg(S s, Rec m) {
    final peers = [for (final p in asList(m['peers'])) asMap(p)];
    final events = [for (final (i, e) in asList(m['events']).indexed) parseLogLine(i, '$e')];
    DateTime? seen(Rec r) {
      final t = asInt(r['handshake']) ?? 0;
      return t <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(t);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (m['running'] != true)
          Note(s.p('AmneziaWG is not running on this server.', 'AmneziaWG روی این سرور روشن نیست.')),
        GlassTable<Rec>(
          rows: peers,
          id: (r) => '${r['interface']}|${r['email']}|${r['allowedIPs']}',
          search: (r) => '${r['email']} ${r['endpoint']} ${r['tag']} ${r['allowedIPs']}',
          emptyTitle: s.p('No device has connected', 'هیچ دستگاهی وصل نشده'),
          emptyIcon: Icons.devices_other_rounded,
          dateOf: seen,
          filters: [
            TFilter('on', s.t('online'), (r) => r['online'] == true, color: okColor),
          ],
          total: (l) => fmtBytes(l.fold<int>(
              0, (a, r) => a + (asInt(r['up']) ?? 0) + (asInt(r['down']) ?? 0))),
          cols: [
            TCol(s.p('User', 'کاربر'),
                (c, r) => Cell2('${r['email']}',
                    bottom: ltr('${r['endpoint'] ?? ''}'),
                    leading: Dot(r['online'] == true ? okColor : SoftColors.of(c).muted)),
                sort: (r) => '${r['email']}', flex: 5),
            TCol(s.p('Traffic', 'مصرف'),
                (c, r) => Text(
                    fmtBytes((asInt(r['up']) ?? 0) + (asInt(r['down']) ?? 0), decimals: 1),
                    style: const TextStyle(fontSize: 12.5)),
                sort: (r) => (asInt(r['up']) ?? 0) + (asInt(r['down']) ?? 0), flex: 3, end: true),
          ],
          onTap: (r) => _detail('${r['email']}', '', [
            (s.p('Inbound', 'اینباند'), '${r['tag'] ?? ''}'),
            (s.p('Interface', 'اینترفیس'), '${r['interface'] ?? ''}'),
            ('Endpoint', '${r['endpoint'] ?? ''}'),
            ('Allowed IPs', '${r['allowedIPs'] ?? ''}'),
            (s.p('Last handshake', 'آخرین اتصال'), fmtDate(seen(r))),
            (s.t('download'), fmtBytes(asInt(r['down']) ?? 0)),
            (s.t('upload'), fmtBytes(asInt(r['up']) ?? 0)),
          ]),
        ),
        const SizedBox(height: 16),
        Text(s.p('Events', 'رویدادها'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        _panelTable(s, events),
      ],
    );
  }
}

// ---------------------------------------------------------------- backup

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, required this.api});

  final PanelApi api;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _keepHost = true;

  Future<void> _download(String path) async {
    final s = S.of(context);
    (String, dynamic)? file;
    await runBusy(context, () async => file = await widget.api.download(path), quiet: true);
    if (file == null || !mounted) return;
    try {
      final saved = await AppFiles.save(file!.$1, file!.$2);
      if (saved && mounted) showSnack(context, s.p('Backup saved.', 'پشتیبان ذخیره شد.'));
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Future<void> _restore() async {
    final s = S.of(context);
    final f = await AppFiles.open();
    if (f == null || !mounted) return;
    final ok = await confirmDialog(context,
        title: s.p('Restore this backup?', 'این پشتیبان برگردانده شود؟'),
        message: s.p(
            '${f.$1}\n\nUsers, inbounds and settings now on ${widget.api.config.name} are replaced, and the panel restarts.',
            '${ltr(f.$1)}\n\nکاربران، اینباندها و تنظیمات فعلی ${widget.api.config.name} جایگزین می‌شوند و پنل دوباره راه‌اندازی می‌شود.'),
        action: s.p('Restore', 'بازگردانی'),
        danger: true);
    if (!ok || !mounted) return;
    await runBusy(
      context,
      () => widget.api.raw('POST', '$_srv/importDB',
          upload: Upload('db', f.$1, f.$2, {'keepHostSettings': '$_keepHost'}),
          timeout: const Duration(minutes: 5)),
      done: s.p('Restored. The panel is restarting; give it a few seconds.',
          'برگردانده شد. پنل در حال راه‌اندازی دوباره است؛ چند ثانیه صبر کنید.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final v3 = widget.api.isV3;
    return Scaffold(
      appBar: AppBar(title: Text(s.p('Backup and restore', 'پشتیبان و بازگردانی'))),
      body: ListView(
        padding: pagePad(context),
        children: [
          MenuRow(
            icon: Icons.download_rounded,
            title: s.p('Download backup', 'دریافت پشتیبان'),
            subtitle: s.p('The whole panel database, saved on this phone',
                'کل پایگاه‌دادهٔ پنل، روی همین گوشی'),
            onTap: () => _download('$_srv/getDb'),
          ),
          if (v3)
            MenuRow(
              icon: Icons.swap_horizontal_circle_outlined,
              title: s.p('Download for the other database type', 'دریافت برای نوع دیگر پایگاه‌داده'),
              subtitle: s.p('To move between SQLite and PostgreSQL', 'برای جابه‌جایی بین SQLite و PostgreSQL'),
              onTap: () => _download('$_srv/getMigration'),
            ),
          if (v3)
            MenuRow(
              icon: Icons.send_rounded,
              title: s.p('Send backup to Telegram', 'ارسال پشتیبان به تلگرام'),
              subtitle: s.p('The panel bot sends it to the admins', 'ربات پنل آن را برای ادمین‌ها می‌فرستد'),
              onTap: () => runBusy(context, () => widget.api.post('/panel/api/backuptotgbot'),
                  done: s.p('Sent.', 'فرستاده شد.')),
            ),
          const SizedBox(height: 8),
          MenuRow(
            icon: Icons.settings_backup_restore_rounded,
            title: s.p('Restore from a file', 'بازگردانی از فایل'),
            subtitle: s.p('.db or .dump; replaces what is on the panel now',
                '‎.db یا ‎.dump؛ جای اطلاعات فعلی پنل را می‌گیرد'),
            danger: true,
            onTap: _restore,
          ),
          if (v3)
            SwitchListTile(
              title: Text(s.p('Keep this server’s own settings', 'نگه‌داشتن تنظیمات همین سرور')),
              subtitle: Text(s.p('Port, path, certificate and domain stay as they are',
                  'پورت، مسیر، گواهی و دامنه تغییر نمی‌کنند')),
              value: _keepHost,
              onChanged: (v) => setState(() => _keepHost = v),
            ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------- versions

/// Panel update, Xray versions, geo files and scheduled geo updates.
class VersionsScreen extends StatefulWidget {
  const VersionsScreen({super.key, required this.api});

  final PanelApi api;

  @override
  State<VersionsScreen> createState() => _VersionsScreenState();
}

class _VersionsScreenState extends State<VersionsScreen> {
  static const _geoFiles = [
    'geosite.dat', 'geoip.dat', 'geosite_IR.dat', 'geoip_IR.dat', //
    'geosite_RU.dat', 'geoip_RU.dat',
  ];
  int _tab = 0;

  Future<void> _updatePanel(Rec info) async {
    final s = S.of(context);
    final api = widget.api;
    final target = '${info['latestVersion'] ?? ''}';
    final ok = await confirmDialog(context,
        title: s.p('Update the panel?', 'پنل به‌روز شود؟'),
        message: s.p('It installs $target and restarts. The panel is unreachable for a minute or two.',
            '${ltr(target)} نصب و پنل دوباره راه‌اندازی می‌شود. یکی دو دقیقه در دسترس نیست.'),
        action: s.p('Update', 'به‌روزرسانی'));
    if (!ok || !mounted) return;
    await runBusy(context, () async {
      final run = asInt(asMap(await api.post('$_srv/updatePanel'))['runId']);
      // The panel goes away while it updates; keep asking until it answers.
      for (var i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(seconds: 3));
        try {
          final st = asMap(await api.get('$_srv/getUpdateStatus'));
          if (run != null && asInt(st['runId']) != run) continue;
          if (st['state'] == 'success') return;
          if (st['state'] == 'failed') {
            throw ApiException(s.p('The update failed. See the panel log.',
                'به‌روزرسانی انجام نشد. لاگ پنل را ببینید.'));
          }
        } on ApiException catch (e) {
          if (e.statusCode == null && '$e'.contains(s.p('update failed', 'انجام نشد'))) rethrow;
        } catch (_) {}
      }
      throw ApiException(s.p('No answer from the panel yet. Check it in a minute.',
          'پنل هنوز جواب نداده. یک دقیقه دیگر سر بزنید.'));
    }, done: s.p('Panel updated.', 'پنل به‌روز شد.'));
    if (mounted) setState(() {});
  }

  Future<void> _installXray(String v) async {
    final s = S.of(context);
    final ok = await confirmDialog(context,
        title: s.p('Switch Xray to $v?', 'Xray به ${ltr(v)} تغییر کند؟'),
        message: s.p('Connections drop for a few seconds. An old version may not support every setting.',
            'اتصال‌ها چند ثانیه قطع می‌شوند. نسخهٔ قدیمی ممکن است همهٔ تنظیمات را پشتیبانی نکند.'),
        action: s.p('Switch', 'تغییر'));
    if (!ok || !mounted) return;
    await runBusy(
        context,
        () => widget.api.post('$_srv/installXray/${Uri.encodeComponent(v)}',
            timeout: const Duration(minutes: 5)));
    if (mounted) setState(() {});
  }

  Future<void> _geo(String? file) async {
    final s = S.of(context);
    final ok = await confirmDialog(context,
        title: file == null
            ? s.p('Update all geo files?', 'همهٔ فایل‌های جغرافیایی به‌روز شوند؟')
            : s.p('Update $file?', '${ltr(file)} به‌روز شود؟'),
        message: s.p('Xray restarts when the download is done.', 'بعد از دریافت، Xray دوباره راه می‌افتد.'),
        action: s.p('Update', 'به‌روزرسانی'));
    if (!ok || !mounted) return;
    await runBusy(
        context,
        () => widget.api.post('$_srv/updateGeofile${file == null ? '' : '/$file'}',
            timeout: const Duration(minutes: 5)));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final api = widget.api;
    final v3 = api.isV3;
    return Scaffold(
      appBar: AppBar(title: Text(s.p('Versions and updates', 'نسخه‌ها و به‌روزرسانی'))),
      body: ListView(
        padding: pagePad(context),
        children: [
          if (v3)
            Loader<Rec>(
              load: () async {
                try {
                  return asMap(await api.get('$_srv/getPanelUpdateInfo'));
                } on ApiException {
                  return {}; // the panel could not reach GitHub
                }
              },
              builder: (context, info, reload) => _panelCard(s, info, reload),
            ),
          Segments(
            labels: ['Xray', s.p('Geo files', 'فایل‌های جغرافیایی')],
            index: _tab,
            onTap: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 12),
          if (_tab == 0)
            Loader<(List<String>, String?)>(
              load: () async {
                final r = await Future.wait<dynamic>([
                  api.get('$_srv/getXrayVersion'),
                  api.status(),
                ]);
                return (
                  asList(r[0]).map((e) => '$e').toList(),
                  (r[1].coreVersion as String?)?.replaceFirst(RegExp('^v'), '')
                );
              },
              builder: (context, d, reload) => _xrayTable(s, d.$1, d.$2),
            )
          else ...[
            if (v3)
              MenuRow(
                icon: Icons.schedule_rounded,
                title: s.p('Scheduled updates', 'به‌روزرسانی زمان‌بندی‌شده'),
                subtitle: s.p('Xray downloads geo files by itself, also custom ones',
                    'Xray خودش فایل‌ها را می‌گیرد؛ فایل دلخواه هم می‌شود'),
                onTap: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => GeodataScreen(api: api))),
              ),
            GlassTable<String>(
              rows: _geoFiles,
              id: (f) => f,
              search: (f) => f,
              cols: [
                TCol(s.p('File', 'فایل'),
                    (c, f) => Text(ltr(f), style: const TextStyle(fontWeight: FontWeight.w600)),
                    sort: (f) => f, flex: 5),
                TCol('', (c, f) => Icon(Icons.refresh_rounded, color: Theme.of(c).colorScheme.primary),
                    flex: 1, end: true),
              ],
              onTap: _geo,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.refresh_rounded),
              label: Text(s.p('Update all', 'به‌روزرسانی همه')),
              onPressed: () => _geo(null),
            ),
          ],
        ],
      ),
    );
  }

  Widget _panelCard(S s, Rec info, Future<void> Function() reload) {
    final dev = info['channel'] == 'dev';
    final newer = info['updateAvailable'] == true;
    String version(String v, String c) => [
          '${info[v] ?? ''}',
          if (dev && '${info[c] ?? ''}'.isNotEmpty) '(${'${info[c]}'.substring(0, '${info[c]}'.length.clamp(0, 8))})',
        ].join(' ');
    return GlassCard(
      title: s.p('Panel', 'پنل'),
      icon: Icons.dashboard_customize_outlined,
      trailing: info.isEmpty
          ? null
          : Pill(newer ? s.p('Update available', 'نسخهٔ جدید هست') : s.p('Up to date', 'به‌روز'),
              color: newer ? warnColor : okColor),
      children: [
        if (info.isEmpty)
          Text(s.p('The panel could not check for updates.', 'پنل نتوانست نسخهٔ جدید را بررسی کند.'))
        else ...[
          KV(s.p('Installed', 'نصب‌شده'), version('currentVersion', 'currentCommit'), ltr: true),
          KV(s.p('Latest', 'آخرین'), version('latestVersion', 'latestCommit'), ltr: true),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(s.p('Development channel', 'کانال توسعه')),
            subtitle: Text(s.p('Newest build, may be unstable', 'تازه‌ترین بیلد؛ شاید ناپایدار')),
            value: dev,
            onChanged: (v) async {
              if (await runBusy(
                  context, () => widget.api.post('$_srv/setUpdateChannel', form: {'dev': '$v'}))) {
                await reload();
              }
            },
          ),
          if (newer)
            FilledButton.icon(
              icon: const Icon(Icons.system_update_alt_rounded),
              label: Text(s.p('Update panel', 'به‌روزرسانی پنل')),
              onPressed: () => _updatePanel(info),
            ),
        ],
      ],
    );
  }

  Widget _xrayTable(S s, List<String> versions, String? current) {
    bool on(String v) => v.replaceFirst(RegExp('^v'), '') == current;
    return GlassTable<String>(
      rows: versions,
      id: (v) => v,
      search: (v) => v,
      emptyTitle: s.p('The panel sent no versions', 'پنل نسخه‌ای نفرستاد'),
      cols: [
        TCol(s.p('Version', 'نسخه'),
            (c, v) => Text(ltr(v), style: const TextStyle(fontWeight: FontWeight.w600)),
            flex: 4),
        TCol(
            '',
            (c, v) => on(v)
                ? Pill(s.p('Installed', 'نصب‌شده'), color: okColor)
                : Text(s.p('Install', 'نصب'),
                    style: TextStyle(
                        color: Theme.of(c).colorScheme.primary, fontWeight: FontWeight.w600)),
            flex: 3,
            end: true),
      ],
      onTap: (v) => on(v) ? null : _installXray(v),
    );
  }
}

/// Geo files Xray downloads on a schedule (`geodata` in the template).
class GeodataScreen extends StatelessWidget {
  const GeodataScreen({super.key, required this.api});

  final PanelApi api;

  static final _file = RegExp(r'^[A-Za-z0-9._-]+\.dat$', caseSensitive: false);

  Rec _geo(XrayTemplate t) => asMap(t.root['geodata']);

  Future<bool> _edit(BuildContext context, void Function(Rec g, List<Rec> assets) fn) =>
      editTemplate(context, api, (t) {
        final g = _geo(t);
        final assets = [for (final a in asList(g['assets'])) asMap(a)];
        fn(g, assets);
        if (assets.isEmpty) {
          t.root.remove('geodata');
        } else {
          t.root['geodata'] = {...g, 'assets': assets};
        }
      });

  Future<void> _form(BuildContext context, VoidCallback reload, [Rec? old]) async {
    final s = S.of(context);
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MapFormScreen(
          title: old == null ? s.p('New file', 'فایل جدید') : s.p('Edit file', 'ویرایش فایل'),
          initial: {'url': '${old?['url'] ?? ''}', 'file': '${old?['file'] ?? ''}'},
          groups: [
            FGroup('File', 'فایل', Icons.public_rounded, [
              FF('url', 'Address (HTTPS)', 'نشانی (HTTPS)',
                  hint: 'https://example.com/geosite_custom.dat', required: true),
              FF('file', 'File name', 'نام فایل',
                  hint: 'geosite_custom.dat',
                  help: ('Empty = taken from the address', 'خالی = از نشانی گرفته می‌شود')),
            ]),
          ],
          validate: (s, m) {
            final url = '${m['url']}'.trim();
            if (!url.startsWith('https://')) return s.p('Only HTTPS works.', 'فقط HTTPS کار می‌کند.');
            if ('${m['file']}'.trim().isEmpty) {
              m['file'] = Uri.tryParse(url)?.pathSegments.lastOrNull ?? '';
            }
            return _file.hasMatch('${m['file']}'.trim())
                ? null
                : s.p('The file name must end in .dat', 'نام فایل باید به ‎.dat ختم شود');
          },
          onSave: (m) => saveTemplateEdit(api, (t) {
            final g = _geo(t);
            final assets = [for (final a in asList(g['assets'])) asMap(a)];
            final row = {'url': '${m['url']}'.trim(), 'file': '${m['file']}'.trim()};
            final i = old == null ? -1 : assets.indexWhere((a) => a['file'] == old['file']);
            i < 0 ? assets.add(row) : assets[i] = row;
            t.root['geodata'] = {'cron': '0 4 * * *', ...g, 'assets': assets};
          }),
        ),
      ),
    );
    if (ok == true) reload();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    Rec geo = {};
    var tags = <String>[];
    return RecordsScreen(
      title: s.p('Scheduled geo files', 'فایل‌های زمان‌بندی‌شده'),
      load: () async {
        final t = XrayTemplate.parse(await api.xrayConfig());
        geo = _geo(t);
        tags = {
          for (final o in t.outbounds)
            if (o['protocol'] != 'blackhole' && '${o['tag'] ?? ''}'.isNotEmpty) '${o['tag']}',
          ...asList(api.xrayExtras['subscriptionOutboundTags']).map((e) => '$e'),
        }.toList();
        return [for (final a in asList(geo['assets'])) asMap(a)];
      },
      id: (r) => '${r['file']}',
      search: (r) => '${r['file']} ${r['url']}',
      emptyTitle: s.p('Nothing scheduled', 'چیزی زمان‌بندی نشده'),
      emptyIcon: Icons.schedule_rounded,
      top: (context, rows, reload) => [
        MenuRow(
          icon: Icons.schedule_rounded,
          title: s.p('Schedule', 'زمان‌بندی'),
          subtitle: ltr('${geo['cron'] ?? '0 4 * * *'}  ·  ${geo['outbound'] ?? 'direct'}'),
          onTap: rows.isEmpty
              ? () => showSnack(context, s.p('Add a file first.', 'اول یک فایل اضافه کنید.'))
              : () async {
                  final ok = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MapFormScreen(
                        title: s.p('Schedule', 'زمان‌بندی'),
                        initial: {
                          'cron': geo['cron'] ?? '0 4 * * *',
                          'outbound': geo['outbound'] ?? '',
                        },
                        groups: [
                          FGroup('Schedule', 'زمان‌بندی', Icons.schedule_rounded, [
                            const FF('cron', 'Cron', 'زمان (cron)',
                                required: true,
                                help: ('minute hour day month weekday', 'دقیقه ساعت روز ماه روزِ‌هفته')),
                            FF('outbound', 'Download through', 'دریافت از راه',
                                kind: FK.select, options: ['', ...tags]),
                          ]),
                        ],
                        validate: (s, m) => '${m['cron']}'.trim().split(RegExp(r'\s+')).length == 5
                            ? null
                            : s.p('Cron needs five parts.', 'cron باید پنج بخش داشته باشد.'),
                        onSave: (m) => saveTemplateEdit(api, (t) {
                          final g = _geo(t);
                          g['cron'] = '${m['cron']}'.trim();
                          isBlank(m['outbound']) ? g.remove('outbound') : g['outbound'] = m['outbound'];
                          t.root['geodata'] = g;
                        }),
                      ),
                    ),
                  );
                  if (ok == true) reload();
                },
        ),
      ],
      menu: (context, rows, reload) => [
        Act(Icons.playlist_add_rounded, s.p('Add the usual files', 'افزودن فایل‌های معمول'), () async {
          final ok = await _edit(context, (g, assets) {
            g['cron'] ??= '0 4 * * *';
            final have = {for (final a in assets) a['file']};
            for (final a in asList(api.xrayExtras['geodataSources']).map(asMap)) {
              if (!have.contains(a['file'])) assets.add({'url': a['url'], 'file': a['file']});
            }
          });
          if (ok) reload();
        }),
      ],
      onAdd: _form,
      cols: [
        TCol(s.p('File', 'فایل'), (c, r) => Cell2(ltr('${r['file']}'), bottom: ltr('${r['url']}')),
            sort: (r) => '${r['file']}'),
      ],
      actions: (context, r, reload) => [
        Act(Icons.edit_outlined, s.t('edit'), () => _form(context, reload, r)),
        Act(Icons.delete_outline_rounded, s.t('delete'), () async {
          if (await _edit(context, (g, assets) => assets.removeWhere((a) => a['file'] == r['file']))) {
            reload();
          }
        }, danger: true),
      ],
    );
  }
}

// --------------------------------------------------------------- history

class _Metric {
  const _Metric(this.en, this.fa, this.keys, this.unit, {this.names = const [], this.max});

  final String en, fa, unit;
  final List<String> keys, names;
  final double? max;
}

String _fmtMetric(double v, String unit) => switch (unit) {
      '%' => ltr('${v.toStringAsFixed(1)}%'),
      'B' => fmtBytes(v, decimals: 1),
      'B/s' => fmtSpeed(v.round()),
      'ns' => ltr('${(v / 1e6).toStringAsFixed(2)} ms'),
      'ms' => ltr('${v.round()} ms'),
      'load' => ltr(v.toStringAsFixed(2)),
      _ => ltr('${v.round()}${unit.isEmpty ? '' : ' $unit'}'),
    };

/// Charts of the server's and Xray's recorded history.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.api});

  final PanelApi api;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  static const _buckets = {
    2: ('2 minutes', '۲ دقیقه'),
    60: ('1 hour', '۱ ساعت'),
    180: ('3 hours', '۳ ساعت'),
    360: ('6 hours', '۶ ساعت'),
    720: ('12 hours', '۱۲ ساعت'),
    1440: ('24 hours', '۲۴ ساعت'),
    2880: ('2 days', '۲ روز'),
    10080: ('7 days', '۷ روز'),
  };
  static const _system = [
    _Metric('CPU', 'پردازنده', ['cpu'], '%', max: 100),
    _Metric('Memory and swap', 'رم و سواپ', ['mem', 'swap'], '%', names: ['RAM', 'Swap'], max: 100),
    _Metric('Bandwidth', 'پهنای باند', ['netDown', 'netUp'], 'B/s', names: ['↓', '↑']),
    _Metric('Online users', 'کاربران آنلاین', ['online'], ''),
    _Metric('Connections', 'اتصال‌ها', ['tcpCount', 'udpCount'], '', names: ['TCP', 'UDP']),
    _Metric('Packets', 'بسته‌ها', ['pktDown', 'pktUp'], 'pkt/s', names: ['↓', '↑']),
    _Metric('Disk speed', 'سرعت دیسک', ['diskRead', 'diskWrite'], 'B/s', names: ['Read', 'Write']),
    _Metric('Disk usage', 'پر بودن دیسک', ['diskUsage'], '%', max: 100),
    _Metric('System load', 'بار سیستم', ['load1', 'load5', 'load15'], 'load',
        names: ['1m', '5m', '15m']),
  ];
  static const _xray = [
    _Metric('Heap memory', 'حافظهٔ Heap', ['xrAlloc'], 'B'),
    _Metric('Memory from the system', 'حافظهٔ گرفته‌شده از سیستم', ['xrSys'], 'B'),
    _Metric('Heap objects', 'شیءهای Heap', ['xrHeapObjects'], ''),
    _Metric('Garbage collections', 'تعداد GC', ['xrNumGC'], ''),
    _Metric('GC pause', 'مکث GC', ['xrPauseNs'], 'ns'),
  ];

  int _tab = 0;
  int _bucket = 60;

  Future<List<(double, double)>> _points(String path) async => [
        for (final p in asList(await widget.api.get(path)).map(asMap))
          (asDouble(p['t']) ?? 0, asDouble(p['v']) ?? 0),
      ];

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.p('History', 'تاریخچه'))),
      body: ListView(
        padding: pagePad(context),
        children: [
          Segments(
            labels: [s.p('Server', 'سرور'), 'Xray', s.p('Outbounds', 'اوتباندها')],
            index: _tab,
            onTap: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 10),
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
          if (_tab == 0)
            for (final m in _system) _chart(s, m, (k) => '$_srv/history/$k/$_bucket')
          else
            Loader<Rec>(
              key: ValueKey('state$_tab'),
              load: () async => asMap(await widget.api.get('$_srv/xrayMetricsState')),
              builder: (context, st, _) {
                if (st['enabled'] != true) {
                  return Note(
                      s.p('Xray metrics are off. Turn them on in Xray › Basics › Metrics.',
                              'آمار Xray خاموش است. از Xray › پایه › آمار روشنش کنید.') +
                          ('${st['reason'] ?? ''}'.isEmpty ? '' : '\n${ltr('${st['reason']}')}'),
                      color: warnColor);
                }
                if (_tab == 1) {
                  return Column(children: [
                    for (final m in _xray) _chart(s, m, (k) => '$_srv/xrayMetricsHistory/$k/$_bucket'),
                  ]);
                }
                return _observatory(s);
              },
            ),
        ],
      ),
    );
  }

  Widget _observatory(S s) => Loader<List<Rec>>(
        load: () async =>
            [for (final e in asList(await widget.api.get('$_srv/xrayObservatory'))) asMap(e)],
        every: const Duration(seconds: 10),
        builder: (context, rows, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ObservatoryTable(rows: rows),
            const SizedBox(height: 14),
            for (final r in rows)
              _chart(s, _Metric('${r['tag']}', '${r['tag']}', ['${r['tag']}'], 'ms'),
                  (k) => '$_srv/xrayObservatoryHistory/${Uri.encodeComponent(k)}/$_bucket'),
          ],
        ),
      );

  Widget _chart(S s, _Metric m, String Function(String key) path) {
    final g = SoftColors.of(context);
    final colors = [g.accent.last, g.second, warnColor];
    return SizedBox(
      key: ValueKey('${m.en}|$_bucket'),
      child: Loader<List<List<(double, double)>>>(
        every: _bucket == 2 ? const Duration(seconds: 4) : const Duration(seconds: 30),
        load: () => Future.wait([for (final k in m.keys) _points(path(k))]),
        builder: (context, lines, _) {
          final first = lines.first;
          final all = [for (final l in lines) for (final p in l) p.$2];
          String clock(double t) {
            final d = DateTime.fromMillisecondsSinceEpoch((t * 1000).round());
            String two(int v) => v.toString().padLeft(2, '0');
            final hm = '${two(d.hour)}:${two(d.minute)}';
            return ltr(_bucket >= 1440 ? '${two(d.month)}-${two(d.day)} $hm' : hm);
          }

          final small = TextStyle(fontSize: 11, color: g.muted);
          return GlassCard(
            title: s.p(m.en, m.fa),
            trailing: first.isEmpty
                ? null
                : Text(_fmtMetric(first.last.$2, m.unit),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            children: [
              if (all.isEmpty)
                Text(s.p('No samples yet', 'هنوز نمونه‌ای نیست'), style: small)
              else ...[
                LiveChart(
                  height: 92,
                  maxY: m.max,
                  capacity: first.length < 2 ? 2 : first.length,
                  lines: [
                    for (final (i, l) in lines.indexed)
                      ChartLine([for (final p in l) p.$2], colors[i % 3], fill: i == 0),
                  ],
                ),
                const SizedBox(height: 6),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    children: [
                      Text(clock(first.first.$1), style: small),
                      const Spacer(),
                      for (final (i, n) in m.names.indexed) ...[
                        Dot(colors[i % 3]),
                        const SizedBox(width: 4),
                        Text(
                            '$n ${lines[i].isEmpty ? '' : _fmtMetric(lines[i].last.$2, m.unit)}  ',
                            style: small),
                      ],
                      if (m.names.isEmpty)
                        Text(
                            '${s.p('average', 'میانگین')} ${_fmtMetric(all.reduce((a, b) => a + b) / all.length, m.unit)}',
                            style: small),
                      const Spacer(),
                      Text(clock(first.last.$1), style: small),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Health of the outbounds Xray is probing.
class ObservatoryTable extends StatelessWidget {
  const ObservatoryTable({super.key, required this.rows});

  final List<Rec> rows;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    DateTime? at(dynamic v) {
      final t = asInt(v) ?? 0;
      return t <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(t * 1000);
    }

    return GlassTable<Rec>(
      rows: rows,
      id: (r) => '${r['tag']}',
      search: (r) => '${r['tag']}',
      emptyIcon: Icons.monitor_heart_outlined,
      emptyTitle: s.p('No outbound is being watched. Set it up in Xray › Observatory.',
          'هیچ اوتباندی پایش نمی‌شود. از Xray › پایش تنظیمش کنید.'),
      filters: [
        TFilter('up', s.p('Alive', 'سالم'), (r) => r['alive'] == true, color: okColor),
        TFilter('down', s.p('Down', 'قطع'), (r) => r['alive'] != true, color: badColor),
      ],
      cols: [
        TCol(s.p('Outbound', 'اوتباند'),
            (c, r) => Cell2('${r['tag']}',
                bottom: fmtDate(at(r['lastSeenTime'])),
                leading: Dot(r['alive'] == true ? okColor : badColor)),
            sort: (r) => '${r['tag']}', flex: 5),
        TCol(s.p('Delay', 'تأخیر'),
            (c, r) => Text(r['alive'] == true ? ltr('${asInt(r['delay'])} ms') : '-',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            sort: (r) => asInt(r['delay']), flex: 2, end: true),
      ],
    );
  }
}

// ---------------------------------------------------------- live config

/// The config Xray runs with right now (read-only).
class RunningConfigScreen extends StatelessWidget {
  const RunningConfigScreen({super.key, required this.api});

  final PanelApi api;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return JsonViewScreen(
      title: s.p('Live Xray config', 'کانفیگ فعال Xray'),
      fileName: 'config.json',
      load: () => api.get('$_srv/getConfigJson'),
    );
  }
}

/// Read-only JSON with search, copy and save.
class JsonViewScreen extends StatefulWidget {
  const JsonViewScreen({super.key, required this.title, required this.load, required this.fileName});

  final String title, fileName;
  final Future<dynamic> Function() load;

  @override
  State<JsonViewScreen> createState() => _JsonViewScreenState();
}

class _JsonViewScreenState extends State<JsonViewScreen> {
  String _text = '';
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
              tooltip: s.t('copy'),
              icon: const Icon(Icons.copy_rounded),
              onPressed: () => copyText(context, _text)),
          IconButton(
              tooltip: s.p('Save to a file', 'ذخیره در فایل'),
              icon: const Icon(Icons.download_rounded),
              onPressed: () => saveTextFile(context, widget.fileName, _text)),
        ],
      ),
      body: Loader<List<String>>(
        load: () async {
          final v = await widget.load();
          _text = v is String ? JsonEditorScreen.tryPretty(v) : JsonEditorScreen.pretty(v);
          return _text.split('\n');
        },
        builder: (context, lines, _) {
          final g = SoftColors.of(context);
          final shown = [
            for (final (i, l) in lines.indexed)
              if (_q.isEmpty || l.toLowerCase().contains(_q)) (i + 1, l),
          ];
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: s.p('Show only lines with…', 'فقط خط‌های شامل…')),
                  onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                ),
              ),
              Expanded(
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectionArea(
                    child: ListView.builder(
                      padding: pagePad(context),
                      itemCount: shown.length,
                      itemBuilder: (_, i) => Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SelectionContainer.disabled(
                            child: SizedBox(
                              width: 40,
                              child: Text('${shown[i].$1}',
                                  style: TextStyle(fontSize: 11, height: 1.6, color: g.muted)),
                            ),
                          ),
                          Expanded(
                            child: Text(shown[i].$2,
                                style: const TextStyle(
                                    fontSize: 12, height: 1.5, fontFamily: 'monospace')),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
