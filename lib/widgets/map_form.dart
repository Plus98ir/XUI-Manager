import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n.dart';
import '../screens/json_editor_screen.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/json.dart';
import 'common.dart';
import 'form_section.dart';
import 'glass.dart';
import 'multi_select_field.dart';

enum FK {
  text,
  number,
  decimal,
  toggle,
  select,

  /// Picks several of the options; stored as a list.
  multi,

  /// List of strings, one per line.
  lines,
  secret,

  /// Nested JSON value, edited in the JSON editor. With [FF.asString] it is
  /// stored as JSON text.
  json,

  /// Bytes shown as GB.
  gb,

  /// Unix milliseconds.
  date,
  note,

  /// A button: runs [FF.action].
  button,

  /// List of maps, each edited with [FF.item] in its own form.
  items,

  /// Map of text to text, one "name: value" per line.
  pairs,
}

typedef FMap = Map<String, dynamic>;

/// One field over a JSON map. [path] is dotted ("pingConfig.interval").
class FF {
  const FF(
    this.path,
    this.en,
    this.fa, {
    this.kind = FK.text,
    this.options = const [],
    this.optionLabel,
    this.hint,
    this.help,
    this.showIf,
    this.required = false,
    this.omitEmpty = false,
    this.asString = false,
    this.joined = false,
    this.maxLines = 1,
    this.def,
    this.action,
    this.icon,
    this.onChanged,
    this.suffix,
    this.item = const [],
    this.itemLabel,
    this.newItem = const {},
  });

  final String path, en, fa;
  final FK kind;

  /// Values of a select / multi. A select also keeps an unknown stored value.
  final List<Object?> options;
  final String Function(S s, Object? v)? optionLabel;
  final String? hint;

  /// Explanation under the field: (en, fa).
  final (String, String)? help;
  final bool Function(FMap m)? showIf;
  final bool required;

  /// Removes the key when the value is empty / zero / off.
  final bool omitEmpty;

  /// [FK.json] stored as text; [FK.number] stored as text.
  final bool asString;

  /// [FK.lines] and [FK.multi] stored as one comma-separated text.
  final bool joined;
  final int maxLines;

  /// Shown when the key is missing.
  final Object? def;
  final Future<void> Function(BuildContext context, FMap m)? action;
  final IconData? icon;

  /// Runs after the value changed, to adjust other fields.
  final void Function(FMap m)? onChanged;

  /// Small button inside a text field, e.g. "generate".
  final (IconData, Future<String?> Function(BuildContext context, FMap m))? suffix;

  /// [FK.items]: fields of one item, its one-line summary and a new one.
  final List<FF> item;
  final String Function(FMap item)? itemLabel;
  final Map<String, Object?> newItem;
}

class FGroup {
  const FGroup(this.en, this.fa, this.icon, this.fields, {this.showIf});

  final String en, fa;
  final IconData icon;
  final List<FF> fields;
  final bool Function(FMap m)? showIf;
}

/// Value at a dotted path; a number steps into a list ("peers.0.endpoint").
Object? pathGet(FMap m, String path) {
  Object? cur = m;
  for (final p in path.split('.')) {
    if (cur is Map) {
      cur = cur[p];
    } else if (cur is List) {
      final i = int.tryParse(p) ?? -1;
      if (i < 0 || i >= cur.length) return null;
      cur = cur[i];
    } else {
      return null;
    }
  }
  return cur;
}

/// Sets (or removes) the value at a dotted path, creating what is missing.
void pathSet(FMap m, String path, Object? v, {bool remove = false}) {
  final parts = path.split('.');
  Object cur = m;
  for (var n = 0; n < parts.length - 1; n++) {
    final next = _at(cur, parts[n]);
    if (next == null && remove) return;
    final wantList = int.tryParse(parts[n + 1]) != null;
    if (wantList ? next is List<dynamic> : next is FMap) {
      cur = next!;
      continue;
    }
    final Object made = wantList ? <dynamic>[] : asMap(next);
    _store(cur, parts[n], made);
    cur = made;
  }
  if (remove) {
    if (cur is Map) cur.remove(parts.last);
  } else {
    _store(cur, parts.last, v);
  }
}

Object? _at(Object c, String key) {
  if (c is Map) return c[key];
  final l = c as List, i = int.parse(key);
  return i < l.length ? l[i] : null;
}

void _store(Object c, String key, Object? v) {
  if (c is Map) {
    c[key] = v;
    return;
  }
  final l = c as List, i = int.parse(key);
  while (l.length <= i) {
    l.add(<String, dynamic>{});
  }
  l[i] = v;
}

bool isBlank(Object? v) =>
    v == null ||
    v == '' ||
    v == false ||
    v == 0 ||
    (v is List && v.isEmpty) ||
    (v is Map && v.isEmpty);

/// Fields over a map, rebuilt as it changes. Text fields keep their own
/// text; bump [revision] after changing the map from outside.
class MapFields extends StatefulWidget {
  const MapFields({
    super.key,
    required this.map,
    required this.fields,
    this.onChanged,
    this.revision = 0,
  });

  final FMap map;
  final List<FF> fields;
  final VoidCallback? onChanged;
  final int revision;

  @override
  State<MapFields> createState() => _MapFieldsState();
}

class _MapFieldsState extends State<MapFields> {
  int _rev = 0;

  FMap get m => widget.map;

  void _put(FF f, Object? v, {bool rebuild = true}) {
    pathSet(m, f.path, v, remove: f.omitEmpty && isBlank(v));
    if (f.onChanged != null) {
      f.onChanged!(m);
      _rev++;
    }
    if (rebuild || f.onChanged != null) setState(() {});
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final f in widget.fields)
            if (f.showIf == null || f.showIf!(m)) _field(context, f),
        ],
      );

  List<String> _listOf(FF f) {
    final v = pathGet(m, f.path) ?? f.def;
    if (v is String) {
      return v.split(RegExp(r'[,\n]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }
    return asList(v).map((e) => '$e').toList();
  }

  Object? _parse(FF f, String x) {
    final t = x.trim();
    switch (f.kind) {
      case FK.number:
        return f.asString ? t : int.tryParse(t) ?? (f.omitEmpty ? null : 0);
      case FK.decimal:
        return double.tryParse(t) ?? (f.omitEmpty ? null : 0);
      case FK.gb:
        return ((double.tryParse(t) ?? 0) * 1073741824).round();
      case FK.lines:
        final l = [
          for (final e in x.split(f.joined ? RegExp(r'[,\n]') : '\n'))
            if (e.trim().isNotEmpty) e.trim()
        ];
        return f.joined ? l.join(',') : l;
      case FK.pairs:
        return {
          for (final e in x.split('\n'))
            if (e.contains(':') && e.split(':').first.trim().isNotEmpty)
              e.substring(0, e.indexOf(':')).trim(): e.substring(e.indexOf(':') + 1).trim()
        };
      default:
        return x;
    }
  }

  Widget _field(BuildContext context, FF f) {
    final s = S.of(context);
    final label = s.p(f.en, f.fa);
    final help = f.help == null ? null : s.p(f.help!.$1, f.help!.$2);
    final v = pathGet(m, f.path) ?? f.def;
    switch (f.kind) {
      case FK.note:
        return Note(label, icon: f.icon ?? Icons.info_outline_rounded);
      case FK.button:
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: OutlinedButton.icon(
            icon: Icon(f.icon ?? Icons.play_arrow_rounded, size: 18),
            label: Text(label),
            onPressed: () async {
              await f.action!(context, m);
              if (!mounted) return;
              setState(() => _rev++);
              widget.onChanged?.call();
            },
          ),
        );
      case FK.toggle:
        return _toggle(context, f, label, help, v == true);
      case FK.select:
        final opts = [...f.options];
        if (!opts.contains(v)) opts.insert(0, v);
        return _labeled(
          context,
          label,
          help,
          DropdownButtonFormField<Object?>(
            key: ValueKey('${f.path}#$_rev#${widget.revision}#$v'),
            initialValue: v,
            isExpanded: true,
            decoration: const InputDecoration(isDense: true),
            items: [
              for (final o in opts)
                DropdownMenuItem(
                  value: o,
                  child: Text(
                      f.optionLabel?.call(s, o) ??
                          (o == null || o == '' ? s.p('Default', 'پیش‌فرض') : '$o'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (x) => _put(f, x),
          ),
        );
      case FK.multi:
        final ints = f.options.isNotEmpty && f.options.every((o) => o is int);
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: MultiSelectField(
            label: label,
            options: [for (final o in f.options) '$o'],
            selected: _listOf(f).toSet(),
            labelOf: f.optionLabel == null
                ? null
                : (o) => f.optionLabel!(s, ints ? int.tryParse(o) : o),
            onChanged: (x) => _put(f,
                f.joined ? x.join(',') : (ints ? [for (final e in x) asInt(e)] : x.toList())),
          ),
        );
      case FK.json:
        return _json(context, f, label, help, v);
      case FK.date:
        return _date(context, f, label, help, asInt(v) ?? 0);
      case FK.items:
        return _items(context, f, label, help);
      case FK.text ||
            FK.number ||
            FK.decimal ||
            FK.lines ||
            FK.secret ||
            FK.gb ||
            FK.pairs:
        final lines = f.kind == FK.lines || f.kind == FK.pairs;
        return _labeled(
          context,
          label,
          help,
          _TextBox(
            key: ValueKey('${f.path}#$_rev#${widget.revision}'),
            initial: f.kind == FK.pairs
                ? [
                    for (final e in asMap(v).entries)
                      '${e.key}: ${e.value is List ? (e.value as List).join(', ') : e.value}'
                  ].join('\n')
                : lines
                ? _listOf(f).join('\n')
                : f.kind == FK.gb
                    ? bytesToGbText(asInt(v) ?? 0)
                    : v?.toString() ?? '',
            hint: f.hint ?? (f.kind == FK.pairs ? 'Header: value' : null),
            secret: f.kind == FK.secret,
            minLines: lines ? 2 : 1,
            maxLines: lines ? 6 : f.maxLines,
            number: f.kind == FK.number || f.kind == FK.decimal || f.kind == FK.gb,
            decimal: f.kind == FK.decimal || f.kind == FK.gb,
            validator:
                f.required ? (x) => (x ?? '').trim().isEmpty ? s.t('required') : null : null,
            suffix: f.suffix == null ? null : _suffix(f),
            onChanged: (x) => _put(f, _parse(f, x), rebuild: false),
          ),
        );
    }
  }

  Widget _suffix(FF f) => IconButton(
        icon: Icon(f.suffix!.$1),
        onPressed: () async {
          try {
            final r = await f.suffix!.$2(context, m);
            if (r == null || !mounted) return;
            _put(f, r, rebuild: false);
            setState(() => _rev++);
          } catch (e) {
            if (mounted) showSnack(context, '$e', error: true);
          }
        },
      );

  Widget _toggle(BuildContext context, FF f, String label, String? help, bool on) {
    final c = Theme.of(context).inputDecorationTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: c.fillColor,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: c.enabledBorder!.borderSide.color)),
        child: SwitchListTile(
          dense: true,
          contentPadding: const EdgeInsetsDirectional.only(start: 14, end: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          subtitle: help == null ? null : Text(help, style: const TextStyle(fontSize: 11.5)),
          value: on,
          onChanged: (x) => _put(f, x),
        ),
      ),
    );
  }

  Widget _json(BuildContext context, FF f, String label, String? help, Object? v) {
    final s = S.of(context);
    final text = v is String ? v : (isBlank(v) ? '' : JsonEditorScreen.pretty(v));
    final empty = text.trim().isEmpty;
    return MenuRow(
      icon: Icons.data_object_rounded,
      title: label,
      subtitle: empty ? (help ?? s.t('field_empty')) : text.replaceAll(RegExp(r'\s+'), ' '),
      onTap: () async {
        final r = await Navigator.push<Object?>(
          context,
          MaterialPageRoute(
            builder: (_) => JsonEditorScreen(
              title: label,
              help: help,
              initial: empty ? '{}' : JsonEditorScreen.tryPretty(text),
            ),
          ),
        );
        if (r == null || !mounted) return;
        _put(f, f.asString ? (isBlank(r) ? '' : JsonEditorScreen.compact(r)) : r);
      },
    );
  }

  Widget _items(BuildContext context, FF f, String label, String? help) {
    final s = S.of(context);
    final list = asList(pathGet(m, f.path));
    Future<void> edit(int? i) async {
      final r = await editMap(
        context,
        title: label,
        fields: f.item,
        initial: i == null ? Map<String, dynamic>.from(f.newItem) : asMap(list[i]),
      );
      if (r == null || !mounted) return;
      _put(f, i == null ? [...list, r] : ([...list]..[i] = r));
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: GlassCard(
        title: label,
        trailing: IconButton(
            tooltip: s.p('Add', 'افزودن'),
            icon: const Icon(Icons.add_rounded),
            onPressed: () => edit(null)),
        children: [
          if (list.isEmpty)
            Text(help ?? s.p('Nothing here yet', 'هنوز چیزی نیست'),
                style: TextStyle(fontSize: 12, color: SoftColors.of(context).muted)),
          for (final (i, e) in list.indexed)
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => edit(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                          f.itemLabel?.call(asMap(e)) ?? JsonEditorScreen.compact(e),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: s.t('delete'),
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () {
                    final l = [...list]..removeAt(i);
                    _put(f, l);
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _date(BuildContext context, FF f, String label, String? help, int ms) {
    final d = ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
    return _labeled(
      context,
      label,
      help,
      InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          final p = await showDatePicker(
            context: context,
            initialDate: d ?? DateTime.now().add(const Duration(days: 30)),
            firstDate: DateTime(2020),
            lastDate: DateTime(2100),
          );
          if (p != null && mounted) {
            _put(f, DateTime(p.year, p.month, p.day, 23, 59, 59).millisecondsSinceEpoch);
          }
        },
        child: InputDecorator(
          decoration: InputDecoration(
            isDense: true,
            suffixIcon: d == null
                ? const Icon(Icons.event_outlined)
                : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => _put(f, 0)),
          ),
          child: Text(d == null ? S.of(context).t('unlimited') : fmtDate(d)),
        ),
      ),
    );
  }

  Widget _labeled(BuildContext context, String label, String? help, Widget field) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
              child:
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
            ),
            field,
            if (help != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4, top: 4),
                child: Text(help,
                    style: TextStyle(fontSize: 11.5, color: SoftColors.of(context).muted)),
              ),
          ],
        ),
      );
}

class _TextBox extends StatefulWidget {
  const _TextBox({
    super.key,
    required this.initial,
    required this.onChanged,
    this.hint,
    this.secret = false,
    this.number = false,
    this.decimal = false,
    this.minLines = 1,
    this.maxLines = 1,
    this.validator,
    this.suffix,
  });

  final String initial;
  final String? hint;
  final bool secret, number, decimal;
  final int minLines, maxLines;
  final ValueChanged<String> onChanged;
  final FormFieldValidator<String>? validator;
  final Widget? suffix;

  @override
  State<_TextBox> createState() => _TextBoxState();
}

class _TextBoxState extends State<_TextBox> {
  bool _hide = true;

  @override
  Widget build(BuildContext context) => TextFormField(
        initialValue: widget.initial,
        obscureText: widget.secret && _hide,
        textDirection: TextDirection.ltr,
        autocorrect: false,
        keyboardType: widget.number
            ? TextInputType.numberWithOptions(decimal: widget.decimal, signed: true)
            : (widget.maxLines > 1 ? TextInputType.multiline : null),
        inputFormatters: widget.number
            ? [FilteringTextInputFormatter.allow(RegExp(widget.decimal ? r'[-0-9.]' : r'[-0-9]'))]
            : null,
        minLines: widget.secret ? 1 : widget.minLines,
        maxLines: widget.secret ? 1 : widget.maxLines,
        validator: widget.validator,
        decoration: InputDecoration(
          isDense: true,
          hintText: widget.hint ?? S.of(context).t('field_empty'),
          suffixIcon: widget.secret
              ? IconButton(
                  icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _hide = !_hide),
                )
              : widget.suffix,
        ),
        onChanged: widget.onChanged,
      );
}

/// Opens a form over a copy of [initial]; returns the edited map, or null
/// when it was left. Nothing is sent to the panel.
Future<FMap?> editMap(
  BuildContext context, {
  required String title,
  List<FF> fields = const [],
  List<FGroup> Function(FMap m)? groups,
  required FMap initial,
  String? Function(S s, FMap map)? validate,
  bool json = false,
}) async {
  FMap? out;
  await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (_) => MapFormScreen(
        title: title,
        groups: groups == null ? [FGroup('', '', Icons.tune_rounded, fields)] : const [],
        groupsOf: groups,
        initial: initial,
        local: true,
        json: json,
        validate: validate,
        onSave: (m) async => out = m,
      ),
    ),
  );
  return out;
}

/// Full-screen form over a JSON map; pops `true` after a successful save.
class MapFormScreen extends StatefulWidget {
  const MapFormScreen({
    super.key,
    required this.title,
    required this.groups,
    required this.initial,
    required this.onSave,
    this.validate,
    this.saveLabel,
    this.groupsOf,
    this.local = false,
    this.json = false,
  });

  final String title;

  /// One group is shown open without an accordion header.
  final List<FGroup> groups;

  /// Groups that depend on the values, instead of [groups].
  final List<FGroup> Function(FMap m)? groupsOf;

  /// The caller keeps the map: "Apply" instead of "Save", no message.
  final bool local;

  /// Adds a button that opens the whole map as JSON.
  final bool json;
  final FMap initial;
  final Future<void> Function(FMap map) onSave;

  /// Returns an error message, or null when the map can be saved.
  final String? Function(S s, FMap map)? validate;
  final String? saveLabel;

  @override
  State<MapFormScreen> createState() => _MapFormScreenState();
}

class _MapFormScreenState extends State<MapFormScreen> {
  late final FMap _m = deepCopy(widget.initial);
  final _form = GlobalKey<FormState>();
  final _accordion = GlobalKey<FormAccordionState>();
  bool _saving = false;
  bool _dirty = false;
  int _rev = 0;

  List<FGroup> get _groups => [
        for (final g in widget.groupsOf?.call(_m) ?? widget.groups)
          if (g.showIf == null || g.showIf!(_m)) g
      ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _accordion.currentState?.open(_groups.first.en);
    });
  }

  Future<void> _editJson() async {
    final v = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            JsonEditorScreen(title: widget.title, initial: JsonEditorScreen.pretty(_m)),
      ),
    );
    if (v is! Map || !mounted) return;
    setState(() {
      _m
        ..clear()
        ..addAll(asMap(v));
      _dirty = true;
      _rev++;
    });
  }

  Future<void> _save() async {
    final s = S.of(context);
    if (!_form.currentState!.validate()) {
      showSnack(context, s.p('Fill in the required fields.', 'فیلدهای لازم را پر کنید.'),
          error: true);
      return;
    }
    final err = widget.validate?.call(s, _m);
    if (err != null) return showSnack(context, err, error: true);
    setState(() => _saving = true);
    try {
      await widget.onSave(_m);
      if (!mounted) return;
      if (!widget.local) showSnack(context, s.t('done'));
      setState(() => _dirty = false);
      // The route must see the cleared flag before it is popped.
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final groups = _groups;
    void changed() => setState(() => _dirty = true);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (did, _) async {
        if (did || _saving) return;
        if (await confirmDialog(context,
                title: s.t('discard_q'), action: s.t('discard'), danger: true) &&
            context.mounted) {
          setState(() => _dirty = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title), actions: [
          if (widget.json)
            IconButton(
                tooltip: s.t('advanced_json'),
                icon: const Icon(Icons.data_object_rounded),
                onPressed: _editJson),
        ]),
        body: Form(
          key: _form,
          child: FormAccordion(
            key: _accordion,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                if (groups.length == 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: MapFields(
                        map: _m,
                        fields: groups.first.fields,
                        onChanged: changed,
                        revision: _rev),
                  )
                else
                  for (final g in groups)
                    FormSection(
                      key: ValueKey(g.en),
                      id: g.en,
                      title: s.p(g.en, g.fa),
                      icon: g.icon,
                      children: [
                        MapFields(
                            map: _m, fields: g.fields, onChanged: changed, revision: _rev)
                      ],
                    ),
              ],
            ),
          ),
        ),
        bottomNavigationBar:
            SaveBar(
                busy: _saving,
                onSave: _save,
                label: widget.saveLabel ?? s.t(widget.local ? 'apply' : 'save')),
      ),
    );
  }
}

/// Full-width save button under a form.
class SaveBar extends StatelessWidget {
  const SaveBar({super.key, required this.busy, required this.onSave, required this.label});

  final bool busy;
  final VoidCallback? onSave;
  final String label;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: busy ? null : onSave,
            icon: busy
                ? const SizedBox.square(
                    dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.check_rounded),
            label: Text(label),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          ),
        ),
      );
}
