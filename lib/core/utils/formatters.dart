class Formatters {
  static String money(double value) {
    final rounded = value.round();
    final isNeg = rounded < 0;
    final digits = rounded.abs().toString().replaceAllMapped(
          RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]},',
        );
    return isNeg ? '-$digits' : digits;
  }

  static String moneyDecimal(double value) {
    if (value == value.roundToDouble()) {
      return money(value);
    }
    final fixed = value.toStringAsFixed(2);
    final parts = fixed.split('.');
    final whole = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
    return '$whole.${parts[1]}';
  }

  static String distance(double km) {
    if (km < 1.0) {
      return '${(km * 1000).round()} ม.';
    }
    return '${km.toStringAsFixed(1)} กม.';
  }

  static String durationMinutes(int mins) {
    if (mins < 60) return '$mins นาที';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '$h ชม.' : '$h ชม. $m น.';
  }

  static String thaiDateTime(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = ((dt.year + 543) % 100).toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/$y $hh:$mm';
  }

  static String thaiTimeOnly(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm น.';
  }

  static String normalizePhone(String raw) {
    var digits = raw.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.startsWith('+66')) {
      digits = '0${digits.substring(3)}';
    } else if (digits.startsWith('66') && digits.length >= 10) {
      digits = '0${digits.substring(2)}';
    }
    return digits;
  }

  static String prettyPhone(String phone) {
    final p = normalizePhone(phone);
    if (p.length == 10 && p.startsWith('0')) {
      return '${p.substring(0, 3)}-${p.substring(3, 6)}-${p.substring(6)}';
    }
    return phone;
  }
}
