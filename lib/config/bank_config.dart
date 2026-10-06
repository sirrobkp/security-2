/// Bank account details shown to the user when they buy the Premium (3,000 TZS)
/// subscription. Edit these values to match your real bank account.
///
/// This is intentionally the ONLY place these values live, so updating your
/// bank details never requires touching UI code.
class BankConfig {
  static const String bankName = 'CRDB Bank';
  static const String accountName = 'Nixx Security Ltd';
  static const String accountNumber = '0150 XXXXXXX 00';
  static const String branch = 'Dar es Salaam Main Branch';
  static const String swiftCode = 'CORUTZTZ';

  /// Shown to the user as instructions after they see the bank details.
  static const String instructions =
      'Send the exact amount to the account above, then tap "I\'ve Paid" below '
      'and keep your payment reference/slip. Your subscription will be '
      'activated by our team shortly after the transfer is confirmed.';
}
