import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../l10n.dart';
import '../theme.dart';
import 'soft.dart';

/// Space a scrolling page leaves around its content, including the floating
/// nav bar below it.
EdgeInsets pagePad(BuildContext context, {double top = 8, double side = 16}) =>
    EdgeInsets.fromLTRB(side, top, side, 24 + MediaQuery.paddingOf(context).bottom);

/// Real frosted pane for things that float over content: blurs what is
/// behind it. Use [SoftBox] for cards inside a page.
class GlassPane extends StatelessWidget {
  const GlassPane({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(28)),
    this.blur = 26,
    this.tint = 0.55,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final BorderRadius radius;
  final double blur;

  /// How solid the pane is, 0..1.
  final double tint;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final g = SoftColors.of(context);
    final base = g.dark ? Color.lerp(g.bg[1], Colors.white, 0.05)! : Colors.white;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [BoxShadow(color: g.shadow, blurRadius: 30, offset: const Offset(0, 12))],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: radius,
              color: base.withValues(alpha: tint),
              border: Border.all(color: g.tileBorder),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet made of glass, with a drag handle.
Future<T?> showGlassSheet<T>({required BuildContext context, required WidgetBuilder builder}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      barrierColor: Colors.black.withValues(alpha: 0.4),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: GlassPane(
          tint: SoftColors.of(ctx).dark ? 0.74 : 0.8,
          radius: const BorderRadius.vertical(top: Radius.circular(30)),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: SoftColors.of(ctx).muted.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Flexible(child: builder(ctx)),
              ],
            ),
          ),
        ),
      ),
    );

/// Dialog over a blurred page.
Future<T?> showGlassDialog<T>(
        {required BuildContext context,
        required WidgetBuilder builder,
        bool barrierDismissible = true}) =>
    showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (ctx) => BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: builder(ctx),
      ),
    );

/// One entry of an action sheet.
class Act {
  const Act(this.icon, this.label, this.run, {this.danger = false, this.hint});

  final IconData icon;
  final String label;
  final String? hint;
  final bool danger;
  final VoidCallback run;
}

/// Sheet with a list of actions for one record.
Future<void> showActions(BuildContext context, String title, List<Act> acts, {Widget? top}) async {
  final picked = await showGlassSheet<Act>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Text(title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          ),
          if (top != null) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 10), child: top),
          for (final a in acts)
            ListTile(
              dense: true,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              leading: IconBadge(icon: a.icon, size: 36, color: a.danger ? badColor : null),
              title: Text(a.label,
                  style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: a.danger ? badColor : null)),
              subtitle: a.hint == null ? null : Text(a.hint!),
              onTap: () => Navigator.pop(ctx, a),
            ),
        ],
      ),
    ),
  );
  picked?.run();
}

class NavItem {
  const NavItem(this.icon, this.label);

  final IconData icon;
  final String label;
}

/// Floating glass navigation pill.
class GlassNavBar extends StatelessWidget {
  const GlassNavBar({super.key, required this.items, required this.index, required this.onTap});

  final List<NavItem> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final g = SoftColors.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Align(
        heightFactor: 1,
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
            child: GlassPane(
              radius: BorderRadius.circular(36),
              tint: g.dark ? 0.5 : 0.62,
              padding: const EdgeInsets.all(5),
              child: Row(
                children: [
                  for (final (i, it) in items.indexed)
                    Expanded(
                      child: Semantics(
                        selected: i == index,
                        button: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(32),
                          onTap: () => onTap(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                            height: 56,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(32),
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: i == index
                                    ? g.accent
                                    : [g.accent.first.withValues(alpha: 0), g.accent.last.withValues(alpha: 0)],
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(it.icon,
                                    size: 21,
                                    color: i == index
                                        ? g.onAccent ?? Colors.white
                                        : theme.colorScheme.onSurface),
                                const SizedBox(height: 1),
                                Text(it.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                                        color: i == index
                                            ? g.onAccent ?? Colors.white
                                            : theme.colorScheme.onSurface)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Title block at the top of a tab.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const []});

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  if (subtitle != null)
                    Text(subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: SoftColors.of(context).muted, fontSize: 12.5)),
                ],
              ),
            ),
            for (final a in actions) ...[const SizedBox(width: 8), a],
          ],
        ),
      );
}

/// Small colored status tag.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color, this.ltr = false});

  final String text;
  final Color? color;
  final bool ltr;

  @override
  Widget build(BuildContext context) {
    final g = SoftColors.of(context);
    final c = color ?? g.muted;
    final ink = g.dark ? Color.lerp(c, Colors.white, 0.35)! : Color.lerp(c, Colors.black, 0.35)!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: g.dark ? 0.16 : 0.14),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Text(text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: ltr ? TextDirection.ltr : null,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: ink)),
    );
  }
}

/// Card with a title row.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    this.title,
    this.icon,
    this.trailing,
    required this.children,
    this.onTap,
  });

  final String? title;
  final IconData? icon;
  final Widget? trailing;
  final List<Widget> children;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SoftBox(
          radius: 24,
          depth: 3,
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null) ...[
                Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(title!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    ),
                    if (trailing != null) trailing!,
                  ],
                ),
                const SizedBox(height: 10),
              ],
              ...children,
            ],
          ),
        ),
      );
}

/// Label on one side, value on the other. Long values wrap below.
class KV extends StatelessWidget {
  const KV(this.label, this.value, {super.key, this.ltr = false, this.color, this.onTap});

  final String label, value;
  final bool ltr;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: SoftColors.of(context).muted, fontSize: 13)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(value,
                    textAlign: TextAlign.end,
                    textDirection: ltr ? TextDirection.ltr : null,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: color)),
              ),
            ],
          ),
        ),
      );
}

/// Tappable row that opens a page or runs an action.
class MenuRow extends StatelessWidget {
  const MenuRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool danger;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SoftBox(
          radius: 22,
          depth: 2,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          onTap: onTap,
          child: Row(
            children: [
              IconBadge(icon: icon, size: 40, color: danger ? badColor : null),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: danger ? badColor : null)),
                    if (subtitle != null)
                      Text(subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: SoftColors.of(context).muted)),
                  ],
                ),
              ),
              trailing ??
                  Icon(Icons.chevron_right_rounded, color: SoftColors.of(context).muted),
            ],
          ),
        ),
      );
}

/// Colored note inside a page.
class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.color, this.icon = Icons.info_outline_rounded});

  final String text;
  final Color? color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: c),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.6))),
        ],
      ),
    );
  }
}

/// Asks for one line of text; null when cancelled.
Future<String?> askText(BuildContext context, String title,
    {String initial = '', String? hint, String? action, bool multiline = false, TextInputType? type}) async {
  final s = S.of(context);
  final c = TextEditingController(text: initial);
  final v = await showGlassDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        minLines: multiline ? 4 : 1,
        maxLines: multiline ? 10 : 1,
        keyboardType: type,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: multiline ? null : (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('cancel'))),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text), child: Text(action ?? s.t('apply'))),
      ],
    ),
  );
  return v?.trim();
}

/// Asks for the 6-digit code of a panel with two-factor sign-in.
Future<String?> askTwoFactorCode(BuildContext context) {
  final s = S.of(context);
  return askText(context, s.p('Two-factor code', 'کد ورود دومرحله‌ای'),
      hint: '123456', type: TextInputType.number, action: s.p('Sign in', 'ورود'));
}

/// Runs [op] behind a blocking spinner and reports the result.
Future<bool> runBusy(BuildContext context, Future<void> Function() op,
    {String? done, bool quiet = false}) async {
  final s = S.of(context);
  final nav = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.of(context);
  showGlassDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(canPop: false, child: Center(child: CircularProgressIndicator())),
  );
  void snack(String m, [Color? c]) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m), backgroundColor: c, behavior: SnackBarBehavior.floating));
  try {
    await op();
    nav.pop();
    if (!quiet) snack(done ?? s.t('done'));
    return true;
  } catch (e) {
    nav.pop();
    snack('$e', badColor);
    return false;
  }
}
