import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/models.dart';
import 'json.dart';

/// True when version [a] is newer than [b] ("v1.2.3", "3.8.5", "1.2.0+3").
bool isNewerVersion(String a, String b) {
  List<int> parts(String v) => RegExp(r'\d+')
      .allMatches(v.split('+').first.split('-').first)
      .map((m) => int.parse(m[0]!))
      .toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
    if (p != q) return p > q;
  }
  return false;
}

/// A GitHub release: its version and APK assets by file name.
class Release {
  const Release({required this.version, required this.notes, required this.assets});

  final String version;
  final String notes;
  final Map<String, String> assets;

  factory Release.fromJson(Map<String, dynamic> j) => Release(
        version: (asStr(j['tag_name']) ?? '').replaceFirst(RegExp('^v'), ''),
        notes: asStr(j['body']) ?? '',
        assets: {
          for (final a in asList(j['assets']).map(asMap))
            if (asStr(a['name']) != null && asStr(a['browser_download_url']) != null)
              asStr(a['name'])!: asStr(a['browser_download_url'])!,
        },
      );

  /// The APK built for the first ABI this device supports, else the
  /// universal one.
  String? apkFor(List<String> abis) {
    for (final abi in abis) {
      final hit = assets.entries.where((e) => e.key.endsWith('$abi-release.apk')).firstOrNull;
      if (hit != null) return hit.value;
    }
    return assets.entries.where((e) => e.key.endsWith('.apk')).firstOrNull?.value;
  }
}

Future<Release> _latestRelease(String repo) async {
  final client = HttpClient()..userAgent = 'XUI-Manager';
  try {
    final req = await client
        .getUrl(Uri.parse('https://api.github.com/repos/$repo/releases/latest'))
        .timeout(const Duration(seconds: 15));
    req.headers.set('Accept', 'application/vnd.github+json');
    final res = await req.close().timeout(const Duration(seconds: 15));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw HttpException('GitHub HTTP ${res.statusCode}');
    return Release.fromJson(asMap(jsonDecode(body)));
  } finally {
    client.close();
  }
}

/// In-app updates from this app's GitHub releases. Android side:
/// MainActivity's `xui_manager/update` channel (added by tool/patch_android.py).
class AppUpdater {
  static const repo = 'Plus98ir/XUI-Manager';
  static const _ch = MethodChannel('xui_manager/update');

  static String? _version;

  /// Installed version name, or null off Android.
  static Future<String?> currentVersion() async {
    if (_version != null || !Platform.isAndroid) return _version;
    try {
      return _version = await _ch.invokeMethod<String>('version');
    } catch (_) {
      return null;
    }
  }

  /// The latest release when it is newer than the installed app.
  static Future<Release?> check() async {
    final current = await currentVersion();
    if (current == null) return null;
    final r = await _latestRelease(repo);
    if (r.version.isEmpty || !isNewerVersion(r.version, current)) return null;
    return r;
  }

  /// Downloads the right APK and hands it to the system installer.
  /// [onProgress] gets 0..1, or null while the size is unknown.
  static Future<void> install(Release r, void Function(double?) onProgress) async {
    final abis = (await _ch.invokeListMethod<String>('abis')) ?? const <String>[];
    final url = r.apkFor(abis);
    if (url == null) throw const FileSystemException('No APK in this release');
    final dir = Directory('${await _ch.invokeMethod<String>('cacheDir')}/updates');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final file = File('${dir.path}/xui-manager-${r.version}.apk');

    final client = HttpClient()..userAgent = 'XUI-Manager';
    try {
      final res = await (await client.getUrl(Uri.parse(url))).close();
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final total = res.contentLength;
      var got = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in res.timeout(const Duration(seconds: 30))) {
          sink.add(chunk);
          got += chunk.length;
          onProgress(total > 0 ? got / total : null);
        }
      } finally {
        await sink.close();
      }
    } finally {
      client.close();
    }
    await _ch.invokeMethod('install', {'path': file.path});
  }
}

/// Latest upstream release of each panel type, fetched once per app run.
class PanelReleases {
  static final _cache = <PanelType, Future<String?>>{};

  static String repoFor(PanelType t) => switch (t) {
        PanelType.threeXui => 'MHSanaei/3x-ui',
        PanelType.alireza => 'alireza0/x-ui',
        PanelType.marzban => 'Gozargah/Marzban',
      };

  static Future<String?> latest(PanelType t) => _cache[t] ??= _latestRelease(repoFor(t))
      .then<String?>((r) => r.version.isEmpty ? null : r.version)
      .catchError((Object _) {
        _cache.remove(t); // retry on the next screen
        return null;
      });

  /// The newer upstream version, or null when [installed] is current/unknown.
  static Future<String?> newerThan(PanelType t, String? installed) async {
    if (installed == null || installed.isEmpty) return null;
    final v = await latest(t);
    return v != null && isNewerVersion(v, installed) ? v : null;
  }
}
