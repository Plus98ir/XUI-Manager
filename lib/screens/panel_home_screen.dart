import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/http.dart';
import '../api/panel_api.dart';
import '../l10n.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/data_table.dart';
import '../widgets/glass.dart';
import '../widgets/panel_switcher.dart';
import '../widgets/soft.dart';
import 'dashboard_tab.dart';
import 'inbounds_tab.dart';
import 'more_tab.dart';
import 'panel_form_screen.dart';
import 'users_tab.dart';
import 'web_panel_screen.dart';
import 'xray_tab.dart';

/// One panel: five tabs (home, users, inbounds, Xray, more) under a floating
/// glass bar. Tabs are built when first opened and then kept.
class PanelHomeScreen extends StatefulWidget {
  const PanelHomeScreen({super.key, required this.panelId, this.initialTab = 0});

  final String panelId;
  final int initialTab;

  @override
  State<PanelHomeScreen> createState() => _PanelHomeScreenState();
}

class _PanelHomeScreenState extends State<PanelHomeScreen> {
  PanelApi? _api;
  String? _apiSignature;
  late int _tab = widget.initialTab;
  late final Set<int> _opened = {widget.initialTab};
  UserFilter _userFilter = UserFilter.all;
  bool _askingCode = false;

  @override
  void dispose() {
    _api?.dispose();
    super.dispose();
  }

  /// (Re)creates the API client when the panel's settings change.
  PanelApi _ensureApi(PanelConfig cfg) {
    final sig = jsonEncode(cfg.toJson());
    if (_api == null || sig != _apiSignature) {
      _api?.dispose();
      _api = PanelApi.create(cfg);
      _apiSignature = sig;
      _prepare(_api!);
    }
    return _api!;
  }

  /// Finds out what the panel can do, so tabs show the right actions.
  Future<void> _prepare(PanelApi api) async {
    try {
      await api.prepare();
    } on TwoFactorRequired {
      await _askCode(api);
      return;
    } catch (_) {
      // The tabs show the connection error themselves.
    }
    if (mounted && api == _api) setState(() {});
  }

  Future<void> _askCode(PanelApi api) async {
    if (_askingCode || !mounted) return;
    _askingCode = true;
    try {
      final code = await askTwoFactorCode(context);
      if (code == null || code.isEmpty || !mounted) return;
      await api.loginWithCode(code);
      await api.prepare();
      if (mounted) setState(() => _opened.removeWhere((i) => i != _tab));
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      _askingCode = false;
    }
  }

  Future<void> _openSwitcher() async {
    final result = await showPanelSwitcher(context, currentId: widget.panelId);
    if (!mounted || result == null) return;
    switch (result) {
      case SwitchTo(:final panelId):
        if (panelId != widget.panelId) _switchTo(panelId);
      case EditPanel(:final panel):
        await Navigator.push(
            context, MaterialPageRoute(builder: (_) => PanelFormScreen(panel: panel)));
      case AddPanel():
        final id = await Navigator.push<String>(
            context, MaterialPageRoute(builder: (_) => const PanelFormScreen()));
        if (id != null && mounted) _switchTo(id);
    }
  }

  void _switchTo(String id) {
    final p = context.read<AppState>().panelById(id);
    if (p != null) Navigator.pushReplacement(context, panelRoute(p, fade: true));
  }

  void _go(int tab) => setState(() {
        _tab = tab;
        _opened.add(tab);
      });

  void _openUsers(UserFilter f) {
    _userFilter = f;
    _go(1);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final cfg = context.watch<AppState>().panelById(widget.panelId);
    if (cfg == null) {
      // Panel was deleted.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
      });
      return const Scaffold();
    }
    final api = _ensureApi(cfg);

    final tabs = <(NavItem, Widget Function(bool active))>[
      (
        NavItem(Icons.grid_view_rounded, s.p('Home', 'خانه')),
        (on) => DashboardTab(
              api: api,
              active: on,
              header: (st, error) => _PanelBar(
                panel: cfg,
                stats: st,
                error: error,
                onSwitch: _openSwitcher,
                onWeb: () =>
                    Navigator.pushReplacement(context, panelRoute(cfg, web: true, fade: true)),
              ),
              onUsers: _openUsers,
              onInbounds: () => _go(2),
              onTwoFactor: () => _askCode(api),
            )
      ),
      (
        NavItem(Icons.people_alt_outlined, s.t('users')),
        (on) => UsersTab(api: api, active: on, initialFilter: _userFilter)
      ),
      (
        NavItem(Icons.hub_outlined, s.t('inbounds')),
        (on) => InboundsTab(api: api, active: on)
      ),
      if (api.hasPanelSettings)
        (const NavItem(Icons.alt_route_rounded, 'Xray'), (on) => XrayTab(api: api)),
      (
        NavItem(Icons.tune_rounded, s.p('More', 'بیشتر')),
        (on) => MoreTab(api: api, panel: cfg, onSwitch: _openSwitcher)
      ),
    ];
    final tab = _tab.clamp(0, tabs.length - 1);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SoftColors.of(context).dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: PopScope(
        canPop: tab == 0,
        onPopInvokedWithResult: (did, _) {
          if (!did) _go(0);
        },
        child: Scaffold(
          extendBody: true,
          body: IndexedStack(
            index: tab,
            children: [
              for (final (i, t) in tabs.indexed)
                TickerMode(
                  enabled: i == tab,
                  // A new API client (panel edited) starts every tab afresh.
                  child: KeyedSubtree(
                    key: ValueKey('$i#$_apiSignature'),
                    child: _opened.contains(i) || i == tab ? t.$2(i == tab) : const SizedBox(),
                  ),
                ),
            ],
          ),
          bottomNavigationBar:
              GlassNavBar(items: [for (final t in tabs) t.$1], index: tab, onTap: _go),
        ),
      ),
    );
  }
}

/// Glass pill with the panel's name and state; tap to switch panels.
class _PanelBar extends StatelessWidget {
  const _PanelBar({
    required this.panel,
    required this.stats,
    required this.error,
    required this.onSwitch,
    required this.onWeb,
  });

  final PanelConfig panel;
  final ServerStats? stats;
  final Object? error;
  final VoidCallback onSwitch, onWeb;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final g = SoftColors.of(context);
    final st = stats;
    final (color, label) = error != null
        ? (badColor, s.p('Offline', 'قطع'))
        : st == null
            ? (g.muted, '…')
            : (okColor, s.p('Connected', 'وصل'));
    final versions = [
      if (st?.panelVersion != null)
        '${panel.type.shortLabel} ${st!.panelVersion}'
      else
        panel.type.label,
      if (st?.coreVersion != null) 'Xray ${st!.coreVersion}',
    ].join(' · ');
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 4, bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: SoftBox(
              radius: 30,
              depth: 3,
              padding: const EdgeInsetsDirectional.fromSTEB(8, 7, 12, 7),
              onTap: onSwitch,
              child: Row(
                children: [
                  PanelTypeAvatar(type: panel.type, size: 38),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(panel.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                        Text(versions,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(fontSize: 11, color: g.muted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Dot(color, glow: true),
                  const SizedBox(width: 7),
                  Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  Tooltip(
                    message: s.t('switch_panel'),
                    child: Icon(Icons.unfold_more_rounded, size: 20, color: g.muted),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          GlassIconButton(
            tooltip: s.t('web_panel'),
            icon: Icons.language_rounded,
            onPressed: onWeb,
          ),
        ],
      ),
    );
  }
}
