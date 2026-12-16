import 'dart:async';

import 'package:flutter/material.dart';

import '../api/http.dart';
import '../api/panel_api.dart';
import '../l10n.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/updates.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/live_chart.dart';
import '../widgets/soft.dart';
import 'server_screens.dart';
import 'users_tab.dart' show UserFilter;

class DashboardTab extends StatefulWidget {
  const DashboardTab({
    super.key,
    required this.api,
    required this.active,
    this.header,
    this.onUsers,
    this.onInbounds,
    this.onTwoFactor,
  });

  final PanelApi api;
  final bool active;

  /// The panel pill above the cards.
  final Widget Function(ServerStats? stats, Object? error)? header;
  final ValueChanged<UserFilter>? onUsers;
  final VoidCallback? onInbounds;

  /// Asks for the 2FA code, then the page loads again.
  final Future<void> Function()? onTwoFactor;

  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab> {
  ServerStats? _stats;
  UserSummary? _summary;
  Object? _error;
  bool _busy = false;
  bool _restarting = false;
  int _tick = 0;
  Timer? _timer;
  bool _showIp = false;
  bool _panelUpdateChecked = false;
  String? _panelUpdate; // newer upstream panel version
  List<InboundInfo>? _inbounds;
  final _up = Series(), _down = Series(), _tcp = Series(), _udp = Series();

  void _record(ServerStats st) {
    _up.add(st.netUpSpeed?.toDouble());
    _down.add(st.netDownSpeed?.toDouble());
    _tcp.add(st.tcpCount?.toDouble());
    _udp.add(st.udpCount?.toDouble());
  }

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (widget.active && mounted && !_busy && (ModalRoute.of(context)?.isCurrent ?? true)) {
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
    _busy = true;
    try {
      final st = await widget.api.status();
      var summary = UserSummary.fromStats(st);
      // x-ui has no user counters in its status; count from the user list,
      // but not on every tick.
      if (summary == null) {
        summary = _summary;
        if (!silent || summary == null || _tick % 15 == 0) {
          summary = UserSummary.fromUsers(await widget.api.users());
          _inbounds = await widget.api.inbounds();
        }
      } else if (!silent || _inbounds == null) {
        _inbounds = await widget.api.inbounds();
      }
      _tick++;
      if (!mounted) return;
      setState(() {
        _record(st);
        _stats = st;
        _summary = summary;
        _error = null;
      });
      _checkPanelUpdate(st.panelVersion);
    } catch (e) {
      if (!mounted) return;
      if (!silent || _stats == null) setState(() => _error = e);
    } finally {
      _busy = false;
    }
  }

  Future<void> _checkPanelUpdate(String? installed) async {
    if (_panelUpdateChecked || installed == null) return;
    _panelUpdateChecked = true;
    final v = await PanelReleases.newerThan(widget.api.config.type, installed);
    if (v != null && mounted) setState(() => _panelUpdate = v);
  }

  Future<void> _stop() async {
    final s = S.of(context);
    final ok = await confirmDialog(context,
        title: s.p('Stop Xray?', 'Xray متوقف شود؟'),
        message: s.p('Every user loses the connection until it starts again.',
            'اتصال همهٔ کاربران تا روشن‌شدن دوباره قطع می‌شود.'),
        action: s.p('Stop', 'توقف'),
        danger: true);
    if (!ok || !mounted) return;
    await runBusy(context, widget.api.stopCore);
    if (mounted) await _load();
  }

  Widget _panelUpdateBanner(S s, ServerStats st) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SoftBox(
        radius: 20,
        depth: 3,
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: warnColor.withValues(alpha: 0.18),
              foregroundColor: warnColor,
              child: const Icon(Icons.system_update_alt_rounded),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.n('panel_update_available', widget.api.config.type.label),
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(
                      s
                          .t('panel_update_msg')
                          .replaceAll('{a}', ltr(st.panelVersion ?? '-'))
                          .replaceAll('{b}', ltr(_panelUpdate!)),
                      style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => setState(() => _panelUpdate = null),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _restart() async {
    final s = S.of(context);
    final ok = await confirmDialog(context,
        title: s.t('restart_core_q'),
        message: s.t('restart_core_msg'),
        action: s.t('restart_core'));
    if (!ok) return;
    setState(() => _restarting = true);
    try {
      await widget.api.restartCore();
      if (mounted) showSnack(context, s.t('done'));
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _restarting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final st = _stats;
    final header = widget.header?.call(st, _error);
    if (st == null) {
      final Widget body;
      if (_error is TwoFactorRequired && widget.onTwoFactor != null) {
        body = ErrorView(
            message: s.p('This panel needs a two-factor code.', 'این پنل کد ورود دومرحله‌ای می‌خواهد.'),
            onRetry: () async {
              await widget.onTwoFactor!();
              await _load();
            });
      } else if (_error != null) {
        body = ErrorView(
            message: '$_error',
            onRetry: () {
              setState(() => _error = null);
              _load();
            });
      } else {
        body = const Center(child: CircularProgressIndicator());
      }
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [if (header != null) header, Expanded(child: body)]),
      );
    }

    double? pct(int? used, int? total) =>
        used == null || total == null || total == 0 ? null : used * 100 / total;
    String part(int? used, int? total) => '/ ${fmtBytes(total ?? 0, decimals: 1)}';
    final g = SoftColors.of(context);
    final down = g.accent.last;
    final up = g.second;
    final api = widget.api;
    final ips = [if (st.ipv4 != null) st.ipv4!, if (st.ipv6 != null) st.ipv6!];
    final small = TextStyle(fontSize: 11.5, color: g.muted);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: pagePad(context, top: 0),
        children: [
          if (header != null) header else const SizedBox(height: 8),
          if (_panelUpdate != null) _panelUpdateBanner(s, st),
          GlassCard(
            title: s.t('server_status'),
            trailing: Text(s.p('live · 2 s', 'زنده · هر ۲ ثانیه'), style: small),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Ring(label: s.t('cpu'), value: st.cpu, color: down, sub: [
                    if (st.cpuCores != null) '${ltr('${st.cpuCores}')} ${s.t('cores')}',
                    if ((st.cpuMhz ?? 0) > 0)
                      ltr('${(st.cpuMhz! / 1000).toStringAsFixed(1)} GHz'),
                  ]),
                  _Ring(
                      label: s.t('ram'),
                      value: pct(st.memUsed, st.memTotal),
                      color: up,
                      sub: [fmtBytes(st.memUsed, decimals: 1), part(st.memUsed, st.memTotal)]),
                  _Ring(
                      label: s.t('swap'),
                      value: pct(st.swapUsed, st.swapTotal) ?? 0,
                      color: const Color(0xFF60A5FA),
                      sub: [fmtBytes(st.swapUsed ?? 0, decimals: 1), part(st.swapUsed, st.swapTotal)]),
                  _Ring(
                      label: s.t('disk'),
                      value: pct(st.diskUsed, st.diskTotal),
                      color: warnColor,
                      sub: [fmtBytes(st.diskUsed, decimals: 1), part(st.diskUsed, st.diskTotal)]),
                ],
              ),
              if (st.loads.isNotEmpty) ...[
                const SizedBox(height: 10),
                Divider(height: 1, color: g.tileBorder),
                const SizedBox(height: 4),
                KV(s.t('load'), st.loads.map((e) => e.toStringAsFixed(2)).join(' · '), ltr: true),
              ],
            ],
          ),
          _CoreCard(
            stats: st,
            restarting: _restarting,
            onRestart: _restart,
            onStop: api.isMarzban ? null : _stop,
          ),
          if (_summary != null)
            _UsersCard(
              summary: _summary!,
              inbounds: _inbounds,
              onUsers: widget.onUsers,
              onInbounds: widget.onInbounds,
            ),
          GlassCard(
            title: s.t('overall_speed'),
            trailing: Text(s.p('last 2 min', '۲ دقیقهٔ اخیر'), style: small),
            children: [
              Row(
                children: [
                  _Speed(label: '${s.t('download')} ↓', value: st.netDownSpeed, color: down),
                  _Speed(label: '${s.t('upload')} ↑', value: st.netUpSpeed, color: up),
                ],
              ),
              const SizedBox(height: 8),
              LiveChart(
                height: 96,
                lines: [ChartLine(_down.values, down), ChartLine(_up.values, up, fill: false)],
              ),
              const SizedBox(height: 10),
              _Stats(items: [
                (s.t('total_received'), fmtBytes(st.netRecv)),
                (s.t('total_sent'), fmtBytes(st.netSent)),
                (s.t('peak'), fmtSpeed((_up.peak + _down.peak).round())),
              ]),
            ],
          ),
          if (st.tcpCount != null)
            GlassCard(
              title: s.t('open_sockets'),
              trailing: Text(ltr('${(st.tcpCount ?? 0) + (st.udpCount ?? 0)}'),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              children: [
                LiveChart(
                  height: 64,
                  lines: [ChartLine(_tcp.values, down), ChartLine(_udp.values, up, fill: false)],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _Legend(color: down, text: 'TCP ${st.tcpCount}'),
                    const SizedBox(width: 16),
                    _Legend(color: up, text: 'UDP ${st.udpCount ?? 0}'),
                  ],
                ),
              ],
            ),
          GlassCard(
            title: s.p('Server', 'سرور'),
            children: [
              if (st.uptime != null)
                KV(s.p('Server uptime', 'روشن بودن سرور'), fmtUptime(st.uptime, s)),
              if (st.appUptime != null)
                KV(s.p('Panel uptime', 'روشن بودن پنل'), fmtUptime(st.appUptime, s)),
              if (st.panelVersion != null) KV(s.t('panel_version'), st.panelVersion!, ltr: true),
              if (st.appMem != null) KV(s.t('panel_ram'), fmtBytes(st.appMem)),
              if (st.appThreads != null) KV(s.t('threads'), '${st.appThreads}'),
              for (final ip in ips)
                KV(ip.contains(':') ? 'IPv6' : 'IPv4',
                    _showIp ? ip : ip.replaceAll(RegExp(r'[0-9a-fA-F]'), '•'),
                    ltr: true, onTap: () => setState(() => _showIp = !_showIp)),
              if (ips.isNotEmpty)
                Text(
                    _showIp
                        ? s.p('Tap an IP to hide it', 'برای پنهان کردن، روی IP بزنید')
                        : s.p('Tap an IP to show it', 'برای دیدن، روی IP بزنید'),
                    style: small),
            ],
          ),
          if (api.hasPanelSettings) _tools(s),
        ],
      ),
    );
  }

  /// Everything on the panel's own overview page that is not a number.
  Widget _tools(S s) {
    final api = widget.api;
    final tiles = <(IconData, String, Widget)>[
      (Icons.article_outlined, s.p('Panel log', 'لاگ پنل'), LogsScreen(api: api)),
      (Icons.receipt_long_outlined, s.p('Access log', 'لاگ دسترسی'), LogsScreen(api: api, tab: 1)),
      (Icons.save_outlined, s.p('Backup', 'پشتیبان'), BackupScreen(api: api)),
      (Icons.system_update_alt_rounded, s.p('Versions', 'نسخه‌ها'), VersionsScreen(api: api)),
      (Icons.show_chart_rounded, s.p('History', 'تاریخچه'), HistoryScreen(api: api)),
      (Icons.data_object_rounded, s.p('Live config', 'کانفیگ فعال'), RunningConfigScreen(api: api)),
    ];
    return LayoutBuilder(
      builder: (context, box) => GridView.count(
        crossAxisCount: box.maxWidth > 640 ? 6 : 3,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.12,
        children: [
          for (final (icon, label, page) in tiles)
            SoftBox(
              radius: 22,
              depth: 2,
              padding: const EdgeInsets.all(6),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconBadge(icon: icon, size: 38),
                  const SizedBox(height: 6),
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Percentage ring with a name and two small lines under it.
class _Ring extends StatelessWidget {
  const _Ring({required this.label, required this.value, required this.color, required this.sub});

  final String label;
  final double? value;
  final Color color;
  final List<String> sub;

  @override
  Widget build(BuildContext context) {
    final g = SoftColors.of(context);
    final v = ((value ?? 0) / 100).clamp(0.0, 1.0).toDouble();
    return Expanded(
      child: Column(
        children: [
          SizedBox.square(
            dimension: 62,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: const EdgeInsets.all(3),
                  child: CircularProgressIndicator(
                    value: v,
                    strokeWidth: 6,
                    strokeCap: StrokeCap.round,
                    color: v >= 0.9 ? badColor : color,
                    backgroundColor: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.1),
                  ),
                ),
                Center(
                  child: Text(value == null ? '-' : ltr('${value!.round()}%'),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          for (final l in sub)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(l, style: TextStyle(fontSize: 10.5, color: g.muted)),
            ),
        ],
      ),
    );
  }
}

class _Speed extends StatelessWidget {
  const _Speed({required this.label, required this.value, required this.color});

  final String label;
  final int? value;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Dot(color),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(fontSize: 12, color: SoftColors.of(context).muted)),
            ]),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(fmtSpeed(value),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
}

class _CoreCard extends StatelessWidget {
  const _CoreCard(
      {required this.stats, required this.restarting, required this.onRestart, this.onStop});

  final ServerStats stats;
  final bool restarting;
  final VoidCallback onRestart;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final running = stats.coreRunning;
    final color = stats.coreState == null ? Colors.grey : (running ? okColor : badColor);
    final error = stats.coreError ?? '';
    return GlassCard(
      children: [
        Row(
          children: [
            IconBadge(icon: Icons.bolt_rounded, color: color, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      stats.coreState == null
                          ? 'Xray'
                          : 'Xray · ${running ? s.t('running') : s.t('stopped')}',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  if (stats.coreVersion != null)
                    Text('v${stats.coreVersion}',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(fontSize: 12, color: SoftColors.of(context).muted)),
                ],
              ),
            ),
            if (restarting)
              const Padding(
                padding: EdgeInsets.all(13),
                child:
                    SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else
              GlassIconButton(
                tooltip: s.t('restart_core'),
                icon: Icons.restart_alt_rounded,
                onPressed: onRestart,
              ),
            if (onStop != null && running) ...[
              const SizedBox(width: 8),
              GlassIconButton(
                tooltip: s.p('Stop Xray', 'توقف Xray'),
                icon: Icons.power_settings_new_rounded,
                color: badColor,
                onPressed: onStop!,
              ),
            ],
          ],
        ),
        if (error.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(error, style: const TextStyle(color: badColor, fontSize: 12.5)),
        ],
      ],
    );
  }
}

/// User counters (tap one to see those users) and a line about inbounds.
class _UsersCard extends StatelessWidget {
  const _UsersCard({required this.summary, required this.inbounds, this.onUsers, this.onInbounds});

  final UserSummary summary;
  final List<InboundInfo>? inbounds;
  final ValueChanged<UserFilter>? onUsers;
  final VoidCallback? onInbounds;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final g = SoftColors.of(context);
    final items = [
      (s.t('total'), summary.total, null, UserFilter.all),
      (s.t('online'), summary.online, okColor, UserFilter.online),
      (s.t('filter_active'), summary.active, g.accent.last, UserFilter.active),
      (s.t('filter_expired'), summary.expired, badColor, UserFilter.expired),
      (s.t('filter_limited'), summary.limited, warnColor, UserFilter.limited),
      (s.t('filter_disabled'), summary.disabled, g.muted, UserFilter.disabled),
    ];
    final ibs = inbounds;
    final byProtocol = <String, int>{};
    for (final i in ibs ?? const <InboundInfo>[]) {
      byProtocol[i.protocol] = (byProtocol[i.protocol] ?? 0) + 1;
    }
    final active = ibs?.where((i) => i.enabled).length;
    return GlassCard(
      title: s.p('Users and inbounds', 'کاربران و اینباندها'),
      children: [
        for (final row in [items.sublist(0, 3), items.sublist(3)])
          Row(
            children: [
              for (final (label, n, color, f) in row)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: onUsers == null ? null : () => onUsers!(f),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        children: [
                          Text('$n',
                              style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                  color: color == null
                                      ? null
                                      : Color.lerp(
                                          color, g.dark ? Colors.white : Colors.black, 0.25))),
                          Text(label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: g.muted)),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        if (ibs != null) ...[
          const SizedBox(height: 4),
          Divider(height: 1, color: g.tileBorder),
          InkWell(
            onTap: onInbounds,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Text(s.p('${ibs.length} inbounds · $active active',
                      '${ibs.length} اینباند · $active فعال'),
                      style: TextStyle(fontSize: 12, color: g.muted)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(byProtocol.entries.map((e) => '${e.key} ${e.value}').join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(fontSize: 12, color: g.muted)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 10, height: 3, color: color),
          const SizedBox(width: 6),
          Text(text,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ],
      );
}

/// Row of label / value pairs split by thin dividers.
class _Stats extends StatelessWidget {
  const _Stats({required this.items});

  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) {
    final g = SoftColors.of(context);
    final theme = Theme.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (label, value)) in items.indexed) ...[
            if (i > 0) VerticalDivider(width: 18, color: g.tileBorder),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(color: g.muted)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(value,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
