import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/panel_api.dart';
import '../l10n.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../utils/random.dart';
import '../widgets/common.dart';
import '../widgets/form_section.dart';
import '../widgets/inbound_picker.dart';
import '../widgets/map_form.dart';
import 'user_tools.dart' show renewalFields;

const _trafficResets = ['never', 'hourly', 'daily', 'weekly', 'monthly'];
const _flows = ['', 'xtls-rprx-vision', 'xtls-rprx-vision-udp443'];
const _vmessSecurity = ['auto', 'aes-128-gcm', 'chacha20-poly1305', 'none', 'zero'];

/// Create / edit a user with every field the panel's own form offers.
class UserFormScreen extends StatefulWidget {
  const UserFormScreen({super.key, required this.api, this.user, this.template});

  final PanelApi api;
  final PanelUser? user;

  /// New user with the plan of this one (its own name and keys).
  final PanelUser? template;

  @override
  State<UserFormScreen> createState() => _UserFormScreenState();
}

class _UserFormScreenState extends State<UserFormScreen> {
  final _form = GlobalKey<FormState>();
  final _c = <String, TextEditingController>{};
  bool _enabled = true;
  bool _startOnFirstUse = false;
  late final String _initialDays;
  late final bool _initialStart;
  Set<int> _inboundIds = {};
  Set<String> _protocols = {};
  String _flow = '';
  String _vmessSec = 'auto';
  String _trafficReset = 'never';
  List<InboundInfo>? _inbounds;
  List<String> _groups = const [];
  Object? _loadError;
  bool _ready = false;
  bool _saving = false;

  bool get _isEdit => widget.user != null;
  UserFormKind get _kind => widget.api.userFormKind;
  bool get _mz => _kind == UserFormKind.marzban;
  bool get _v3 => _kind == UserFormKind.xuiV3;
  /// The user as the panel has it now (the list may be a few seconds old).
  PanelUser? _fresh;
  Map<String, dynamic> get _raw => (_fresh ?? widget.user)?.raw ?? const {};

  /// Plan fields come from here: the edited user or the one being copied.
  Map<String, dynamic> get _plan => widget.template?.raw ?? _raw;
  String _planInt(String k) => '${asInt(_plan[k]) ?? 0}';
  final _accordion = GlobalKey<FormAccordionState>();

  /// 3.x fields that only some protocols need, edited as a map.
  final FMap _x = {};
  List<(int, int, String)> _hosts = const []; // (id, inbound, name)

  TextEditingController _ctl(String key, [String initial = '']) =>
      _c.putIfAbsent(key, () => TextEditingController(text: initial));

  String _rawStr(String k) => asStr(_raw[k]) ?? '';
  String _rawInt(String k) => '${asInt(_raw[k]) ?? 0}';

  @override
  void initState() {
    super.initState();
    final u = widget.user ?? widget.template;
    _ctl('name', widget.user?.name ?? randomUserName());
    _ctl('gb', u == null ? '0' : bytesToGbText(u.total));
    String days;
    if (u == null) {
      days = '30';
    } else if (u.expiryDaysAfterFirstUse != null) {
      days = '${u.expiryDaysAfterFirstUse}';
      _startOnFirstUse = true;
    } else if (u.expiry == null) {
      days = '0';
    } else {
      final hours = u.expiry!.difference(DateTime.now()).inHours;
      days = hours <= 0 ? '0' : '${(hours / 24).ceil()}';
    }
    _ctl('days', days);
    _initialDays = days;
    _initialStart = _startOnFirstUse;
    _ctl('limitIp', '${u?.limitIp ?? 0}');
    _ctl('note', u?.note ?? '');
    _enabled = u?.enabled ?? true;
    _load();
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Detects the panel kind, then fills panel-specific fields.
  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      await widget.api.prepare();
      final edited = widget.user;
      if (edited != null) {
        try {
          _fresh = await widget.api.refreshUser(edited);
        } catch (_) {
          // Fall back to the list's copy.
        }
      }
      List<InboundInfo> list = [];
      if (!_isEdit || _v3) {
        list = await widget.api.inbounds();
        if (!_mz) list = list.where(widget.api.acceptsClients).toList();
      }
      var groups = const <String>[];
      if (_v3) {
        try {
          groups = await widget.api.groups();
        } catch (_) {
          // The group field still accepts free text.
        }
      }
      var hosts = const <(int, int, String)>[];
      if (_v3 && widget.api.isV3) {
        try {
          hosts = [
            for (final h in asList(await widget.api.get('/panel/api/hosts/raw')).map(asMap))
              (
                asInt(h['id']) ?? 0,
                asInt(h['inboundId']) ?? 0,
                [h['remark'], h['address']].where((e) => '${e ?? ''}'.isNotEmpty).join(' · ')
              ),
          ];
        } catch (_) {
          // Host rules are optional.
        }
      }
      if (!mounted) return;
      final u = widget.user;
      setState(() {
        _hosts = hosts;
        final ips = _raw['allowedIPs'];
        _x
          ..clear()
          ..addAll({
            for (final k in const [
              'auth', 'privateKey', 'publicKey', 'preSharedKey', 'forwardedPorts', 'secret', 'adTag', //
            ])
              k: _rawStr(k),
            if (u == null) 'auth': randomString(16),
            'allowedIPs': ips is List ? ips.join(', ') : _rawStr('allowedIPs'),
            'keepAlive': _rawStr('keepAlive'),
            'wgDeviceLimit': asInt(_raw['wgDeviceLimit']) ?? 0,
            'resetWeekday': asInt(_plan['resetWeekday']) ?? 0,
            'reverseTag': asStr(asMap(_raw['reverse'])['tag']) ?? '',
            'clientHostRuleIds': [...asList(_raw['clientHostRuleIds'])],
          });
        _inbounds = list;
        _groups = groups;
        if ((u ?? widget.template) != null && _v3) {
          _inboundIds = asList(_plan['inboundIds']).map(asInt).whereType<int>().toSet();
        } else if (_inboundIds.isEmpty && list.isNotEmpty && !_mz) {
          _inboundIds = {list.first.id!};
        }
        if (_mz && !_isEdit) _protocols = list.map((e) => e.protocol).toSet();
        // Credentials / extras: prefilled from the user or freshly generated.
        _ctl('uuid', u != null ? (_rawStr('uuid').isNotEmpty ? _rawStr('uuid') : _rawStr('id')) : uuidV4());
        _ctl('password', u != null ? _rawStr('password') : randomString(16));
        _ctl('subId', u != null ? _rawStr('subId') : randomString(16));
        _ctl('limitHwid', _planInt('limitHwid'));
        _ctl('tgId', u != null ? _rawInt('tgId') : '0');
        _ctl('group', asStr(_plan['group']) ?? '');
        _ctl('reset', _planInt('reset'));
        _ctl('resetDay', _planInt('resetDay'));
        _ctl('resetMax', _planInt('resetMax'));
        _ctl('trafficResetDay', (asInt(_plan['trafficResetDay']) ?? 0) > 0 ? _planInt('trafficResetDay') : '1');
        _flow = _flows.contains('${_plan['flow']}') ? '${_plan['flow']}' : '';
        _vmessSec = _vmessSecurity.contains(_rawStr('security')) ? _rawStr('security') : 'auto';
        _trafficReset =
            _trafficResets.contains('${_plan['trafficReset']}') ? '${_plan['trafficReset']}' : 'never';
        _ready = true;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  Set<String> get _selectedProtocols {
    if (_isEdit && !_v3) return {widget.user?.protocol ?? ''};
    final list = _inbounds ?? const [];
    return list.where((i) => _inboundIds.contains(i.id)).map((i) => i.protocol).toSet();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final days = int.tryParse(_ctl('days').text) ?? 0;
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(Duration(days: days > 0 ? days : 30)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 3650)),
    );
    if (picked == null) return;
    final end = DateTime(picked.year, picked.month, picked.day, 23, 59);
    setState(() {
      _startOnFirstUse = false;
      _ctl('days').text = '${(end.difference(now).inHours / 24).ceil()}';
    });
  }

  int _int(String k) => int.tryParse(_ctl(k).text.trim()) ?? 0;

  Future<void> _save() async {
    final s = S.of(context);
    if (!_form.currentState!.validate()) {
      // Closed sections hide their errors; the required ones are in Basic.
      _accordion.currentState?.open(s.t('section_basic'));
      showSnack(context, s.t('form_has_errors'), error: true);
      return;
    }
    if (!_mz && (!_isEdit || _v3) && _inboundIds.isEmpty) {
      showSnack(context, s.t('select_inbounds'), error: true);
      return;
    }
    if (!_isEdit && _mz && _protocols.isEmpty) {
      showSnack(context, s.t('select_protocol'), error: true);
      return;
    }
    final u = widget.user;
    final gb = double.tryParse(_ctl('gb').text.trim()) ?? 0;
    final days = _int('days');
    DateTime? expiry;
    int? afterFirstUse;
    final expiryChanged = _ctl('days').text.trim() != _initialDays || _startOnFirstUse != _initialStart;
    if (u != null && !expiryChanged) {
      expiry = u.expiry;
      afterFirstUse = u.expiryDaysAfterFirstUse;
    } else if (days > 0) {
      if (_startOnFirstUse) {
        afterFirstUse = days;
      } else {
        expiry = DateTime.now().add(Duration(days: days));
      }
    }
    final protos = _selectedProtocols;
    final extra = <String, dynamic>{};
    if (!_mz) {
      extra['subId'] = _ctl('subId').text.trim();
      extra['reset'] = _int('reset');
      if (protos.contains('vless') || protos.contains('vmess') || _v3) {
        extra['uuid'] = _ctl('uuid').text.trim();
      }
      if (protos.contains('trojan') || protos.contains('shadowsocks') || _v3) {
        extra['password'] = _ctl('password').text.trim();
      }
      // Empty flow on create lets the panel inherit the inbound's flow.
      if (protos.contains('vless') && (_flow.isNotEmpty || _isEdit)) extra['flow'] = _flow;
      if (protos.contains('vmess')) extra['security'] = _vmessSec;
      if (_v3) {
        extra.addAll({
          'limitHwid': _int('limitHwid'),
          'tgId': _int('tgId'),
          'group': _ctl('group').text.trim(),
          'resetDay': _int('resetDay'),
          'resetMax': _int('resetMax'),
          'trafficReset': _trafficReset,
          'trafficResetDay': _int('trafficResetDay') == 0 ? 1 : _int('trafficResetDay'),
          'resetWeekday': asInt(_x['resetWeekday']) ?? 0,
          'clientHostRuleIds': [...asList(_x['clientHostRuleIds'])],
        });
        // Only what this user's protocols use: the panel makes the rest.
        void put(String k, [Object? v]) {
          final value = v ?? '${_x[k] ?? ''}'.trim();
          if (value != '' || (_rawStr(k).isNotEmpty && _isEdit)) extra[k] = value;
        }

        if (protos.contains('hysteria') || protos.contains('tuic')) put('auth');
        if (protos.contains('vless')) {
          final tag = '${_x['reverseTag'] ?? ''}'.trim();
          if (tag.isNotEmpty) {
            extra['reverse'] = {...asMap(_raw['reverse']), 'tag': tag};
          } else if (_isEdit) {
            extra['reverse'] = null;
          }
        }
        if (_tunnel(protos)) {
          for (final k in const ['privateKey', 'publicKey', 'preSharedKey']) {
            put(k);
          }
          final ips = '${_x['allowedIPs'] ?? ''}'
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
          if (ips.isNotEmpty) extra['allowedIPs'] = ips;
          final ka = '${_x['keepAlive'] ?? ''}'.trim();
          if (ka.isNotEmpty) extra['keepAlive'] = int.tryParse(ka) ?? ka;
          extra['wgDeviceLimit'] = asInt(_x['wgDeviceLimit']) ?? 0;
          if (protos.contains('amneziawg')) put('forwardedPorts');
        }
        if (protos.contains('mtproto')) {
          put('secret');
          put('adTag');
        }
      }
    }
    final draft = UserDraft(
      name: _ctl('name').text.trim(),
      totalBytes: (gb * 1073741824).round(),
      expiry: expiry,
      expiryDaysAfterFirstUse: afterFirstUse,
      enabled: _enabled,
      limitIp: _int('limitIp'),
      note: _ctl('note').text.trim(),
      inboundId: _inboundIds.isEmpty ? null : _inboundIds.first,
      inboundIds: _v3 ? _inboundIds : const {},
      protocols: _protocols,
      flow: _flow,
      extra: extra,
    );
    setState(() => _saving = true);
    try {
      if (u != null) {
        await widget.api.updateUser(u, draft);
      } else {
        await widget.api.createUser(draft);
      }
      if (!mounted) return;
      showSnack(context, s.t('done'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static bool _tunnel(Set<String> p) =>
      p.contains('wireguard') || p.contains('amneziawg') || p.contains('masque');

  /// Fields of [_x] for the picked protocols.
  List<FF> _protocolFields(Set<String> p) {
    Future<String?> key(BuildContext _, FMap __) async => randomWireguardKey();
    return [
      if (p.contains('hysteria') || p.contains('tuic'))
        FF('auth', 'Hysteria / TUIC password', 'رمز Hysteria / TUIC',
            suffix: (Icons.autorenew_rounded, (_, __) async => randomString(16))),
      if (_tunnel(p)) ...[
        const FF('note', 'Leave a key empty and the panel makes it.',
            'کلید را خالی بگذارید تا پنل خودش بسازد.',
            kind: FK.note),
        FF('privateKey', 'Private key', 'کلید خصوصی',
            suffix: (Icons.autorenew_rounded, key),
            onChanged: (m) => m['publicKey'] = ''),
        const FF('publicKey', 'Public key', 'کلید عمومی'),
        const FF('preSharedKey', 'Pre-shared key', 'کلید مشترک'),
        const FF('allowedIPs', 'Addresses (Allowed IPs)', 'آدرس‌ها (Allowed IPs)',
            hint: '10.0.0.2/32'),
        const FF('keepAlive', 'Keep alive (seconds)', 'Keep alive (ثانیه)', hint: '25'),
        const FF('wgDeviceLimit', 'WireGuard device limit', 'سقف دستگاه WireGuard',
            kind: FK.number, help: ('0 = unlimited', '۰ = نامحدود')),
        if (p.contains('amneziawg'))
          const FF('forwardedPorts', 'Forwarded ports', 'پورت‌های هدایت‌شده',
              hint: '80,443,8000-8100'),
      ],
      if (p.contains('mtproto')) ...const [
        FF('secret', 'MTProto secret', 'سکرت MTProto',
            help: ('Empty = made by the panel', 'خالی = پنل می‌سازد')),
        FF('adTag', 'MTProto ad tag', 'تگ تبلیغ MTProto'),
      ],
      if (p.contains('vless'))
        const FF('reverseTag', 'Reverse proxy tag', 'تگ پراکسی معکوس'),
    ];
  }

  // ------------------------------------------------------------------ widgets

  Widget _num(String key, String label, {String? helper, String? suffix, bool decimal = false}) =>
      TextFormField(
        controller: _ctl(key),
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(decimal ? r'[0-9.]' : r'[0-9]'))
        ],
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 2,
          suffixText: suffix,
        ),
      );

  Widget _text(String key, String label,
          {IconData? icon, VoidCallback? regen, bool ltr = true, int maxLines = 1}) =>
      TextFormField(
        controller: _ctl(key),
        textDirection: ltr ? TextDirection.ltr : null,
        autocorrect: false,
        maxLines: maxLines,
        minLines: 1,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: icon == null ? null : Icon(icon),
          suffixIcon: regen == null
              ? null
              : IconButton(
                  tooltip: S.of(context).t('generate'),
                  icon: const Icon(Icons.autorenew_rounded),
                  onPressed: regen,
                ),
        ),
      );

  /// Free-text group with a picker of the panel's existing groups.
  Widget _groupField(S s) => TextFormField(
        controller: _ctl('group'),
        autocorrect: false,
        decoration: InputDecoration(
          labelText: s.t('group'),
          prefixIcon: const Icon(Icons.folder_outlined),
          suffixIcon: _groups.isEmpty
              ? null
              : PopupMenuButton<String>(
                  tooltip: s.t('choose_group'),
                  icon: const Icon(Icons.arrow_drop_down_rounded),
                  onSelected: (g) => setState(() => _ctl('group').text = g),
                  itemBuilder: (_) => [
                    for (final g in _groups) PopupMenuItem(value: g, child: Text(g)),
                  ],
                ),
        ),
      );

  Widget _dropdown<T>(String label, T value, List<T> items, String Function(T) text,
          ValueChanged<T> onChanged) =>
      DropdownButtonFormField<T>(
        key: ValueKey('$label$value'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final i in items)
            DropdownMenuItem(
                value: i, child: Text(text(i), maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) {
          if (v != null) setState(() => onChanged(v));
        },
      );

  Widget _pair(Widget a, Widget b) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)],
      );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    Widget body;
    if (_loadError != null) {
      body = ErrorView(message: '$_loadError', onRetry: _load);
    } else if (!_ready) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = Form(key: _form, child: _fields(s));
    }
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? s.t('edit_user') : s.t('add_user'))),
      body: body,
      bottomNavigationBar: !_ready
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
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

  Widget _fields(S s) {
    final protos = _selectedProtocols;
    final showInbounds = !_mz && (!_isEdit || _v3);
    const gap = SizedBox(height: 14);
    return FormAccordion(
      key: _accordion,
      child: _fieldList(s, protos, showInbounds, gap),
    );
  }

  Widget _fieldList(S s, Set<String> protos, bool showInbounds, SizedBox gap) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        FormSection(
          title: s.t('section_basic'),
          icon: Icons.person_outline,
          children: [
            if (showInbounds) ...[
              if ((_inbounds ?? const []).isEmpty)
                Text(s.t('no_inbounds'))
              else
                InboundPickerField(
                  inbounds: _inbounds!,
                  selected: _inboundIds,
                  multi: _v3,
                  onChanged: (v) => setState(() => _inboundIds = v),
                ),
              gap,
            ],
            if (_mz && !_isEdit) ...[
              _MarzbanProtocols(
                all: (_inbounds ?? const []).map((e) => e.protocol).toSet(),
                selected: _protocols,
                onChanged: (v) => setState(() => _protocols = v),
              ),
              if (_protocols.contains('vless')) ...[
                gap,
                _dropdown<String>(s.t('flow'), _flow, _flows,
                    (f) => f.isEmpty ? s.t('flow_none') : f, (v) => _flow = v),
              ],
              gap,
            ],
            TextFormField(
              controller: _ctl('name'),
              enabled: !(_isEdit && _mz),
              textDirection: TextDirection.ltr,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: _mz ? s.t('username') : s.t('user_name'),
                helperText: _mz ? s.t('username_rule') : null,
                prefixIcon: const Icon(Icons.badge_outlined),
                suffixIcon: _isEdit
                    ? null
                    : IconButton(
                        tooltip: s.t('generate'),
                        icon: const Icon(Icons.casino_outlined),
                        onPressed: () => _ctl('name').text = randomUserName(),
                      ),
              ),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return s.t('required');
                if (_mz && !RegExp(r'^[a-z0-9_]{3,32}$').hasMatch(t)) return s.t('username_rule');
                return null;
              },
            ),
            gap,
            _pair(
              _num('gb', s.t('data_limit_gb'),
                  helper: s.t('zero_unlimited'), suffix: 'GB', decimal: true),
              TextFormField(
                controller: _ctl('days'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: s.t('duration_days'),
                  helperText: s.t('zero_unlimited'),
                  suffixIcon: IconButton(
                    tooltip: s.t('pick_date'),
                    icon: const Icon(Icons.event_outlined),
                    onPressed: _pickDate,
                  ),
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.t('start_on_first_use')),
              subtitle: Text(s.t('start_on_first_use_help')),
              value: _startOnFirstUse,
              onChanged: (v) => setState(() => _startOnFirstUse = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.t('enabled')),
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
          ],
        ),
        if (!_mz) ...[
          FormSection(
            title: s.t('section_limits'),
            icon: Icons.devices_outlined,
            children: [
              if (_v3)
                _pair(_num('limitIp', s.t('ip_limit'), helper: s.t('zero_unlimited')),
                    _num('limitHwid', s.t('hwid_limit'), helper: s.t('zero_unlimited')))
              else
                _num('limitIp', s.t('ip_limit'), helper: s.t('zero_unlimited')),
            ],
          ),
          FormSection(
            title: s.t('section_renew'),
            icon: Icons.autorenew_rounded,
            initiallyExpanded: _isEdit && (asInt(_raw['reset']) ?? 0) > 0,
            children: [
              _num('reset', s.t('renew_days'), helper: s.t('renew_days_help')),
              if (_v3) ...[
                gap,
                MapFields(map: _x, fields: [renewalFields[2]]),
                gap,
                _pair(_num('resetDay', s.t('renew_on_day'), helper: '0-31'),
                    _num('resetMax', s.t('renew_max'), helper: s.t('zero_unlimited'))),
                gap,
                _dropdown<String>(s.t('traffic_reset'), _trafficReset, _trafficResets,
                    (r) => s.t('reset_$r'), (v) => _trafficReset = v),
                if (_trafficReset == 'monthly') ...[
                  gap,
                  _num('trafficResetDay', s.t('traffic_reset_day'), helper: '1-31'),
                ],
              ],
            ],
          ),
        ],
        FormSection(
          title: s.t('section_more'),
          icon: Icons.notes_outlined,
          initiallyExpanded: (widget.user?.note ?? '').isNotEmpty,
          children: [
            _text('note', s.t('note'), icon: Icons.notes_outlined, ltr: false, maxLines: 3),
            if (_v3) ...[
              gap,
              _groupField(s),
              gap,
              _num('tgId', s.t('telegram_id')),
              if (_hosts.any((h) => _inboundIds.contains(h.$2))) ...[
                gap,
                MapFields(
                  key: ValueKey('hosts${_inboundIds.length}'),
                  map: _x,
                  fields: [
                    FF('clientHostRuleIds', 'Only these hosts', 'فقط این هاست‌ها',
                        kind: FK.multi,
                        options: [
                          for (final h in _hosts)
                            if (_inboundIds.contains(h.$2)) h.$1,
                        ],
                        optionLabel: (s, v) =>
                            _hosts.where((h) => h.$1 == v).firstOrNull?.$3 ?? '#$v'),
                  ],
                ),
              ],
            ],
          ],
        ),
        if (!_mz)
          FormSection(
            title: s.t('section_credentials'),
            icon: Icons.key_outlined,
            children: [
              if (protos.contains('vless') || protos.contains('vmess') || _v3) ...[
                _text('uuid', 'UUID', regen: () => setState(() => _ctl('uuid').text = uuidV4())),
                gap,
              ],
              if (protos.contains('trojan') || protos.contains('shadowsocks') || _v3) ...[
                _text('password', s.t('password'),
                    regen: () => setState(() => _ctl('password').text = randomString(16))),
                gap,
              ],
              _text('subId', s.t('sub_id'),
                  regen: () => setState(() => _ctl('subId').text = randomString(16))),
              if (protos.contains('vless')) ...[
                gap,
                _dropdown<String>(s.t('flow'), _flow, _flows,
                    (f) => f.isEmpty ? s.t('flow_none') : f, (v) => _flow = v),
              ],
              if (protos.contains('vmess')) ...[
                gap,
                _dropdown<String>(s.t('vmess_security'), _vmessSec, _vmessSecurity, (v) => v,
                    (v) => _vmessSec = v),
              ],
              if (_v3 && _protocolFields(protos).isNotEmpty) ...[
                gap,
                MapFields(
                    key: ValueKey(protos.join()), map: _x, fields: _protocolFields(protos)),
              ],
            ],
          ),
      ],
    );
  }
}

class _MarzbanProtocols extends StatelessWidget {
  const _MarzbanProtocols({required this.all, required this.selected, required this.onChanged});

  final Set<String> all;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final list = all.toList()..sort();
    if (list.isEmpty) return Text(s.t('no_inbounds'));
    return InputDecorator(
      decoration: InputDecoration(labelText: s.t('protocols')),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final p in list)
            FilterChip(
              label: Text(p.toUpperCase()),
              selected: selected.contains(p),
              selectedColor: brandGreen.withValues(alpha: 0.25),
              onSelected: (v) => onChanged({...selected}..let(v, p)),
            ),
        ],
      ),
    );
  }
}

extension on Set<String> {
  Set<String> let(bool add, String p) {
    add ? this.add(p) : remove(p);
    return this;
  }
}
