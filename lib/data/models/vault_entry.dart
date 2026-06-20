import 'package:uuid/uuid.dart';

/// In-memory shape of a vault entry. The on-disk shape is the encrypted
/// [EncryptedEntry] in `vault_repository.dart`; this is what the UI sees once
/// the vault is unlocked.
class VaultEntry {
  VaultEntry({
    String? id,
    required this.title,
    required this.username,
    required this.password,
    this.url = '',
    this.notes = '',
    this.category = 'Other',
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  final String id;
  final String title;
  final String username;
  final String password;
  final String url;
  final String notes;
  final String category;
  final DateTime createdAt;
  final DateTime updatedAt;

  VaultEntry copyWith({
    String? title,
    String? username,
    String? password,
    String? url,
    String? notes,
    String? category,
  }) {
    return VaultEntry(
      id: id,
      title: title ?? this.title,
      username: username ?? this.username,
      password: password ?? this.password,
      url: url ?? this.url,
      notes: notes ?? this.notes,
      category: category ?? this.category,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'username': username,
        'password': password,
        'url': url,
        'notes': notes,
        'category': category,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory VaultEntry.fromJson(Map<String, dynamic> json) => VaultEntry(
        id: json['id'] as String?,
        title: (json['title'] ?? '') as String,
        username: (json['username'] ?? '') as String,
        password: (json['password'] ?? '') as String,
        url: (json['url'] ?? '') as String,
        notes: (json['notes'] ?? '') as String,
        category: (json['category'] ?? 'Other') as String,
        createdAt: DateTime.tryParse((json['createdAt'] ?? '') as String) ??
            DateTime.now(),
        updatedAt: DateTime.tryParse((json['updatedAt'] ?? '') as String) ??
            DateTime.now(),
      );
}

const kDefaultCategories = <String>[
  'Social',
  'Banking',
  'Work',
  'Email',
  'Shopping',
  'Other',
];
