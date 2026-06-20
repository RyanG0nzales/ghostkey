import 'dart:convert';

import '../../core/crypto/vault_cipher.dart';
import '../models/vault_entry.dart';

/// Encrypted JSON export. The export blob is wrapped under the *current vault
/// key* — to import on another device, the user must use the same master
/// password. We never write a plaintext export.
class ImportExportService {
  ImportExportService(this._cipher);

  final VaultCipher _cipher;

  Future<String> exportEncrypted(List<VaultEntry> entries) async {
    final payload = {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'entries': entries.map((e) => e.toJson()).toList(),
    };
    return _cipher.encryptString(jsonEncode(payload));
  }

  Future<List<VaultEntry>> importEncrypted(String blob) async {
    final json = jsonDecode(await _cipher.decryptString(blob))
        as Map<String, dynamic>;
    final raw = (json['entries'] as List?) ?? const [];
    return raw
        .map((e) => VaultEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Parses CSV using a user-supplied column mapping. The mapping maps the
  /// VaultEntry field name (`title`, `username`, `password`, `url`, `notes`,
  /// `category`) to the zero-based column index in the CSV. Title, username,
  /// and password are required.
  List<VaultEntry> importCsv(String csv, Map<String, int> mapping) {
    if (!mapping.containsKey('title') ||
        !mapping.containsKey('username') ||
        !mapping.containsKey('password')) {
      throw ArgumentError('mapping must include title, username, password');
    }
    final lines = const LineSplitter().convert(csv);
    if (lines.isEmpty) return const [];
    final entries = <VaultEntry>[];
    // Skip the header row (first line) when present. We detect a header by
    // checking whether the title cell looks like a column name.
    final start = _looksLikeHeader(_parseRow(lines.first), mapping) ? 1 : 0;
    for (var i = start; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      final cells = _parseRow(line);
      String cell(String key) {
        final idx = mapping[key];
        if (idx == null || idx >= cells.length) return '';
        return cells[idx];
      }

      final title = cell('title');
      final username = cell('username');
      final password = cell('password');
      if (title.isEmpty && username.isEmpty && password.isEmpty) continue;
      entries.add(VaultEntry(
        title: title,
        username: username,
        password: password,
        url: cell('url'),
        notes: cell('notes'),
        category:
            cell('category').isEmpty ? 'Other' : cell('category'),
      ));
    }
    return entries;
  }

  bool _looksLikeHeader(List<String> row, Map<String, int> mapping) {
    final idx = mapping['title'];
    if (idx == null || idx >= row.length) return false;
    final v = row[idx].toLowerCase();
    return v == 'title' || v == 'name' || v == 'site';
  }

  /// Minimal RFC-4180-ish CSV row parser: handles quoted cells with embedded
  /// commas and double-quote escapes.
  List<String> _parseRow(String line) {
    final out = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < line.length && line[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buf.write(c);
        }
      } else {
        if (c == ',') {
          out.add(buf.toString());
          buf.clear();
        } else if (c == '"') {
          inQuotes = true;
        } else {
          buf.write(c);
        }
      }
    }
    out.add(buf.toString());
    return out;
  }
}
