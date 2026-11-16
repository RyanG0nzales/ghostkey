import 'dart:convert';
import 'dart:math';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as pkg_crypto;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/ecc/api.dart';
import 'package:pointycastle/ecc/curves/prime256v1.dart';
import 'package:pointycastle/key_generators/api.dart';
import 'package:pointycastle/key_generators/ec_key_generator.dart';
import 'package:pointycastle/signers/ecdsa_signer.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/random/fortuna_random.dart';

/// Generates, stores, and retrieves a self-signed ECDSA P-256 TLS certificate
/// for the GhostKey LAN server.
///
/// The certificate is generated once at first use and stored in the OS
/// keystore via [flutter_secure_storage]. Subsequent starts reuse the stored
/// cert without re-generating.
///
/// The SHA-256 fingerprint of the DER certificate is stored separately and
/// exposed to the UI so the user can verify it in their browser (TOFU).
class LanCertStore {
  LanCertStore({FlutterSecureStorage? storage})
    : _storage = storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;

  static const _kCert = 'gk.lan.cert.v1';
  static const _kKey = 'gk.lan.key.v1';
  static const _kFingerprint = 'gk.lan.fingerprint.v1';

  /// Returns a [SecurityContext] backed by a stored or freshly-generated
  /// self-signed ECDSA P-256 certificate. Call this once when starting the
  /// server; the result is not cached here — the caller owns the context.
  Future<SecurityContext> getOrCreate() async {
    final certPem = await _storage.read(key: _kCert);
    final keyPem = await _storage.read(key: _kKey);
    if (certPem != null && keyPem != null) {
      return _buildContext(certPem, keyPem);
    }
    return _generate();
  }

  /// Returns the stored certificate fingerprint as `XX:XX:XX:...` (SHA-256,
  /// upper-case hex pairs separated by colons), or `null` if no cert exists
  /// yet. The fingerprint is set by [getOrCreate].
  Future<String?> getFingerprint() => _storage.read(key: _kFingerprint);

  /// Deletes the stored cert and key, forcing the next [getOrCreate] call to
  /// generate a fresh certificate with a new fingerprint.
  Future<void> regenerate() async {
    await _storage.delete(key: _kCert);
    await _storage.delete(key: _kKey);
    await _storage.delete(key: _kFingerprint);
  }

  // ── private ────────────────────────────────────────────────────────────────

  Future<SecurityContext> _generate() async {
    // Seed a Fortuna PRNG from dart:math's cryptographically secure source.
    final dartRnd = Random.secure();
    final seed = Uint8List.fromList(
      List.generate(32, (_) => dartRnd.nextInt(256)),
    );
    final rng = FortunaRandom()..seed(KeyParameter(seed));

    // Generate ECDSA P-256 key pair.
    final domainParams = ECCurve_prime256v1();
    final keyGen = ECKeyGenerator()
      ..init(ParametersWithRandom(ECKeyGeneratorParameters(domainParams), rng));
    final keyPair = keyGen.generateKeyPair();
    final privateKey = keyPair.privateKey as ECPrivateKey;
    final publicKey = keyPair.publicKey as ECPublicKey;

    // Build and sign the X.509 v3 self-signed certificate.
    final certDer = _buildCert(privateKey, publicKey, rng);
    final certPem = _toPem(certDer, 'CERTIFICATE');

    // Encode the private key as SEC1 / "EC PRIVATE KEY" PEM.
    final keyDer = _buildEcPrivateKeyDer(privateKey, publicKey);
    final keyPem = _toPem(keyDer, 'EC PRIVATE KEY');

    // SHA-256 fingerprint of the raw DER certificate (what browsers display).
    final fpBytes = pkg_crypto.sha256.convert(certDer).bytes;
    final fingerprint = fpBytes
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(':');

    await _storage.write(key: _kCert, value: certPem);
    await _storage.write(key: _kKey, value: keyPem);
    await _storage.write(key: _kFingerprint, value: fingerprint);

    return _buildContext(certPem, keyPem);
  }

  static SecurityContext _buildContext(String certPem, String keyPem) {
    // withTrustedRoots: false — this context is for the SERVER side only;
    // it doesn't need to verify any client certs or trust any CA roots.
    final ctx = SecurityContext(withTrustedRoots: false);
    ctx.useCertificateChainBytes(utf8.encode(certPem));
    ctx.usePrivateKeyBytes(utf8.encode(keyPem));
    return ctx;
  }

  // ── X.509 DER construction ─────────────────────────────────────────────────

  /// Builds a minimal X.509 v3 self-signed certificate DER blob.
  static Uint8List _buildCert(
    ECPrivateKey privateKey,
    ECPublicKey publicKey,
    SecureRandom rng,
  ) {
    // ── TBSCertificate fields ────────────────────────────────────────────
    // version [0] EXPLICIT INTEGER (2 = v3)
    final version = _Der.contextSpecificConstructed(0, _Der.intVal(2));

    // serialNumber — 8 random bytes interpreted as a positive integer.
    final serialBytes = rng.nextBytes(8);
    // Clear the high bit to ensure positive DER INTEGER without 0x00 padding.
    serialBytes[0] &= 0x7F;
    final serial = _Der.integerFromBytes(serialBytes);

    // signatureAlgorithm: ecdsa-with-SHA256 (1.2.840.10045.4.3.2).
    // Per RFC 5758 §3.2 the parameters field MUST be absent (not NULL).
    final sigAlg = _Der.sequence([_Der.oid(_kOidEcdsaSha256)]);

    // issuer and subject: CN=GhostKey-LAN
    final name = _buildName('GhostKey-LAN');

    // validity: now ± 10 years
    final now = DateTime.now().toUtc();
    final validity = _Der.sequence([
      _Der.utcTime(now),
      _Der.utcTime(now.add(const Duration(days: 3650))),
    ]);

    // subjectPublicKeyInfo
    final spki = _buildSpki(publicKey);

    final tbs = _Der.sequence([
      version,
      serial,
      sigAlg,
      name,
      validity,
      name, // subject == issuer for self-signed
      spki,
    ]);

    // ── Signature ────────────────────────────────────────────────────────
    // ECDSASigner(SHA256Digest()) hashes the input internally before signing.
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

    // Certificate ::= SEQUENCE { tbs, sigAlg, BIT STRING sig }
    return _Der.sequence([tbs, sigAlg, _Der.bitString(sigDer)]);
  }

  /// Name ::= SEQUENCE OF RelativeDistinguishedName
  static Uint8List _buildName(String cn) {
    final atv = _Der.sequence([
      _Der.oid(_kOidCommonName), // 2.5.4.3
      _Der.utf8String(cn),
    ]);
    return _Der.sequence([_Der.set([atv])]);
  }

  /// SubjectPublicKeyInfo for id-ecPublicKey / prime256v1.
  static Uint8List _buildSpki(ECPublicKey publicKey) {
    final algId = _Der.sequence([
      _Der.oid(_kOidEcPublicKey), // 1.2.840.10045.2.1
      _Der.oid(_kOidPrime256v1), // 1.2.840.10045.3.1.7
    ]);

    // Uncompressed EC point: 0x04 || X (32 BE bytes) || Y (32 BE bytes).
    final q = publicKey.Q!;
    final ecPoint = Uint8List(65);
    ecPoint[0] = 0x04;
    _writeBigInt32(q.x!.toBigInteger()!, ecPoint, 1);
    _writeBigInt32(q.y!.toBigInteger()!, ecPoint, 33);

    return _Der.sequence([algId, _Der.bitString(ecPoint)]);
  }

  /// SEC1 ECPrivateKey (RFC 5915) DER encoding.
  static Uint8List _buildEcPrivateKeyDer(
    ECPrivateKey privateKey,
    ECPublicKey publicKey,
  ) {
    final d = Uint8List(32);
    _writeBigInt32(privateKey.d!, d, 0);

    final q = publicKey.Q!;
    final ecPoint = Uint8List(65);
    ecPoint[0] = 0x04;
    _writeBigInt32(q.x!.toBigInteger()!, ecPoint, 1);
    _writeBigInt32(q.y!.toBigInteger()!, ecPoint, 33);

    return _Der.sequence([
      _Der.intVal(1), // version = 1
      _Der.octetString(d),
      _Der.contextSpecificConstructed(0, _Der.oid(_kOidPrime256v1)),
      _Der.contextSpecificConstructed(1, _Der.bitString(ecPoint)),
    ]);
  }

  // ── OIDs ──────────────────────────────────────────────────────────────────

  // commonName 2.5.4.3
  static const _kOidCommonName = [2, 5, 4, 3];
  // id-ecPublicKey 1.2.840.10045.2.1
  static const _kOidEcPublicKey = [1, 2, 840, 10045, 2, 1];
  // prime256v1 1.2.840.10045.3.1.7
  static const _kOidPrime256v1 = [1, 2, 840, 10045, 3, 1, 7];
  // ecdsa-with-SHA256 1.2.840.10045.4.3.2
  static const _kOidEcdsaSha256 = [1, 2, 840, 10045, 4, 3, 2];

  // ── Helpers ───────────────────────────────────────────────────────────────

  /// Writes [n] as exactly 32 big-endian bytes starting at [offset] in [out].
  static void _writeBigInt32(BigInt n, Uint8List out, int offset) {
    var hex = n.toRadixString(16);
    if (hex.length.isOdd) hex = '0$hex';
    // Right-align into 32 bytes, zero-padding on the left.
    final start = 32 - (hex.length ~/ 2);
    for (var i = 0; i < 32; i++) {
      if (i < start) {
        out[offset + i] = 0;
      } else {
        final hi = i - start;
        out[offset + i] =
            int.parse(hex.substring(hi * 2, hi * 2 + 2), radix: 16);
      }
    }
  }

  static String _toPem(Uint8List der, String label) {
    final b64 = base64.encode(der);
    final buf = StringBuffer('-----BEGIN $label-----\n');
    for (var i = 0; i < b64.length; i += 64) {
      buf.writeln(b64.substring(i, (i + 64).clamp(0, b64.length)));
    }
    buf.write('-----END $label-----');
    return buf.toString();
  }
}

// ── Minimal DER encoding ───────────────────────────────────────────────────

/// A thin, self-contained DER encoder covering only the ASN.1 primitives
/// needed to build an X.509 self-signed certificate.
class _Der {
  _Der._();

  static Uint8List sequence(List<Uint8List> items) =>
      _tlv(0x30, _concat(items));

  static Uint8List set(List<Uint8List> items) => _tlv(0x31, _concat(items));

  /// INTEGER from a small non-negative int.
  static Uint8List intVal(int value) =>
      integerFromBigInt(BigInt.from(value));

  /// INTEGER from a [BigInt] (positive).
  static Uint8List integerFromBigInt(BigInt value) {
    if (value == BigInt.zero) return _tlv(0x02, Uint8List.fromList([0x00]));
    var hex = value.toRadixString(16);
    if (hex.length.isOdd) hex = '0$hex';
    final bytes = <int>[];
    for (var i = 0; i < hex.length; i += 2) {
      bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    // DER requires a leading 0x00 byte when the high bit is set (positive).
    if (bytes.first & 0x80 != 0) bytes.insert(0, 0x00);
    return _tlv(0x02, Uint8List.fromList(bytes));
  }

  /// INTEGER from raw positive bytes (e.g. serial number).
  static Uint8List integerFromBytes(Uint8List bytes) {
    final content = (bytes.first & 0x80 != 0)
        ? Uint8List.fromList([0x00, ...bytes])
        : bytes;
    return _tlv(0x02, content);
  }

  /// BIT STRING — always 0 unused bits.
  static Uint8List bitString(Uint8List data) {
    final content = Uint8List(data.length + 1);
    content[0] = 0x00; // unused bits
    content.setRange(1, content.length, data);
    return _tlv(0x03, content);
  }

  static Uint8List octetString(Uint8List data) => _tlv(0x04, data);

  /// OID encoding using VLQ (variable-length quantity).
  static Uint8List oid(List<int> components) {
    final bytes = <int>[];
    // The first two arcs are encoded as 40*first + second.
    bytes.addAll(_vlq(40 * components[0] + components[1]));
    for (var i = 2; i < components.length; i++) {
      bytes.addAll(_vlq(components[i]));
    }
    return _tlv(0x06, Uint8List.fromList(bytes));
  }

  static Uint8List utf8String(String s) =>
      _tlv(0x0C, Uint8List.fromList(utf8.encode(s)));

  /// UTCTime — format YYMMDDHHMMSSZ (years 2000–2049 map to 00–49).
  static Uint8List utcTime(DateTime dt) {
    final y = (dt.year % 100).toString().padLeft(2, '0');
    final s = '$y${_d2(dt.month)}${_d2(dt.day)}'
        '${_d2(dt.hour)}${_d2(dt.minute)}${_d2(dt.second)}Z';
    return _tlv(0x17, Uint8List.fromList(ascii.encode(s)));
  }

  /// context-specific constructed tag [tag] wrapping [content].
  static Uint8List contextSpecificConstructed(int tag, Uint8List content) =>
      _tlv(0xA0 | tag, content);

  // ── internal ──────────────────────────────────────────────────────────────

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

  /// Variable-length quantity encoding (big-endian 7-bit groups, MSB-first).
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

