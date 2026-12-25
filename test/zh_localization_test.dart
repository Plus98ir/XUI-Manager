import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xui_manager/api/http.dart';
import 'package:xui_manager/l10n.dart';

// Keys whose Chinese value is intentionally identical to the English source
// (protocol names, product names, bare technical abbreviations, link schemas).
// Listing them here is the point: anything else that equals English is a
// genuine untranslated miss and must fail.
const _keepAsEn = {
  'connections', 'cpu', 'flow', 'ipv4', 'ipv6', 'telegram_id',
  'grp_happ', 'grp_ldap', 'grp_incy', 'out_from_link_hint',
  // kept as English on purpose, aligned with the 3x-ui panel's own zh-CN terms:
  'fallbacks', 'section_stream', 'route_mark',
};

/// Map keys of a top-level `const _name = {` literal block.
Set<String> _mapKeys(String src, String marker) {
  final i = src.indexOf(marker);
  if (i < 0) return {};
  final j = src.indexOf('\n};', i);
  final block = src.substring(i, j < 0 ? src.length : j);
  final re = RegExp(r"^[ \t]*'((?:[^'\\]|\\.)*)'\s*:");
  final out = <String>{};
  for (final raw in block.split('\n')) {
    final line = raw.endsWith('\r') ? raw.substring(0, raw.length - 1) : raw;
    final m = re.firstMatch(line);
    if (m != null) out.add(m.group(1)!);
  }
  return out;
}

void main() {
  final src = File('lib/l10n.dart').readAsStringSync();
  final zh = S('zh');

  group('zh main table (t / _zh)', () {
    test('representative keys resolve to Chinese', () {
      expect(zh.t('app_name'), 'XUI 管理器');
      expect(zh.t('add_panel'), '添加面板');
      expect(zh.t('settings'), '设置');
      expect(zh.t('dashboard'), '仪表盘');
      expect(zh.t('status_active'), '启用');
    });

    test('every _en key exists in _zh', () {
      final en = _mapKeys(src, 'const _en = {');
      final zhk = _mapKeys(src, 'const _zh = {');
      expect(en.length, greaterThan(300));
      final missing = en.where((k) => !zhk.contains(k)).toList();
      expect(missing, isEmpty, reason: '_zh missing keys: $missing');
    });

    test('_zh never silently equals English outside the keep-as-EN list', () {
      final en = _mapKeys(src, 'const _en = {');
      final enS = S('en');
      final offenders = <String>[];
      for (final k in en) {
        if (_keepAsEn.contains(k)) continue;
        if (zh.t(k) == enS.t(k)) offenders.add(k);
      }
      expect(offenders, isEmpty,
          reason: 'untranslated _zh values: $offenders');
    });

    test('zh is LTR like en, not fa', () {
      expect(zh.fa, isFalse);
    });
  });

  group('zh inline table (p / _zhInline)', () {
    final inlineKeys = _mapKeys(src, 'const _zhInline = {');

    test('_zhInline populated (642 static strings)', () {
      expect(inlineKeys.length, 642);
    });

    test('every _zhInline key returns its Chinese value, never the raw key', () {
      // p() falls back to the passed-in English when the key is absent from
      // _zhInline; v == k therefore means a misspelled / dropped key.
      final misses = <String>[];
      for (final k in inlineKeys) {
        if (zh.p(k, '') == k) misses.add(k);
      }
      expect(misses, isEmpty,
          reason: 'inline keys that fall back to English: $misses');
    });

    test('sample pairs return Chinese, not the English fallback', () {
      expect(zh.p('Backup', 'بکاپ'), '备份');
      expect(zh.p('Search', 'جستجو'), '搜索');
      expect(zh.p('Home', 'خانه'), '主页');
      expect(zh.p('Actions', 'عملیات'), '操作');
    });

    test('en locale keeps the English first arg (no regression)', () {
      expect(S('en').p('Backup', 'بکاپ'), 'Backup');
      expect(S('en').p('Home', 'خانه'), 'Home');
    });

    test('fa locale still wins the second arg', () {
      expect(S('fa').p('Backup', 'بکاپ'), 'بکاپ');
    });

    test('unknown inline string falls back to English, never crashes', () {
      expect(zh.p('This is not a real key', 'x'), 'This is not a real key');
    });

    test('zh-Hans subtags normalise to zh via S.of path', () {
      const l = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
      expect(l.languageCode, 'zh');
      final hans = S(l.languageCode);
      expect(hans.t('app_name'), 'XUI 管理器');
      expect(hans.p('Backup', 'بکاپ'), '备份');
    });
  });

  group('supportedLocales registration', () {
    test('plain zh is declared alongside fa/en (no separate zh-Hans entry)', () {
      expect(S.supportedLocales.any((l) => l.languageCode == 'zh'), isTrue);
      expect(S.supportedLocales.length, 3);
    });
  });

  group('API error localization (resolveError / ApiException.toString)', () {
    final saved = currentLang;
    tearDown(() => currentLang = saved);

    test('zh resolves a static error key to Chinese', () {
      currentLang = 'zh';
      expect(ApiException('Not supported by this panel.', key: 'err_not_supported').toString(),
          '该面板不支持此操作。');
      expect(ApiException('Needs 3X-UI 3.x.', key: 'err_needs_v3').toString(),
          '需要 3X-UI 3.x。');
    });

    test('zh substitutes {name} placeholders from args', () {
      currentLang = 'zh';
      final e = ApiException('Login failed (HTTP 500).', statusCode: 500,
          key: 'err_login_failed', args: {'status': 500});
      expect(e.toString(), '登录失败（HTTP 500）。');
    });

    test('en keeps the English string verbatim (no zh leak, no regression)', () {
      currentLang = 'en';
      expect(ApiException('Needs 3X-UI 3.x.', key: 'err_needs_v3').toString(),
          'Needs 3X-UI 3.x.');
      expect(ApiException('Login failed (HTTP 500).', statusCode: 500,
          key: 'err_login_failed', args: {'status': 500}).toString(),
          'Login failed (HTTP 500).');
    });

    test('a panel-returned message with no key passes through untouched', () {
      currentLang = 'zh';
      // Panel's own j['msg'] text: never given a key, must stay verbatim.
      expect(ApiException('invalid credentials').toString(), 'invalid credentials');
    });

    test('fa keeps its English fallback (only zh is resolved for now)', () {
      currentLang = 'fa';
      expect(ApiException('Needs 3X-UI 3.x.', key: 'err_needs_v3').toString(),
          'Needs 3X-UI 3.x.');
    });
  });
}
