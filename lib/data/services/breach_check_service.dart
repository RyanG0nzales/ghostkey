import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Optional Have I Been Pwned check using the k-anonymity API:
/// only the first 5 chars of the SHA-1 hash leave the device. The full
/// password and the full hash are never transmitted.
///
/// Returns the number of times the password has been seen in breaches, or
/// `null` if the check failed (offline, etc.). 0 means safe.
class BreachCheckService {
  BreachCheckService({http.Client? client}) : _client = client ?? http.Client();

  static const _endpoint = 'https://api.pwnedpasswords.com/range/';

  final http.Client _client;

  Future<int?> countBreaches(String password) async {
    final hash = sha1.convert(utf8.encode(password)).toString().toUpperCase();
    final prefix = hash.substring(0, 5);
    final suffix = hash.substring(5);
    try {
      final res = await _client.get(
        Uri.parse('$_endpoint$prefix'),
        headers: const {'Add-Padding': 'true'},
      );
      if (res.statusCode != 200) return null;
      for (final line in const LineSplitter().convert(res.body)) {
        final parts = line.split(':');
        if (parts.length != 2) continue;
        if (parts[0].trim().toUpperCase() == suffix) {
          return int.tryParse(parts[1].trim()) ?? 0;
        }
      }
      return 0;
    } catch (_) {
      return null;
    }
  }
}
