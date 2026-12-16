import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n.dart';
import '../theme.dart';
import '../utils/format.dart';
import 'common.dart';
import 'soft.dart';

/// A column of [GlassTable]. Tapping its title sorts by [sort].
class TCol<T> {
  const TCol(this.label, this.cell, {this.sort, this.flex = 3, this.wide = false, this.end = false});

  final String label;
  final Widget Function(BuildContext context, T row) cell;
  final Comparable<Object?>? Function(T row)? sort;
  final int flex;

  /// Only shown when there is room (tablet / landscape).
  final bool wide;
  final bool end;
}

/// Page-specific filter chip.
class TFilter<T> {
  const TFilter(this.id, this.label, this.test, {this.color});

  final String id, label;
  final bool Function(T row) test;
  final Color? color;
}

/// The one table every list of records uses: search, sort by tapping a
/// column, time filter, page filters, 10/25/50 rows per page and a footer
/// with the count and total. Not scrollable itself: put it in a ListView.
class GlassTable<T> extends StatefulWidget {
  const GlassTable({
    super.key,
    required this.rows,
    required this.cols,
    required this.id,
    required this.search,
    this.filters = const [],
    this.initialFilter,
    this.dateOf,
    this.onTap,
    this.selected,
    this.onSelect,
    this.total,
    this.emptyIcon = Icons.inbox_outlined,
    this.emptyTitle,
    this.searchHint,
    this.sortCol,
    this.ascending = true,
    this.dim,
  });

  final List<T> rows;
  final List<TCol<T>> cols;
  final String Function(T row) id;

  /// Text the search box looks in.
  final String Function(T row) search;
  final List<TFilter<T>> filters;
  final String? initialFilter;

  /// Enables the time filter (all / this month / last month / 3 months).
  final DateTime? Function(T row)? dateOf;
  final ValueChanged<T>? onTap;

  /// Multi-select: the picked ids and the callback that replaces them.
  /// Long-press a row to start.
  final Set<String>? selected;
  final void Function(Set<String> ids)? onSelect;

  /// Total shown in the footer for the rows that match.
  final String Function(List<T> rows)? total;
  final IconData emptyIcon;
  final String? emptyTitle, searchHint;

  /// Initial sort column; null keeps the given order.
  final int? sortCol;
  final bool ascending;

  /// Draws a row faded (disabled records).
  final bool Function(T row)? dim;

  @override
  State<GlassTable<T>> createState() => _GlassTableState<T>();
}

class _GlassTableState<T> extends State<GlassTable<T>> {
  String _q = '';
  late String? _filter = widget.initialFilter;
  int _time = 0;
  late int? _sort = widget.sortCol;
  late bool _asc = widget.ascending;
  int _size = 10;
  int _page = 0;

  @override
  void didUpdateWidget(GlassTable<T> old) {
    super.didUpdateWidget(old);
    if (old.initialFilter != widget.initialFilter) {
      _filter = widget.initialFilter;
      _page = 0;
    }
  }

  bool _inTime(T r) {
    if (_time == 0 || widget.dateOf == null) return true;
    final d = widget.dateOf!(r);
    if (d == null) return false;
    final now = DateTime.now();
    final month = DateTime(now.year, now.month);
    return switch (_time) {
      1 => !d.isBefore(month),
      2 => !d.isBefore(DateTime(now.year, now.month - 1)) && d.isBefore(month),
      _ => !d.isBefore(DateTime(now.year, now.month - 2)),
    };
  }

  List<T> _matching() {
    final f = widget.filters.where((f) => f.id == _filter).firstOrNull;
    final out = [
      for (final r in widget.rows)
        if ((f == null || f.test(r)) &&
            _inTime(r) &&
            (_q.isEmpty || widget.search(r).toLowerCase().contains(_q)))
          r
    ];
    final by = _sort == null ? null : widget.cols[_sort!].sort;
    if (by == null) return out;
    // Stable: equal rows keep the panel's order; rows without a value go last.
    final keyed = [for (final (i, r) in out.indexed) (by(r), i, r)]..sort((a, b) {
        final x = a.$1, y = b.$1;
        if (x == null || y == null) {
          if (x == null && y == null) return a.$2.compareTo(b.$2);
          return x == null ? 1 : -1;
        }
        final c = _asc ? x.compareTo(y) : y.compareTo(x);
        return c != 0 ? c : a.$2.compareTo(b.$2);
      });
    return [for (final k in keyed) k.$3];
  }

  void _toggle(T r) {
    final ids = {...?widget.selected};
    final id = widget.id(r);
    ids.contains(id) ? ids.remove(id) : ids.add(id);
    widget.onSelect!(ids);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final g = SoftColors.of(context);
    final theme = Theme.of(context);
    final rows = _matching();
    final pages = math.max(1, (rows.length / _size).ceil());
    final page = math.min(_page, pages - 1);
    final from = page * _size;
    final view = rows.skip(from).take(_size).toList();
    final selecting = widget.selected?.isNotEmpty ?? false;

    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 640;
      final cols = [
        for (final (i, c) in widget.cols.indexed)
          if (wide || !c.wide) (i, c)
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: widget.searchHint ?? s.p('Search…', 'جستجو…'),
              border: _pillBorder(g.tileBorder),
              enabledBorder: _pillBorder(g.tileBorder),
              focusedBorder: _pillBorder(theme.colorScheme.primary),
            ),
            onChanged: (v) => setState(() {
              _q = v.trim().toLowerCase();
              _page = 0;
            }),
          ),
          if (widget.filters.isNotEmpty) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(children: [
                for (final f in [
                  TFilter<T>('', s.p('All', 'همه'), (_) => true),
                  ...widget.filters,
                ])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text('${f.label} ${ltr('${widget.rows.where(f.test).length}')}'),
                      labelStyle: theme.chipTheme.labelStyle?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: f.color == null
                              ? null
                              : Color.lerp(f.color, g.dark ? Colors.white : Colors.black, 0.35)),
                      selected: (_filter ?? '') == f.id,
                      onSelected: (_) => setState(() {
                        _filter = f.id.isEmpty ? null : f.id;
                        _page = 0;
                      }),
                    ),
                  ),
              ]),
            ),
          ],
          if (widget.dateOf != null) ...[
            const SizedBox(height: 6),
            Segments(
              labels: [
                s.p('All', 'همه'),
                s.p('This month', 'این ماه'),
                s.p('Last month', 'ماه قبل'),
                s.p('3 months', '۳ ماه'),
              ],
              index: _time,
              onTap: (i) => setState(() {
                _time = i;
                _page = 0;
              }),
            ),
          ],
          const SizedBox(height: 12),
          SoftBox(
            radius: 24,
            depth: 4,
            padding: EdgeInsets.zero,
            child: rows.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: EmptyView(
                        icon: widget.emptyIcon,
                        title: widget.emptyTitle ?? s.p('Nothing here', 'چیزی نیست')),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 14, 0),
                        child: Row(
                          children: [
                            if (selecting) _selectAll(rows),
                            for (final (i, c) in cols)
                              Expanded(flex: c.flex, child: _head(context, i, c)),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: g.tileBorder),
                      for (final (n, r) in view.indexed) ...[
                        if (n > 0)
                          Divider(
                              height: 1,
                              indent: 14,
                              endIndent: 14,
                              color: g.tileBorder.withValues(alpha: g.tileBorder.a * 0.5)),
                        _row(context, r, cols, selecting),
                      ],
                      Divider(height: 1, color: g.tileBorder),
                      _footer(context, rows, from, view.length, page, pages),
                    ],
                  ),
          ),
        ],
      );
    });
  }

  OutlineInputBorder _pillBorder(Color c) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide(color: c));

  /// Selects every matching row, not only this page.
  Widget _selectAll(List<T> rows) {
    final all = rows.every((r) => widget.selected!.contains(widget.id(r)));
    return SizedBox(
      width: 34,
      child: Checkbox(
        visualDensity: VisualDensity.compact,
        tristate: true,
        value: all ? true : null,
        onChanged: (_) => widget.onSelect!(all ? {} : {for (final r in rows) widget.id(r)}),
      ),
    );
  }

  Widget _head(BuildContext context, int i, TCol<T> c) {
    final active = _sort == i;
    final color = active ? Theme.of(context).colorScheme.primary : SoftColors.of(context).muted;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: c.sort == null
          ? null
          : () => setState(() {
                if (active) {
                  _asc = !_asc;
                } else {
                  _sort = i;
                  _asc = true;
                }
              }),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 2),
        child: Row(
          mainAxisAlignment: c.end ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: [
            Flexible(
              child: Text(c.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: color)),
            ),
            if (active)
              Icon(_asc ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded,
                  size: 18, color: color),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, T r, List<(int, TCol<T>)> cols, bool selecting) {
    final picked = widget.selected?.contains(widget.id(r)) ?? false;
    return InkWell(
      onTap: selecting ? () => _toggle(r) : (widget.onTap == null ? null : () => widget.onTap!(r)),
      onLongPress: widget.onSelect == null ? null : () => _toggle(r),
      child: Container(
        color: picked ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.12) : null,
        padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 10),
        child: Opacity(
          opacity: (widget.dim?.call(r) ?? false) ? 0.6 : 1,
          child: Row(
            children: [
              if (selecting)
                SizedBox(
                  width: 34,
                  child: Checkbox(
                    visualDensity: VisualDensity.compact,
                    value: picked,
                    onChanged: (_) => _toggle(r),
                  ),
                ),
              for (final (_, c) in cols)
                Expanded(
                  flex: c.flex,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Align(
                      alignment:
                          c.end ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                      child: c.cell(context, r),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _footer(BuildContext context, List<T> rows, int from, int shown, int page, int pages) {
    final s = S.of(context);
    final g = SoftColors.of(context);
    final small = TextStyle(fontSize: 12, color: g.muted);
    Widget arrow(IconData icon, String tip, VoidCallback? go) => IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          style: IconButton.styleFrom(
              backgroundColor: g.tile, side: BorderSide(color: g.tileBorder)),
          icon: Icon(icon, size: 18),
          onPressed: go,
        );
    final total = widget.total?.call(rows);
    final range = ltr('${from + 1}–${from + shown}');
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              [
                '$range ${s.p('of', 'از')} ${ltr('${rows.length}')}',
                if (total != null) total,
              ].join('\n'),
              style: small,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          for (final n in const [10, 25, 50])
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() {
                _size = n;
                _page = 0;
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 10),
                child: Text('$n',
                    style: small.copyWith(
                        fontWeight: _size == n ? FontWeight.w800 : null,
                        color: _size == n ? Theme.of(context).colorScheme.primary : null)),
              ),
            ),
          const SizedBox(width: 4),
          arrow(Icons.chevron_left_rounded, s.p('Previous page', 'صفحهٔ قبل'),
              page > 0 ? () => setState(() => _page = page - 1) : null),
          arrow(Icons.chevron_right_rounded, s.p('Next page', 'صفحهٔ بعد'),
              page < pages - 1 ? () => setState(() => _page = page + 1) : null),
        ],
      ),
    );
  }
}

/// Segmented pill used for the time filter and page tabs.
class Segments extends StatelessWidget {
  const Segments({super.key, required this.labels, required this.index, required this.onTap});

  final List<String> labels;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final g = SoftColors.of(context);
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: g.tile,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: g.tileBorder),
      ),
      child: Row(
        children: [
          for (final (i, l) in labels.indexed)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: () => onTap(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: i == index ? (g.dark ? 0.24 : 0.16) : 0),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(l,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                          color: i == index ? null : g.muted)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Two-line cell: a strong first line and a muted second one.
class Cell2 extends StatelessWidget {
  const Cell2(this.top, {super.key, this.bottom, this.color, this.leading});

  final String top;
  final String? bottom;
  final Color? color;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 8)],
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(top,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                if ((bottom ?? '').isNotEmpty)
                  Text(bottom!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 11.5, color: color ?? SoftColors.of(context).muted)),
              ],
            ),
          ),
        ],
      );
}

/// Status light in front of a record.
class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.glow = false});

  final Color color;
  final bool glow;

  @override
  Widget build(BuildContext context) => Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          boxShadow:
              glow ? [BoxShadow(color: color.withValues(alpha: 0.35), spreadRadius: 3.5)] : null,
        ),
      );
}

/// "used / total" with a bar under it.
class UsageCell extends StatelessWidget {
  const UsageCell({super.key, required this.used, required this.total});

  final int used, total;

  @override
  Widget build(BuildContext context) {
    final v = total > 0 ? (used / total).clamp(0.0, 1.0).toDouble() : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
              '${fmtBytes(used, decimals: 1)} / ${total > 0 ? fmtBytes(total, decimals: 0) : '∞'}',
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: v ?? 0,
            minHeight: 4,
            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
            color: usageColor(v),
          ),
        ),
      ],
    );
  }
}
