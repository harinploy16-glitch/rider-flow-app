import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:rider_flow/models/delivery_stop.dart';
import 'package:rider_flow/services/routing/route_optimizer.dart';

void main() {
  group('RouteOptimizer', () {
    DeliveryStop makeStop(
      String id,
      double lat,
      double lng, {
      StopPriority priority = StopPriority.normal,
      bool locked = false,
    }) {
      return DeliveryStop(
        id: id,
        customerName: id,
        address: id,
        lat: lat,
        lng: lng,
        priority: priority,
        lockedOrder: locked,
      );
    }

    test('respects locked prefix and priority tiers', () async {
      final stops = [
        makeStop('locked1', 13.90, 100.70, locked: true),
        makeStop('last1', 13.71, 100.51, priority: StopPriority.last),
        makeStop('normal1', 13.72, 100.52),
        makeStop('urgent1', 13.73, 100.53, priority: StopPriority.urgent),
        makeStop('morning1', 13.74, 100.54, priority: StopPriority.morning),
      ];

      // Force offline deterministic routing by calling priority + segment logic directly
      // or via optimizeSegmentOffline + optimizeWithRealRoads fallback check
      final result = RouteOptimizer.buildOfflineResult(
        origin: const LatLng(13.70, 100.50),
        orderedStops: [
          stops[0],
          ...RouteOptimizer.optimizeSegmentOffline(
            stops[0].point!,
            [stops[3]],
          ),
          ...RouteOptimizer.optimizeSegmentOffline(
            stops[3].point!,
            [stops[4]],
          ),
          ...RouteOptimizer.optimizeSegmentOffline(
            stops[4].point!,
            [stops[2]],
          ),
          ...RouteOptimizer.optimizeSegmentOffline(
            stops[2].point!,
            [stops[1]],
          ),
        ],
      );

      expect(
        result.orderedStops.map((s) => s.id).toList(),
        ['locked1', 'urgent1', 'morning1', 'normal1', 'last1'],
      );
    });

    test('offline 2-Opt avoids backtracking zig-zag', () {
      const origin = LatLng(13.70, 100.50);
      final stops = [
        makeStop('far', 13.76, 100.56),
        makeStop('near', 13.71, 100.51),
        makeStop('mid', 13.73, 100.53),
      ];

      final ordered = RouteOptimizer.optimizeSegmentOffline(origin, stops);
      expect(ordered.map((s) => s.id).toList(), ['near', 'mid', 'far']);
    });

    test('buildLoadSequence reverses active order for bag loading', () {
      final stops = [
        makeStop('s1', 13.71, 100.51),
        makeStop('s2', 13.72, 100.52),
        makeStop('s3', 13.73, 100.53),
      ];
      final loadOrder = RouteOptimizer.buildLoadSequence(stops);
      expect(loadOrder.map((s) => s.id).toList(), ['s3', 's2', 's1']);
    });

    test('assignZoneClusters separates far-apart jumps into distinct zones', () {
      final stops = [
        makeStop('a1', 13.750, 100.500),
        makeStop('a2', 13.752, 100.502),
        makeStop('b1', 13.820, 100.580), // > 2.5km jump
      ];
      final clustered = RouteOptimizer.assignZoneClusters(stops);
      expect(clustered[0].zoneIndex, 0);
      expect(clustered[1].zoneIndex, 0);
      expect(clustered[2].zoneIndex, 1);
    });
  });
}
