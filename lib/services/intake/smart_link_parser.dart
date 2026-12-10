import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../../core/utils/formatters.dart';
import '../../models/delivery_stop.dart';
import '../../models/saved_customer.dart';
import 'plus_code_decoder.dart';

class ParsedPinResult {
  ParsedPinResult({
    this.point,
    this.name = '',
    this.address = '',
    this.phone = '',
    this.codAmount = 0,
    this.parcelCode = '',
    this.parcelCount = 1,
    this.parcelTags = const [],
    this.priority = StopPriority.normal,
    this.note = '',
    this.sourceUrl = '',
    this.matchedFromCustomerBook = false,
  });

  final LatLng? point;
  final String name;
  final String address;
  final String phone;
  final double codAmount;
  final String parcelCode;
  final int parcelCount;
  final List<String> parcelTags;
  final StopPriority priority;
  final String note;
  final String sourceUrl;
  final bool matchedFromCustomerBook;
}

class PlaceSearchHit {
  PlaceSearchHit({
    required this.title,
    required this.subtitle,
    required this.point,
  });

  final String title;
  final String subtitle;
  final LatLng point;
}

class DuplicateMatch {
  DuplicateMatch({
    required this.existingStop,
    required this.reason,
  });

  final DeliveryStop existingStop;
  final String reason;
}

/// Parses messy Thai chat messages, multi-customer blocks, FB/LINE/Google Maps
/// links, geo: URIs, DMS coordinates, and offline Google Plus Codes.
class SmartLinkParser {
  static final _urlRegex = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);
  static final _geoRegex = RegExp(r'geo:([^\s<>"]+)', caseSensitive: false);
  static final _phoneRegex = RegExp(
    r'(?:\+66|0)[\s.-]?[689]\d[\s.-]?\d{3}[\s.-]?\d{4}|0[2-7][\s.-]?\d{3}[\s.-]?\d{3,4}',
  );
  static final _codPrefixRegex = RegExp(
    r'(?:cod|เก็บปลายทาง|ปลายทาง|ยอดเก็บ|เก็บเงิน|ยอด)\s*[:=]?\s*([\d,]+(?:\.\d{1,2})?)\s*(?:บาท|บ\.|฿|\.-)?',
    caseSensitive: false,
  );
  static final _codSuffixRegex = RegExp(
    r'([\d,]+(?:\.\d{1,2})?)\s*(?:บาท|บ\.|฿|\.-)',
  );
  static final _parcelCodeLabeledRegex = RegExp(
    r'(?:รหัส(?:พัสดุ)?|เลข(?:พัสดุ|tracking)?|tracking|track|parcel)\s*[:#=]?\s*([A-Z0-9-]{6,22})',
    caseSensitive: false,
  );
  static final _parcelCodePrefixRegex = RegExp(
    r'\b((?:TH|EY|EX|EB|RP|SPX|KER|KEX|FL|JT|JNT)[A-Z0-9]{6,18})\b',
  );
  static final _parcelCountRegex = RegExp(
    r'(\d{1,2})\s*(?:กล่อง|ชิ้น|ห่อ|ลัง|ถุง)',
  );
  static final _dmsRegex = RegExp(
    r'''(\d{1,2})°(\d{1,2})'(\d{1,2}(?:\.\d+)?)"?\s*([NS])\s*[,\s]+\s*(\d{1,3})°(\d{1,2})'(\d{1,2}(?:\.\d+)?)"?\s*([EW])''',
    caseSensitive: false,
  );
  static final _bang3d4dRegex = RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)');
  static final _atCoordRegex = RegExp(r'/@(-?\d+\.\d+),(-?\d+\.\d+)');
  static final _queryCoordRegex = RegExp(
    r'[?&](?:q|query|ll|destination|center|daddr|sll)=(-?\d+\.\d+)(?:,|%2C|\+|\s)+(-?\d+\.\d+)',
    caseSensitive: false,
  );
  static final _rawCoordRegex =
      RegExp(r'(-?\d{1,2}\.\d{4,})\s*[,\s]\s*(-?\d{1,3}\.\d{4,})');
  static final _placePathRegex = RegExp(r'/maps/place/([^/@?]+)');
  static final _ogTitleRegex = RegExp(
    r'''<meta\s+[^>]*property=["']og:title["'][^>]*content=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final _ogTitleAltRegex = RegExp(
    r'''<meta\s+[^>]*content=["']([^"']+)["'][^>]*property=["']og:title["']''',
    caseSensitive: false,
  );
  static final _ogImageCenterRegex =
      RegExp(r'center=(-?\d+\.\d+)(?:%2C|,)(-?\d+\.\d+)', caseSensitive: false);

  /// Intelligently splits bulk pasted text into one block per customer,
  /// preserving multi-line details belonging to the same customer.
  static List<String> splitMultiCustomerBlocks(String rawText) {
    final normalized = rawText.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return [];

    // 1. Blank lines clearly separate customer blocks
    if (RegExp(r'\n\s*\n').hasMatch(normalized)) {
      return normalized
          .split(RegExp(r'\n\s*\n+'))
          .map((b) => b.trim())
          .where((b) => b.isNotEmpty)
          .toList();
    }

    final lines = normalized
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length <= 1) return [normalized];

    // 2. Numbered items like "1. ...", "2) ...", "#1 ...", "จุดที่ 1"
    final numberedLines = lines
        .where((l) => RegExp(r'^(?:#?\d+[.)\]:]|จุด(?:ที่)?\s*\d+)').hasMatch(l))
        .length;
    if (numberedLines >= 2) {
      final blocks = <String>[];
      final buf = <String>[];
      for (final line in lines) {
        if (RegExp(r'^(?:#?\d+[.)\]:]|จุด(?:ที่)?\s*\d+)').hasMatch(line) &&
            buf.isNotEmpty) {
          blocks.add(buf.join('\n'));
          buf.clear();
        }
        buf.add(line);
      }
      if (buf.isNotEmpty) blocks.add(buf.join('\n'));
      return blocks;
    }

    // 3. Group lines by anchor signals (URL/geo/coord/phone) so a customer
    // spread over Name -> Phone -> Link doesn't break into fragments.
    final blocks = <String>[];
    var current = <String>[];
    var hasPinOrUrl = false;
    var hasPhone = false;

    bool lineHasUrlOrCoord(String line) =>
        _urlRegex.hasMatch(line) ||
        _geoRegex.hasMatch(line) ||
        _rawCoordRegex.hasMatch(line) ||
        PlusCodeDecoder.extractCandidate(line) != null;

    for (final line in lines) {
      final linePin = lineHasUrlOrCoord(line);
      final linePhone = _phoneRegex.hasMatch(line);

      final startsNewCustomer = current.isNotEmpty &&
          ((hasPinOrUrl && linePin) ||
              (hasPinOrUrl && hasPhone && !linePin) ||
              (hasPhone && linePhone && !linePin));

      if (startsNewCustomer) {
        blocks.add(current.join('\n'));
        current = <String>[];
        hasPinOrUrl = false;
        hasPhone = false;
      }

      current.add(line);
      if (linePin) hasPinOrUrl = true;
      if (linePhone) hasPhone = true;
    }
    if (current.isNotEmpty) {
      blocks.add(current.join('\n'));
    }

    return blocks;
  }

  static String extractPhone(String text) {
    final m = _phoneRegex.firstMatch(text);
    if (m == null) return '';
    return Formatters.normalizePhone(m.group(0)!);
  }

  static double extractCod(String text) {
    // Strip phone numbers before matching COD so phone digits aren't misread
    final withoutPhones = text.replaceAll(_phoneRegex, ' ');
    final m1 = _codPrefixRegex.firstMatch(withoutPhones);
    if (m1 != null) {
      final v = double.tryParse(m1.group(1)!.replaceAll(',', '')) ?? 0;
      if (v > 0 && v < 1000000) return v;
    }
    final m2 = _codSuffixRegex.firstMatch(withoutPhones);
    if (m2 != null) {
      final v = double.tryParse(m2.group(1)!.replaceAll(',', '')) ?? 0;
      if (v > 0 && v < 1000000) return v;
    }
    return 0;
  }

  static String extractParcelCode(String text) {
    final m1 = _parcelCodeLabeledRegex.firstMatch(text);
    if (m1 != null) return m1.group(1)!.toUpperCase();
    final m2 = _parcelCodePrefixRegex.firstMatch(text);
    if (m2 != null) return m2.group(1)!.toUpperCase();
    return '';
  }

  static int extractParcelCount(String text) {
    final m = _parcelCountRegex.firstMatch(text);
    if (m == null) return 1;
    final count = int.tryParse(m.group(1)!) ?? 1;
    return count.clamp(1, 99);
  }

  static StopPriority extractPriority(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('ด่วน') || lower.contains('ส่งก่อน')) {
      return StopPriority.urgent;
    }
    if (lower.contains('ก่อนเที่ยง') ||
        lower.contains('ช่วงเช้า') ||
        lower.contains('ก่อน 12')) {
      return StopPriority.morning;
    }
    if (lower.contains('ท้ายสุด') ||
        lower.contains('หลังสุด') ||
        lower.contains('ส่งเย็น')) {
      return StopPriority.last;
    }
    return StopPriority.normal;
  }

  static List<String> extractTags(String text) {
    final tags = <String>[];
    if (text.contains('แช่แข็ง') || text.contains('เย็น')) {
      tags.add('แช่เย็น');
    }
    if (text.contains('แตกง่าย') || text.contains('ระวังแตก')) {
      tags.add('แตกง่าย');
    }
    if (text.contains('อาหาร') || text.contains('กับข้าว')) {
      tags.add('อาหาร');
    }
    return tags;
  }

  static String unwrapRedirectUrl(String url) {
    try {
      final uri = Uri.parse(url);
      final host = uri.host.toLowerCase();
      if (host.contains('facebook.com') && uri.path.startsWith('/l.php')) {
        final inner = uri.queryParameters['u'];
        if (inner != null && inner.isNotEmpty) return inner;
      }
      if (host.contains('line.me') && uri.queryParameters['url'] != null) {
        return uri.queryParameters['url']!;
      }
    } catch (_) {}
    return url;
  }

  static LatLng? extractCoordsFromUrl(String url) {
    final decoded = _decodeSafe(url);

    // 1. Exact pin marker !3dLAT!4dLNG
    final allBang = _bang3d4dRegex.allMatches(decoded).toList();
    if (allBang.isNotEmpty) {
      final m = allBang.last;
      final pt = _tryLatLng(m.group(1), m.group(2));
      if (pt != null) return pt;
    }

    // 2. Query parameters q= / ll= / destination= / center=
    final qm = _queryCoordRegex.firstMatch(url);
    if (qm != null) {
      final pt = _tryLatLng(qm.group(1), qm.group(2));
      if (pt != null) return pt;
    }

    // 3. /@lat,lng
    final atm = _atCoordRegex.firstMatch(decoded);
    if (atm != null) {
      final pt = _tryLatLng(atm.group(1), atm.group(2));
      if (pt != null) return pt;
    }

    return null;
  }

  static LatLng? extractDmsCoords(String text) {
    final m = _dmsRegex.firstMatch(text);
    if (m == null) return null;
    final latD = double.parse(m.group(1)!);
    final latM = double.parse(m.group(2)!);
    final latS = double.parse(m.group(3)!);
    final latHem = m.group(4)!.toUpperCase();

    final lngD = double.parse(m.group(5)!);
    final lngM = double.parse(m.group(6)!);
    final lngS = double.parse(m.group(7)!);
    final lngHem = m.group(8)!.toUpperCase();

    var lat = latD + (latM / 60.0) + (latS / 3600.0);
    var lng = lngD + (lngM / 60.0) + (lngS / 3600.0);
    if (latHem == 'S') lat = -lat;
    if (lngHem == 'W') lng = -lng;
    return _tryLatLng(lat.toString(), lng.toString());
  }

  static (LatLng?, String) parseGeoUri(String geoStr) {
    LatLng? pt;
    var label = '';
    try {
      final body = geoStr.substring(4);
      final parts = body.split('?');
      final coords = parts[0].split(',');
      if (coords.length >= 2) {
        final cand = _tryLatLng(coords[0], coords[1]);
        if (cand != null && !(cand.latitude == 0 && cand.longitude == 0)) {
          pt = cand;
        }
      }
      if (parts.length > 1) {
        final qMatch = RegExp(r'(?:^|&)q=([^&]+)').firstMatch(parts[1]);
        if (qMatch != null) {
          final qVal = _decodeSafe(qMatch.group(1)!).replaceAll('+', ' ');
          final paren = RegExp(r'\((.+)\)').firstMatch(qVal);
          if (paren != null) label = paren.group(1)!.trim();
          final qCoord =
              RegExp(r'(-?\d+\.\d+)\s*,\s*(-?\d+\.\d+)').firstMatch(qVal);
          if (qCoord != null) {
            final cand = _tryLatLng(qCoord.group(1), qCoord.group(2));
            if (cand != null) pt = cand;
          } else if (label.isEmpty) {
            label = qVal.trim();
          }
        }
      }
    } catch (_) {}
    return (pt, label);
  }

  /// Fast synchronous offline parse for unit tests, instant preview, and fallback.
  static ParsedPinResult parseOffline(
    String rawInput, {
    LatLng referencePoint = const LatLng(13.7563, 100.5018),
    List<SavedCustomer> customerBook = const [],
  }) {
    final text = rawInput.trim();
    final phone = extractPhone(text);
    final cod = extractCod(text);
    final parcelCode = extractParcelCode(text);
    final parcelCount = extractParcelCount(text);
    final priority = extractPriority(text);
    final tags = extractTags(text);

    LatLng? point;
    var placeName = '';
    var sourceUrl = '';
    var matchedBook = false;

    final geoMatch = _geoRegex.firstMatch(text);
    if (geoMatch != null) {
      sourceUrl = geoMatch.group(0)!;
      final (pt, lbl) = parseGeoUri(sourceUrl);
      point = pt;
      if (lbl.isNotEmpty) placeName = lbl;
    }

    if (point == null) {
      final urlMatch = _urlRegex.firstMatch(text);
      if (urlMatch != null) {
        sourceUrl = unwrapRedirectUrl(
          urlMatch.group(0)!.replaceAll(RegExp(r'[.,)\]]+$'), ''),
        );
        point = extractCoordsFromUrl(sourceUrl);
        final uName = _extractPlaceNameFromUrl(sourceUrl);
        if (uName.isNotEmpty) placeName = uName;
      }
    }

    point ??= extractDmsCoords(text);

    var plusCodeToken = '';
    if (point == null) {
      final plusCand = PlusCodeDecoder.extractCandidate(text);
      if (plusCand != null) {
        plusCodeToken = plusCand.$1;
        point = PlusCodeDecoder.decode(
          plusCodeToken,
          referenceLat: referencePoint.latitude,
          referenceLng: referencePoint.longitude,
        );
      }
    }

    if (point == null) {
      final rawMatch = _rawCoordRegex.firstMatch(text);
      if (rawMatch != null) {
        point = _tryLatLng(rawMatch.group(1), rawMatch.group(2));
      }
    }

    var cleanText = _cleanRemainingText(text, plusCodeToken: plusCodeToken);
    var savedNote = '';

    // Auto-match frequent customer from SQLite address book if phone matches
    if (phone.isNotEmpty && customerBook.isNotEmpty) {
      final match = customerBook.where((c) => c.phone == phone).firstOrNull;
      if (match != null) {
        matchedBook = true;
        point ??= match.point;
        if (placeName.isEmpty && match.customerName.isNotEmpty) {
          placeName = match.customerName;
        }
        if (cleanText.isEmpty && match.address.isNotEmpty) {
          cleanText = match.address;
        }
        savedNote = match.defaultNote;
      }
    }

    final displayName = cleanText.isNotEmpty
        ? _truncate(cleanText, 48)
        : (placeName.isNotEmpty && !_looksLikeCoords(placeName)
            ? placeName
            : '');

    return ParsedPinResult(
      point: point,
      name: displayName,
      address: cleanText.isNotEmpty ? cleanText : placeName,
      phone: phone,
      codAmount: cod,
      parcelCode: parcelCode,
      parcelCount: parcelCount,
      parcelTags: tags,
      priority: priority,
      note: savedNote.isNotEmpty
          ? savedNote
          : (cleanText == displayName ? '' : cleanText),
      sourceUrl: sourceUrl,
      matchedFromCustomerBook: matchedBook,
    );
  }

  /// Full async parse: follows short redirect URLs (maps.app.goo.gl, share.google,
  /// l.facebook.com), geocodes Plus Code locality or place names via Nominatim.
  static Future<ParsedPinResult> parseAsync(
    String rawInput, {
    LatLng referencePoint = const LatLng(13.7563, 100.5018),
    List<SavedCustomer> customerBook = const [],
  }) async {
    var effectiveRef = referencePoint;
    final plusCand = PlusCodeDecoder.extractCandidate(rawInput);
    if (plusCand != null &&
        PlusCodeDecoder.isShort(plusCand.$1) &&
        plusCand.$2.isNotEmpty) {
      final hits = await searchPlaces(plusCand.$2, limit: 1);
      if (hits.isNotEmpty) {
        effectiveRef = hits.first.point;
      }
    }

    final base = parseOffline(
      rawInput,
      referencePoint: effectiveRef,
      customerBook: customerBook,
    );
    if (base.point != null) return base;

    LatLng? point = base.point;
    var placeName = base.name;
    final sourceUrl = base.sourceUrl;

    if (sourceUrl.startsWith('http')) {
      final (finalUrl, html) = await _resolveRedirectAndFetch(sourceUrl);
      point = extractCoordsFromUrl(finalUrl) ?? _extractCoordsFromHtml(html);

      final urlTitle = _extractPlaceNameFromUrl(finalUrl);
      final htmlTitle = _extractOgTitle(html);
      if (urlTitle.isNotEmpty) {
        placeName = urlTitle;
      } else if (htmlTitle.isNotEmpty) {
        placeName = htmlTitle;
      }
    }

    if (point == null && placeName.isNotEmpty) {
      final hits = await searchPlaces(placeName, limit: 1);
      if (hits.isNotEmpty) {
        point = hits.first.point;
      }
    }

    final finalName = base.name.isNotEmpty
        ? base.name
        : (placeName.isNotEmpty && !_looksLikeCoords(placeName)
            ? _truncate(placeName, 48)
            : (point != null
                ? 'จุดส่ง (${point.latitude.toStringAsFixed(4)}, ${point.longitude.toStringAsFixed(4)})'
                : 'จุดส่งใหม่'));

    return ParsedPinResult(
      point: point,
      name: finalName,
      address: base.address.isNotEmpty ? base.address : placeName,
      phone: base.phone,
      codAmount: base.codAmount,
      parcelCode: base.parcelCode,
      parcelCount: base.parcelCount,
      parcelTags: base.parcelTags,
      priority: base.priority,
      note: base.note,
      sourceUrl: sourceUrl,
      matchedFromCustomerBook: base.matchedFromCustomerBook,
    );
  }

  /// Detects potential duplicate active stop by phone number or proximity (<35 m).
  static DuplicateMatch? findDuplicateStop({
    required List<DeliveryStop> existingStops,
    required String phone,
    required LatLng? point,
    String? excludeStopId,
  }) {
    final normPhone = Formatters.normalizePhone(phone);
    for (final s in existingStops) {
      if (excludeStopId != null && s.id == excludeStopId) continue;
      if (!s.isActive) continue;

      if (normPhone.length >= 9 &&
          Formatters.normalizePhone(s.phone) == normPhone) {
        return DuplicateMatch(
          existingStop: s,
          reason: 'เบอร์โทรซ้ำกับ "${s.displayTitle}"',
        );
      }
      if (point != null && s.point != null) {
        final distM = _haversineKm(point, s.point!) * 1000.0;
        if (distM <= 35.0) {
          return DuplicateMatch(
            existingStop: s,
            reason:
                'พิกัดใกล้กับ "${s.displayTitle}" (${distM.round()} ม.)',
          );
        }
      }
    }
    return null;
  }

  static Future<List<PlaceSearchHit>> searchPlaces(
    String query, {
    int limit = 6,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'format': 'json',
        'limit': '$limit',
        'countrycodes': 'th',
        'accept-language': 'th',
        'q': q,
      });
      final res = await http.get(
        uri,
        headers: {'User-Agent': 'RiderFlowApp/1.0 (Android)'},
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return [];
      final list = jsonDecode(res.body) as List;
      return list.map((e) {
        final m = e as Map<String, dynamic>;
        final display = (m['display_name'] as String? ?? '').trim();
        final parts = display.split(',');
        final title = parts.isNotEmpty ? parts.first.trim() : display;
        final sub = parts.length > 1
            ? parts.skip(1).take(3).map((s) => s.trim()).join(', ')
            : '';
        return PlaceSearchHit(
          title: title,
          subtitle: sub,
          point: LatLng(
            double.parse(m['lat'] as String),
            double.parse(m['lon'] as String),
          ),
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<String> reverseGeocode(LatLng point) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'format': 'json',
        'lat': '${point.latitude}',
        'lon': '${point.longitude}',
        'accept-language': 'th',
      });
      final res = await http.get(
        uri,
        headers: {'User-Agent': 'RiderFlowApp/1.0 (Android)'},
      ).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return '';
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final display = (body['display_name'] as String? ?? '').trim();
      if (display.isEmpty) return '';
      return display.split(',').take(3).map((s) => s.trim()).join(', ');
    } catch (_) {
      return '';
    }
  }

  static Future<(String, String)> _resolveRedirectAndFetch(
    String startUrl,
  ) async {
    var currentUrl = startUrl;
    var html = '';
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7)
      ..userAgent =
          'Mozilla/5.0 (Linux; Android 15; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
    try {
      for (var hop = 0; hop < 8; hop++) {
        final uri = Uri.parse(currentUrl);
        final req = await client.getUrl(uri);
        req.followRedirects = false;
        req.headers.set('Accept-Language', 'th-TH,th;q=0.9,en;q=0.8');
        final res = await req.close().timeout(const Duration(seconds: 8));
        if (res.statusCode >= 300 && res.statusCode < 400) {
          final loc = res.headers.value(HttpHeaders.locationHeader);
          await res.drain<void>();
          if (loc == null || loc.isEmpty) break;
          final next = uri.resolve(loc).toString();
          currentUrl = unwrapRedirectUrl(next);
          if (extractCoordsFromUrl(currentUrl) != null) {
            return (currentUrl, '');
          }
        } else {
          if (res.statusCode >= 200 && res.statusCode < 300) {
            final bytes = <int>[];
            await for (final chunk in res) {
              bytes.addAll(chunk);
              if (bytes.length > 140000) break;
            }
            html = utf8.decode(bytes, allowMalformed: true);
          } else {
            await res.drain<void>();
          }
          break;
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    return (currentUrl, html);
  }

  static LatLng? _extractCoordsFromHtml(String html) {
    if (html.isEmpty) return null;
    for (final rx in [_bang3d4dRegex, _ogImageCenterRegex, _atCoordRegex]) {
      final m = rx.firstMatch(html);
      if (m != null) {
        final pt = _tryLatLng(m.group(1), m.group(2));
        if (pt != null) return pt;
      }
    }
    return null;
  }

  static String _extractPlaceNameFromUrl(String url) {
    final m = _placePathRegex.firstMatch(url);
    if (m != null) {
      final raw = _decodeSafe(m.group(1)!).replaceAll('+', ' ').trim();
      if (raw.isNotEmpty && !_looksLikeCoords(raw)) return raw;
    }
    try {
      final uri = Uri.parse(url);
      final q = uri.queryParameters['q'] ?? uri.queryParameters['query'] ?? '';
      if (q.isNotEmpty && !_looksLikeCoords(q)) return q.trim();
    } catch (_) {}
    return '';
  }

  static String _extractOgTitle(String html) {
    if (html.isEmpty) return '';
    final raw = _ogTitleRegex.firstMatch(html)?.group(1) ??
        _ogTitleAltRegex.firstMatch(html)?.group(1) ??
        '';
    final cleaned = raw
        .replaceAll('· Google Maps', '')
        .replaceAll('- Google Maps', '')
        .replaceAll('Google Maps', '')
        .replaceAll('&amp;', '&')
        .replaceAll('&#39;', "'")
        .replaceAll('&quot;', '"')
        .trim();
    return cleaned.isNotEmpty && !_looksLikeCoords(cleaned) ? cleaned : '';
  }

  static String _cleanRemainingText(String text, {String plusCodeToken = ''}) {
    var out = text
        .replaceAll(_urlRegex, ' ')
        .replaceAll(_geoRegex, ' ')
        .replaceAll(_dmsRegex, ' ')
        .replaceAll(_phoneRegex, ' ')
        .replaceAll(_codPrefixRegex, ' ')
        .replaceAll(_codSuffixRegex, ' ')
        .replaceAll(_parcelCodeLabeledRegex, ' ')
        .replaceAll(_parcelCodePrefixRegex, ' ')
        .replaceAll(_parcelCountRegex, ' ')
        .replaceAll(_rawCoordRegex, ' ');

    if (plusCodeToken.isNotEmpty) {
      out = out.replaceAll(RegExp(RegExp.escape(plusCodeToken), caseSensitive: false), ' ');
    }

    out = out.replaceAll(
      RegExp(
        r'(?<=^|\s)(?:ส่งด่วน|ด่วน|ส่งก่อน|ส่งท้ายสุด|ก่อนเที่ยง|แช่เย็น|แช่แข็ง|ระวังแตก|แตกง่าย)(?=\s|$)',
      ),
      ' ',
    );

    return out
        .replaceAll(RegExp(r'^#?\d+[.)\]:]\s*', multiLine: true), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'^[,:\-|/]+|[,:\-|/]+$'), '')
        .trim();
  }

  static LatLng? _tryLatLng(String? latStr, String? lngStr) {
    if (latStr == null || lngStr == null) return null;
    final lat = double.tryParse(latStr.trim());
    final lng = double.tryParse(lngStr.trim());
    if (lat == null || lng == null) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return LatLng(lat, lng);
  }

  static bool _looksLikeCoords(String s) =>
      RegExp(r'^\s*-?\d{1,2}\.\d+\s*,\s*-?\d{1,3}\.\d+\s*$').hasMatch(s);

  static String _decodeSafe(String s) {
    try {
      return Uri.decodeComponent(s);
    } catch (_) {
      return s;
    }
  }

  static String _truncate(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';

  static double _haversineKm(LatLng a, LatLng b) {
    const r = 6371.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180.0;
    final dLon = (b.longitude - a.longitude) * math.pi / 180.0;
    final p1 = a.latitude * math.pi / 180.0;
    final p2 = b.latitude * math.pi / 180.0;
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(p1) * math.cos(p2) * math.sin(dLon / 2) * math.sin(dLon / 2);
    return 2 * r * math.asin(math.min(1.0, math.sqrt(h)));
  }
}
