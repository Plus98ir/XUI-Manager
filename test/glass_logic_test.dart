import 'package:flutter_test/flutter_test.dart';
import 'package:xui_manager/screens/routing_screen.dart';
import 'package:xui_manager/utils/totp.dart';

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
}
