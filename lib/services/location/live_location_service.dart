import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

class LivePositionSample {
  const LivePositionSample({
    required this.point,
    this.headingDegrees = 0,
    this.speedKmh = 0,
  });

  final LatLng point;
  final double headingDegrees;
  final double speedKmh;
}

class LiveLocationService {
  static Future<bool> ensurePermission() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return false;

      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      return perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }

  static Future<LivePositionSample?> fetchOnce() async {
    try {
      final ok = await ensurePermission();
      if (!ok) return null;
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      return LivePositionSample(
        point: LatLng(pos.latitude, pos.longitude),
        headingDegrees: pos.heading.isFinite ? pos.heading : 0,
        speedKmh: pos.speed.isFinite && pos.speed > 0 ? pos.speed * 3.6 : 0,
      );
    } catch (_) {
      return null;
    }
  }

  static Stream<LivePositionSample> positionStream() {
    return Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 8,
      ),
    ).map(
      (pos) => LivePositionSample(
        point: LatLng(pos.latitude, pos.longitude),
        headingDegrees: pos.heading.isFinite ? pos.heading : 0,
        speedKmh: pos.speed.isFinite && pos.speed > 0 ? pos.speed * 3.6 : 0,
      ),
    );
  }
}
