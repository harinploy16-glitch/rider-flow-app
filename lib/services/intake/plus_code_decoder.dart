import 'dart:math' as math;
import 'package:latlong2/latlong.dart';

/// Pure-Dart offline decoder/encoder for Google Plus Codes (Open Location Code).
class PlusCodeDecoder {
  static const String _alphabet = '23456789CFGHJMPQRVWX';
  static const int _base = 20;
  static const String _separator = '+';
  static const String _padding = '0';
  static const int _separatorPos = 8;
  static const int _pairCodeLen = 10;
  static const int _gridRows = 5;
  static const int _gridCols = 4;
  static const List<double> _pairResolutions = [20.0, 1.0, 0.05, 0.0025, 0.000125];

  static final RegExp _plusCodeRegex = RegExp(
    r'\b([23456789CFGHJMPQRVWX]{2,8}\+[23456789CFGHJMPQRVWX]{2,4})\b',
    caseSensitive: false,
  );

  /// Extracts a Plus Code token and optional trailing locality text.
  static (String code, String locality)? extractCandidate(String text) {
    final m = _plusCodeRegex.firstMatch(text.toUpperCase());
    if (m == null) return null;
    final code = m.group(1)!;
    final after = text.substring(m.end).trim();
    // Grab up to the first line break or punctuation break as locality hint
    final locality = after
        .split(RegExp(r'[\n\r,;]+'))
        .first
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return (code, locality);
  }

  static bool isValid(String code) {
    final upper = code.trim().toUpperCase();
    final sepIdx = upper.indexOf(_separator);
    if (sepIdx == -1 || sepIdx > _separatorPos || sepIdx % 2 != 0) {
      return false;
    }
    final clean = upper.replaceAll(_separator, '');
    if (clean.length < 4) return false;
    var seenPadding = false;
    for (var i = 0; i < clean.length; i++) {
      final ch = clean[i];
      if (ch == _padding) {
        if (i >= _separatorPos) return false;
        seenPadding = true;
      } else {
        if (seenPadding) return false;
        if (!_alphabet.contains(ch)) return false;
      }
    }
    return true;
  }

  static bool isFull(String code) {
    if (!isValid(code)) return false;
    return code.indexOf(_separator) == _separatorPos;
  }

  static bool isShort(String code) {
    if (!isValid(code)) return false;
    final idx = code.indexOf(_separator);
    return idx >= 0 && idx < _separatorPos;
  }

  static String encode(double latitude, double longitude, {int codeLength = 10}) {
    var lat = latitude.clamp(-90.0, 90.0);
    final lng = ((longitude + 180.0) % 360.0 + 360.0) % 360.0 - 180.0;
    if (lat == 90.0) {
      lat -= 0.00001;
    }

    var latVal = lat + 90.0;
    var lngVal = lng + 180.0;
    final buf = StringBuffer();

    final pairs = math.min(codeLength, _pairCodeLen) ~/ 2;
    for (var i = 0; i < pairs; i++) {
      final res = _pairResolutions[i];
      final latDigit = (latVal / res).floor().clamp(0, _base - 1);
      final lngDigit = (lngVal / res).floor().clamp(0, _base - 1);
      latVal -= latDigit * res;
      lngVal -= lngDigit * res;
      buf.write(_alphabet[latDigit]);
      buf.write(_alphabet[lngDigit]);
      if (i == 3) buf.write(_separator);
    }

    while (buf.length < _separatorPos) {
      buf.write(_padding);
    }
    if (!buf.toString().contains(_separator)) {
      buf.write(_separator);
    }

    if (codeLength > _pairCodeLen) {
      var latStep = _pairResolutions.last;
      var lngStep = _pairResolutions.last;
      for (var i = _pairCodeLen; i < codeLength; i++) {
        latStep /= _gridRows;
        lngStep /= _gridCols;
        final row = (latVal / latStep).floor().clamp(0, _gridRows - 1);
        final col = (lngVal / lngStep).floor().clamp(0, _gridCols - 1);
        latVal -= row * latStep;
        lngVal -= col * lngStep;
        buf.write(_alphabet[row * _gridCols + col]);
      }
    }

    return buf.toString();
  }

  static LatLng? decode(
    String rawCode, {
    double referenceLat = 13.7563,
    double referenceLng = 100.5018,
  }) {
    var code = rawCode.trim().toUpperCase();
    if (!isValid(code)) return null;

    if (isShort(code)) {
      code = recoverNearest(
        code,
        referenceLat: referenceLat,
        referenceLng: referenceLng,
      );
    }
    if (!isFull(code)) return null;

    final clean = code.replaceAll(_separator, '').replaceAll(_padding, '');
    var latLo = -90.0;
    var lngLo = -180.0;
    var latRes = 400.0;
    var lngRes = 400.0;

    final pairCount = math.min(clean.length, _pairCodeLen);
    for (var i = 0; i < pairCount; i += 2) {
      latRes /= _base;
      lngRes /= _base;
      final latIdx = _alphabet.indexOf(clean[i]);
      final lngIdx = _alphabet.indexOf(clean[i + 1]);
      if (latIdx < 0 || lngIdx < 0) return null;
      latLo += latIdx * latRes;
      lngLo += lngIdx * lngRes;
    }

    for (var i = _pairCodeLen; i < clean.length; i++) {
      latRes /= _gridRows;
      lngRes /= _gridCols;
      final idx = _alphabet.indexOf(clean[i]);
      if (idx < 0) return null;
      final row = idx ~/ _gridCols;
      final col = idx % _gridCols;
      latLo += row * latRes;
      lngLo += col * lngRes;
    }

    final centerLat = (latLo + latRes / 2).clamp(-90.0, 90.0);
    final centerLng = (lngLo + lngRes / 2).clamp(-180.0, 180.0);
    return LatLng(centerLat, centerLng);
  }

  static String recoverNearest(
    String shortCode, {
    required double referenceLat,
    required double referenceLng,
  }) {
    final upper = shortCode.trim().toUpperCase();
    final sepIdx = upper.indexOf(_separator);
    if (sepIdx < 0 || sepIdx >= _separatorPos) return upper;

    final paddingLen = _separatorPos - sepIdx;
    final resolution = math.pow(_base, 2 - (paddingLen / 2)).toDouble();
    final halfRes = resolution / 2.0;

    final refFull = encode(referenceLat, referenceLng);
    final candidate = '${refFull.substring(0, paddingLen)}$upper';
    final decoded = _decodeFullDirect(candidate);
    if (decoded == null) return candidate;

    var lat = decoded.latitude;
    var lng = decoded.longitude;
    if (referenceLat + halfRes < lat && lat - resolution >= -90) {
      lat -= resolution;
    } else if (referenceLat - halfRes > lat && lat + resolution <= 90) {
      lat += resolution;
    }

    if (referenceLng + halfRes < lng) {
      lng -= resolution;
    } else if (referenceLng - halfRes > lng) {
      lng += resolution;
    }

    return encode(lat, lng, codeLength: candidate.replaceAll(_separator, '').length);
  }

  static LatLng? _decodeFullDirect(String fullCode) {
    if (!isFull(fullCode)) return null;
    final clean = fullCode.replaceAll(_separator, '').replaceAll(_padding, '');
    var latLo = -90.0;
    var lngLo = -180.0;
    var latRes = 400.0;
    var lngRes = 400.0;

    final pairCount = math.min(clean.length, _pairCodeLen);
    for (var i = 0; i < pairCount; i += 2) {
      latRes /= _base;
      lngRes /= _base;
      final latIdx = _alphabet.indexOf(clean[i]);
      final lngIdx = _alphabet.indexOf(clean[i + 1]);
      if (latIdx < 0 || lngIdx < 0) return null;
      latLo += latIdx * latRes;
      lngLo += lngIdx * lngRes;
    }
    return LatLng(latLo + latRes / 2, lngLo + lngRes / 2);
  }
}
