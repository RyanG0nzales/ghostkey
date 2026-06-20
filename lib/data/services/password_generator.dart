import 'dart:math';

class PasswordGeneratorOptions {
  const PasswordGeneratorOptions({
    this.length = 20,
    this.includeUppercase = true,
    this.includeLowercase = true,
    this.includeNumbers = true,
    this.includeSymbols = true,
  });

  final int length;
  final bool includeUppercase;
  final bool includeLowercase;
  final bool includeNumbers;
  final bool includeSymbols;

  PasswordGeneratorOptions copyWith({
    int? length,
    bool? includeUppercase,
    bool? includeLowercase,
    bool? includeNumbers,
    bool? includeSymbols,
  }) {
    return PasswordGeneratorOptions(
      length: length ?? this.length,
      includeUppercase: includeUppercase ?? this.includeUppercase,
      includeLowercase: includeLowercase ?? this.includeLowercase,
      includeNumbers: includeNumbers ?? this.includeNumbers,
      includeSymbols: includeSymbols ?? this.includeSymbols,
    );
  }
}

class PasswordGenerator {
  PasswordGenerator({Random? random}) : _random = random ?? Random.secure();

  static const _upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  static const _lower = 'abcdefghijkmnopqrstuvwxyz';
  static const _digits = '23456789';
  static const _symbols = r'!@#$%^&*()-_=+[]{};:,.?/';

  final Random _random;

  /// Generates a password that satisfies the requested character classes.
  /// Each enabled class is guaranteed to appear at least once.
  String generate(PasswordGeneratorOptions opts) {
    // Real check, not `assert` — asserts are no-ops in release builds, and we
    // never want to silently emit an out-of-range (e.g. trivially short)
    // password if a caller passes a bad length.
    if (opts.length < 8 || opts.length > 64) {
      throw ArgumentError.value(opts.length, 'length', 'must be in 8..64');
    }
    final pools = <String>[
      if (opts.includeUppercase) _upper,
      if (opts.includeLowercase) _lower,
      if (opts.includeNumbers) _digits,
      if (opts.includeSymbols) _symbols,
    ];
    if (pools.isEmpty) {
      throw ArgumentError('At least one character class must be enabled');
    }
    final all = pools.join();
    final chars = <String>[
      for (final pool in pools) pool[_random.nextInt(pool.length)],
    ];
    while (chars.length < opts.length) {
      chars.add(all[_random.nextInt(all.length)]);
    }
    chars.shuffle(_random);
    return chars.join();
  }
}
