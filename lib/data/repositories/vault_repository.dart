import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';

import '../../core/crypto/vault_cipher.dart';
import '../models/vault_entry.dart';

/// On-disk vault. Each Hive value is a single AES-GCM blob produced by
/// [VaultCipher] — the JSON of the entry is encrypted *before* being handed
/// to Hive, so even a leaked Hive box file reveals nothing without the key.
class VaultRepository {
  VaultRepository(this._cipher, this._box);

  static const String boxName = 'gk_vault_v1';

  final VaultCipher _cipher;
  final Box<String> _box;

  static Future<Box<String>> openBox() async {
    return Hive.openBox<String>(boxName);
  }

  Future<List<VaultEntry>> readAll() async {
    final entries = <VaultEntry>[];
    for (final blob in _box.values) {
      try {
        final json = await _cipher.decryptString(blob);
        entries.add(VaultEntry.fromJson(jsonDecode(json) as Map<String, dynamic>));
      } catch (_) {
        // Skip corrupted entries rather than failing the whole vault load.
      }
    }
    entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return entries;
  }

  Future<void> upsert(VaultEntry entry) async {
    final blob = await _cipher.encryptString(jsonEncode(entry.toJson()));
    await _box.put(entry.id, blob);
  }

  Future<void> delete(String id) => _box.delete(id);

  Future<void> clear() => _box.clear();

  /// Re-encrypts every entry under a new cipher (used when the master password
  /// changes). Returns the new repository instance bound to [newCipher].
  Future<VaultRepository> reencryptWith(VaultCipher newCipher) async {
    final all = await readAll();
    await _box.clear();
    final next = VaultRepository(newCipher, _box);
    for (final entry in all) {
      await next.upsert(entry);
    }
    return next;
  }
}
