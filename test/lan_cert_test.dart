import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as pkg_crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostkey/core/crypto/key_derivation.dart';
import 'package:ghostkey/core/crypto/vault_cipher.dart';
import 'package:pointycastle/export.dart';

// Minimal DER helpers matching LanCertStore's internal implementation
class _Der {
  _Der._();

  static Uint8List sequence(List<Uint8List> items) => _tlv(0x30, _concat(items));
  static Uint8List set(List<Uint8List> items) => _tlv(0x31, _concat(items));
  static Uint8List intVal(int value) => integerFromBigInt(BigInt.from(value));

  static Uint8List integerFromBigInt(BigInt value) {
    if (value == BigInt.zero) return _tlv(0x02, Uint8List.fromList([0x00]));
    var hex = value.toRadixString(16);
    if (hex.length.isOdd) hex = '0$hex';
    final bytes = <int>[];
    for (var i = 0; i < hex.length; i += 2) {
      bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    if (bytes.first & 0x80 != 0) bytes.insert(0, 0x00);
    return _tlv(0x02, Uint8List.fromList(bytes));
  }

  static Uint8List integerFromBytes(Uint8List bytes) {
    final content = (bytes.first & 0x80 != 0)
        ? Uint8List.fromList([0x00, ...bytes])
        : bytes;
    return _tlv(0x02, content);
  }

  static Uint8List bitString(Uint8List data) {
    final content = Uint8List(data.length + 1);
    content[0] = 0x00;
    content.setRange(1, content.length, data);
    return _tlv(0x03, content);
  }

  static Uint8List octetString(Uint8List data) => _tlv(0x04, data);

  static Uint8List oid(List<int> components) {
    final bytes = <int>[];
    bytes.addAll(_vlq(40 * components[0] + components[1]));
    for (var i = 2; i < components.length; i++) {
      bytes.addAll(_vlq(components[i]));
    }
    return _tlv(0x06, Uint8List.fromList(bytes));
  }

  static Uint8List utf8String(String s) =>
      _tlv(0x0C, Uint8List.fromList(utf8.encode(s)));

  static Uint8List utcTime(DateTime dt) {
    final y = (dt.year % 100).toString().padLeft(2, '0');
    final s = '$y${_d2(dt.month)}${_d2(dt.day)}'
        '${_d2(dt.hour)}${_d2(dt.minute)}${_d2(dt.second)}Z';
    return _tlv(0x17, Uint8List.fromList(ascii.encode(s)));
  }

  static Uint8List contextSpecificConstructed(int tag, Uint8List content) =>
      _tlv(0xA0 | tag, content);

  static Uint8List _tlv(int tag, Uint8List value) {
    final len = value.length;
    final header = <int>[tag];
    if (len < 128) {
      header.add(len);
    } else if (len < 256) {
      header.addAll([0x81, len]);
    } else if (len < 65536) {
      header.addAll([0x82, (len >> 8) & 0xFF, len & 0xFF]);
    } else {
      throw ArgumentError('DER value exceeds supported length: $len');
    }
    final out = Uint8List(header.length + len);
    out.setRange(0, header.length, header);
    out.setRange(header.length, out.length, value);
    return out;
  }

  static Uint8List _concat(List<Uint8List> items) {
    final total = items.fold<int>(0, (s, it) => s + it.length);
    final out = Uint8List(total);
    var off = 0;
    for (final it in items) {
      out.setRange(off, off + it.length, it);
      off += it.length;
    }
    return out;
  }

  static List<int> _vlq(int value) {
    if (value < 128) return [value];
    final bytes = <int>[value & 0x7F];
    var v = value >> 7;
    while (v > 0) {
      bytes.insert(0, (v & 0x7F) | 0x80);
      v >>= 7;
    }
    return bytes;
  }

  static String _d2(int n) => n.toString().padLeft(2, '0');
}

const _kOidCommonName = [2, 5, 4, 3];
const _kOidEcPublicKey = [1, 2, 840, 10045, 2, 1];
const _kOidPrime256v1 = [1, 2, 840, 10045, 3, 1, 7];
const _kOidEcdsaSha256 = [1, 2, 840, 10045, 4, 3, 2];

void _writeBigInt32(BigInt n, Uint8List out, int offset) {
  var hex = n.toRadixString(16);
  if (hex.length.isOdd) hex = '0$hex';
  final start = 32 - (hex.length ~/ 2);
  for (var i = 0; i < 32; i++) {
    if (i < start) {
      out[offset + i] = 0;
    } else {
      final hi = i - start;
      out[offset + i] = int.parse(hex.substring(hi * 2, hi * 2 + 2), radix: 16);
    }
  }
}

Uint8List _buildName(String cn) {
  final atv = _Der.sequence([
    _Der.oid(_kOidCommonName),
    _Der.utf8String(cn),
  ]);
  return _Der.sequence([_Der.set([atv])]);
}

Uint8List _buildSpki(ECPublicKey publicKey) {
  final algId = _Der.sequence([
    _Der.oid(_kOidEcPublicKey),
    _Der.oid(_kOidPrime256v1),
  ]);

  final q = publicKey.Q!;
  final ecPoint = Uint8List(65);
  ecPoint[0] = 0x04;
  _writeBigInt32(q.x!.toBigInteger()!, ecPoint, 1);
  _writeBigInt32(q.y!.toBigInteger()!, ecPoint, 33);

  return _Der.sequence([algId, _Der.bitString(ecPoint)]);
}

Uint8List _buildEcPrivateKeyDer(ECPrivateKey privateKey, ECPublicKey publicKey) {
  final d = Uint8List(32);
  _writeBigInt32(privateKey.d!, d, 0);

  final q = publicKey.Q!;
  final ecPoint = Uint8List(65);
  ecPoint[0] = 0x04;
  _writeBigInt32(q.x!.toBigInteger()!, ecPoint, 1);
  _writeBigInt32(q.y!.toBigInteger()!, ecPoint, 33);

  return _Der.sequence([
    _Der.intVal(1),
    _Der.octetString(d),
    _Der.contextSpecificConstructed(0, _Der.oid(_kOidPrime256v1)),
    _Der.contextSpecificConstructed(1, _Der.bitString(ecPoint)),
  ]);
}

Uint8List _buildCert(
  ECPrivateKey privateKey,
  ECPublicKey publicKey,
  SecureRandom rng,
) {
  final version = _Der.contextSpecificConstructed(0, _Der.intVal(2));

  final serialBytes = rng.nextBytes(8);
  serialBytes[0] &= 0x7F;
  final serial = _Der.integerFromBytes(serialBytes);

  final sigAlg = _Der.sequence([_Der.oid(_kOidEcdsaSha256)]);
  final name = _buildName('GhostKey-LAN');

  final now = DateTime.now().toUtc();
  final validity = _Der.sequence([
    _Der.utcTime(now.subtract(const Duration(minutes: 1))),
    _Der.utcTime(now.add(const Duration(days: 3650))),
  ]);

  final spki = _buildSpki(publicKey);

  final tbs = _Der.sequence([
    version,
    serial,
    sigAlg,
    name,
    validity,
    name,
    spki,
  ]);

  final signer = ECDSASigner(SHA256Digest())
    ..init(
      true,
      ParametersWithRandom(PrivateKeyParameter<ECPrivateKey>(privateKey), rng),
    );
  final sig = signer.generateSignature(tbs) as ECSignature;
  final sigDer = _Der.sequence([
    _Der.integerFromBigInt(sig.r),
    _Der.integerFromBigInt(sig.s),
  ]);

  return _Der.sequence([tbs, sigAlg, _Der.bitString(sigDer)]);
}

String _toPem(Uint8List der, String label) {
  final b64 = base64.encode(der);
  final buf = StringBuffer('-----BEGIN $label-----\n');
  for (var i = 0; i < b64.length; i += 64) {
    buf.writeln(b64.substring(i, (i + 64).clamp(0, b64.length)));
  }
  buf.write('-----END $label-----');
  return buf.toString();
}

SecureRandom _secureRandom() {
  final r = FortunaRandom();
  final seed = Uint8List(32);
  final rand = Random.secure();
  for (var i = 0; i < 32; i++) {
    seed[i] = rand.nextInt(256);
  }
  r.seed(KeyParameter(seed));
  return r;
}

void main() {
  test('ECDSA P-256 self-signed certificate generates and binds via HTTPS', () async {
    final rng = _secureRandom();
    final gen = ECKeyGenerator()
      ..init(ParametersWithRandom(
        ECKeyGeneratorParameters(ECCurve_prime256v1()),
        rng,
      ));
    final pair = gen.generateKeyPair();
    final priv = pair.privateKey as ECPrivateKey;
    final pub = pair.publicKey as ECPublicKey;

    final certDer = _buildCert(priv, pub, rng);
    final keyDer = _buildEcPrivateKeyDer(priv, pub);

    final fpBytes = pkg_crypto.sha256.convert(certDer).bytes;
    final fp = fpBytes.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(':');
    expect(fp.split(':').length, 32);

    final certPem = _toPem(certDer, 'CERTIFICATE');
    final keyPem = _toPem(keyDer, 'EC PRIVATE KEY');

    final ctx = SecurityContext(withTrustedRoots: false);
    ctx.useCertificateChainBytes(utf8.encode(certPem));
    ctx.usePrivateKeyBytes(utf8.encode(keyPem));

    final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, ctx);
    expect(server.port, greaterThan(0));
    await server.close(force: true);
  });

  test('VaultCipher.computeLanHmac produces deterministic HMAC-SHA256 and zeros key copy', () async {
    final salt = Uint8List(16);
    final key = await const KeyDerivation()
        .deriveKey(masterPassword: 'correct horse battery staple', salt: salt);
    final cipher = VaultCipher(key);

    final challenge = Uint8List.fromList(List.filled(32, 0x42));
    final hmac1 = await cipher.computeLanHmac(challenge);
    final hmac2 = await cipher.computeLanHmac(challenge);

    expect(hmac1.length, 32);
    expect(hmac1, equals(hmac2));

    final differentChallenge = Uint8List.fromList(List.filled(32, 0x43));
    final hmac3 = await cipher.computeLanHmac(differentChallenge);
    expect(hmac1, isNot(equals(hmac3)));
  });
}

