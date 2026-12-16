import 'package:flutter/material.dart';

import 'soft.dart';

/// Keeps at most one [FormSection] below it open: opening a section closes
/// the one that was open. Every section starts closed.
class FormAccordion extends StatefulWidget {
  const FormAccordion({super.key, required this.child, this.expandAll = false});

  final Widget child;

  /// Shows every section open (e.g. while filtering by a search).
  final bool expandAll;

  @override
  State<FormAccordion> createState() => FormAccordionState();
}

class FormAccordionState extends State<FormAccordion> {
  String? _open;

  /// Opens the section titled [id] (closing the others).
  void open(String id) => setState(() => _open = id);

  void _toggle(String id) => setState(() => _open = _open == id ? null : id);

  @override
  Widget build(BuildContext context) =>
      _AccordionScope(
          open: _open, all: widget.expandAll, toggle: _toggle, child: widget.child);
}

class _AccordionScope extends InheritedWidget {
  const _AccordionScope(
      {required this.open, required this.all, required this.toggle, required super.child});

  final String? open;
  final bool all;
  final void Function(String id) toggle;

  bool isOpen(String id) => all || open == id;

  @override
  bool updateShouldNotify(_AccordionScope old) => old.open != open || old.all != all;
}

/// Collapsible card used to group form fields. Closed children stay mounted
/// (hidden), so form validation still sees their fields.
class FormSection extends StatefulWidget {
  const FormSection({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.initiallyExpanded = true,
    this.badge,
    this.id,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  /// Ignored inside a [FormAccordion].
  final bool initiallyExpanded;

  /// Small count shown after the title.
  final String? badge;

  /// Accordion id; defaults to [title].
  final String? id;

  @override
  State<FormSection> createState() => _FormSectionState();
}

class _FormSectionState extends State<FormSection> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scope = context.dependOnInheritedWidgetOfExactType<_AccordionScope>();
    final id = widget.id ?? widget.title;
    final expanded = scope != null ? scope.isOpen(id) : _expanded;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: SoftBox(
        depth: 4,
        radius: 20,
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => scope != null
                  ? scope.toggle(id)
                  : setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 12, 14),
                child: Row(
                  children: [
                    Icon(widget.icon, color: theme.colorScheme.primary),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                          ),
                          if (widget.badge != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(widget.badge!, style: theme.textTheme.labelSmall),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedRotation(
                      turns: expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(Icons.expand_more_rounded),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: Visibility(
                visible: expanded,
                maintainState: true,
                child: Padding(
                  // Top padding leaves room for the first field's floating label.
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: widget.children,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
