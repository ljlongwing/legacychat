// LJ fork: SMS/Google Voice bridges keep contacts' numbers to themselves; a
// server job (dockervm /usr/local/bin/matrix_phone_numbers.py) publishes them
// as account data {ghost mxid: "+1..."}.

import 'package:matrix/matrix.dart';

const phoneNumbersType = 'tech.mylegacy.phone_numbers';

/// +1XXXXXXXXXX as (XXX) XXX-XXXX; anything else (short codes, foreign) as is.
String formatPhoneNumber(String phone) {
  final m = RegExp(r'^\+1(\d{3})(\d{3})(\d{4})$').firstMatch(phone);
  return m == null ? phone : '(${m[1]}) ${m[2]}-${m[3]}';
}

extension PhoneNumbers on Client {
  String? phoneNumberFor(String? userId) {
    final phone = accountData[phoneNumbersType]?.content[userId];
    return phone is String ? formatPhoneNumber(phone) : null;
  }

  /// A number to dial for [userId]: the published one, or the number a
  /// bridge ghost carries in its ID (texts, WhatsApp, Google Voice).
  String? dialableNumberFor(String? userId) {
    if (userId == null) return null;
    final phone = accountData[phoneNumbersType]?.content[userId];
    if (phone is String) return phone;
    final m = RegExp(
      r'^@(?:phonesms_|whatsapp_|gvoice_\d+\.)\+?(\d{7,15}):',
    ).firstMatch(userId);
    return m == null ? null : '+${m[1]}';
  }
}
