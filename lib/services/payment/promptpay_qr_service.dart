/// Pure-Dart EMVCo Thai PromptPay QR payload generator with CRC16-CCITT.
class PromptPayQrService {
  static String? sanitizeTarget(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return null;

    // 10-digit Thai mobile number -> 0066 + 9 digits
    if (digits.length == 10 && digits.startsWith('0')) {
      return '0066${digits.substring(1)}';
    }
    // 11-digit 66XXXXXXXXX -> 0066XXXXXXXXX
    if (digits.length == 11 && digits.startsWith('66')) {
      return '00$digits';
    }
    // 13-digit National ID / Tax ID or 15-digit E-Wallet ID
    if (digits.length == 13 || digits.length == 15) {
      return digits;
    }
    return null;
  }

  static String? buildPayload({
    required String target,
    double? amount,
  }) {
    final sanitized = sanitizeTarget(target);
    if (sanitized == null) return null;

    final subTag = sanitized.startsWith('0066') && sanitized.length == 13
        ? '01' // Mobile number (0066 + 9 digits)
        : (sanitized.length == 15 ? '03' : '02'); // E-Wallet ID or National/Tax ID

    final merchantAccountInfo = _tlv('00', 'A000000677010111') +
        _tlv(subTag, sanitized);

    final buf = StringBuffer()
      ..write(_tlv('00', '01')) // Payload Format Indicator
      ..write(_tlv('01', amount != null && amount > 0 ? '12' : '11')) // Dynamic vs Static
      ..write(_tlv('29', merchantAccountInfo))
      ..write(_tlv('53', '764')) // THB currency
      ..write(_tlv('58', 'TH')); // Country Code

    if (amount != null && amount > 0) {
      buf.write(_tlv('54', amount.toStringAsFixed(2)));
    }

    final withoutCrc = '${buf.toString()}6304';
    final crc = crc16Ccitt(withoutCrc);
    return '$withoutCrc$crc';
  }

  static String _tlv(String tag, String value) {
    final len = value.length.toString().padLeft(2, '0');
    return '$tag$len$value';
  }

  static String crc16Ccitt(String input) {
    var crc = 0xFFFF;
    for (final byte in input.codeUnits) {
      crc ^= (byte & 0xFF) << 8;
      for (var i = 0; i < 8; i++) {
        if ((crc & 0x8000) != 0) {
          crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
        } else {
          crc = (crc << 1) & 0xFFFF;
        }
      }
    }
    return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
  }
}
