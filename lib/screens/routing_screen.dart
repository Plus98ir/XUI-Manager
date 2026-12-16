import 'dart:convert';

import 'package:flutter/material.dart';

import '../api/panel_api.dart';
import '../l10n.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import '../utils/xray_template.dart';
import '../widgets/common.dart';
import '../widgets/form_section.dart';
import '../widgets/multi_select_field.dart';
import '../widgets/soft.dart';
import 'json_editor_screen.dart';
import 'server_screens.dart' show saveTextFile;
import 'xray_common.dart';
import '../widgets/glass.dart';

const _strategies = ['AsIs', 'IPIfNonMatch', 'IPOnDemand'];

/// Routing rules of the panel's Xray template: reorder, add, edit, delete.
/// Rules from pasted JSON: a list of rules, `{"rules": [...]}` or a whole
/// config with `routing.rules`.
List<Map<String, dynamic>>? rulesFromText(String text) {
  try {
    final v = jsonDecode(text);
    final list = v is List
        ? v
        : v is Map && v['rules'] is List
            ? v['rules'] as List
            : v is Map && v['routing'] is Map
                ? asList((v['routing'] as Map)['rules'])
                : v is Map
                    ? [v]
                    : null;
    if (list == null) return null;
    final rules = [for (final r in list) if (r is Map) asMap(r)];
    return rules.isEmpty ? null : rules;
  } catch (_) {
    return null;
  }
}

class RoutingScreen extends StatefulWidget {
  const RoutingScreen({super.key, required this.api});

  final PanelApi api;

  @override
  State<RoutingScreen> createState() => _RoutingScreenState();
}

class _RoutingScreenState extends State<RoutingScreen> with XrayTemplateEditor {
  @override
  PanelApi get api => widget.api;

  List<String> _inboundTags = const [];
  Map<String, String> _inboundRemarks = const {};
  List<String> _userEmails = const [];

  @override
  void initState() {
    super.initState();
    loadTemplate();
  }

  @override
  Future<void> onTemplateLoaded() async {
    try {
      final ibs = await api.inbounds();
      if (!mounted) return;
      setState(() {
        _inboundTags = {
          ...tpl?.inboundTags ?? const <String>[],
          for (final i in ibs)
            if (i.tag.isNotEmpty) i.tag,
        }.toList();
        _inboundRemarks = {
          for (final i in ibs)
            if (i.tag.isNotEmpty) i.tag: i.remark,
        };
      });
      // Emails for the rule's "User" picker, like the panel.
      final users = await api.users();
      if (mounted) setState(() => _userEmails = {for (final u in users) u.name}.toList());
    } catch (_) {
      if (mounted) setState(() => _inboundTags = tpl?.inboundTags ?? const []);
    }
  }

  Future<void> _edit(int? index) async {
    final t = tpl!;
    final rule = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => RuleFormScreen(
          rule: index == null ? null : t.rules[index],
          // Like the panel: template outbounds, subscription/reverse outbounds,
          // then balancers.
          targets: {
            ...t.outboundTags,
            ...api.extraOutboundTags,
            ...t.balancerTags.map((b) => 'balancer:$b'),
          }.toList(),
          inboundTags: _inboundTags,
          inboundRemarks: _inboundRemarks,
          userEmails: _userEmails,
        ),
      ),
    );
    if (rule == null) return;
    change(() => index == null ? t.rules.add(rule) : t.rules[index] = rule);
  }

  Future<void> _delete(int i) async {
    final s = S.of(context);
    final ok = await confirmDialog(context,
        title: '${s.t('delete')}?',
        message: ruleSummary(tpl!.rules[i]).join('\n'),
        action: s.t('delete'),
        danger: true);
    if (ok) change(() => tpl!.rules.removeAt(i));
  }

  void _menu() {
    final s = S.of(context);
    final rules = tpl!.rules;
    final text = const JsonEncoder.withIndent('  ').convert(rules);
    Future<void> import(bool replace) async {
      final pasted = await askText(context, s.p('Paste rules (JSON)', 'قانون‌ها را بچسبانید (JSON)'),
          hint: '[{"outboundTag": "direct", "domain": ["geosite:category-ir"]}]',
          multiline: true,
          action: s.p('Import', 'وارد کن'));
      if (pasted == null || pasted.isEmpty || !mounted) return;
      final got = rulesFromText(pasted);
      if (got == null) {
        showSnack(context, s.p('No rules found in this text.', 'قانونی در این متن پیدا نشد.'), error: true);
        return;
      }
      change(() {
        if (replace) rules.clear();
        rules.addAll(got);
      });
      showSnack(context, s.p('${got.length} rules added. Save to keep them.', '${got.length} قانون اضافه شد. برای ماندن ذخیره کنید.'));
    }

    showActions(context, s.t('routing'), [
      Act(Icons.data_object_rounded, s.p('Edit all rules as JSON', 'ویرایش همهٔ قانون‌ها به‌صورت JSON'), () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => JsonEditorScreen(
              title: s.p('Routing rules', 'قانون‌های مسیریابی'),
              initial: text,
              onSave: (json) async {
                final got = rulesFromText(json.trim().isEmpty ? '[]' : json);
                if (got == null && json.trim() != '[]') {
                  throw Exception(s.p('Expected a list of rules.', 'یک فهرست از قانون‌ها لازم است.'));
                }
                change(() => rules
                  ..clear()
                  ..addAll(got ?? const []));
              },
            ),
          ),
        );
      }, hint: s.p('Applied here; then Save', 'اینجا اعمال می‌شود؛ بعد ذخیره کنید')),
      Act(Icons.copy_rounded, s.p('Copy rules', 'کپی قانون‌ها'), () => copyText(context, text)),
      Act(Icons.save_alt_rounded, s.p('Save rules to a file', 'ذخیرهٔ قانون‌ها در فایل'),
          () => saveTextFile(context, 'routing-rules.json', text)),
      Act(Icons.playlist_add_rounded, s.p('Import rules (add)', 'وارد کردن قانون (افزودن)'),
          () => import(false)),
      Act(Icons.swap_vert_rounded, s.p('Import rules (replace all)', 'وارد کردن قانون (جایگزینی همه)'),
          () => import(true),
          danger: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final t = tpl;
    Widget? body = loadingBody();
    if (body == null) {
      final rules = t!.rules;
      final strategy = _strategies.contains(t.domainStrategy) ? t.domainStrategy : null;
      body = CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            sliver: SliverToBoxAdapter(
              child: SoftBox(
                radius: 20,
                depth: 3,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: strategy,
                      decoration: InputDecoration(labelText: s.t('domain_strategy')),
                      items: [
                        for (final v in _strategies) DropdownMenuItem(value: v, child: Text(v)),
                      ],
                      onChanged: (v) => change(() => t.domainStrategy = v ?? 'AsIs'),
                    ),
                    const SizedBox(height: 10),
                    Text(s.t('rule_order_hint'),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: SoftColors.of(context).muted)),
                  ],
                ),
              ),
            ),
          ),
          if (rules.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyView(
                  icon: Icons.alt_route_rounded,
                  title: s.t('no_rules'),
                  subtitle: s.t('no_rules_hint')),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              sliver: SliverReorderableList(
                itemCount: rules.length,
                onReorderItem: (a, b) => change(() => rules.insert(b, rules.removeAt(a))),
                itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
                  key: ObjectKey(rules[i]),
                  index: i,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _RuleCard(
                      rule: rules[i],
                      index: i,
                      onTap: () => _edit(i),
                      onDelete: () => _delete(i),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await confirmLeave() && context.mounted) {
          setState(() => dirty = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.t('routing')),
          actions: [
            if (t != null)
              IconButton(
                  tooltip: s.p('More', 'بیشتر'),
                  icon: const Icon(Icons.more_horiz_rounded),
                  onPressed: _menu),
            if (t != null)
              IconButton(
                  tooltip: s.t('add_rule'),
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () => _edit(null)),
          ],
        ),
        body: body,
        bottomNavigationBar: t == null ? null : saveBar(),
      ),
    );
  }
}

class _RuleCard extends StatelessWidget {
  const _RuleCard({
    required this.rule,
    required this.index,
    required this.onTap,
    required this.onDelete,
  });

  final Map<String, dynamic> rule;
  final int index;
  final VoidCallback onTap, onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final g = SoftColors.of(context);
    final target = asStr(rule['outboundTag']) ??
        (rule['balancerTag'] != null ? 'balancer:${rule['balancerTag']}' : '-');
    final lines = ruleSummary(rule);
    final blocked = target.contains('block');
    return SoftBox(
      radius: 20,
      depth: 3,
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 0, 10),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: theme.colorScheme.primary.withValues(alpha: 0.14),
            ),
            child: Text(ltr('${index + 1}'),
                style: theme.textTheme.labelMedium
                    ?.copyWith(fontWeight: FontWeight.w800, color: theme.colorScheme.primary)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.arrow_forward_rounded,
                        size: 16, color: blocked ? badColor : theme.colorScheme.primary),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(target,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800, color: blocked ? badColor : null)),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                for (final l in lines.isEmpty ? ['-'] : lines)
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(l,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: g.muted)),
                  ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded),
            color: g.muted,
            onPressed: onDelete,
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Icon(Icons.drag_indicator_rounded, color: g.muted.withValues(alpha: 0.6)),
          ),
        ],
      ),
    );
  }
}

/// Add / edit one routing rule, laid out like the panel's rule form. Pops
/// with the new rule map.
class RuleFormScreen extends StatefulWidget {
  const RuleFormScreen({
    super.key,
    this.rule,
    required this.targets,
    required this.inboundTags,
    this.inboundRemarks = const {},
    this.userEmails = const [],
  });

  final Map<String, dynamic>? rule;

  /// Outbound tags, plus balancers as `balancer:TAG`.
  final List<String> targets;
  final List<String> inboundTags;

  /// Inbound remark by tag, shown next to the tag.
  final Map<String, String> inboundRemarks;

  /// Client emails for the "User" picker.
  final List<String> userEmails;

  @override
  State<RuleFormScreen> createState() => _RuleFormScreenState();
}

const _networks = ['tcp', 'udp'];
const _protocols = ['http', 'tls', 'quic', 'bittorrent'];
const _customTarget = '\u0000custom';

class _RuleFormScreenState extends State<RuleFormScreen> {
  late Map<String, dynamic> _base;
  String? _target;
  bool _enabled = true;
  final _comment = TextEditingController();
  final _domain = TextEditingController();
  final _ip = TextEditingController();
  final _port = TextEditingController();
  final _sourceIp = TextEditingController();
  final _sourcePort = TextEditingController();
  final _vlessRoute = TextEditingController();
  final _networkSel = <String>{};
  final _protocolSel = <String>{};
  final _inboundSel = <String>{};
  final _userSel = <String>{};
  int _rev = 0;

  static List<String> _items(dynamic v) {
    if (v == null) return const [];
    final list = v is List ? v.map((e) => '$e') : '$v'.split(',');
    return list.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }

  @override
  void initState() {
    super.initState();
    _fill(widget.rule ?? {'type': 'field'});
  }

  void _fill(Map<String, dynamic> r) {
    _base = Map<String, dynamic>.from(r);
    _target = asStr(r['outboundTag']) ??
        (r['balancerTag'] != null ? 'balancer:${r['balancerTag']}' : null);
    _enabled = r['enabled'] != false;
    _comment.text = asStr(r['comment']) ?? '';
    _domain.text = _items(r['domain']).join('\n');
    _ip.text = _items(r['ip']).join('\n');
    _sourceIp.text = _items(r['sourceIP'] ?? r['source']).join('\n');
    _port.text = asStr(r['port']) ?? '';
    _sourcePort.text = asStr(r['sourcePort']) ?? '';
    _vlessRoute.text = asStr(r['vlessRoute']) ?? '';
    void set(Set<String> sel, dynamic v) => sel
      ..clear()
      ..addAll(_items(v));
    set(_networkSel, r['network']);
    set(_protocolSel, r['protocol']);
    set(_inboundSel, r['inboundTag']);
    set(_userSel, r['user']);
    _rev++;
  }

  @override
  void dispose() {
    for (final c in [_comment, _domain, _ip, _port, _sourceIp, _sourcePort, _vlessRoute]) {
      c.dispose();
    }
    super.dispose();
  }

  static List<String> _lines(TextEditingController c) =>
      c.text.split(RegExp(r'[\n,]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  Map<String, dynamic> _build() {
    final r = Map<String, dynamic>.from(_base)
      ..remove('outboundTag')
      ..remove('balancerTag')
      ..remove('source');
    r['type'] = r['type'] ?? 'field';
    final t = _target ?? '';
    if (t.startsWith('balancer:')) {
      r['balancerTag'] = t.substring(9);
    } else if (t.isNotEmpty) {
      r['outboundTag'] = t;
    }
    void put(String k, Object? v) {
      final empty = v == null || (v is String && v.isEmpty) || (v is List && v.isEmpty);
      empty ? r.remove(k) : r[k] = v;
    }

    // The panel only writes these when they differ from the defaults.
    _enabled ? r.remove('enabled') : r['enabled'] = false;
    put('comment', _comment.text.trim());
    put('domain', _lines(_domain));
    put('ip', _lines(_ip));
    put('sourceIP', _lines(_sourceIp));
    put('user', _userSel.toList());
    put('port', _port.text.trim());
    put('sourcePort', _sourcePort.text.trim());
    put('vlessRoute', _vlessRoute.text.trim());
    put('network', _networkSel.join(','));
    put('protocol', _protocolSel.toList());
    put('inboundTag', _inboundSel.toList());
    return r;
  }

  void _submit() {
    final s = S.of(context);
    final r = _build();
    if (_target == null || _target!.isEmpty) {
      showSnack(context, s.t('rule_no_target'), error: true);
      return;
    }
    if (ruleSummary(r).isEmpty && r['attrs'] == null && r['sourceIP'] == null) {
      showSnack(context, s.t('rule_empty'), error: true);
      return;
    }
    Navigator.pop(context, r);
  }

  Future<void> _json() async {
    final s = S.of(context);
    final v = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (_) => JsonEditorScreen(
            title: s.t('advanced_json'), initial: JsonEditorScreen.pretty(_build())),
      ),
    );
    if (v is Map) setState(() => _fill(Map<String, dynamic>.from(asMap(v))));
  }

  /// A tag the lists don't know (e.g. an outbound added outside the panel).
  Future<void> _typeTarget() async {
    final s = S.of(context);
    final c = TextEditingController(text: _target ?? '');
    final v = await showGlassDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('rule_custom_tag')),
        content: TextField(
          controller: c,
          autofocus: true,
          textDirection: TextDirection.ltr,
          autocorrect: false,
          decoration: const InputDecoration(hintText: 'warp'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(s.t('apply'))),
        ],
      ),
    );
    c.dispose();
    setState(() {
      if (v != null && v.isNotEmpty) _target = v;
      _rev++;
    });
  }

  Widget _multi(String label, List<String> options, Set<String> sel,
          {String Function(String)? labelOf}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: MultiSelectField(
          label: label,
          options: options,
          selected: sel,
          labelOf: labelOf,
          onChanged: (v) => setState(() => sel
            ..clear()
            ..addAll(v)),
        ),
      );

  Widget _field(String label, TextEditingController c, {String? hint, int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          minLines: lines,
          maxLines: lines == 1 ? 1 : 8,
          textDirection: TextDirection.ltr,
          autocorrect: false,
          decoration: InputDecoration(labelText: label, hintText: hint, helperText: null),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final targets = {...widget.targets, if (_target != null) _target!}.toList();
    String inboundLabel(String tag) {
      final remark = widget.inboundRemarks[tag] ?? '';
      return remark.isEmpty ? tag : '$tag  ·  $remark';
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.rule == null ? s.t('new_rule') : s.t('edit_rule')),
        actions: [
          IconButton(
              tooltip: s.t('advanced_json'),
              icon: const Icon(Icons.data_object_rounded),
              onPressed: _json),
        ],
      ),
      body: FormAccordion(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            FormSection(
              title: s.t('rule_target'),
              icon: Icons.call_split_rounded,
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey('target#$_rev'),
                  initialValue: _target,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.t('rule_target')),
                  items: [
                    for (final t in targets)
                      DropdownMenuItem(
                          value: t,
                          child: Text(t.startsWith('balancer:') ? '⚖ ${t.substring(9)}' : t,
                              maxLines: 1, overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(
                      value: _customTarget,
                      child: Text(s.t('rule_custom_tag'),
                          style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                    ),
                  ],
                  onChanged: (v) => v == _customTarget
                      ? _typeTarget()
                      : setState(() => _target = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.t('enabled')),
                  value: _enabled,
                  onChanged: (v) => setState(() => _enabled = v),
                ),
                _field(s.t('rule_comment'), _comment),
              ],
            ),
            FormSection(
              title: s.t('rule_match'),
              icon: Icons.filter_alt_outlined,
              children: [
                Text(s.t('rule_match_hint'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: SoftColors.of(context).muted)),
                const SizedBox(height: 12),
                _field(s.t('rule_domain'), _domain, hint: s.t('rule_domain_hint'), lines: 3),
                _field(s.t('rule_ip'), _ip, hint: s.t('rule_ip_hint'), lines: 3),
                _field(s.t('rule_port'), _port, hint: '53,443,1000-2000'),
                _multi(s.t('rule_network'), _networks, _networkSel),
                _multi(s.t('rule_protocol'), _protocols, _protocolSel),
                _multi(s.t('rule_inbound'), widget.inboundTags, _inboundSel,
                    labelOf: inboundLabel),
                _multi(s.t('rule_user'), widget.userEmails, _userSel),
                _field(s.t('rule_source_ip'), _sourceIp, hint: '10.0.0.0/8', lines: 2),
                _field(s.t('rule_source_port'), _sourcePort, hint: '1000-2000'),
                _field(s.t('rule_vless_route'), _vlessRoute, hint: '53,443'),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _submit,
            icon: const Icon(Icons.check_rounded),
            label: Text(s.t('apply')),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          ),
        ),
      ),
    );
  }
}
