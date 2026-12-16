import 'package:flutter/material.dart';

import '../api/panel_api.dart';
import '../l10n.dart';
import '../utils/json.dart';
import '../utils/xray_template.dart';
import '../widgets/glass.dart';
import '../widgets/soft.dart';
import 'json_editor_screen.dart';
import 'outbounds_screen.dart';
import 'routing_screen.dart';
import 'server_screens.dart';
import 'vpn_screens.dart';
import 'xray_common.dart';
import 'xray_pages.dart';

/// Everything on the panel's Xray page, as a menu with live counts.
class XrayTab extends StatefulWidget {
  const XrayTab({super.key, required this.api});

  final PanelApi api;

  @override
  State<XrayTab> createState() => _XrayTabState();
}

class _XrayTabState extends State<XrayTab> {
  XrayTemplate? _t;

  PanelApi get api => widget.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The menu works without the counts, so an error here is not shown; each
  /// page reports its own.
  Future<void> _load() async {
    try {
      final t = await loadXray(api);
      if (mounted) setState(() => _t = t);
    } catch (_) {}
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) _load();
  }

  Future<void> _json() async {
    final s = S.of(context);
    String json = '';
    if (!await runBusy(context, () async => json = await api.xrayConfig(), quiet: true)) return;
    if (!mounted) return;
    await _open(JsonEditorScreen(
      title: s.t('xray_config'),
      initial: json,
      help: s.t('xray_config_help'),
      onSave: api.saveXrayConfig,
    ));
  }

  Future<void> _defaults() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => JsonViewScreen(
          title: S.of(context).p('Default config', 'کانفیگ پیش‌فرض'),
          fileName: 'xray-default.json',
          load: () => api.get('/panel/api/xray/getDefaultJsonConfig'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final t = _t;
    final v3 = api.isV3;
    String? count(int? n, String en, String fa) => n == null ? null : s.p('$n $en', '$n $fa');
    final dns = t == null
        ? null
        : t.root['dns'] is Map
            ? count(asList(asMap(t.root['dns'])['servers']).length, 'servers', 'سرور')
            : s.p('Off', 'خاموش');
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: pagePad(context),
        children: [
          PageHeader(title: 'Xray', actions: [
            GlassIconButton(
                tooltip: s.t('restart_xray'),
                icon: Icons.restart_alt_rounded,
                onPressed: () => restartXray(context, api)),
          ]),
          MenuRow(
              icon: Icons.tune_rounded,
              title: s.p('General', 'عمومی'),
              subtitle: s.p('Quick blocking and direct access, logs, statistics, limits',
                  'مسدودسازی و دسترسی مستقیم سریع، لاگ، آمار، محدودیت‌ها'),
              onTap: () => _open(XrayBasicsScreen(api: api))),
          MenuRow(
              icon: Icons.call_split_rounded,
              title: s.t('outbounds'),
              subtitle: count(
                      t?.outboundTags.where((x) => !x.startsWith('_bl_')).length, 'outbounds', 'خروجی') ??
                  '…',
              onTap: () => _open(OutboundsScreen(api: api))),
          MenuRow(
              icon: Icons.alt_route_rounded,
              title: s.t('routing'),
              subtitle: count(t?.rules.length, 'rules', 'قانون') ?? '…',
              onTap: () => _open(RoutingScreen(api: api))),
          MenuRow(
              icon: Icons.balance_rounded,
              title: s.p('Balancers', 'بالانسرها'),
              subtitle: count(t?.balancerTags.length, 'balancers', 'بالانسر') ?? '…',
              onTap: () => _open(BalancersScreen(api: api))),
          MenuRow(
              icon: Icons.dns_outlined,
              title: 'DNS',
              subtitle: dns ?? '…',
              onTap: () => _open(XrayDnsScreen(api: api))),
          if (v3) ...[
            MenuRow(
                icon: Icons.rss_feed_rounded,
                title: s.p('Outbound subscriptions', 'اشتراک‌های خروجی'),
                subtitle: s.p('Servers from a link, kept up to date',
                    'سرورهای یک لینک که خودکار به‌روز می‌شوند'),
                onTap: () => _open(OutboundSubsScreen(api: api))),
            MenuRow(
                icon: Icons.cloud_outlined,
                title: 'Cloudflare WARP',
                subtitle: t == null
                    ? '…'
                    : t.outboundTags.any((x) => x.startsWith('warp'))
                        ? s.p('Added', 'اضافه شده')
                        : s.p('Not added', 'اضافه نشده'),
                onTap: () => _open(WarpScreen(api: api))),
            MenuRow(
                icon: Icons.shield_outlined,
                title: 'NordVPN',
                subtitle: count(t?.outboundTags.where((x) => x.startsWith('nord-')).length,
                    'servers', 'سرور'),
                onTap: () => _open(NordScreen(api: api))),
            MenuRow(
                icon: Icons.vpn_lock_outlined,
                title: 'Private Internet Access',
                subtitle: count(t?.outboundTags.where((x) => x.startsWith('pia-')).length,
                    'servers', 'سرور'),
                onTap: () => _open(PiaScreen(api: api))),
            MenuRow(
                icon: Icons.troubleshoot_rounded,
                title: s.p('Where does it go?', 'از کجا می‌رود؟'),
                subtitle: s.p('Test the routing of a domain or IP', 'تست مسیر یک دامنه یا آی‌پی'),
                onTap: () => _open(RouteTestScreen(api: api))),
            MenuRow(
                icon: Icons.public_rounded,
                title: s.p('Geo files content', 'محتوای فایل‌های Geo'),
                subtitle: s.p('Browse geosite and geoip categories', 'دیدن دسته‌های geosite و geoip'),
                onTap: () => _open(GeoBrowserScreen(api: api))),
            MenuRow(
                icon: Icons.cloud_download_outlined,
                title: s.p('Extra geo files', 'فایل‌های Geo اضافه'),
                subtitle: s.p('Files Xray downloads on a schedule', 'فایل‌هایی که Xray طبق برنامه می‌گیرد'),
                onTap: () => _open(GeodataScreen(api: api))),
          ],
          MenuRow(
              icon: Icons.data_object_rounded,
              title: s.t('xray_config'),
              subtitle: s.p('The whole template as JSON', 'کل قالب به‌صورت JSON'),
              onTap: _json),
          if (v3)
            MenuRow(
                icon: Icons.restore_page_outlined,
                title: s.p('Default config', 'کانفیگ پیش‌فرض'),
                subtitle: s.p('What the panel starts with, to copy from',
                    'کانفیگ اولیهٔ پنل، برای کپی گرفتن'),
                onTap: _defaults),
        ],
      ),
    );
  }
}
