import 'package:flutter/material.dart';

import '../l10n.dart';
import '../utils/format.dart';
import '../utils/updates.dart';
import 'common.dart';
import 'glass.dart';

/// Looks for a newer app release and offers to install it. [manual] also
/// reports "up to date" and network errors.
Future<void> checkAppUpdate(BuildContext context, {bool manual = false}) async {
  final s = S.of(context);
  if (manual) showSnack(context, s.t('checking_updates'));
  Release? r;
  try {
    r = await AppUpdater.check();
  } catch (_) {
    if (manual && context.mounted) showSnack(context, s.t('app_update_check_failed'), error: true);
    return;
  }
  if (!context.mounted) return;
  if (r == null) {
    if (manual) {
      final v = await AppUpdater.currentVersion();
      if (context.mounted) showSnack(context, s.n('app_up_to_date', ltr(v ?? '-')));
    }
    return;
  }
  await showGlassDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UpdateDialog(release: r!),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.release});

  final Release release;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _busy = false;
  double? _progress;
  String? _error;

  Future<void> _install() async {
    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
    });
    try {
      await AppUpdater.install(widget.release, (p) {
        if (mounted) setState(() => _progress = p);
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final notes = widget.release.notes.trim();
    final pct = _progress == null ? '' : ltr('${(_progress! * 100).round()}%');
    return AlertDialog(
      icon: const Icon(Icons.system_update_rounded),
      title: Text(s.t('app_update_title')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.n('app_update_msg', ltr(widget.release.version))),
            if (notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(s.t('app_update_notes'),
                  style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: SingleChildScrollView(
                  child: Text(notes, style: theme.textTheme.bodySmall),
                ),
              ),
            ],
            if (_busy) ...[
              const SizedBox(height: 16),
              Text(s.n('app_update_downloading', pct)),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _progress),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(s.n('app_update_failed', _error!),
                  style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(s.t('app_update_later')),
        ),
        FilledButton(
          onPressed: _busy ? null : _install,
          child: Text(s.t('app_update_install')),
        ),
      ],
    );
  }
}
