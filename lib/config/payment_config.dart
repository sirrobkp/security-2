/// Where users send their payment.
///
/// >>> EDIT THESE BEFORE SHIPPING <<<
/// Until all three bank fields below are filled in, the payment screen shows a
/// warning and the "I've made the payment" button stays disabled, so nobody can
/// be told to pay into a placeholder account.
class PaymentConfig {
  PaymentConfig._();

  static const String bankName = 'YOUR BANK NAME';
  static const String accountName = 'YOUR ACCOUNT NAME';
  static const String accountNumber = 'YOUR ACCOUNT NUMBER';

  /// Optional extra lines shown under the bank details, e.g. a branch, a SWIFT
  /// code, or a mobile-money number. Leave empty for none.
  static const List<String> extraLines = <String>[];

  /// Optional contact shown on the waiting screen (phone / WhatsApp / email).
  static const String supportContact = '';

  /// Prefix for payment references, e.g. "SV-4F9K2A".
  static const String referencePrefix = 'SV-';

  static bool get isConfigured =>
      !bankName.startsWith('YOUR ') &&
      !accountName.startsWith('YOUR ') &&
      !accountNumber.startsWith('YOUR ');

  /// A short code that identifies THIS USER on a bank statement.
  ///
  /// It is derived from the user id, so it is the same every time — nothing has
  /// to be stored, and it still matches if the user closes the app after paying.
  /// The admin app shows it next to each request so a payment can be matched.
  static String referenceFor(String uid) {
    final clean = uid.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    final code = clean.length >= 6 ? clean.substring(0, 6) : clean.padRight(6, '0');
    return '$referencePrefix$code';
  }
}
