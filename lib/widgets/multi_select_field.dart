import 'package:flutter/material.dart';

import '../l10n.dart';
import 'glass.dart';

/// Dropdown-style field that opens a checklist menu; shows the picked values.
class MultiSelectField extends StatelessWidget {
  const MultiSelectField({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.labelOf,
  });

  /// Display text for an option (defaults to the option itself).
  final String Function(String)? labelOf;

  final String label;
  final List<String> options;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  Future<void> _pick(BuildContext context) async {
    final s = S.of(context);
    final all = {...options, ...selected}.toList();
    final picked = {...selected};
    final result = await showGlassSheet<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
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
                        CheckboxListTile(
                          value: picked.contains(o),
                          title: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(labelOf?.call(o) ?? o,
                                textAlign: Directionality.of(ctx) == TextDirection.rtl
                                    ? TextAlign.right
                                    : TextAlign.left),
                          ),
                          onChanged: (v) =>
                              setSheet(() => v == true ? picked.add(o) : picked.remove(o)),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Row(
                    children: [
                      TextButton(
                        onPressed: () => setSheet(picked.clear),
                        child: Text(s.t('select_any')),
                      ),
                      const Spacer(),
                      FilledButton(
                        // Keep the option order, not the tap order.
                        onPressed: () =>
                            Navigator.pop(ctx, {...all.where(picked.contains)}),
                        child: Text(s.t('apply')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _pick(context),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.arrow_drop_down_rounded),
        ),
        isEmpty: false,
        child: selected.isEmpty
            ? Text(s.t('select_any'),
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor))
            : Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final v in selected)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(v,
                          textDirection: TextDirection.ltr,
                          style: theme.textTheme.labelMedium),
                    ),
                ],
              ),
      ),
    );
  }
}
