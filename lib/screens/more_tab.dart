import 'package:flutter/material.dart';

import '../api/panel_api.dart';
import '../l10n.dart';
import '../models/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import 'account_screens.dart';
import 'groups_screen.dart';
import 'hosts_screen.dart';
import 'nodes_screen.dart';
import 'panel_form_screen.dart';
import 'panel_settings_screen.dart';
import 'server_screens.dart';
import 'settings_screen.dart';
import 'web_panel_screen.dart';

/// Everything that is not on the other tabs: panel settings, security,
/// groups, hosts, nodes, maintenance and the app's own settings.
class MoreTab extends StatelessWidget {
  const MoreTab({super.key, required this.api, required this.panel, required this.onSwitch});

  final PanelApi api;
  final PanelConfig panel;
  final VoidCallback onSwitch;

  void _open(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  Future<void> _restartPanel(BuildContext context) async {
    final s = S.of(context);
    if (!await confirmDialog(context,
            title: s.t('restart_panel_q'),
            message: s.t('restart_panel_msg'),
            action: s.t('restart_panel')) ||
        !context.mounted) {
      return;
    }
    await runBusy(context, api.restartPanel);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final full = api.hasPanelSettings;
    final v3 = api.isV3;
    return ListView(
      padding: pagePad(context),
      children: [
        PageHeader(title: s.p('More', 'بیشتر'), subtitle: panel.name),
        if (full) ...[
          SectionTitle(s.p('Panel', 'پنل')),
          MenuRow(
              icon: Icons.settings_outlined,
              title: s.p('Panel settings', 'تنظیمات پنل'),
              subtitle: s.p('Web, subscription, Telegram, email, LDAP…',
                  'وب، اشتراک، تلگرام، ایمیل، LDAP…'),
              onTap: () => _open(context, PanelSettingsScreen(api: api))),
          MenuRow(
              icon: Icons.security_rounded,
              title: s.p('Account and security', 'حساب و امنیت'),
              subtitle: v3
                  ? s.p('Login, two-factor sign-in, API tokens', 'ورود، ورود دومرحله‌ای، توکن‌های API')
                  : s.p('Login, two-factor sign-in', 'ورود، ورود دومرحله‌ای'),
              onTap: () => _open(context, AccountScreen(api: api, panel: panel))),
          if (v3) ...[
            MenuRow(
                icon: Icons.folder_outlined,
                title: s.p('Groups', 'گروه‌ها'),
                subtitle: s.p('User groups and their hosts', 'گروه‌های کاربر و هاست‌هایشان'),
                onTap: () => _open(context, GroupsScreen(api: api))),
            MenuRow(
                icon: Icons.dns_rounded,
                title: s.p('Hosts', 'هاست‌ها'),
                subtitle: s.p('Addresses users get in links and subscriptions',
                    'آدرس‌هایی که کاربران در لینک و اشتراک می‌گیرند'),
                onTap: () => _open(context, HostsScreen(api: api))),
            MenuRow(
                icon: Icons.device_hub_rounded,
                title: s.p('Nodes', 'نودها'),
                subtitle: s.p('Other servers run by this panel', 'سرورهای دیگری که این پنل اداره می‌کند'),
                onTap: () => _open(context, NodesScreen(api: api))),
            MenuRow(
                icon: Icons.balance_rounded,
                title: s.p('Subscription balancers', 'بالانسرهای اشتراک'),
                subtitle: s.p('Let the phone app pick the best inbound',
                    'انتخاب بهترین اینباند به عهدهٔ برنامهٔ گوشی'),
                onTap: () => _open(context, SubBalancersScreen(api: api))),
          ],
          SectionTitle(s.p('Maintenance', 'نگهداری')),
          MenuRow(
              icon: Icons.save_outlined,
              title: s.p('Backup and restore', 'پشتیبان و بازگردانی'),
              onTap: () => _open(context, BackupScreen(api: api))),
          MenuRow(
              icon: Icons.article_outlined,
              title: s.p('Logs', 'لاگ‌ها'),
              onTap: () => _open(context, LogsScreen(api: api))),
          MenuRow(
              icon: Icons.system_update_alt_rounded,
              title: s.p('Versions and geo files', 'نسخه‌ها و فایل‌های Geo'),
              onTap: () => _open(context, VersionsScreen(api: api))),
          MenuRow(
              icon: Icons.restart_alt_rounded,
              title: s.t('restart_panel'),
              danger: true,
              trailing: const SizedBox(),
              onTap: () => _restartPanel(context)),
        ],
        SectionTitle(s.p('This app', 'این برنامه')),
        MenuRow(
            icon: Icons.language_rounded,
            title: s.t('web_panel'),
            subtitle: s.p('The panel’s own pages, signed in', 'صفحه‌های خود پنل، واردشده'),
            onTap: () => Navigator.pushReplacement(context, panelRoute(panel, web: true, fade: true))),
        MenuRow(
            icon: Icons.edit_outlined,
            title: s.p('Edit this panel', 'ویرایش این پنل'),
            subtitle: s.p('Address, login, name', 'آدرس، ورود، نام'),
            onTap: () => _open(context, PanelFormScreen(panel: panel))),
        MenuRow(
            icon: Icons.swap_horiz_rounded,
            title: s.t('switch_panel'),
            onTap: onSwitch),
        MenuRow(
            icon: Icons.view_list_rounded,
            title: s.p('All panels', 'همهٔ پنل‌ها'),
            onTap: () => Navigator.of(context).popUntil((r) => r.isFirst)),
        MenuRow(
            icon: Icons.palette_outlined,
            title: s.t('settings'),
            subtitle: s.p('Style, language, updates', 'ظاهر، زبان، به‌روزرسانی'),
            onTap: () => _open(context, const SettingsScreen())),
        if (!full)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              s.p('More tools show up for 3X-UI panels.', 'ابزارهای بیشتر برای پنل‌های 3X-UI نمایش داده می‌شوند.'),
              style: TextStyle(fontSize: 12, color: SoftColors.of(context).muted),
            ),
          ),
      ],
    );
  }
}
