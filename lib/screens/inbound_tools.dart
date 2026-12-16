import 'dart:async';
import 'dart:math' as math;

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

const _rw = '/panel/api/realityWatch';

DateTime? _secs(Object? v) {
  final n = asInt(v) ?? 0;
  if (n <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(n < 100000000000 ? n * 1000 : n);
}

String _yes(S s, Object? v) => v == true ? s.p('yes', 'بله') : s.p('no', 'خیر');

/// What a probe of a Reality target found.
class VerdictView extends StatelessWidget {
  const VerdictView(this.v, {super.key});

  final Rec v;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final ok = v['feasible'] == true;
    final names = asList(v['serverNames']).where((e) => '$e'.isNotEmpty).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Note(
          ok
              ? s.p('Usable as a Reality target.', 'برای Reality قابل استفاده است.')
              : '${s.p('Not usable', 'قابل استفاده نیست')}${'${v['reason'] ?? ''}'.isEmpty ? '' : ': ${v['reason']}'}',
          color: ok ? okColor : badColor,
          icon: ok ? Icons.check_circle_outline_rounded : Icons.cancel_outlined,
        ),
        KV(s.p('Target', 'مقصد'), '${v['target'] ?? v['host'] ?? ''}', ltr: true),
        if (v['ip'] != null) KV('IP', '${v['ip']}', ltr: true),
        if (v['latencyMs'] != null) KV(s.p('Latency', 'تأخیر'), ltr('${v['latencyMs']} ms')),
        KV('TLS 1.3', _yes(s, v['tls13'])),
        KV('HTTP/2', _yes(s, v['h2'])),
        KV('X25519', _yes(s, v['x25519'])),
        KV(s.p('Valid certificate', 'گواهی معتبر'), _yes(s, v['certValid'])),
        if ('${v['certIssuer'] ?? ''}'.isNotEmpty) KV(s.p('Issuer', 'صادرکننده'), '${v['certIssuer']}'),
        if ('${v['notAfter'] ?? ''}'.isNotEmpty)
          KV(s.p('Valid until', 'اعتبار تا'), fmtDate(DateTime.tryParse('${v['notAfter']}'))),
        if (names.isNotEmpty) KV(s.p('Server names', 'نام‌های سرور'), names, ltr: true),
        if (v['privateTarget'] == true)
          Note(s.p('This is a private address.', 'این یک آدرس خصوصی است.'), color: warnColor),
      ],
    );
  }
}

Future<void> showVerdict(BuildContext context, Rec v, {List<Widget> actions = const []}) =>
    showGlassSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [VerdictView(v), ...actions],
          ),
        ),
      ),
    );

/// The panel's watch over Reality targets: when a target stops answering it
/// can switch to a spare by itself.
class RealityWatchScreen extends StatelessWidget {
  const RealityWatchScreen({super.key, required this.api, this.only});

  final PanelApi api;

  /// Shows only this inbound.
  final int? only;

  Future<void> _test(BuildContext context, int id, VoidCallback reload, [String initial = '']) async {
    final s = S.of(context);
    final t = await askText(context, s.p('Test a target', 'تست یک مقصد'),
        initial: initial, hint: 'www.example.com:443', action: s.p('Test', 'تست'));
    if (t == null || t.isEmpty || !context.mounted) return;
    Rec v = {};
    if (!await runBusy(context, () async => v = asMap(await api.post('$_rw/test', json: {'target': t})),
            quiet: true) ||
        !context.mounted) {
      return;
    }
    await showVerdict(context, v, actions: [
      if (v['feasible'] == true)
        FilledButton.icon(
          icon: const Icon(Icons.swap_horiz_rounded, size: 18),
          label: Text(s.p('Switch to it now', 'همین حالا به آن برو')),
          onPressed: () async {
            Navigator.pop(context);
            if (await runBusy(context, () => api.post('$_rw/switch/$id', json: {'target': t}))) {
              reload();
            }
          },
        ),
    ]);
  }

  Future<void> _spares(BuildContext context, Rec r, VoidCallback reload) async {
    final s = S.of(context);
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MapFormScreen(
          title: s.p('Spare targets', 'مقصدهای یدک'),
          initial: {'auto': r['auto'] == true, 'spares': [...asList(r['spares'])]},
          groups: [
            FGroup('Watch', 'پایش', Icons.radar_rounded, [
              const FF('auto', 'Switch by itself when the target dies', 'وقتی مقصد از کار افتاد خودکار عوض شود',
                  kind: FK.toggle),
              const FF('spares', 'Spares, best first', 'یدک‌ها، بهترین اول',
                  kind: FK.lines,
                  hint: 'www.example.com:443',
                  help: ('One host[:port] per line, at most 10.', 'هر خط یک host[:port]، حداکثر ۱۰.')),
            ]),
          ],
          validate: (s, m) => asList(m['spares']).length > 10
              ? s.p('At most 10 spares.', 'حداکثر ۱۰ یدک.')
              : null,
          onSave: (m) => api.post('$_rw/save/${r['inboundId']}',
              json: {'auto': m['auto'] == true, 'spares': asList(m['spares'])}),
        ),
      ),
    );
    if (saved == true) reload();
  }

  void _history(BuildContext context, Rec r) {
    final s = S.of(context);
    final events = [for (final e in asList(r['events'])) asMap(e)].reversed.toList();
    showGlassSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(s.p('Switch history', 'سابقهٔ تعویض'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            if (events.isEmpty) Text(s.p('No switch yet.', 'هنوز تعویضی نبوده.')),
            for (final e in events)
              GlassCard(children: [
                KV(s.p('When', 'زمان'), fmtDate(_secs(e['at']))),
                KV(s.p('From', 'از'), '${e['from'] ?? ''}', ltr: true),
                KV(s.p('To', 'به'), '${e['to'] ?? ''}', ltr: true),
                if ('${e['reason'] ?? ''}'.isNotEmpty) KV(s.p('Why', 'علت'), '${e['reason']}', ltr: true),
              ]),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    var names = <int, String>{};
    return RecordsScreen(
      title: s.p('Reality target watch', 'پایش مقصد Reality'),
      load: () async {
        names = {for (final i in await api.inbounds()) if (i.id != null) i.id!: i.title};
        final rows = [for (final r in asList(await api.get('$_rw/list'))) asMap(r)];
        return only == null ? rows : rows.where((r) => asInt(r['inboundId']) == only).toList();
      },
      id: (r) => '${r['inboundId']}',
      name: (r) => names[asInt(r['inboundId'])] ?? '#${r['inboundId']}',
      search: (r) => '${names[asInt(r['inboundId'])] ?? ''} ${r['target']} ${asList(r['spares']).join(' ')}',
      emptyIcon: Icons.radar_rounded,
      emptyTitle: s.p('No Reality inbound is watched.', 'هیچ اینباند Reality پایش نمی‌شود.'),
      filters: [
        TFilter('bad', s.p('Failing', 'خراب'), (r) => r['ok'] != true, color: badColor),
        TFilter('auto', s.p('Switches by itself', 'تعویض خودکار'), (r) => r['auto'] == true),
      ],
      cols: [
        TCol(s.p('Inbound', 'اینباند'), (c, r) {
          final ok = r['ok'] == true;
          return Cell2(names[asInt(r['inboundId'])] ?? '#${r['inboundId']}',
              bottom: ltr('${r['target'] ?? ''}'),
              leading: Dot(ok ? okColor : badColor, glow: !ok));
        }, sort: (r) => names[asInt(r['inboundId'])] ?? '', flex: 5),
        TCol(s.p('Latency', 'تأخیر'),
            (c, r) => Text(r['ok'] == true ? ltr('${r['latencyMs'] ?? '-'} ms') : s.p('down', 'قطع'),
                style: TextStyle(color: r['ok'] == true ? null : badColor)),
            sort: (r) => asInt(r['latencyMs']) ?? 99999,
            flex: 2,
            end: true),
        TCol(s.p('Spares', 'یدک'),
            (c, r) => Text('${ltr('${asList(r['spares']).length}')}'
                '${r['auto'] == true ? ' · ${s.p('auto', 'خودکار')}' : ''}'),
            sort: (r) => asList(r['spares']).length,
            flex: 2,
            end: true),
      ],
      actions: (context, r, reload) {
        final id = asInt(r['inboundId'])!;
        return [
          if ('${r['reason'] ?? ''}'.isNotEmpty)
            Act(Icons.error_outline_rounded, '${r['reason']}', () {},
                hint: s.p('Checked ${fmtDate(_secs(r['checkedAt']))}', 'بررسی ${fmtDate(_secs(r['checkedAt']))}')),
          Act(Icons.playlist_add_rounded, s.p('Spares and auto switch', 'یدک‌ها و تعویض خودکار'),
              () => _spares(context, r, reload)),
          for (final sp in asList(r['spares']).take(5))
            Act(Icons.swap_horiz_rounded, s.p('Switch to $sp', 'رفتن به $sp'), () async {
              if (await runBusy(context, () => api.post('$_rw/switch/$id', json: {'target': '$sp'}))) {
                reload();
              }
            }, hint: s.p('Only if it passes the check', 'فقط اگر از تست رد شود')),
          Act(Icons.network_check_rounded, s.p('Test a target', 'تست یک مقصد'),
              () => _test(context, id, reload, '${r['target'] ?? ''}')),
          Act(Icons.history_rounded, s.p('Switch history', 'سابقهٔ تعویض'), () => _history(context, r)),
        ];
      },
    );
  }
}

/// Probes domains, IPs or CIDR ranges from the server and ranks them as
/// Reality targets.
class RealityScanScreen extends StatefulWidget {
  const RealityScanScreen({super.key, required this.api});

  final PanelApi api;

  @override
  State<RealityScanScreen> createState() => _RealityScanScreenState();
}

class _RealityScanScreenState extends State<RealityScanScreen> {
  final _q = TextEditingController();
  List<Rec>? _rows;
  bool _busy = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    setState(() => _busy = true);
    try {
      final l = asList(await widget.api.raw('POST', '/panel/api/server/scanRealityTargets',
          form: {'targets': _q.text.trim()}, timeout: const Duration(minutes: 3)));
      if (mounted) setState(() => _rows = [for (final r in l) asMap(r)]);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final rows = _rows;
    return Scaffold(
      appBar: AppBar(title: Text(s.p('Find Reality targets', 'یافتن مقصد Reality'))),
      body: ListView(
        padding: pagePad(context),
        children: [
          TextField(
            controller: _q,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: s.p('Domains, IPs or ranges', 'دامنه، IP یا رنج'),
              hintText: 'www.example.com, 1.2.3.0/24',
              helperText: s.p('Comma separated. Empty: the panel’s own list.',
                  'با کاما جدا کنید. خالی: فهرست خود پنل.'),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _scan,
            icon: _busy
                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.travel_explore_rounded, size: 18),
            label: Text(_busy ? s.p('Scanning…', 'در حال بررسی…') : s.p('Scan', 'بررسی')),
          ),
          const SizedBox(height: 16),
          if (rows != null)
            GlassTable<Rec>(
              rows: rows,
              id: (r) => '${r['target']}#${r['ip']}',
              search: (r) => '${r['target']} ${r['ip']} ${r['certSubject']}',
              emptyTitle: s.p('Nothing found.', 'چیزی پیدا نشد.'),
              filters: [
                TFilter('ok', s.p('Usable', 'قابل استفاده'), (r) => r['feasible'] == true, color: okColor),
              ],
              onTap: (r) => showVerdict(context, r, actions: [
                OutlinedButton.icon(
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: Text(s.t('copy')),
                    onPressed: () => copyText(context, '${r['target']}')),
              ]),
              cols: [
                TCol(s.p('Target', 'مقصد'), (c, r) {
                  final ok = r['feasible'] == true;
                  return Cell2('${r['target']}',
                      bottom: ok ? '${r['certIssuer'] ?? ''}' : '${r['reason'] ?? ''}',
                      leading: Dot(ok ? okColor : badColor));
                }, sort: (r) => '${r['target']}', flex: 6),
                TCol(s.p('Latency', 'تأخیر'), (c, r) => Text(ltr('${r['latencyMs'] ?? '-'} ms')),
                    sort: (r) => asInt(r['latencyMs']) ?? 99999, flex: 2, end: true),
              ],
            ),
        ],
      ),
    );
  }
}

const _moveSteps = [
  'reserve_source',
  'reserve_destination',
  'capture_source',
  'stage_destination',
  'validate_destination',
  'quiesce_source',
  'verify_destination',
  'finalize_ownership',
  'cleanup_source',
  'release_source',
  'release_destination',
];

/// Moves a turned-off inbound with its users to another server of the
/// fleet: check, reserve, start; follows the panel's progress.
class MoveInboundScreen extends StatefulWidget {
  const MoveInboundScreen({
    super.key,
    required this.api,
    required this.inbound,
    required this.nodes,
    required this.source,
  });

  final PanelApi api;
  final InboundInfo inbound;
  final List<Rec> nodes;

  /// Node id the inbound is on; 0 = this panel.
  final int source;

  @override
  State<MoveInboundScreen> createState() => _MoveInboundScreenState();
}

class _MoveInboundScreenState extends State<MoveInboundScreen> {
  static const _m = '/panel/api/inbounds/move';
  late bool _enabled = widget.inbound.enabled;
  int? _target;
  Rec? _preview, _status;
  String _error = '';
  bool _busy = false;
  Timer? _timer;

  int get _id => widget.inbound.id!;
  String? get _phase => _status?['phase'] as String?;

  @override
  void initState() {
    super.initState();
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_busy && _phase != null && !{'completed', 'cancelled', 'reserved'}.contains(_phase)) _poll();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    try {
      final st = asMap(await widget.api.get('$_m/$_id/status'));
      if (mounted) setState(() => _status = '${st['operationId'] ?? ''}'.isEmpty ? null : st);
    } catch (_) {
      // No move yet.
    }
  }

  Future<void> _call(Future<void> Function() op) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await op();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _name(Object? id) {
    final n = asInt(id) ?? 0;
    if (n == 0) return S.of(context).p('Main panel', 'پنل اصلی');
    return '${widget.nodes.firstWhere((r) => asInt(r['id']) == n, orElse: () => {'name': '#$n'})['name']}';
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final st = _status;
    final phase = _phase;
    final step = '${st?['step'] ?? ''}';
    final active = phase != null && phase != 'completed' && phase != 'cancelled';
    final abortable = phase == 'aborting' ||
        (phase == 'recovery_required' && _moveSteps.take(5).contains(step));
    final dests = [
      0,
      for (final r in widget.nodes)
        if (r['enable'] != false && asInt(r['id']) != null) asInt(r['id'])!,
    ].where((d) => d != widget.source).toList();
    Widget btn(String label, IconData icon, Future<void> Function() op, {bool danger = false}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: (danger ? OutlinedButton.icon : FilledButton.icon)(
            onPressed: _busy ? null : () => _call(op),
            icon: Icon(icon, size: 18),
            label: Text(label),
          ),
        );
    Future<void> change(String action) async {
      await widget.api.post('$_m/operation/${st!['operationId']}/$action');
      await _poll();
    }

    return Scaffold(
      appBar: AppBar(title: Text(s.p('Move "${widget.inbound.title}"', 'انتقال «${widget.inbound.title}»'))),
      body: ListView(
        padding: pagePad(context),
        children: [
          if (_enabled && !active) ...[
            Note(
                s.p('Turn the inbound off first. Its users are cut off until the move is done.',
                    'اول اینباند را خاموش کنید. کاربرانش تا پایان انتقال قطع می‌شوند.'),
                color: warnColor),
            btn(s.p('Turn it off', 'خاموشش کن'), Icons.toggle_off_outlined, () async {
              await widget.api.setInboundEnabled(_id, false);
              if (mounted) setState(() => _enabled = false);
            }),
          ],
          GlassCard(
            title: s.p('Where to', 'مقصد'),
            icon: Icons.drive_file_move_outline,
            children: [
              KV(s.p('Now on', 'الان روی'), _name(widget.source)),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                initialValue: _target,
                isExpanded: true,
                decoration: InputDecoration(labelText: s.p('Move to', 'انتقال به'), isDense: true),
                items: [for (final d in dests) DropdownMenuItem(value: d, child: Text(_name(d)))],
                onChanged: active
                    ? null
                    : (v) => setState(() {
                          _target = v;
                          _preview = null;
                        }),
              ),
              const SizedBox(height: 12),
              if (!active && _target != null && !_enabled)
                btn(s.p('Check', 'بررسی'), Icons.fact_check_outlined, () async {
                  final p = asMap(await widget.api.post('$_m/$_id/preview', json: {'destinationId': _target}));
                  if (mounted) setState(() => _preview = p);
                }),
            ],
          ),
          if (_preview != null && !active)
            GlassCard(
              title: s.p('Ready to move', 'آمادهٔ انتقال'),
              icon: Icons.checklist_rounded,
              children: [
                KV(s.p('From', 'از'), '${_preview!['sourceName']} · ${_preview!['sourceAddress']}'),
                KV(s.p('To', 'به'), '${_preview!['targetName']} · ${_preview!['targetAddress']}'),
                KV(s.t('users'), ltr('${_preview!['clientCount'] ?? 0}')),
                KV(s.t('port'), ltr('${_preview!['port'] ?? ''}')),
                const SizedBox(height: 8),
                btn(s.p('Reserve', 'رزرو'), Icons.lock_outline_rounded, () async {
                  final r = asMap(await widget.api.post('$_m/$_id/reserve',
                      json: {'destinationId': _target, 'snapshotDigest': _preview!['snapshotDigest']}));
                  if (mounted) setState(() => _status = r);
                }),
              ],
            ),
          if (st != null)
            GlassCard(
              title: s.p('Move', 'انتقال'),
              icon: Icons.sync_alt_rounded,
              trailing: Pill('$phase', color: switch (phase) {
                'completed' => okColor,
                'cancelled' => SoftColors.of(context).muted,
                'recovery_required' || 'aborting' => badColor,
                _ => Theme.of(context).colorScheme.primary,
              }),
              children: [
                KV(s.p('From', 'از'), _name(st['sourceNodeId'])),
                KV(s.p('To', 'به'), _name(st['targetNodeId'])),
                if (step.isNotEmpty) ...[
                  KV(s.p('Step', 'مرحله'), step.replaceAll('_', ' '), ltr: true),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                      value: math.max(_moveSteps.indexOf(step), 0) / _moveSteps.length,
                      borderRadius: BorderRadius.circular(4)),
                  const SizedBox(height: 12),
                ],
                if (phase == 'reserved') ...[
                  btn(s.p('Start', 'شروع'), Icons.play_arrow_rounded, () => change('start')),
                  btn(s.t('cancel'), Icons.close_rounded, () => change('cancel'), danger: true),
                ],
                if (phase == 'recovery_required')
                  btn(s.p('Check and resume', 'بررسی و ادامه'), Icons.healing_rounded, () => change('recover')),
                if (abortable) btn(s.p('Abort', 'لغو'), Icons.close_rounded, () => change('cancel'), danger: true),
                if (phase == 'completed')
                  Note(s.p('Moved. The inbound stays off; turn it on when ready.',
                      'منتقل شد. اینباند خاموش می‌ماند؛ هر وقت آماده بود روشنش کنید.'), color: okColor),
                if (phase == 'cancelled') Note(s.p('Cancelled.', 'لغو شد.')),
              ],
            ),
          if (_error.isNotEmpty) ...[
            Note(_error, color: badColor, icon: Icons.error_outline_rounded),
            if ((_target ?? 0) != 0)
              btn(s.p('Enroll this panel on the node', 'ثبت این پنل روی نود'), Icons.how_to_reg_outlined,
                  () async {
                await widget.api.post('$_m/enroll/$_target');
                if (mounted) setState(() => _preview = null);
              }),
          ],
        ],
      ),
    );
  }
}
