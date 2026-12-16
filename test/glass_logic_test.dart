import 'package:flutter_test/flutter_test.dart';
import 'package:xui_manager/models/models.dart';
import 'package:xui_manager/screens/routing_screen.dart';
import 'package:xui_manager/utils/totp.dart';

import 'support/fake_api.dart';

void main() {
  test('totp matches the RFC 6238 SHA-1 vector', () {
    // Secret "12345678901234567890" in Base32; at t=59 s the 8-digit code is
    // 94287082, so the 6-digit one is its last six digits.
    const secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    expect(totpCode(secret, now: DateTime.fromMillisecondsSinceEpoch(59000)), '287082');
    expect(totpCode(secret, now: DateTime.fromMillisecondsSinceEpoch(1111111109000)), '081804');
    expect(totpCode('not base32!'), isNull);
    expect(totpCode(''), isNull);
  });

  test('rules import accepts a list, {rules}, a whole config or one rule', () {
    expect(rulesFromText('[{"outboundTag":"direct"},{"outboundTag":"warp"}]')!.length, 2);
    expect(rulesFromText('{"rules":[{"outboundTag":"direct"}]}')!.single['outboundTag'], 'direct');
    expect(rulesFromText('{"routing":{"rules":[{"outboundTag":"x"}]}}')!.single['outboundTag'], 'x');
    expect(rulesFromText('{"outboundTag":"one"}')!.single['outboundTag'], 'one');
    expect(rulesFromText('[]'), isNull);
    expect(rulesFromText('not json'), isNull);
  });

  test('nodes fall back to nodes/list on 3x-ui v3.12 (no overview)', () async {
    final cfg = const PanelConfig(id: 't', name: 't', type: PanelType.threeXui, url: 'http://x');
    final newer = FakeApi(cfg);
    expect((await newer.nodesOverview())['fleet'], isNotNull);

    final old = FakeApi(cfg)..missing.add('/panel/api/nodes/overview');
    final o = await old.nodesOverview();
    expect(o['fleet'], isNull);
    expect((o['nodes'] as List).length, 2);
    // The 404 is remembered: the second call goes straight to the list.
    await old.nodesOverview();
    expect(old.calls.where((c) => c.endsWith('/overview')).length, 1);
  });

  test('hasRoute: only a 404 means missing, and it is cached', () async {
    final cfg = const PanelConfig(id: 't', name: 't', type: PanelType.threeXui, url: 'http://x');
    final api = FakeApi(cfg)..missing.add('/panel/api/inbounds/move/1/status');
    expect(await api.hasRoute('/panel/api/inbounds/move/1/status'), isFalse);
    expect(await api.hasRoute('/panel/api/inbounds/move/1/status'), isFalse);
    expect(api.calls.length, 1);
    expect(await api.hasRoute('/panel/api/nodes/list'), isTrue);
  });
}
