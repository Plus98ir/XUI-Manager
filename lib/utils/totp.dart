import 'package:crypto/crypto.dart';

const _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

/// The current 6-digit code (RFC 6238, SHA-1, 30 s) for a Base32 [secret];
/// null when the secret is empty or not Base32.
String? totpCode(String secret, {DateTime? now}) {
  final clean = secret.replaceAll(RegExp(r'[\s=-]'), '').toUpperCase();
  if (clean.length < 8) return null;
  final key = <int>[];
  var buffer = 0, bits = 0;
  for (final c in clean.split('')) {
    final v = _alphabet.indexOf(c);
    if (v < 0) return null;
    buffer = ((buffer << 5) | v) & 0xFFFFF;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      key.add((buffer >> bits) & 0xFF);
    }
  }
  var step = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 30000;
  final msg = List<int>.filled(8, 0);
  for (var i = 7; i >= 0; i--) {
    msg[i] = step & 0xFF;
    step >>= 8;
  }
  final h = Hmac(sha1, key).convert(msg).bytes;
  final o = h.last & 0xF;
  final n = ((h[o] & 0x7F) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
  return '${n % 1000000}'.padLeft(6, '0');
}
