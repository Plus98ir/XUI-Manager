import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/panel_api.dart';
import '../models/models.dart';
import '../l10n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../utils/json.dart';
import '../widgets/form_section.dart';
import '../widgets/glass.dart';
import '../widgets/soft.dart';
import 'json_editor_screen.dart';
import 'xray_common.dart';

/// Every panel setting (/setting/all), grouped like the panel's own
/// settings page, with search. Saved back in one call like the panel does.
class PanelSettingsScreen extends StatefulWidget {
  const PanelSettingsScreen({super.key, required this.api});

  final PanelApi api;

  @override
  State<PanelSettingsScreen> createState() => _PanelSettingsScreenState();
}

class _Group {
  const _Group(this.id, this.icon, this.match);
  final String id;
  final IconData icon;
  final bool Function(String key) match;
}

// Match order: first match wins.
final _groups = <_Group>[
  _Group('grp_happ', Icons.phone_iphone, (k) => k.startsWith('subHapp') || k == 'happLinkEnable'),
  _Group('grp_incy', Icons.phone_android_rounded, (k) => k.startsWith('subIncy')),
  _Group('grp_sub_json', Icons.data_object, (k) => k.startsWith('subJson')),
  _Group('grp_sub_clash', Icons.alt_route, (k) => k.startsWith('subClash')),
  _Group('grp_sub', Icons.link, (k) => k.startsWith('sub')),
  _Group('grp_telegram', Icons.telegram, (k) => k.startsWith('tg')),
  _Group('grp_discord', Icons.forum_outlined, (k) => k.startsWith('discord')),
  _Group('grp_wechat', Icons.chat_outlined, (k) => k.startsWith('wechat')),
  _Group('grp_email', Icons.mail_outline, (k) => k.startsWith('smtp')),
  _Group('grp_ldap', Icons.account_tree_outlined, (k) => k.startsWith('ldap')),
  _Group('grp_security', Icons.security, (k) => k.startsWith('twoFactor')),
  _Group('grp_panel', Icons.dashboard_customize_outlined, (k) => true),
];

// Display order: the main panel group first.
List<_Group> get _displayOrder => [
      _groups.last,
      ..._groups.where((g) => g.id == 'grp_security'),
      ..._groups.where((g) => g.id == 'grp_sub'),
      ..._groups.where((g) => !{'grp_panel', 'grp_security', 'grp_sub'}.contains(g.id)),
    ];

// Secrets come back blank; leaving them blank keeps the stored value.
const _secrets = {
  'tgBotToken',
  'smtpPassword',
  'discordBotToken',
  'ldapPassword',
  'twoFactorToken',
  'wechatToken',
  'wechatWebhookURL',
};

// Stored secrets that the panel can be told to clear (blank alone keeps them).
const _clearable = {
  'tgBotToken',
  'smtpPassword',
  'discordBotToken',
  'ldapPassword',
  'wechatToken',
  'wechatWebhookURL',
};

const _langs = [
  'en-US', 'fa-IR', 'ar-EG', 'zh-CN', 'zh-TW', 'ja-JP', 'ru-RU', 'vi-VN', //
  'es-ES', 'id-ID', 'uk-UA', 'tr-TR', 'pt-BR', 'sk-SK',
];

/// Settings that take one of a few values: key -> values ('' = default).
const _choices = <String, List<String>>{
  'subHappSubInfoColor': ['', 'blue', 'green', 'red'],
  'subHappTunMode': ['', 'system', 'gvisor'],
  'subHappTunType': ['', 'singbox', 'tun2proxy', 'default', 'xray'],
  'subHappPingType': ['', 'proxy', 'proxy-head', 'tcp', 'icmp'],
  'subHappLocalProxyAuth': ['', 'auto', 'disable'],
  'subHappAutoConnectType': ['', 'lowestdelay', 'lastused', 'random'],
  'subHappPerAppMode': ['', 'off', 'on', 'bypass'],
  'subIncySortOrder': ['', 'none', 'ping', 'name'],
  'subIncyPerAppMode': ['', 'proxy', 'bypass'],
  'subIncyFragmentPackets': ['', 'tlshello', '1-3', '1', 'all'],
  'subIncyNoisesType': ['', 'rand', 'str', 'hex'],
  'networkTrafficMode': ['legacy', 'auto', 'manual'],
  'smtpEncryptionType': ['none', 'starttls', 'tls'],
  'wechatMode': ['wecom', 'webhook'],
  'subHostSortMode': ['inbound-first', 'hosts-first'],
  'inboundListOrder': ['id', 'remark', 'port', 'protocol', 'subSortIndex'],
  'datepicker': ['gregorian', 'jalalian'],
  'tgLang': _langs,
  'wechatLang': _langs,
};

/// Incy on/off settings are text: '' (app default), '1' or '0'.
bool _incySwitch(String k, Object? v) =>
    v is String && k.startsWith('subIncy') && RegExp(r'(Enable|Enabled|Detect|HideCheck)$').hasMatch(k);
// Changing these needs the current 2FA code, so they are shown read-only.
const _readOnly = {'twoFactorEnable', 'twoFactorToken'};

bool _multiline(String k) => RegExp(
        r'(Rules|Template|Announce|Dns|Mux|Observatory|FinalMask|List|Routes|CIDRs|Allowlist|Events|Candidates|TruthyValues|InboundTags|Regex)$')
    .hasMatch(k);

/// "tgBotChatId" -> "Tg Bot Chat Id".
String _humanize(String key) {
  final words = key
      .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(RegExp(r'([A-Z]+)([A-Z][a-z])'), (m) => '${m[1]} ${m[2]}');
  return words.isEmpty ? key : words[0].toUpperCase() + words.substring(1);
}

class _PanelSettingsScreenState extends State<PanelSettingsScreen> {
  Map<String, dynamic>? _settings;
  Object? _error;
  bool _saving = false;
  bool _dirty = false;
  String _q = '';
  int _rev = 0;
  final Set<String> _clears = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final m = await widget.api.panelSettings();
      if (mounted) {
        setState(() {
          _settings = m;
          _dirty = false;
          _rev++;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _set(String k, dynamic v) {
    _settings![k] = v;
    if (!_dirty) setState(() => _dirty = true);
  }

  Future<void> _save() async {
    final s = S.of(context);
    setState(() => _saving = true);
    try {
      final body = Map<String, dynamic>.from(_settings!)
        ..removeWhere((k, _) => k.startsWith('has'));
      for (final k in _clears) {
        body[k] = '';
        body['clear${k[0].toUpperCase()}${k.substring(1)}'] = true;
      }
      await widget.api.savePanelSettings(body);
      if (!mounted) return;
      showSnack(context, s.t('settings_saved'));
      _clears.clear();
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _restartPanel() async {
    final s = S.of(context);
    final ok = await confirmDialog(context,
        title: s.t('restart_panel_q'), message: s.t('restart_panel_msg'), action: s.t('restart_panel'));
    if (!ok) return;
    try {
      await widget.api.restartPanel();
      if (mounted) showSnack(context, s.t('done'));
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  String _label(S s, String key) {
    final t = s.t('set_$key');
    return t == 'set_$key' ? _humanize(key) : t;
  }

  Widget _keyText(String key) => Directionality(
        textDirection: TextDirection.ltr,
        child: Text(key,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: SoftColors.of(context).muted)),
      );

  Widget _field(S s, String key, dynamic value) {
    final label = _label(s, key);
    final readOnly = _readOnly.contains(key);
    if (value is bool) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: Theme.of(context).inputDecorationTheme.fillColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
                color: Theme.of(context).inputDecorationTheme.enabledBorder!.borderSide.color),
          ),
          child: SwitchListTile(
            contentPadding: const EdgeInsetsDirectional.only(start: 14, end: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            subtitle: _keyText(key),
            value: value,
            onChanged: readOnly ? null : (v) => setState(() => _set(key, v)),
          ),
        ),
      );
    }
    final choices = _choices[key] ?? (_incySwitch(key, value) ? const ['', '1', '0'] : null);
    if (choices != null) {
      final opts = [...choices, if (!choices.contains('${value ?? ''}')) '${value ?? ''}'];
      String name(String o) => switch (o) {
            '' => s.p('Default', 'پیش‌فرض'),
            '1' when _incySwitch(key, value) => s.p('On', 'روشن'),
            '0' when _incySwitch(key, value) => s.p('Off', 'خاموش'),
            'jalalian' => s.p('Solar (Jalali)', 'شمسی'),
            'gregorian' => s.p('Gregorian', 'میلادی'),
            _ => o,
          };
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: DropdownButtonFormField<String>(
          key: ValueKey('$key#$_rev'),
          initialValue: '${value ?? ''}',
          isExpanded: true,
          decoration: InputDecoration(isDense: true, labelText: label, helperText: key),
          items: [
            for (final o in opts)
              DropdownMenuItem(
                  value: o, child: Text(name(o), maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => _set(key, v ?? ''),
        ),
      );
    }
    final isInt = value is int;
    final secret = _secrets.contains(key);
    final hasSecret = _settings!['has${key[0].toUpperCase()}${key.substring(1)}'] == true;
    // Label sits above a clearly framed box, so empty fields still look
    // like something to fill in.
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(label,
                      maxLines: 2,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                ),
                const SizedBox(width: 8),
                Flexible(child: _keyText(key)),
              ],
            ),
          ),
          TextFormField(
            key: ValueKey('$key#$_rev'),
            initialValue: value?.toString() ?? '',
            enabled: !readOnly,
            obscureText: secret,
            textDirection: TextDirection.ltr,
            autocorrect: false,
            keyboardType: isInt ? TextInputType.number : null,
            inputFormatters: isInt ? [FilteringTextInputFormatter.allow(RegExp(r'[-0-9]'))] : null,
            maxLines: secret ? 1 : (_multiline(key) ? 4 : 1),
            minLines: 1,
            decoration: InputDecoration(
              isDense: true,
              hintText: _clears.contains(key)
                  ? s.p('Will be removed on save', 'با ذخیره پاک می‌شود')
                  : secret && hasSecret
                      ? s.t('secret_keep')
                      : s.t('field_empty'),
              suffixIcon: secret && hasSecret && _clearable.contains(key)
                  ? IconButton(
                      tooltip: s.p('Remove the stored value', 'پاک کردن مقدار ذخیره‌شده'),
                      icon: Icon(_clears.contains(key)
                          ? Icons.undo_rounded
                          : Icons.delete_outline_rounded),
                      onPressed: () => setState(() {
                        if (!_clears.remove(key)) _clears.add(key);
                        _dirty = true;
                      }),
                    )
                  : null,
            ),
            onChanged: (v) {
              _clears.remove(key);
              _set(key, isInt ? (int.tryParse(v) ?? 0) : v);
            },
          ),
        ],
      ),
    );
  }

  /// Test buttons of a group; they use the saved settings.
  List<Widget> _tests(S s, String group) {
    if (!widget.api.isV3) return const [];
    final tests = switch (group) {
      'grp_telegram' => [
          ('testTgBot', s.p('Send a test message', 'ارسال پیام آزمایشی')),
          ('tgBotCapabilities', s.p('Check the bot', 'بررسی ربات')),
        ],
      'grp_email' => [('testSmtp', s.p('Test the mail server', 'تست سرور ایمیل'))],
      'grp_discord' => [('testDiscord', s.p('Send a test message', 'ارسال پیام آزمایشی'))],
      'grp_wechat' => [('testWechat', s.p('Send a test message', 'ارسال پیام آزمایشی'))],
      _ => const <(String, String)>[],
    };
    return [
      for (final (path, label) in tests)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: OutlinedButton.icon(
            icon: const Icon(Icons.science_outlined, size: 18),
            label: Text(label),
            onPressed: () => _test(path),
          ),
        ),
    ];
  }

  Future<void> _test(String path) async {
    final s = S.of(context);
    if (_dirty) {
      showSnack(context, s.p('Save first: the test uses the saved settings.',
          'اول ذخیره کنید: تست از تنظیمات ذخیره‌شده استفاده می‌کند.'));
      return;
    }
    Object? res;
    if (!await runBusy(context, () async => res = await widget.api.post('/panel/api/setting/$path'),
            done: s.p('Test passed.', 'تست موفق بود.')) ||
        !mounted) {
      return;
    }
    final m = asMap(res);
    if (path == 'tgBotCapabilities' && m.isNotEmpty) {
      await showActions(context, s.p('Bot', 'ربات'), [
        for (final e in m.entries) Act(Icons.info_outline_rounded, '${e.key}: ${e.value}', () {}),
      ]);
    }
  }

  bool _loadingXray = false;

  Future<void> _openXray() async {
    final s = S.of(context);
    setState(() => _loadingXray = true);
    try {
      final json = await widget.api.xrayConfig();
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => JsonEditorScreen(
            title: s.t('xray_config'),
            initial: json,
            help: s.t('xray_config_help'),
            onSave: widget.api.saveXrayConfig,
          ),
        ),
      );
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loadingXray = false);
    }
  }

  Widget _actions(S s) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SizedBox(
          height: 104,
          child: Row(
            children: [
              Expanded(
                child: ActionTile(
                  icon: Icons.data_object_rounded,
                  label: s.t('xray_config'),
                  caption: 'JSON',
                  busy: _loadingXray,
                  onTap: _openXray,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ActionTile(
                  icon: Icons.restart_alt_rounded,
                  label: s.t('restart_xray'),
                  caption: 'Xray',
                  onTap: () => restartXray(context, widget.api),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ActionTile(
                  icon: Icons.power_settings_new_rounded,
                  color: badColor,
                  label: s.t('restart_panel'),
                  caption: widget.api.config.type.shortLabel,
                  onTap: _restartPanel,
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final st = _settings;
    Widget body;
    if (st == null) {
      body = _error != null
          ? ErrorView(message: '$_error', onRetry: _load)
          : const Center(child: CircularProgressIndicator());
    } else {
      final grouped = <String, List<String>>{};
      for (final k in st.keys) {
        if (k.startsWith('has')) continue;
        final v = st[k];
        if (v is! bool && v is! num && v is! String && v != null) continue;
        if (_q.isNotEmpty &&
            !k.toLowerCase().contains(_q) &&
            !_label(s, k).toLowerCase().contains(_q)) {
          continue;
        }
        final g = _groups.firstWhere((g) => g.match(k));
        grouped.putIfAbsent(g.id, () => []).add(k);
      }
      final list = ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _actions(s),
          const SizedBox(height: 12),
          TextField(
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search),
              hintText: s.t('search_settings'),
            ),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
          for (final g in _displayOrder)
            if (grouped[g.id] != null)
              FormSection(
                key: ValueKey('${g.id}#${_q.isNotEmpty}'),
                title: s.t(g.id),
                badge: '${grouped[g.id]!.length}',
                icon: g.icon,
                id: g.id,
                children: [
                  if (g.id == 'grp_security')
                    Note(s.p('Two-factor sign-in is turned on and off in More › Account and security.',
                        'ورود دومرحله‌ای از «بیشتر › حساب و امنیت» روشن و خاموش می‌شود.')),
                  for (final k in grouped[g.id]!) _field(s, k, st[k]),
                  ..._tests(s, g.id),
                ],
              ),
        ],
      );
      // While searching every matching group is open; otherwise one at a time.
      body = FormAccordion(expandAll: _q.isNotEmpty, child: list);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('panel_settings')),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) => v == 'restart' ? _restartPanel() : _load(),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'reload', child: Text(s.t('refresh'))),
              PopupMenuItem(value: 'restart', child: Text(s.t('restart_panel'))),
            ],
          ),
        ],
      ),
      body: body,
      bottomNavigationBar: st == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: _saving || !_dirty ? null : _save,
                  icon: _saving
                      ? const SizedBox.square(
                          dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.check),
                  label: Text(s.t('save')),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                ),
              ),
            ),
    );
  }
}
