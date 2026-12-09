import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Pure-Dart RSA PKCS#1 v1.5 encryptor compatible with Zhengfang JWGLXT v9's
/// `jsbn` (`rsa.js`: `RSAKey.setPublic(b64tohex(modulus), b64tohex(exponent))`,
/// `hex2b64(rsaKey.encrypt(password))`).
class ZhengfangRsaEncryptor {
  /// Encrypts [plaintext] using the Base64-encoded RSA [modulusBase64] and
  /// [exponentBase64] returned by `/xtgl/login_getPublicKey.html`.
  ///
  /// Returns Base64-encoded ciphertext, matching Zhengfang's `hex2b64(rsaKey.encrypt(mm))`.
  static String encryptPassword({
    required String plaintext,
    required String modulusBase64,
    required String exponentBase64,
    Random? random,
  }) {
    final modulusBytes = base64.decode(modulusBase64.trim());
    final exponentBytes = base64.decode(exponentBase64.trim());

    final n = _bytesToBigInt(modulusBytes);
    final e = _bytesToBigInt(exponentBytes);

    final keyByteLen = (n.bitLength + 7) >> 3;
    final messageBytes = Uint8List.fromList(utf8.encode(plaintext));

    if (messageBytes.length > keyByteLen - 11) {
      throw ArgumentError(
        'Message too long for RSA key size ($keyByteLen bytes).',
      );
    }

    // PKCS#1 v1.5 Type 2 padding: 0x00 || 0x02 || PS (non-zero random) || 0x00 || M
    final rng = random ?? Random.secure();
    final padded = Uint8List(keyByteLen);
    final psLen = keyByteLen - messageBytes.length - 3;

    padded[0] = 0x00;
    padded[1] = 0x02;
    for (int i = 0; i < psLen; i++) {
      // Non-zero random byte in range [1, 255]
      padded[2 + i] = rng.nextInt(255) + 1;
    }
    padded[2 + psLen] = 0x00;
    padded.setRange(3 + psLen, keyByteLen, messageBytes);

    final m = _bytesToBigInt(padded);
    final c = m.modPow(e, n);
    final encryptedBytes = _bigIntToBytes(c, keyByteLen);

    return base64.encode(encryptedBytes);
  }

  static BigInt _bytesToBigInt(List<int> bytes) {
    var result = BigInt.zero;
    for (final byte in bytes) {
      result = (result << 8) | BigInt.from(byte & 0xff);
    }
    return result;
  }

  static Uint8List _bigIntToBytes(BigInt value, int length) {
    final out = Uint8List(length);
    var v = value;
    for (int i = length - 1; i >= 0; i--) {
      out[i] = (v & BigInt.from(0xff)).toInt();
      v = v >> 8;
    }
    return out;
  }
}
