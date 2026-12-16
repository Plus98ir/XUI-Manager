import 'dart:async';

import 'package:flutter/material.dart';

import 'common.dart';

/// Loads a value and builds with it: spinner first, error with a retry
/// button, optional refresh every [every]. Give it a new key to start over
/// with other parameters.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder, this.every, this.wrap});

  final Future<T> Function() load;

  /// Put around the spinner and the error view.
  final Widget Function(Widget child)? wrap;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;
  final Duration? every;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  (T,)? _data;
  Object? _error;
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _arm();
  }

  @override
  void didUpdateWidget(Loader<T> old) {
    super.didUpdateWidget(old);
    if (old.every != widget.every) _arm();
  }

  void _arm() {
    _timer?.cancel();
    _timer = widget.every == null
        ? null
        : Timer.periodic(widget.every!, (_) {
            if (!_busy && (ModalRoute.of(context)?.isCurrent ?? true)) _load(silent: true);
          });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    _busy = true;
    try {
      final d = await widget.load();
      if (mounted) {
        setState(() {
          _data = (d,);
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted || silent) return;
      if (_data != null) showSnack(context, '$e', error: true);
      setState(() => _error = e);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d != null) return widget.builder(context, d.$1, _load);
    final Widget waiting;
    if (_error != null) {
      waiting = ErrorView(
          message: '$_error',
          onRetry: () {
            setState(() => _error = null);
            _load();
          });
    } else {
      waiting = const Center(child: CircularProgressIndicator());
    }
    return widget.wrap?.call(waiting) ?? waiting;
  }
}

/// A whole page that needs data first: its title bar with a spinner, then
/// [builder]'s page.
class LoadPage<T> extends StatelessWidget {
  const LoadPage({super.key, required this.title, required this.load, required this.builder});

  final String title;
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;

  @override
  Widget build(BuildContext context) => Loader<T>(
        load: load,
        wrap: (child) => Scaffold(appBar: AppBar(title: Text(title)), body: child),
        builder: (c, d, _) => builder(c, d),
      );
}
