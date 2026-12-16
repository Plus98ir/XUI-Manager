import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:xui_manager/models/models.dart';
import 'package:xui_manager/utils/inbound_defaults.dart';
import 'package:xui_manager/utils/speed_tracker.dart';
import 'package:xui_manager/utils/updates.dart';

PanelUser _u(int up, int down) =>
    PanelUser(key: 'a', name: 'a', enabled: true, status: UserStatus.active, up: up, down: down);

void main() {
  test('speed tracker: bytes since last change / elapsed, stale after timeout', () {
    final t = SpeedTracker(staleAfter: const Duration(seconds: 20));
    final t0 = DateTime(2026);
    expect(t.update([_u(0, 0)], t0), isEmpty);
    // Counters unchanged at 5s, then +10 MB down at 10s -> 1 MB/s.
    expect(t.update([_u(0, 0)], t0.add(const Duration(seconds: 5)))['a']!.active, isFalse);
    final s = t.update([_u(0, 10000000)], t0.add(const Duration(seconds: 10)))['a']!;
    expect(s.down, 1000000);
    expect(s.up, 0);
    // Kept while counters are between flushes, dropped when stale.
    expect(t.update([_u(0, 10000000)], t0.add(const Duration(seconds: 15)))['a']!.down, 1000000);
    expect(t.update([_u(0, 10000000)], t0.add(const Duration(seconds: 40)))['a']!.active, isFalse);
    // A reset counter never gives a negative speed.
    expect(t.update([_u(0, 0)], t0.add(const Duration(seconds: 45)))['a']!.down, 0);
  });

  test('inbound defaults: network and security switches keep one settings block', () {
    final inb = InboundDefaults.newInbound(v3: true);
    final stream = inb['streamSettings'] as Map<String, dynamic>;
    InboundDefaults.setNetwork(stream, 'ws');
    expect(stream.containsKey('tcpSettings'), isFalse);
    expect(stream['wsSettings'], isA<Map>());
    InboundDefaults.setSecurity(stream, 'reality', v3: true);
    expect((stream['realitySettings'] as Map)['target'], isNotNull);
    InboundDefaults.setSecurity(stream, 'tls', v3: true);
    expect(stream.containsKey('realitySettings'), isFalse);
    expect(stream['tlsSettings'], isA<Map>());
    expect(InboundDefaults.realityAllowed('vless', 'ws'), isFalse);
    expect(InboundDefaults.realityAllowed('vless', 'xhttp'), isTrue);
    expect(InboundDefaults.autoTag({'port': 443, 'listen': ''}), 'inbound-443');
    expect(InboundDefaults.reality(v3: false).containsKey('dest'), isTrue);
    expect(InboundDefaults.ssPassword('2022-blake3-aes-128-gcm').length, 24);
  });

  test('inbound defaults: every panel protocol has settings like the panel form', () {
    for (final p in InboundDefaults.protocolsFor(v3: true)) {
      expect(InboundDefaults.settingsFor(p), isNotEmpty, reason: p);
    }
    final wg = InboundDefaults.settingsFor('wireguard');
    final key = base64.decode(wg['secretKey'] as String);
    expect(key, hasLength(32));
    expect(key[0] & 7, 0); // clamped Curve25519 private key
    expect(key[31] & 0xC0, 0x40);
    // AmneziaWG: the panel builds the server block itself.
    expect(InboundDefaults.settingsFor('amneziawg').containsKey('server'), isFalse);
    final hy = InboundDefaults.streamFor('hysteria', {'network': 'tcp'});
    expect(hy['network'], 'hysteria');
    expect(hy['security'], 'tls');
    expect((hy['tlsSettings'] as Map)['alpn'], ['h3']);
    expect(InboundDefaults.streamFor('wireguard', {'network': 'tcp'}), {'security': 'none'});
    // Back from hysteria to a TCP protocol restores a plain TCP stream.
    expect(InboundDefaults.streamFor('vless', hy)['network'], 'tcp');
    expect(InboundDefaults.protocolsFor(v3: false), contains('dokodemo-door'));
    expect(InboundDefaults.sniffingAllowed('tuic'), isFalse);
  });

  test('inbound defaults: 2.7+ protocol names and fallback rules', () {
    final renamed = InboundDefaults.protocolsFor(v3: false, renamed: true);
    expect(renamed, containsAll(['tunnel', 'mixed']));
    expect(renamed, isNot(contains('socks')));
    // 2.7-2.8 tunnel keeps the dokodemo-door fields; 3.x uses rewrite*.
    expect(InboundDefaults.settingsFor('tunnel', v3: false).containsKey('address'), isTrue);
    expect(InboundDefaults.settingsFor('tunnel').containsKey('allowedNetwork'), isTrue);
    expect(InboundDefaults.streamFor('tunnel', {}, v3: false)['network'], 'tcp');
    expect(InboundDefaults.fallbacksAllowed('vless', 'tcp', 'reality'), isTrue);
    expect(InboundDefaults.fallbacksAllowed('trojan', 'tcp', 'none'), isFalse);
    expect(InboundDefaults.fallbacksAllowed('vless', 'ws', 'tls'), isFalse);
  });

  test('updates: version compare and APK pick', () {
    expect(isNewerVersion('v1.2.0', '1.1.9'), isTrue);
    expect(isNewerVersion('1.1.0', '1.1.0+2'), isFalse);
    expect(isNewerVersion('3.10.0', '3.9.9'), isTrue);
    expect(isNewerVersion('v2.8.5', 'v3.0.0'), isFalse);
    final r = Release.fromJson({
      'tag_name': 'v1.2.0',
      'body': 'notes',
      'assets': [
        {'name': 'xui-manager-universal.apk', 'browser_download_url': 'u'},
        {'name': 'xui-manager-arm64-v8a-release.apk', 'browser_download_url': 'a64'},
        {'name': 'xui-manager-armeabi-v7a-release.apk', 'browser_download_url': 'a32'},
      ],
    });
    expect(r.version, '1.2.0');
    expect(r.apkFor(['arm64-v8a', 'armeabi-v7a']), 'a64');
    expect(r.apkFor(['armeabi-v7a']), 'a32');
    expect(r.apkFor(['x86']), 'u');
  });
}
