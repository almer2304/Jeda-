import 'policy_constants.dart';

class IntentValidationResult {
  final bool isValid;
  final String? errorMessage;

  const IntentValidationResult._(this.isValid, this.errorMessage);

  const IntentValidationResult.valid() : this._(true, null);

  const IntentValidationResult.invalid(String message) : this._(false, message);
}

/// Pure validator for written unlock intents (T14a).
/// Enforces minimum length, minimum word count, and rejects repetitive filler text.
class IntentValidator {
  IntentValidator._();

  static IntentValidationResult validate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.length < PolicyConstants.intentMinChars) {
      return const IntentValidationResult.invalid(
        'Tulis niat minimal ${PolicyConstants.intentMinChars} karakter.',
      );
    }

    final words = trimmed
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.length < PolicyConstants.intentMinWords) {
      return const IntentValidationResult.invalid(
        'Tulis niat minimal ${PolicyConstants.intentMinWords} kata yang jelas.',
      );
    }

    // Reject repeated-word filler like "tes tes tes" or "buka buka buka"
    final uniqueWords = words.map((w) => w.toLowerCase()).toSet();
    if (uniqueWords.length < 2) {
      return const IntentValidationResult.invalid(
        'Hindari kata yang sama diulang-ulang. Jelaskan tujuanmu dengan singkat.',
      );
    }

    // Reject repeated-character gibberish like "aaaaaaaaaaaaaaa" or "ab ab ab ab ab"
    final compact = trimmed.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    final uniqueChars = compact.split('').toSet();
    if (uniqueChars.length < 4) {
      return const IntentValidationResult.invalid(
        'Tulis niat yang bermakna (bukan huruf berulang).',
      );
    }

    final freq = <String, int>{};
    for (int i = 0; i < compact.length; i++) {
      final ch = compact[i];
      freq[ch] = (freq[ch] ?? 0) + 1;
    }
    final maxFreq = freq.values.reduce((a, b) => a > b ? a : b);
    if (maxFreq / compact.length > 0.55) {
      return const IntentValidationResult.invalid(
        'Tulis niat yang jelas (hindari pengulangan karakter).',
      );
    }

    return const IntentValidationResult.valid();
  }
}
