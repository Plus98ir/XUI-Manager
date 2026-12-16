import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/http.dart';
import '../api/panel_api.dart';
import '../l10n.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/inbound_defaults.dart';
import '../utils/json.dart';
import '../utils/random.dart';
import '../widgets/common.dart';
import '../widgets/form_section.dart';
import '../widgets/glass.dart';
import 'json_editor_screen.dart';

/// Add or edit an inbound: basics, protocol, transport, security, sniffing,
/// plus a raw JSON editor for everything else the panel supports.
class InboundFormScreen extends StatefulWidget {
  const InboundFormScreen({super.key, required this.api, this.inboundId});

  final PanelApi api;
  final int? inboundId;

  @override
  State<InboundFormScreen> createState() => _InboundFormScreenState();
}

class _InboundFormScreenState extends State<InboundFormScreen> {
  final _form = GlobalKey<FormState>();
  final _accordion = GlobalKey<FormAccordionState>();
  Map<String, dynamic> _inb = {};
  bool _v3 = false;
  bool _ready = false;
  bool _saving = false;
  bool _genKeys = false;
  Object? _loadError;
  int _rev = 0; // bumps when fields must re-read their initial values
  final _gb = TextEditingController();
  final _days = TextEditingController();
  String _initialDays = '0';

  /// Fallback rows being edited (see [_fallbackFields]).
  List<Map<String, dynamic>> _fallbacks = [];
  bool _fbApi = false;
  List<InboundInfo> _fbChildren = const [];

  bool get _isEdit => widget.inboundId != null;
  Map<String, dynamic> get _stream =>
      (_inb['streamSettings'] ??= <String, dynamic>{}) as Map<String, dynamic>;
  String get _protocol => asStr(_inb['protocol']) ?? 'vless';
  String get _network => asStr(_stream['network']) ?? 'tcp';
  String get _security => asStr(_stream['security']) ?? 'none';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _gb.dispose();
    _days.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      await widget.api.prepare();
      _v3 = widget.api.userFormKind == UserFormKind.xuiV3 || widget.api.v3Protocols;
      final inb = _isEdit
          ? await widget.api.rawInbound(widget.inboundId!)
          : InboundDefaults.newInbound(v3: _v3);
      _fbApi = widget.api.fallbacksApi;
      var fallbacks = <Map<String, dynamic>>[];
      if (_fbApi) {
        try {
          _fbChildren =
              (await widget.api.inbounds()).where((i) => i.id != widget.inboundId).toList();
          if (_isEdit) fallbacks = await widget.api.inboundFallbacks(widget.inboundId!);
        } on NotFoundException {
          _fbApi = false; // early 3.x builds: still settings.fallbacks
        } catch (_) {}
      }
      if (!_fbApi) fallbacks = _settingsFallbacks(inb);
      if (!mounted) return;
      setState(() {
        _inb = _normalize(inb);
        _inb['streamSettings'] = asMap(_inb['streamSettings']);
        _inb['sniffing'] = asMap(_inb['sniffing']);
        _gb.text = bytesToGbText(asInt(_inb['total']) ?? 0);
        final exp = asInt(_inb['expiryTime']) ?? 0;
        final hours = exp > 0
            ? DateTime.fromMillisecondsSinceEpoch(exp).difference(DateTime.now()).inHours
            : 0;
        _days.text = hours > 0 ? '${(hours / 24).ceil()}' : '0';
        _initialDays = _days.text;
        _fallbacks = fallbacks;
        _ready = true;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  static List<Map<String, dynamic>> _settingsFallbacks(Map<String, dynamic> inb) =>
      asList(asMap(inb['settings'])['fallbacks']).map(asMap).toList();

  /// Rows worth saving, in the shape the panel stores.
  List<Map<String, dynamic>> get _fallbacksToSave => [
        for (final (i, r) in _fallbacks.indexed)
          if (asInt(r['childId']) != null || '${r['dest'] ?? ''}'.trim().isNotEmpty)
            {
              if (_fbApi) 'childId': asInt(r['childId']) ?? 0,
              'name': '${r['name'] ?? ''}'.trim(),
              'alpn': '${r['alpn'] ?? ''}'.trim(),
              'path': '${r['path'] ?? ''}'.trim(),
              // Older panels: a numeric dest is a port.
              'dest': !_fbApi && int.tryParse('${r['dest']}'.trim()) != null
                  ? int.parse('${r['dest']}'.trim())
                  : '${r['dest'] ?? ''}'.trim(),
              'xver': asInt(r['xver']) ?? 0,
              if (_fbApi) 'sortOrder': i,
            },
      ];

  /// Deep copy with plain `Map<String, dynamic>` / `List<dynamic>` everywhere,
  /// so nested values can be replaced with any type.
  static Map<String, dynamic> _normalize(Map<String, dynamic> m) =>
      asMap(jsonDecode(jsonEncode(m)));

  void _restructure(void Function() change) {
    setState(() {
      change();
      _inb = _normalize(_inb);
      _rev++;
    });
  }

  /// Reads a value by path; numeric segments index into lists.
  dynamic _get(List<String> path) {
    dynamic cur = _inb;
    for (final p in path) {
      if (cur is Map) {
        cur = cur[p];
      } else if (cur is List) {
        final i = int.tryParse(p);
        cur = i != null && i < cur.length ? cur[i] : null;
      } else {
        return null;
      }
    }
    return cur;
  }

  /// Writes a value by path, creating maps/lists on the way.
  void _set(List<String> path, dynamic value) {
    dynamic cur = _inb;
    for (var k = 0; k < path.length - 1; k++) {
      final p = path[k];
      final nextIsIndex = int.tryParse(path[k + 1]) != null;
      dynamic next;
      if (cur is Map) {
        next = cur[p];
        if (next is! Map && next is! List) {
          next = nextIsIndex ? <dynamic>[] : <String, dynamic>{};
          cur[p] = next;
        }
      } else if (cur is List) {
        final i = int.parse(p);
        while (cur.length <= i) {
          cur.add(nextIsIndex ? <dynamic>[] : <String, dynamic>{});
        }
        next = cur[i];
      }
      cur = next;
    }
    final last = path.last;
    if (cur is Map) {
      cur[last] = value;
    } else if (cur is List) {
      final i = int.parse(last);
      while (cur.length <= i) {
        cur.add(null);
      }
      cur[i] = value;
    }
  }

  // ------------------------------------------------------------ field helpers

  Widget _tf(List<String> path, String label,
      {bool number = false,
      String? helper,
      bool ltr = true,
      Widget? suffix,
      int maxLines = 1,
      String? Function(String)? validator}) {
    return TextFormField(
      key: ValueKey('${path.join('.')}#$_rev'),
      initialValue: _get(path)?.toString() ?? '',
      keyboardType: number ? TextInputType.number : null,
      inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
      textDirection: ltr ? TextDirection.ltr : null,
      autocorrect: false,
      maxLines: maxLines,
      minLines: 1,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 3,
        suffixIcon: suffix,
      ),
      validator: validator == null ? null : (v) => validator(v ?? ''),
      onChanged: (v) => _set(path, number ? (int.tryParse(v) ?? 0) : v),
    );
  }

  /// Comma separated list stored as a JSON array.
  Widget _csv(List<String> path, String label, {String? helper, Widget? suffix}) {
    final list = asList(_get(path)).map((e) => '$e').join(', ');
    return TextFormField(
      key: ValueKey('${path.join('.')}#$_rev'),
      initialValue: list,
      textDirection: TextDirection.ltr,
      autocorrect: false,
      decoration: InputDecoration(
          labelText: label, helperText: helper, helperMaxLines: 2, suffixIcon: suffix),
      onChanged: (v) =>
          _set(path, v.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList()),
    );
  }

  Widget _dd(List<String> path, String label, List<String> options,
      {String Function(String)? text, void Function(String)? onChanged, String? fallback}) {
    var value = asStr(_get(path)) ?? fallback ?? options.first;
    final opts = [...options, if (!options.contains(value)) value];
    return DropdownButtonFormField<String>(
      key: ValueKey('${path.join('.')}#$_rev'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final o in opts)
          DropdownMenuItem(
            value: o,
            child: Text(text?.call(o) ?? o, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v == null) return;
        if (onChanged != null) {
          onChanged(v);
        } else {
          setState(() => _set(path, v));
        }
      },
    );
  }

  Widget _sw(List<String> path, String label,
          {String? subtitle, bool? value, void Function(bool)? onChanged}) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: subtitle == null
            ? null
            : Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
        value: value ?? _get(path) == true,
        onChanged: onChanged ?? (v) => setState(() => _set(path, v)),
      );

  Widget _chips(List<String> path, String label, List<String> options) {
    final sel = asList(_get(path)).map((e) => '$e').toSet();
    return InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final o in options)
            FilterChip(
              label: Text(o),
              selected: sel.contains(o),
              onSelected: (v) => setState(() {
                v ? sel.add(o) : sel.remove(o);
                _set(path, options.where(sel.contains).toList());
              }),
            ),
        ],
      ),
    );
  }

  Widget _pair(Widget a, Widget b) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)],
      );

  // ----------------------------------------------------------------- actions

  Future<void> _generateRealityKeys() async {
    final s = S.of(context);
    setState(() => _genKeys = true);
    try {
      final (priv, pub) = await widget.api.newRealityKeys();
      if (!mounted) return;
      _restructure(() {
        _set(['streamSettings', 'realitySettings', 'privateKey'], priv);
        _set(['streamSettings', 'realitySettings', 'settings', 'publicKey'], pub);
      });
      showSnack(context, s.t('done'));
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _genKeys = false);
    }
  }

  Future<void> _editJson() async {
    final s = S.of(context);
    final result = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (_) => JsonEditorScreen(
          title: s.t('advanced_json'),
          initial: JsonEditorScreen.pretty(_withLegacyFallbacks(_normalize(_inb))),
          help: s.t('advanced_json_help'),
        ),
      ),
    );
    if (result is Map) {
      _restructure(() {
        _inb = asMap(result);
        if (!_fbApi) _fallbacks = _settingsFallbacks(_inb);
      });
      _gb.text = bytesToGbText(asInt(_inb['total']) ?? 0);
    }
  }

  /// Older panels keep fallbacks inside settings.
  Map<String, dynamic> _withLegacyFallbacks(Map<String, dynamic> body) {
    if (!_fbApi && (_protocol == 'vless' || _protocol == 'trojan')) {
      final st = asMap(body['settings']);
      st['fallbacks'] = _fallbacksToSave;
      body['settings'] = st;
    }
    return body;
  }

  Future<void> _save() async {
    final s = S.of(context);
    if (!_form.currentState!.validate()) {
      // Closed sections hide their errors: open the one that has them.
      final port = asInt(_inb['port']) ?? 0;
      _accordion.currentState
          ?.open(s.t(port < 1 || port > 65535 ? 'section_basic' : 'section_protocol'));
      showSnack(context, s.t('form_has_errors'), error: true);
      return;
    }
    final body = _withLegacyFallbacks(_normalize(_inb));
    body['total'] = ((double.tryParse(_gb.text.trim()) ?? 0) * 1073741824).round();
    if (_days.text.trim() != _initialDays) {
      final days = int.tryParse(_days.text.trim()) ?? 0;
      body['expiryTime'] =
          days > 0 ? DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch : 0;
    }
    final tag = asStr(body['tag']) ?? '';
    if (InboundDefaults.isAutoTag(tag)) body['tag'] = InboundDefaults.autoTag(body);

    if (InboundDefaults.v3Tunnel(_protocol, v3: _v3)) {
      final st = asMap(body['settings']);
      if ((asStr(st['rewriteAddress']) ?? '').isEmpty) st.remove('rewriteAddress');
      if ((asInt(st['rewritePort']) ?? 0) == 0) st.remove('rewritePort');
      body['settings'] = st;
    }
    final stream = asMap(body['streamSettings']);
    if (_security == 'reality') {
      final r = asMap(stream['realitySettings']);
      if ((asStr(r['privateKey']) ?? '').isEmpty ||
          (asStr(asMap(r['settings'])['publicKey']) ?? '').isEmpty) {
        showSnack(context, s.t('reality_keys_missing'), error: true);
        return;
      }
    }
    // Older panels expect at least one client on a new inbound.
    if (!_isEdit && !_v3 && InboundDefaults.protocols.contains(_protocol)) {
      final settings = asMap(body['settings']);
      final clients = asList(settings['clients']);
      if (clients.isEmpty) {
        settings['clients'] = [
          {
            'email': randomUserName(),
            'enable': true,
            'subId': randomString(16),
            'totalGB': 0,
            'expiryTime': 0,
            'limitIp': 0,
            'reset': 0,
            if (_protocol == 'vless' || _protocol == 'vmess') 'id': uuidV4(),
            if (_protocol == 'vless') 'flow': '',
            if (_protocol == 'vmess') 'security': 'auto',
            if (_protocol == 'trojan') 'password': randomString(12),
            if (_protocol == 'shadowsocks') ...{
              'method': '',
              'password': InboundDefaults.ssPassword(asStr(settings['method']) ?? ''),
            },
          }
        ];
        body['settings'] = settings;
      }
    }
    setState(() => _saving = true);
    try {
      final id = await widget.api.saveInbound(body, id: widget.inboundId);
      if (_fbApi && id != null && InboundDefaults.fallbacksAllowed(_protocol, _network, _security)) {
        await widget.api.saveInboundFallbacks(id, _fallbacksToSave);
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

  // -------------------------------------------------------------------- build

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
      appBar: AppBar(
        title: Text(_isEdit ? s.t('edit_inbound') : s.t('add_inbound')),
        actions: [
          if (_ready)
            IconButton(
              tooltip: s.t('advanced_json'),
              icon: const Icon(Icons.data_object_rounded),
              onPressed: _editJson,
            ),
        ],
      ),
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
    const gap = SizedBox(height: 14);
    final supported = InboundDefaults.protocols.contains(_protocol);
    final protocolFields = _protocolFields(s);
    return FormAccordion(
      key: _accordion,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          FormSection(
            title: s.t('section_basic'),
            icon: Icons.tune_rounded,
            children: [
              _sw(['enable'], s.t('enabled')),
              _tf(['remark'], s.t('remark'), ltr: false),
              gap,
              if (_isEdit)
                InputDecorator(
                  decoration: InputDecoration(labelText: s.t('protocol')),
                  child: Text(InboundDefaults.protocolLabel(_protocol)),
                )
              else
                _dd(['protocol'], s.t('protocol'), _protocolChoices,
                    text: InboundDefaults.protocolLabel,
                    onChanged: (p) => _restructure(() {
                          _inb['protocol'] = p;
                          _inb['settings'] = InboundDefaults.settingsFor(p, v3: _v3);
                          _inb['streamSettings'] = InboundDefaults.streamFor(p, _stream, v3: _v3);
                          if (!InboundDefaults.realityAllowed(p, _network) &&
                              _security == 'reality') {
                            InboundDefaults.setSecurity(_stream, 'none', v3: _v3);
                          }
                        })),
              gap,
              _pair(
                _tf(['listen'], s.t('listen_ip'), helper: s.t('listen_ip_help')),
                _tf(['port'], s.t('port'),
                    number: true,
                    helper: '1-65535',
                    suffix: IconButton(
                      tooltip: s.t('generate'),
                      icon: const Icon(Icons.casino_outlined),
                      onPressed: () =>
                          _restructure(() => _inb['port'] = InboundDefaults.randomPort()),
                    ), validator: (v) {
                  final p = int.tryParse(v) ?? 0;
                  return p < 1 || p > 65535 ? s.t('invalid_port') : null;
                }),
              ),
              gap,
              if (_v3) ...[
                if (_protocol != 'mtproto') ...[
                  _dd(['shareAddrStrategy'], s.t('share_addr_strategy'),
                      const ['node', 'listen', 'custom'],
                      text: (o) => s.t('share_addr_$o'), fallback: 'node'),
                  gap,
                  if (_get(['shareAddrStrategy']) == 'custom') ...[
                    _tf(['shareAddr'], s.t('share_addr'), helper: 'edge.example.com'),
                    gap,
                  ],
                ],
                _tf(['subSortIndex'], s.t('sub_sort_index'), number: true),
                _sw(['excludeFromSub'], s.t('exclude_from_sub')),
                if (_protocol == 'vless')
                  _sw(['disableFlow'], s.t('disable_flow'), subtitle: s.t('disable_flow_help')),
                gap,
              ],
              _pair(
                TextFormField(
                  controller: _gb,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: InputDecoration(
                      labelText: s.t('data_limit_gb'),
                      suffixText: 'GB',
                      helperText: s.t('zero_unlimited')),
                ),
                TextFormField(
                  controller: _days,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                      labelText: s.t('duration_days'),
                      suffixText: s.t('days'),
                      helperText: s.t('zero_unlimited')),
                ),
              ),
              if (_v3) ...[
                gap,
                _dd(['trafficReset'], s.t('traffic_reset'), InboundDefaults.trafficResets,
                    text: (r) => s.t('reset_$r'), fallback: 'never'),
                if (_get(['trafficReset']) == 'monthly') ...[
                  gap,
                  _tf(['trafficResetDay'], s.t('traffic_reset_day'), number: true),
                ],
              ],
            ],
          ),
          if (protocolFields.isNotEmpty)
            FormSection(
              title: s.t('section_protocol'),
              icon: Icons.settings_input_component_outlined,
              children: protocolFields,
            ),
          if (supported || _protocol == 'hysteria')
            FormSection(
              title: s.t('section_stream'),
              icon: Icons.swap_calls_rounded,
              children: _protocol == 'hysteria' ? _hysteriaFields(s) : _transportFields(s),
            ),
          if (supported || _protocol == 'hysteria')
            FormSection(
              title: s.t('section_security'),
              icon: Icons.shield_outlined,
              children: _securityFields(s),
            ),
          if (InboundDefaults.sniffingAllowed(_protocol))
            FormSection(
              title: s.t('section_sniffing'),
              icon: Icons.travel_explore_outlined,
              children: [
                _sw(['sniffing', 'enabled'], s.t('enabled')),
                if (_get(['sniffing', 'enabled']) == true) ...[
                  _chips(['sniffing', 'destOverride'], s.t('dest_override'),
                      InboundDefaults.sniffDest),
                  _sw(['sniffing', 'metadataOnly'], 'Metadata only'),
                  _sw(['sniffing', 'routeOnly'], 'Route only'),
                ],
              ],
            ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: _editJson,
            icon: const Icon(Icons.data_object_rounded),
            label: Text(s.t('advanced_json')),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
          if (!_protocolChoices.contains(_protocol))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(s.t('protocol_json_only'), textAlign: TextAlign.center),
            ),
        ],
      ),
    );
  }

  List<String> get _protocolChoices =>
      InboundDefaults.protocolsFor(v3: _v3, renamed: widget.api.renamedProtocols);

  bool _genEnc = false;
  String _encKind = 'x25519';

  /// Like the panel's "Generate keys": `xray vlessenc` on the server, pick
  /// the chosen auth, write decryption (server) + encryption (clients).
  Future<void> _generateVlessEnc() async {
    final s = S.of(context);
    setState(() => _genEnc = true);
    try {
      final auths = await widget.api.newVlessEnc();
      final a = auths.where((e) => e['id'] == _encKind).firstOrNull;
      if (a == null) throw ApiException(s.t('vless_enc_missing'));
      _restructure(() {
        _set(['settings', 'decryption'], a['decryption'] ?? 'none');
        _set(['settings', 'encryption'], a['encryption'] ?? 'none');
      });
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _genEnc = false);
    }
  }

  static String _encLabel(String kind) {
    final parts = kind.split('_');
    final key = parts.first == 'mlkem768' ? 'ML-KEM-768' : 'X25519';
    return '$key (${parts.length > 1 ? parts[1] : 'native'})';
  }

  /// Which auth the current encryption uses ("None" when off).
  static String _encSelected(String enc) {
    if (enc.isEmpty || enc == 'none') return 'None';
    final parts = enc.split('.').where((e) => e.isNotEmpty).toList();
    final key = parts.isEmpty ? '' : parts.last;
    final mode = parts.length > 1 ? parts[1] : 'native';
    return _encLabel('${key.length > 300 ? 'mlkem768' : 'x25519'}_$mode');
  }

  /// The panel's "Protocol" tab: settings of the picked protocol, plus
  /// fallbacks for VLESS/Trojan.
  List<Widget> _protocolFields(S s) {
    const gap = SizedBox(height: 14);
    const st = ['settings'];
    Widget account() => _pair(_tf([...st, 'accounts', '0', 'user'], s.t('username')),
        _tf([...st, 'accounts', '0', 'pass'], s.t('password')));
    Widget regen(List<String> path, String Function() value) => IconButton(
          tooltip: s.t('generate'),
          icon: const Icon(Icons.autorenew_rounded),
          onPressed: () => _restructure(() => _set(path, value())),
        );
    final server = [...st, 'server'];
    final v3Tunnel = InboundDefaults.v3Tunnel(_protocol, v3: _v3);
    final fields = switch (_protocol) {
      'vless' => [
          _tf([...st, 'decryption'], 'Decryption'),
          if (_v3 || _get([...st, 'encryption']) != null) ...[
            gap,
            _tf([...st, 'encryption'], 'Encryption'),
          ],
          if (_v3) ...[
            gap,
            DropdownButtonFormField<String>(
              initialValue: _encKind,
              isExpanded: true,
              decoration: InputDecoration(labelText: s.t('generate_keys')),
              items: [
                for (final k in const [
                  'x25519', 'x25519_xorpub', 'x25519_random', //
                  'mlkem768', 'mlkem768_xorpub', 'mlkem768_random',
                ])
                  DropdownMenuItem(
                    value: k,
                    child: Text(_encLabel(k), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => _encKind = v ?? 'x25519',
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _genEnc ? null : _generateVlessEnc,
                    icon: _genEnc
                        ? const SizedBox.square(
                            dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.vpn_key_outlined),
                    label: Text(s.t('generate')),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => _restructure(() {
                    _set([...st, 'decryption'], 'none');
                    _set([...st, 'encryption'], 'none');
                  }),
                  child: Text(s.t('clear')),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, top: 6),
              child: Text(
                  '${s.t('selected')}: ${ltr(_encSelected(asStr(_get([...st, 'encryption'])) ?? ''))}',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        ],
      'shadowsocks' => [
          _dd([...st, 'method'], s.t('ss_method'), InboundDefaults.ssMethods,
              onChanged: (m) => _restructure(() {
                    _set([...st, 'method'], m);
                    _set([...st, 'password'], InboundDefaults.ssPassword(m));
                  })),
          gap,
          _tf([...st, 'password'], s.t('password'),
              suffix: regen([...st, 'password'],
                  () => InboundDefaults.ssPassword(asStr(_get([...st, 'method'])) ?? ''))),
          gap,
          _dd([...st, 'network'], s.t('network'), InboundDefaults.ssNetworks,
              fallback: 'tcp,udp'),
        ],
      'mixed' || 'socks' => [
          _dd([...st, 'auth'], 'Auth', const ['password', 'noauth'], fallback: 'password'),
          if (_get([...st, 'auth']) != 'noauth') ...[gap, account()],
          _sw([...st, 'udp'], 'UDP'),
          if (_get([...st, 'udp']) == true) _tf([...st, 'ip'], 'UDP IP'),
        ],
      'http' => [
          account(),
          _sw([...st, 'allowTransparent'], 'Allow transparent'),
        ],
      'tunnel' || 'dokodemo-door' => [
          _pair(_tf([...st, v3Tunnel ? 'rewriteAddress' : 'address'], s.t('target_address')),
              _tf([...st, v3Tunnel ? 'rewritePort' : 'port'], s.t('target_port'), number: true)),
          gap,
          _dd([...st, v3Tunnel ? 'allowedNetwork' : 'network'], s.t('network'),
              InboundDefaults.ssNetworks,
              fallback: 'tcp,udp'),
          _sw([...st, 'followRedirect'], 'Follow redirect'),
        ],
      'tun' => [
          _pair(_tf([...st, 'name'], 'Interface'), _tf([...st, 'mtu'], 'MTU', number: true)),
          gap,
          _csv([...st, 'gateway'], 'Gateway', helper: s.t('comma_separated')),
          gap,
          _csv([...st, 'dns'], 'DNS', helper: s.t('comma_separated')),
        ],
      'wireguard' => [
          _tf([...st, 'secretKey'], s.t('private_key'),
              suffix: regen([...st, 'secretKey'], randomWireguardKey),
              validator: (v) => v.trim().isEmpty ? s.t('required') : null),
          gap,
          _pair(_tf([...st, 'subnetIp'], s.t('subnet')),
              _tf([...st, 'subnetCidr'], 'CIDR', number: true)),
          gap,
          _tf([...st, 'mtu'], 'MTU', number: true),
          _sw([...st, 'noKernelTun'], 'No kernel TUN'),
        ],
      'amneziawg' => [
          if (_get(server) is! Map)
            Text(s.t('awg_auto'))
          else ...[
            _pair(_tf([...server, 'subnetIp'], s.t('subnet')),
                _tf([...server, 'subnetCidr'], 'CIDR', number: true)),
            gap,
            _pair(_tf([...server, 'primaryDns'], 'DNS 1'),
                _tf([...server, 'secondaryDns'], 'DNS 2')),
          ],
        ],
      'mtproto' => [
          _tf([...st, 'fakeTlsDomain'], 'FakeTLS domain', helper: 'www.cloudflare.com'),
        ],
      'tuic' => [
          _tf([...server, 'certificate'], s.t('cert_file'),
              helper: ltr('/root/cert/example.com/fullchain.pem')),
          gap,
          _tf([...server, 'private_key'], s.t('key_file'),
              helper: ltr('/root/cert/example.com/privkey.pem')),
          gap,
          _panelCertButton(s, [...server, 'certificate'], [...server, 'private_key']),
          gap,
          _tf([...server, 'sni'], 'SNI'),
          gap,
          _dd([...server, 'congestion_control'], 'Congestion control',
              const ['bbr', 'cubic', 'new_reno'],
              fallback: 'bbr'),
          gap,
          _csv([...server, 'alpn'], 'ALPN', helper: s.t('comma_separated')),
          _sw([...server, 'zero_rtt_handshake'], ltr('0-RTT')),
        ],
      _ => <Widget>[],
    };
    final fbProtocol = _protocol == 'vless' || _protocol == 'trojan';
    return [
      ...fields,
      if (fbProtocol && _network == 'tcp') ...[
        if (fields.isNotEmpty) gap,
        if (InboundDefaults.fallbacksAllowed(_protocol, _network, _security))
          ..._fallbackFields(s)
        else
          _hint(s.t('fallbacks_need_tls')),
      ],
    ];
  }

  Widget _hint(String text) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }

  // --------------------------------------------------------------- fallbacks

  /// Fallback rows: 3.x keeps them in their own table (with a child inbound
  /// picker); older panels store them in settings.fallbacks.
  List<Widget> _fallbackFields(S s) {
    final theme = Theme.of(context);
    final free = _fbChildren.where((c) => !_fallbacks.any((r) => r['childId'] == c.id)).toList();
    return [
      Row(
        children: [
          Icon(Icons.call_split_rounded, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${s.t('fallbacks')} (${ltr('${_fallbacks.length}')})',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          if (_fbApi && free.isNotEmpty)
            TextButton(
              onPressed: () => setState(() {
                for (final c in free) {
                  _fallbacks.add(_fallbackRow(childId: c.id));
                }
                _rev++;
              }),
              child: Text(s.t('add_all')),
            ),
          IconButton.filledTonal(
            tooltip: s.t('add_fallback'),
            icon: const Icon(Icons.add_rounded),
            onPressed: () => setState(() => _fallbacks.add(_fallbackRow())),
          ),
        ],
      ),
      if (_fallbacks.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(s.t('no_fallbacks'),
              textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        ),
      for (var i = 0; i < _fallbacks.length; i++) _fallbackCard(s, i),
    ];
  }

  Map<String, dynamic> _fallbackRow({int? childId}) {
    final row = <String, dynamic>{
      if (_fbApi) 'childId': childId,
      'name': '',
      'alpn': '',
      'path': '',
      'dest': '',
      'xver': 0,
    };
    if (childId != null) _deriveFallback(row, childId);
    return row;
  }

  /// Fills SNI / ALPN / path from the child inbound, like the panel does.
  Future<void> _deriveFallback(Map<String, dynamic> row, int childId) async {
    try {
      final child = await widget.api.rawInbound(childId);
      final stream = asMap(child['streamSettings']);
      final tls = asMap(stream['tlsSettings']);
      final net = asStr(stream['network']) ?? '';
      final t = asMap(stream[InboundDefaults.settingsKey(net)]);
      if (!mounted) return;
      setState(() {
        row['name'] = asStr(tls['serverName']) ?? '';
        row['alpn'] = asList(tls['alpn']).map((e) => '$e').join(',');
        row['path'] = switch (net) {
          'grpc' => asStr(t['serviceName']) ?? '',
          'ws' || 'httpupgrade' || 'xhttp' => asStr(t['path']) ?? '',
          _ => '',
        };
        _rev++;
      });
    } catch (_) {}
  }

  Widget _fallbackCard(S s, int i) {
    final theme = Theme.of(context);
    final row = _fallbacks[i];
    Widget field(String key, String label, {String? hint, bool number = false}) => TextFormField(
          key: ValueKey('fb$i.$key#$_rev'),
          initialValue: '${row[key] ?? ''}',
          textDirection: TextDirection.ltr,
          autocorrect: false,
          keyboardType: number ? TextInputType.number : null,
          inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
          decoration: InputDecoration(labelText: label, hintText: hint, isDense: true),
          onChanged: (v) => row[key] = number ? (int.tryParse(v) ?? 0) : v,
        );
    void move(int to) => setState(() {
          _fallbacks.insert(to, _fallbacks.removeAt(i));
          _rev++;
        });
    const gap = SizedBox(height: 10);
    final childId = asInt(row['childId']);
    final known = _fbChildren.any((c) => c.id == childId);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outline.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(ltr('#${i + 1}'), style: const TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: s.t('move_up'),
                icon: const Icon(Icons.arrow_upward_rounded),
                onPressed: i == 0 ? null : () => move(i - 1),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: s.t('move_down'),
                icon: const Icon(Icons.arrow_downward_rounded),
                onPressed: i == _fallbacks.length - 1 ? null : () => move(i + 1),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: s.t('delete'),
                icon: const Icon(Icons.delete_outline_rounded),
                color: badColor,
                onPressed: () => setState(() {
                  _fallbacks.removeAt(i);
                  _rev++;
                }),
              ),
            ],
          ),
          if (_fbApi) ...[
            DropdownButtonFormField<int>(
              key: ValueKey('fb$i.child#$_rev'),
              initialValue: known ? childId : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: s.t('fallback_inbound'), isDense: true),
              items: [
                for (final c in _fbChildren)
                  DropdownMenuItem(
                    value: c.id,
                    child: Text('${c.title} · ${c.protocol}:${c.port ?? ''}',
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) {
                final pristine =
                    '${row['name']}${row['alpn']}${row['path']}${row['dest']}'.isEmpty;
                row['childId'] = v;
                if (v != null && pristine) _deriveFallback(row, v);
              },
            ),
            gap,
          ],
          _pair(field('name', 'SNI', hint: s.t('match_any')),
              field('alpn', 'ALPN', hint: s.t('match_any'))),
          gap,
          _pair(field('path', s.t('path'), hint: '/'),
              field('dest', 'Dest', hint: _fbApi ? s.t('auto') : '80')),
          gap,
          field('xver', 'xver (0-2)', number: true),
        ],
      ),
    );
  }

  List<Widget> _hysteriaFields(S s) {
    const gap = SizedBox(height: 14);
    const obfs = ['streamSettings', 'finalmask', 'udp', '0', 'settings', 'password'];
    return [
      _tf(['streamSettings', 'hysteriaSettings', 'udpIdleTimeout'], 'UDP idle timeout (s)',
          number: true, helper: '2-600'),
      gap,
      _tf(obfs, 'Salamander (obfs) password',
          suffix: IconButton(
            tooltip: s.t('generate'),
            icon: const Icon(Icons.autorenew_rounded),
            onPressed: () => _restructure(() => _set(obfs, randomString(16))),
          )),
    ];
  }

  List<Widget> _transportFields(S s) {
    const gap = SizedBox(height: 14);
    final net = _network;
    final key = InboundDefaults.settingsKey(net);
    final base = ['streamSettings', key];
    return [
      _dd(['streamSettings', 'network'], s.t('transmission'), InboundDefaults.networks,
          text: InboundDefaults.networkLabel,
          onChanged: (n) => _restructure(() {
                final stream = _stream;
                InboundDefaults.setNetwork(stream, n);
                if (_security == 'reality' && !InboundDefaults.realityAllowed(_protocol, n)) {
                  InboundDefaults.setSecurity(stream, 'none', v3: _v3);
                }
                _inb['streamSettings'] = stream;
              })),
      gap,
      ...switch (net) {
        'tcp' => [
            _sw([...base, 'acceptProxyProtocol'], 'Proxy Protocol'),
            _sw([...base, 'header', 'type'], s.t('http_obfuscation'),
                value: _get([...base, 'header', 'type']) == 'http',
                onChanged: (on) => _restructure(() => _set([
                      ...base,
                      'header'
                    ], {
                      'type': on ? 'http' : 'none',
                      if (on)
                        'request': {
                          'version': '1.1',
                          'method': 'GET',
                          'path': ['/'],
                          'headers': {'Host': <String>[]},
                        },
                      if (on)
                        'response': {
                          'version': '1.1',
                          'status': '200',
                          'reason': 'OK',
                          'headers': <String, dynamic>{},
                        },
                    }))),
            if (_get([...base, 'header', 'type']) == 'http') ...[
              _csv([...base, 'header', 'request', 'path'], s.t('path')),
              gap,
              _csv([...base, 'header', 'request', 'headers', 'Host'], s.t('host')),
              gap,
            ],
          ],
        'ws' => [
            _sw([...base, 'acceptProxyProtocol'], 'Proxy Protocol'),
            _pair(_tf([...base, 'host'], s.t('host')), _tf([...base, 'path'], s.t('path'))),
            gap,
            _tf([...base, 'heartbeatPeriod'], s.t('heartbeat_period'), number: true),
            gap,
          ],
        'httpupgrade' => [
            _sw([...base, 'acceptProxyProtocol'], 'Proxy Protocol'),
            _pair(_tf([...base, 'host'], s.t('host')), _tf([...base, 'path'], s.t('path'))),
            gap,
          ],
        'grpc' => [
            _tf([...base, 'serviceName'], 'Service name'),
            gap,
            _tf([...base, 'authority'], 'Authority'),
            _sw([...base, 'multiMode'], 'Multi mode'),
          ],
        'xhttp' => [
            _pair(_tf([...base, 'host'], s.t('host')), _tf([...base, 'path'], s.t('path'))),
            gap,
            _dd([...base, 'mode'], s.t('mode'), InboundDefaults.xhttpModes, fallback: 'auto'),
            gap,
            _pair(
                _tf([...base, 'xPaddingBytes'], 'Padding bytes', helper: '100-1000'),
                _tf([...base, 'scMaxEachPostBytes'], 'Max upload size',
                    helper: '1000000')),
            gap,
          ],
        'kcp' => [
            _pair(_tf([...base, 'mtu'], 'MTU', number: true),
                _tf([...base, 'tti'], 'TTI (ms)', number: true)),
            gap,
            _pair(_tf([...base, 'uplinkCapacity'], 'Uplink (MB/s)', number: true),
                _tf([...base, 'downlinkCapacity'], 'Downlink (MB/s)', number: true)),
            gap,
          ],
        _ => <Widget>[],
      },
      ..._sockoptFields(s),
    ];
  }

  /// The panel's "Sockopt" switch: off removes the block, on adds defaults.
  List<Widget> _sockoptFields(S s) {
    const gap = SizedBox(height: 14);
    const so = ['streamSettings', 'sockopt'];
    final on = _get(so) is Map;
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Sockopt'),
        value: on,
        onChanged: (v) => _restructure(() {
          if (v) {
            _stream['sockopt'] = InboundDefaults.sockopt();
          } else {
            _stream.remove('sockopt');
          }
        }),
      ),
      ..._realIpFields(s),
      if (on) ...[
        _sw([...so, 'acceptProxyProtocol'], 'Proxy Protocol'),
        _sw([...so, 'tcpFastOpen'], 'TCP Fast Open'),
        _sw([...so, 'tcpMptcp'], 'Multipath TCP'),
        _sw([...so, 'penetrate'], 'Penetrate'),
        _sw([...so, 'V6Only'], 'IPv6 only'),
        _pair(
          _dd([...so, 'tproxy'], 'TProxy', const ['off', 'redirect', 'tproxy'], fallback: 'off'),
          _dd([...so, 'tcpcongestion'], 'TCP congestion', const ['bbr', 'cubic', 'reno'],
              fallback: 'bbr'),
        ),
        gap,
        _pair(_tf([...so, 'mark'], s.t('route_mark'), number: true),
            _tf([...so, 'tcpMaxSeg'], 'TCP max seg', number: true)),
        gap,
        _pair(_tf([...so, 'tcpKeepAliveIdle'], 'Keep-alive idle (s)', number: true),
            _tf([...so, 'tcpKeepAliveInterval'], 'Keep-alive interval (s)', number: true)),
      ],
    ];
  }

  /// CDN / relay presets for the visitor's real IP, like the panel's "Real
  /// client IP" (off / Cloudflare / PROXY) plus other CDNs' headers.
  static const _realIpHeaders = {
    'cloudflare': 'CF-Connecting-IP',
    'fastly': 'Fastly-Client-IP',
    'akamai': 'True-Client-IP',
    'xreal': 'X-Real-IP',
    'xff': 'X-Forwarded-For',
  };

  /// Transports whose own settings carry acceptProxyProtocol too.
  static const _proxyField = {'tcp': 'tcpSettings', 'ws': 'wsSettings', 'httpupgrade': 'httpupgradeSettings'};

  /// xray-core reads trusted headers only on these transports.
  static const _headerNetworks = {'ws', 'httpupgrade', 'xhttp', 'grpc'};

  bool _realIpCustom = false;

  String get _realIpPreset {
    const so = ['streamSettings', 'sockopt'];
    final field = _proxyField[_network];
    if (_get([...so, 'acceptProxyProtocol']) == true ||
        (field != null && _get(['streamSettings', field, 'acceptProxyProtocol']) == true)) {
      return 'proxy';
    }
    final list = asList(_get([...so, 'trustedXForwardedFor'])).map((e) => '$e').toList();
    if (_realIpCustom) return 'custom';
    if (list.isEmpty) return 'off';
    for (final e in _realIpHeaders.entries) {
      if (list.length == 1 && list.first.toLowerCase() == e.value.toLowerCase()) return e.key;
    }
    return 'custom';
  }

  void _applyRealIp(String preset) {
    const so = ['streamSettings', 'sockopt'];
    final field = _proxyField[_network];
    _restructure(() {
      _realIpCustom = preset == 'custom';
      if (preset != 'off' && _stream['sockopt'] is! Map) _stream['sockopt'] = InboundDefaults.sockopt();
      final proxy = preset == 'proxy';
      if (field != null && _get(['streamSettings', field]) is Map) {
        _set(['streamSettings', field, 'acceptProxyProtocol'], proxy);
      }
      if (_stream['sockopt'] is! Map) return;
      _set([...so, 'acceptProxyProtocol'], proxy);
      final header = _realIpHeaders[preset];
      if (header != null) {
        _set([...so, 'trustedXForwardedFor'], [header]);
      } else if (preset != 'custom') {
        // Off, or PROXY: a lingering header would override the PROXY address.
        _set([...so, 'trustedXForwardedFor'], <dynamic>[]);
      }
    });
  }

  List<Widget> _realIpFields(S s) {
    const so = ['streamSettings', 'sockopt'];
    final preset = _realIpPreset;
    final labels = {
      'off': s.p('Off / direct', 'خاموش / مستقیم'),
      'cloudflare': 'Cloudflare (CF-Connecting-IP)',
      'fastly': 'Fastly (Fastly-Client-IP)',
      'akamai': 'Akamai (True-Client-IP)',
      'xreal': 'X-Real-IP (nginx …)',
      'xff': 'X-Forwarded-For',
      'proxy': s.p('L4 relay / Spectrum (PROXY protocol)', 'رله یا Spectrum (PROXY protocol)'),
      'custom': s.p('Custom header', 'هدر دلخواه'),
    };
    final headerOn = _realIpHeaders.containsKey(preset) || preset == 'custom';
    return [
      const SizedBox(height: 6),
      DropdownButtonFormField<String>(
        key: ValueKey('realip#$_rev'),
        initialValue: preset,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: s.p('Real client IP', 'IP واقعی کاربر'),
          helperText: s.p('Behind a CDN or relay: record the visitor’s IP, not the CDN’s.',
              'پشت CDN یا رله: IP خود کاربر ثبت شود، نه IP سرور CDN'),
          helperMaxLines: 2,
        ),
        items: [
          for (final e in labels.entries)
            DropdownMenuItem(
                value: e.key, child: Text(e.value, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) {
          if (v != null && v != preset) _applyRealIp(v);
        },
      ),
      const SizedBox(height: 12),
      if (preset == 'custom') ...[
        _csv([...so, 'trustedXForwardedFor'], s.t('real_client_ip'),
            helper: s.p('Header names, comma separated', 'اسم هدرها، با کاما جدا')),
        const SizedBox(height: 12),
      ],
      if (headerOn && !_headerNetworks.contains(_network))
        Note(
            s.p('This header is only read on WebSocket, HTTPUpgrade, XHTTP and gRPC. On $_network it is ignored.',
                'این هدر فقط روی WebSocket، HTTPUpgrade، XHTTP و gRPC خوانده می‌شود و روی $_network نادیده گرفته می‌شود.'),
            color: warnColor,
            icon: Icons.warning_amber_rounded),
      if (preset == 'proxy' && _network == 'kcp')
        Note(
            s.p('PROXY protocol doesn’t work on mKCP. Use TCP, WebSocket, HTTPUpgrade, gRPC or XHTTP.',
                'PROXY protocol روی mKCP کار نمی‌کند. TCP، WebSocket، HTTPUpgrade، gRPC یا XHTTP را انتخاب کنید.'),
            color: warnColor,
            icon: Icons.warning_amber_rounded),
    ];
  }

  /// The panel's "Get cert from panel": its own webCertFile / webKeyFile.
  Future<void> _usePanelCert(List<String> certPath, List<String> keyPath) async {
    final s = S.of(context);
    try {
      final st = await widget.api.panelSettings();
      final cert = asStr(st['webCertFile']) ?? '';
      final key = asStr(st['webKeyFile']) ?? '';
      if (!mounted) return;
      if (cert.isEmpty || key.isEmpty) {
        showSnack(context, s.t('panel_cert_missing'), error: true);
        return;
      }
      _restructure(() {
        _set(certPath, cert);
        _set(keyPath, key);
      });
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Widget _panelCertButton(S s, List<String> certPath, List<String> keyPath) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: OutlinedButton.icon(
          onPressed: () => _usePanelCert(certPath, keyPath),
          icon: const Icon(Icons.verified_outlined),
          label: Text(s.t('use_panel_cert')),
        ),
      );

  Future<void> _generateMldsa65() async {
    try {
      final (seed, verify) = await widget.api.newMldsa65();
      _restructure(() {
        _set(['streamSettings', 'realitySettings', 'mldsa65Seed'], seed);
        _set(['streamSettings', 'realitySettings', 'settings', 'mldsa65Verify'], verify);
      });
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  List<Widget> _securityFields(S s) {
    const gap = SizedBox(height: 14);
    final options = _protocol == 'hysteria'
        ? const ['tls'] // Hysteria always runs over TLS (QUIC)
        : [
            'none',
            if (InboundDefaults.tlsAllowed(_protocol)) 'tls',
            if (InboundDefaults.realityAllowed(_protocol, _network)) 'reality',
          ];
    final tls = ['streamSettings', 'tlsSettings'];
    final re = ['streamSettings', 'realitySettings'];
    // 3.x calls the Reality destination `target`; older panels use `dest`.
    final targetKey = _get([...re, 'target']) != null || (_v3 && _get([...re, 'dest']) == null)
        ? 'target'
        : 'dest';
    Widget regen(VoidCallback onPressed) => IconButton(
          tooltip: s.t('generate'),
          icon: const Icon(Icons.autorenew_rounded),
          onPressed: onPressed,
        );
    return [
      SegmentedButton<String>(
        segments: [
          for (final o in options)
            ButtonSegment(
                value: o,
                label: Text(o == 'none' ? s.t('none') : (o == 'tls' ? 'TLS' : 'Reality'))),
        ],
        selected: {options.contains(_security) ? _security : options.first},
        showSelectedIcon: false,
        onSelectionChanged: (v) => _restructure(() {
          final stream = _stream;
          InboundDefaults.setSecurity(stream, v.first, v3: _v3);
          _inb['streamSettings'] = stream;
        }),
      ),
      if (_security == 'tls') ...[
        gap,
        _tf([...tls, 'serverName'], 'SNI'),
        gap,
        _pair(
          _dd([...tls, 'minVersion'], 'Min TLS', const ['1.0', '1.1', '1.2', '1.3'],
              fallback: '1.2'),
          _dd([...tls, 'maxVersion'], 'Max TLS', const ['1.0', '1.1', '1.2', '1.3'],
              fallback: '1.3'),
        ),
        gap,
        _dd([...tls, 'settings', 'fingerprint'], 'uTLS', ['', ...InboundDefaults.fingerprints],
            text: (o) => o.isEmpty ? s.t('none') : o, fallback: 'chrome'),
        gap,
        _chips([...tls, 'alpn'], 'ALPN', InboundDefaults.alpns),
        gap,
        _tf([...tls, 'certificates', '0', 'certificateFile'], s.t('cert_file'),
            helper: ltr('/root/cert/example.com/fullchain.pem')),
        gap,
        _tf([...tls, 'certificates', '0', 'keyFile'], s.t('key_file'),
            helper: ltr('/root/cert/example.com/privkey.pem')),
        gap,
        _panelCertButton(s, [...tls, 'certificates', '0', 'certificateFile'],
            [...tls, 'certificates', '0', 'keyFile']),
        _sw([...tls, 'certificates', '0', 'oneTimeLoading'], 'One time loading'),
        _sw([...tls, 'certificates', '0', 'buildChain'], 'Build chain'),
        _sw([...tls, 'rejectUnknownSni'], 'Reject unknown SNI'),
      ],
      if (_security == 'reality') ...[
        _sw([...re, 'show'], 'Show'),
        _pair(_tf([...re, 'xver'], 'Xver', number: true),
            _tf([...re, 'maxTimediff'], 'Max time diff (ms)', number: true)),
        gap,
        _dd([...re, 'settings', 'fingerprint'], 'uTLS', InboundDefaults.fingerprints,
            fallback: 'chrome'),
        gap,
        _tf([...re, targetKey], s.t('reality_target'), helper: 'www.speedtest.net:443'),
        gap,
        _csv([...re, 'serverNames'], 'SNI', helper: s.t('comma_separated')),
        gap,
        _pair(_tf([...re, 'minClientVer'], 'Min client ver', helper: '25.9.11'),
            _tf([...re, 'maxClientVer'], 'Max client ver', helper: '25.9.11')),
        gap,
        _csv([...re, 'shortIds'], 'Short IDs',
            helper: s.t('comma_separated'),
            suffix: regen(() => _restructure(() => _set([...re, 'shortIds'],
                [for (var i = 0; i < 4; i++) InboundDefaults.randomShortId()])))),
        gap,
        _tf([...re, 'settings', 'spiderX'], 'SpiderX',
            suffix: regen(() => _restructure(
                () => _set([...re, 'settings', 'spiderX'], '/${randomString(8)}')))),
        gap,
        _tf([...re, 'settings', 'publicKey'], s.t('public_key')),
        gap,
        _tf([...re, 'privateKey'], s.t('private_key')),
        gap,
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _genKeys ? null : _generateRealityKeys,
                icon: _genKeys
                    ? const SizedBox.square(
                        dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.vpn_key_outlined),
                label: Text(s.t('generate_keys')),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => _restructure(() {
                _set([...re, 'privateKey'], '');
                _set([...re, 'settings', 'publicKey'], '');
              }),
              child: Text(s.t('clear')),
            ),
          ],
        ),
        gap,
        _tf([...re, 'mldsa65Seed'], 'mldsa65 Seed'),
        gap,
        _tf([...re, 'settings', 'mldsa65Verify'], 'mldsa65 Verify'),
        gap,
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _generateMldsa65,
                icon: const Icon(Icons.enhanced_encryption_outlined),
                label: const Text('Get new mldsa65'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => _restructure(() {
                _set([...re, 'mldsa65Seed'], '');
                _set([...re, 'settings', 'mldsa65Verify'], '');
              }),
              child: Text(s.t('clear')),
            ),
          ],
        ),
      ],
    ];
  }
}
