import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../../models/delivery_stop.dart';

class OptimizedRouteResult {
  OptimizedRouteResult({
    required this.orderedStops,
    required this.roadPolyline,
    required this.totalDistanceKm,
    required this.totalDurationMinutes,
    required this.usedRealRoads,
  });

  final List<DeliveryStop> orderedStops;
  final List<LatLng> roadPolyline;
  final double totalDistanceKm;
  final int totalDurationMinutes;
  final bool usedRealRoads;
}

class RouteOptimizer {
  /// Urban Thai street detour multiplier for straight-line fallback distances.
  static const double urbanTortuosityFactor = 1.28;

  static double haversineKm(LatLng a, LatLng b) {
    const r = 6371.0;
    final dLat = _rad(b.latitude - a.latitude);
    final dLon = _rad(b.longitude - a.longitude);
    final p1 = _rad(a.latitude);
    final p2 = _rad(b.latitude);
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(p1) * math.cos(p2) * math.sin(dLon / 2) * math.sin(dLon / 2);
    return 2 * r * math.asin(math.min(1.0, math.sqrt(h)));
  }

  static double _rad(double deg) => deg * math.pi / 180.0;

  /// Pure offline Nearest Neighbor + 2-Opt optimization for a single cluster.
  static List<DeliveryStop> optimizeSegmentOffline(
    LatLng start,
    List<DeliveryStop> stops, {
    LatLng? endAnchor,
  }) {
    if (stops.length <= 1) return List<DeliveryStop>.from(stops);

    final remaining = List<DeliveryStop>.from(stops);
    final ordered = <DeliveryStop>[];
    var curr = start;

    while (remaining.isNotEmpty) {
      var bestIdx = 0;
      var bestDist = double.infinity;
      for (var i = 0; i < remaining.length; i++) {
        final d = haversineKm(curr, remaining[i].point!);
        if (d < bestDist) {
          bestDist = d;
          bestIdx = i;
        }
      }
      final chosen = remaining.removeAt(bestIdx);
      ordered.add(chosen);
      curr = chosen.point!;
    }

    if (ordered.length >= 3) {
      var improved = true;
      var pass = 0;
      while (improved && pass < 24) {
        improved = false;
        pass++;
        for (var i = 0; i < ordered.length - 1; i++) {
          for (var k = i + 1; k < ordered.length; k++) {
            final prevPt = i == 0 ? start : ordered[i - 1].point!;
            final nextPt =
                k == ordered.length - 1 ? endAnchor : ordered[k + 1].point!;

            final before = haversineKm(prevPt, ordered[i].point!) +
                (nextPt == null
                    ? 0
                    : haversineKm(ordered[k].point!, nextPt));
            final after = haversineKm(prevPt, ordered[k].point!) +
                (nextPt == null
                    ? 0
                    : haversineKm(ordered[i].point!, nextPt));

            if (after + 1e-6 < before) {
              final slice = ordered.sublist(i, k + 1).reversed.toList();
              ordered.replaceRange(i, k + 1, slice);
              improved = true;
            }
          }
        }
      }
    }

    return ordered;
  }

  /// Groups active stops by geographical breaks so riders can organize parcels
  /// by zone compartments.
  static List<DeliveryStop> assignZoneClusters(List<DeliveryStop> stops) {
    if (stops.isEmpty) return stops;
    var zone = 0;
    final out = <DeliveryStop>[];
    LatLng? prev;

    for (final stop in stops) {
      if (prev != null && stop.point != null) {
        final hopKm = haversineKm(prev, stop.point!);
        if (hopKm >= 2.5 && zone < 5) {
          zone++;
        }
      }
      out.add(stop.copyWith(zoneIndex: zone));
      if (stop.point != null) prev = stop.point;
    }
    return out;
  }

  /// Returns pending stops in reverse delivery order so Stop #1 goes on TOP
  /// of the delivery bag and the last stop goes at the BOTTOM.
  static List<DeliveryStop> buildLoadSequence(List<DeliveryStop> stops) {
    final pending = stops.where((s) => s.isActive).toList();
    return pending.reversed.toList();
  }

  /// Optimizes active stops respecting locked prefix stops (`lockedOrder == true`)
  /// and priority tiers (`urgent -> morning -> normal -> last`).
  static Future<OptimizedRouteResult> optimizeWithRealRoads({
    required LatLng origin,
    required List<DeliveryStop> activeStops,
    LatLng? depot,
    bool returnToDepot = false,
    String vehicle = 'motorcycle',
    bool respectLockedPrefix = true,
  }) async {
    final pinned = activeStops.where((s) => s.point != null).toList();
    if (pinned.isEmpty) {
      return OptimizedRouteResult(
        orderedStops: activeStops,
        roadPolyline: const [],
        totalDistanceKm: 0,
        totalDurationMinutes: 0,
        usedRealRoads: false,
      );
    }

    // Preserve contiguous locked prefix stops if enabled
    final lockedPrefix = <DeliveryStop>[];
    final toOptimize = <DeliveryStop>[];
    if (respectLockedPrefix) {
      var prefixBroken = false;
      for (final stop in pinned) {
        if (!prefixBroken && stop.lockedOrder) {
          lockedPrefix.add(stop);
        } else {
          prefixBroken = true;
          toOptimize.add(stop);
        }
      }
    } else {
      toOptimize.addAll(pinned);
    }

    final segmentOrigin =
        lockedPrefix.isNotEmpty ? lockedPrefix.last.point! : origin;
    final effectiveDepot = returnToDepot ? (depot ?? origin) : null;

    final urgentGroup =
        toOptimize.where((s) => s.priority == StopPriority.urgent).toList();
    final morningGroup =
        toOptimize.where((s) => s.priority == StopPriority.morning).toList();
    final normalGroup =
        toOptimize.where((s) => s.priority == StopPriority.normal).toList();
    final lastGroup =
        toOptimize.where((s) => s.priority == StopPriority.last).toList();

    final optimizedTail = <DeliveryStop>[];
    var anchor = segmentOrigin;

    final groups = [
      (urgentGroup, false),
      (morningGroup, false),
      (normalGroup, lastGroup.isEmpty && effectiveDepot != null),
      (lastGroup, effectiveDepot != null),
    ];

    for (final (group, attachDepot) in groups) {
      if (group.isEmpty) continue;
      final depotPt = attachDepot ? effectiveDepot : null;

      List<DeliveryStop>? osrmOrder;
      if (group.length >= 2 && group.length <= 50) {
        osrmOrder = await _tryOsrmTripOrder(
          origin: anchor,
          stops: group,
          depot: depotPt,
        );
      }
      final chosen = osrmOrder ??
          optimizeSegmentOffline(
            anchor,
            group,
            endAnchor: depotPt,
          );
      optimizedTail.addAll(chosen);
      anchor = chosen.last.point!;
    }

    final combined = assignZoneClusters([
      ...lockedPrefix,
      ...optimizedTail,
    ]);

    final roadResult = await fetchRoadGeometry(
      origin: origin,
      orderedStops: combined,
      depot: effectiveDepot,
      vehicle: vehicle,
    );

    if (roadResult != null) {
      return roadResult;
    }

    return buildOfflineResult(
      origin: origin,
      orderedStops: combined,
      depot: effectiveDepot,
      vehicle: vehicle,
    );
  }

  static OptimizedRouteResult buildOfflineResult({
    required LatLng origin,
    required List<DeliveryStop> orderedStops,
    LatLng? depot,
    String vehicle = 'motorcycle',
  }) {
    final polyline = <LatLng>[origin];
    var totalKm = 0.0;
    var cumMin = 0;
    var prev = origin;
    final speedKmPerMin = (vehicle == 'car' ? 24.0 : 30.0) / 60.0;

    final updated = <DeliveryStop>[];
    for (final stop in orderedStops) {
      if (stop.point == null) {
        updated.add(stop);
        continue;
      }
      final estRoadKm = haversineKm(prev, stop.point!) * urbanTortuosityFactor;
      totalKm += estRoadKm;
      cumMin += math.max(2, (estRoadKm / speedKmPerMin).round());
      updated.add(
        stop.copyWith(
          legDistanceKm: estRoadKm,
          etaMinutes: cumMin,
        ),
      );
      polyline.add(stop.point!);
      prev = stop.point!;
    }

    if (depot != null) {
      final d = haversineKm(prev, depot) * urbanTortuosityFactor;
      totalKm += d;
      cumMin += math.max(2, (d / speedKmPerMin).round());
      polyline.add(depot);
    }

    return OptimizedRouteResult(
      orderedStops: updated,
      roadPolyline: polyline,
      totalDistanceKm: totalKm,
      totalDurationMinutes: cumMin,
      usedRealRoads: false,
    );
  }

  static Future<List<DeliveryStop>?> _tryOsrmTripOrder({
    required LatLng origin,
    required List<DeliveryStop> stops,
    LatLng? depot,
  }) async {
    try {
      final coords = <String>[
        '${origin.longitude},${origin.latitude}',
        ...stops.map((s) => '${s.lng},${s.lat}'),
        if (depot != null) '${depot.longitude},${depot.latitude}',
      ];

      final params = <String, String>{
        'source': 'first',
        'roundtrip': 'false',
        'overview': 'false',
        if (depot != null) 'destination': 'last',
      };

      final uri = Uri.https(
        'router.project-osrm.org',
        '/trip/v1/driving/${coords.join(';')}',
        params,
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 9));
      if (res.statusCode != 200) return null;

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (body['code'] != 'Ok') return null;

      final waypoints = body['waypoints'] as List;
      final indexed = <(int, DeliveryStop)>[];
      for (var i = 0; i < stops.length; i++) {
        final wp = waypoints[i + 1] as Map<String, dynamic>;
        final orderPos = (wp['waypoint_index'] as num).toInt();
        indexed.add((orderPos, stops[i]));
      }
      indexed.sort((a, b) => a.$1.compareTo(b.$1));
      return indexed.map((e) => e.$2).toList();
    } catch (_) {
      return null;
    }
  }

  static Future<OptimizedRouteResult?> fetchRoadGeometry({
    required LatLng origin,
    required List<DeliveryStop> orderedStops,
    LatLng? depot,
    String vehicle = 'motorcycle',
  }) async {
    final pinned = orderedStops.where((s) => s.point != null).toList();
    if (pinned.isEmpty || pinned.length > 55) return null;

    try {
      final coords = <String>[
        '${origin.longitude},${origin.latitude}',
        ...pinned.map((s) => '${s.lng},${s.lat}'),
        if (depot != null) '${depot.longitude},${depot.latitude}',
      ];

      final uri = Uri.https(
        'router.project-osrm.org',
        '/route/v1/driving/${coords.join(';')}',
        {
          'overview': 'full',
          'geometries': 'geojson',
          'steps': 'false',
        },
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (body['code'] != 'Ok') return null;
      final routes = body['routes'] as List;
      if (routes.isEmpty) return null;

      final route = routes.first as Map<String, dynamic>;
      final totalKm = ((route['distance'] as num).toDouble()) / 1000.0;
      final speedFactor = vehicle == 'motorcycle' ? 0.85 : 1.0;
      final totalMin =
          (((route['duration'] as num).toDouble() * speedFactor) / 60.0)
              .round();

      final legs = route['legs'] as List;
      var cumSeconds = 0.0;
      final updatedStops = <DeliveryStop>[];
      for (var i = 0; i < pinned.length; i++) {
        if (i < legs.length) {
          final leg = legs[i] as Map<String, dynamic>;
          final legKm = ((leg['distance'] as num).toDouble()) / 1000.0;
          final legSec = (leg['duration'] as num).toDouble() * speedFactor;
          cumSeconds += legSec;
          updatedStops.add(
            pinned[i].copyWith(
              legDistanceKm: legKm,
              etaMinutes: math.max(1, (cumSeconds / 60.0).round()),
            ),
          );
        } else {
          updatedStops.add(pinned[i]);
        }
      }

      final geomCoords =
          (route['geometry'] as Map<String, dynamic>)['coordinates'] as List;
      final polyline = geomCoords.map((pair) {
        final p = pair as List;
        return LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble());
      }).toList();

      return OptimizedRouteResult(
        orderedStops: updatedStops,
        roadPolyline: polyline,
        totalDistanceKm: totalKm,
        totalDurationMinutes: math.max(1, totalMin),
        usedRealRoads: true,
      );
    } catch (_) {
      return null;
    }
  }
}
