import 'package:flutter/material.dart';

import 'glass.dart';

/// Dropdown-style field that opens a glass bottom sheet with selectable
/// options; shows the picked value in a normal input-looking box. Mirrors
/// [MultiSelectField] but for a single choice, so `DropdownButtonFormField`
/// popups (native white Material menus) can be replaced with the app's
/// glass styling. Generic so callers keep their own option type (String, int,
/// …) and their `String Function(T)` label builders without a cast.
class SingleSelectField<T> extends StatelessWidget {
  const SingleSelectField({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    this.labelOf,
    this.colorOf,
    this.placeholder,
    this.showLabel = true,
    this.helperText,
    this.helperMaxLines,
    this.enabled = true,
  });

  final String label;
  final List<T> options;
  final T? value;
  final ValueChanged<T?> onChanged;

  /// Display text for an option (defaults to the option itself).
  final String Function(T)? labelOf;

  /// Optional text color for an option's row in the sheet (e.g. to highlight
  /// one entry). Returning null keeps the theme color for that row.
  final Color? Function(T)? colorOf;

  /// Shown when no option is selected.
  final String? placeholder;

  /// When false, the box omits its own floating label — use this when an
  /// outer widget already renders the label (as map_form's `_labeled` does).
  final bool showLabel;

  /// Helper text under the box (matches InputDecoration.helperText).
  final String? helperText;
  final int? helperMaxLines;

  /// When false the field is greyed out and does not open.
  final bool enabled;

  TextStyle? _rowStyle(BuildContext ctx, T o) {
    final c = colorOf?.call(o);
    return c == null ? null : TextStyle(color: c);
  }

  String _text(T o) {
    final t = labelOf?.call(o);
    if (t != null && t.isNotEmpty) return t;
    if (o == null || o == '') return placeholder ?? '';
    return '$o';
  }

  Future<void> _pick(BuildContext context) async {
    final all = <T>[...options];
    if (value != null && !all.contains(value)) all.insert(0, value as T);
    // Wrap the choice in a list so a legitimately-null option can be told
    // apart from a dismissed sheet (which returns null).
    final result = await showGlassSheet<List<T?>>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(label, style: Theme.of(ctx).textTheme.titleMedium),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final o in all)
                      ListTile(
                        selected: o == value,
                        title: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(_text(o), style: _rowStyle(ctx, o)),
                        ),
                        trailing: o == value
                            ? Icon(Icons.check_rounded, color: Theme.of(ctx).colorScheme.primary)
                            : null,
                        onTap: () => Navigator.pop(ctx, [o]),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (result != null) onChanged(result.first);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = value == null ? '' : _text(value as T);
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: enabled ? () => _pick(context) : null,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: showLabel ? label : null,
            isDense: true,
            helperText: helperText,
            helperMaxLines: helperMaxLines,
            suffixIcon: const Icon(Icons.arrow_drop_down_rounded),
          ),
          isEmpty: text.isEmpty,
          child: Text(
            text.isEmpty ? (placeholder ?? '') : text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textDirection: TextDirection.ltr,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ),
    );
  }
}
