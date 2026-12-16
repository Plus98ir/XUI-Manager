import 'package:flutter/material.dart';

import '../l10n.dart';
import 'common.dart';
import 'data_table.dart';
import 'glass.dart';

typedef Rec = Map<String, dynamic>;

/// A page with one list of panel records: loads it, shows it in the shared
/// table and opens an action sheet for the tapped row.
class RecordsScreen extends StatefulWidget {
  const RecordsScreen({
    super.key,
    required this.title,
    required this.load,
    required this.cols,
    required this.id,
    required this.search,
    this.name,
    this.filters = const [],
    this.actions,
    this.onTap,
    this.onAdd,
    this.addLabel,
    this.bulk,
    this.top,
    this.dateOf,
    this.total,
    this.dim,
    this.emptyTitle,
    this.emptyIcon = Icons.inbox_outlined,
    this.menu,
    this.embedded = false,
  });

  final String title;
  final Future<List<Rec>> Function() load;
  final List<TCol<Rec>> cols;
  final String Function(Rec r) id, search;

  /// Title of a row's action sheet; defaults to [id].
  final String Function(Rec r)? name;
  final List<TFilter<Rec>> filters;

  /// Actions for a row. [reload] refreshes the list.
  final List<Act> Function(BuildContext context, Rec r, VoidCallback reload)? actions;
  final void Function(BuildContext context, Rec r, VoidCallback reload)? onTap;
  final Future<void> Function(BuildContext context, VoidCallback reload)? onAdd;
  final String? addLabel;

  /// Actions for the rows picked by long-press.
  final List<Act> Function(BuildContext context, List<Rec> rows, VoidCallback reload)? bulk;

  /// Widgets above the table.
  final List<Widget> Function(BuildContext context, List<Rec> rows, VoidCallback reload)? top;
  final DateTime? Function(Rec r)? dateOf;
  final String Function(List<Rec> rows)? total;
  final bool Function(Rec r)? dim;
  final String? emptyTitle;
  final IconData emptyIcon;

  /// Page-level actions behind the app bar's menu button.
  final List<Act> Function(BuildContext context, List<Rec> rows, VoidCallback reload)? menu;

  /// Without its own app bar, as a tab of another page.
  final bool embedded;

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  List<Rec>? _rows;
  Object? _error;
  Set<String> _picked = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.load();
      if (!mounted) return;
      final ids = r.map(widget.id).toSet();
      setState(() {
        _rows = r;
        _error = null;
        _picked = _picked.intersection(ids);
      });
    } catch (e) {
      if (!mounted) return;
      if (_rows != null) showSnack(context, '$e', error: true);
      setState(() => _error = e);
    }
  }

  void _tap(Rec r) {
    if (widget.onTap != null) return widget.onTap!(context, r, _load);
    final acts = widget.actions?.call(context, r, _load) ?? const [];
    if (acts.isNotEmpty) showActions(context, (widget.name ?? widget.id)(r), acts);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final rows = _rows;
    final buttons = [
      if (widget.menu != null && rows != null)
        IconButton(
            tooltip: s.p('More', 'بیشتر'),
            icon: const Icon(Icons.more_horiz_rounded),
            onPressed: () => showActions(context, widget.title, widget.menu!(context, rows, _load))),
      if (widget.onAdd != null)
        IconButton(
            tooltip: widget.addLabel ?? s.p('Add', 'افزودن'),
            icon: const Icon(Icons.add_rounded),
            onPressed: () => widget.onAdd!(context, _load)),
    ];
    final Widget body;
    if (rows == null) {
      body = _error != null
          ? ErrorView(message: '$_error', onRetry: _load)
          : const Center(child: CircularProgressIndicator());
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: pagePad(context),
          children: [
            if (widget.embedded && buttons.isNotEmpty)
              Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons),
            ...?widget.top?.call(context, rows, _load),
            GlassTable<Rec>(
              rows: rows,
              cols: widget.cols,
              id: widget.id,
              search: widget.search,
              filters: widget.filters,
              dateOf: widget.dateOf,
              total: widget.total,
              dim: widget.dim,
              emptyTitle: widget.emptyTitle,
              emptyIcon: widget.emptyIcon,
              onTap: widget.onTap == null && widget.actions == null ? null : _tap,
              selected: widget.bulk == null ? null : _picked,
              onSelect: widget.bulk == null ? null : (v) => setState(() => _picked = v),
            ),
          ],
        ),
      );
    }
    final bar = _picked.isEmpty
        ? null
        : SelectionBar(
            count: _picked.length,
            onClear: () => setState(() => _picked = {}),
            onActions: () {
              final sel = [for (final r in _rows!) if (_picked.contains(widget.id(r))) r];
              showActions(context, s.p('${sel.length} selected', '${sel.length} مورد انتخاب شده'),
                  widget.bulk!(context, sel, _load));
            },
          );
    if (widget.embedded) {
      return Stack(children: [
        Positioned.fill(child: body),
        if (bar != null) Positioned(left: 0, right: 0, bottom: 0, child: bar),
      ]);
    }
    return Scaffold(
      extendBody: true,
      appBar: AppBar(title: Text(widget.title), actions: buttons),
      body: body,
      bottomNavigationBar: bar,
    );
  }
}

/// Floating bar shown while rows are picked.
class SelectionBar extends StatelessWidget {
  const SelectionBar(
      {super.key, required this.count, required this.onClear, required this.onActions});

  final int count;
  final VoidCallback onClear, onActions;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: GlassPane(
          radius: BorderRadius.circular(30),
          padding: const EdgeInsets.all(6),
          child: Row(
            children: [
              IconButton(
                  tooltip: s.t('cancel'), icon: const Icon(Icons.close_rounded), onPressed: onClear),
              Expanded(
                child: Text(s.p('$count selected', '$count انتخاب'),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              FilledButton.icon(
                onPressed: onActions,
                icon: const Icon(Icons.bolt_rounded, size: 18),
                label: Text(s.p('Actions', 'کارها')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
