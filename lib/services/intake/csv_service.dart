import '../../core/utils/formatters.dart';
import '../../models/delivery_round.dart';
import '../../models/delivery_stop.dart';

class CsvService {
  /// Parses RFC-4180 CSV content into DeliveryStops.
  /// Supports Thai/English headers or default column order:
  /// name, phone, address, lat, lng, cod, note, parcel_code
  static List<DeliveryStop> parseStopsFromCsv(String rawCsv) {
    final cleaned = rawCsv.replaceFirst('\uFEFF', '').trim();
    if (cleaned.isEmpty) return [];

    final rows = _parseRows(cleaned);
    if (rows.isEmpty) return [];

    var startIdx = 0;
    var nameCol = 0;
    var phoneCol = 1;
    var addressCol = 2;
    var latCol = 3;
    var lngCol = 4;
    var codCol = 5;
    var noteCol = 6;
    var parcelCol = 7;

    final firstLower = rows.first.map((c) => c.toLowerCase().trim()).toList();
    final looksLikeHeader = firstLower.any((h) =>
        h.contains('name') ||
        h.contains('ชื่อ') ||
        h.contains('phone') ||
        h.contains('เบอร์') ||
        h.contains('lat') ||
        h.contains('address') ||
        h.contains('ที่อยู่'));

    if (looksLikeHeader) {
      startIdx = 1;
      nameCol = _findCol(firstLower, ['name', 'customer', 'ชื่อ', 'ลูกค้า'], fallback: 0);
      phoneCol = _findCol(firstLower, ['phone', 'tel', 'mobile', 'เบอร์', 'โทร'], fallback: 1);
      addressCol = _findCol(firstLower, ['address', 'addr', 'ที่อยู่', 'สถานที่'], fallback: 2);
      latCol = _findCol(firstLower, ['lat', 'latitude', 'ละติจูด'], fallback: 3);
      lngCol = _findCol(firstLower, ['lng', 'lon', 'longitude', 'ลองจิจูด'], fallback: 4);
      codCol = _findCol(firstLower, ['cod', 'amount', 'เก็บปลายทาง', 'ยอด'], fallback: 5);
      noteCol = _findCol(firstLower, ['note', 'remark', 'หมายเหตุ'], fallback: 6);
      parcelCol = _findCol(firstLower, ['parcel', 'tracking', 'code', 'รหัส', 'พัสดุ'], fallback: 7);
    }

    final stops = <DeliveryStop>[];
    final now = DateTime.now().microsecondsSinceEpoch;
    for (var i = startIdx; i < rows.length; i++) {
      final row = rows[i];
      if (row.every((c) => c.trim().isEmpty)) continue;

      String cell(int idx) => idx >= 0 && idx < row.length ? row[idx].trim() : '';

      final name = cell(nameCol);
      final phone = Formatters.normalizePhone(cell(phoneCol));
      final address = cell(addressCol);
      final lat = double.tryParse(cell(latCol));
      final lng = double.tryParse(cell(lngCol));
      final cod = double.tryParse(cell(codCol).replaceAll(',', '')) ?? 0;
      final note = cell(noteCol);
      final parcel = cell(parcelCol);

      if (name.isEmpty && address.isEmpty && lat == null) continue;

      stops.add(
        DeliveryStop(
          id: 'csv_${now}_$i',
          customerName: name,
          phone: phone,
          address: address.isNotEmpty ? address : name,
          lat: lat,
          lng: lng,
          codAmount: cod,
          note: note,
          parcelCode: parcel,
        ),
      );
    }
    return stops;
  }

  /// Exports a round into Excel-friendly UTF-8 BOM CSV.
  static String exportRoundToCsv(DeliveryRound round) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln(
      'ลำดับ,ชื่อลูกค้า,เบอร์โทร,ที่อยู่,สถานะ,วิธีชำระ,ยอดCOD,ยอดที่เก็บจริง,รหัสพัสดุ,จำนวนชิ้น,ละติจูด,ลองจิจูด,หมายเหตุ,เวลาส่งเสร็จ',
    );
    for (var i = 0; i < round.stops.length; i++) {
      final s = round.stops[i];
      final fields = [
        '${i + 1}',
        s.customerName,
        s.phone,
        s.address,
        _statusLabel(s.status),
        _paymentLabel(s.paymentMethod),
        s.codAmount.toStringAsFixed(2),
        s.codCollected.toStringAsFixed(2),
        s.parcelCode,
        '${s.parcelCount}',
        s.lat?.toStringAsFixed(6) ?? '',
        s.lng?.toStringAsFixed(6) ?? '',
        s.failReason.isNotEmpty ? '${s.note} [${s.failReason}]'.trim() : s.note,
        s.completedAt != null ? Formatters.thaiDateTime(s.completedAt!) : '',
      ];
      buf.writeln(fields.map(_escapeCsv).join(','));
    }
    return buf.toString();
  }

  static String _statusLabel(StopStatus s) => switch (s) {
        StopStatus.pending => 'รอส่ง',
        StopStatus.delivered => 'ส่งแล้ว',
        StopStatus.deferred => 'เลื่อนส่ง',
        StopStatus.failed => 'ไม่สำเร็จ',
      };

  static String _paymentLabel(PaymentMethod m) => switch (m) {
        PaymentMethod.none => '-',
        PaymentMethod.cash => 'เงินสด',
        PaymentMethod.transfer => 'โอน/PromptPay',
      };

  static int _findCol(
    List<String> headers,
    List<String> keywords, {
    required int fallback,
  }) {
    for (var i = 0; i < headers.length; i++) {
      for (final kw in keywords) {
        if (headers[i].contains(kw)) return i;
      }
    }
    return fallback;
  }

  static String _escapeCsv(String value) {
    final needsQuotes =
        value.contains(',') || value.contains('"') || value.contains('\n');
    if (!needsQuotes) return value;
    return '"${value.replaceAll('"', '""')}"';
  }

  static List<List<String>> _parseRows(String csv) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < csv.length; i++) {
      final ch = csv[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < csv.length && csv[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          row.add(field.toString());
          field.clear();
        } else if (ch == '\n') {
          row.add(field.toString());
          field.clear();
          rows.add(row);
          row = <String>[];
        } else if (ch != '\r') {
          field.write(ch);
        }
      }
    }

    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }
    return rows;
  }
}
