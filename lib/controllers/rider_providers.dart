import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../data/repositories/rider_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../models/delivery_round.dart';
import '../models/delivery_stop.dart';
import '../models/rider_settings.dart';
import '../models/saved_customer.dart';
import '../services/bridge/intent_bridge.dart';
import '../services/intake/smart_link_parser.dart';
import '../services/location/live_location_service.dart';
import '../services/routing/route_optimizer.dart';
import '../services/voice/rider_tts_service.dart';

final riderRepositoryProvider = Provider<RiderRepository>((ref) {
  return RiderRepository();
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository();
});

class RiderState {
  const RiderState({
    this.initialized = false,
    this.busy = false,
    this.busyMessage = '',
    this.stops = const [],
    this.history = const [],
    this.savedCustomers = const [],
    this.settings = const RiderSettings(),
    this.currentLocation,
    this.headingDegrees = 0,
    this.speedKmh = 0,
    this.roadPolyline = const [],
    this.totalDistanceKm = 0,
    this.totalDurationMinutes = 0,
    this.usedRealRoads = false,
    this.approachingStopId,
    this.undoStops,
    this.undoMessage,
    this.incomingNotice,
    this.roundStartedAt,
  });

  final bool initialized;
  final bool busy;
  final String busyMessage;
  final List<DeliveryStop> stops;
  final List<DeliveryRound> history;
  final List<SavedCustomer> savedCustomers;
  final RiderSettings settings;
  final LatLng? currentLocation;
  final double headingDegrees;
  final double speedKmh;
  final List<LatLng> roadPolyline;
  final double totalDistanceKm;
  final int totalDurationMinutes;
  final bool usedRealRoads;
  final String? approachingStopId;
  final List<DeliveryStop>? undoStops;
  final String? undoMessage;
  final String? incomingNotice;
  final DateTime? roundStartedAt;

  DeliveryStop? get nextPendingStop {
    for (final s in stops) {
      if (s.status == StopStatus.pending) return s;
    }
    for (final s in stops) {
      if (s.status == StopStatus.deferred) return s;
    }
    return null;
  }

  int get deliveredCount =>
      stops.where((s) => s.status == StopStatus.delivered).length;

  int get pendingCount =>
      stops.where((s) => s.status == StopStatus.pending).length;

  int get deferredCount =>
      stops.where((s) => s.status == StopStatus.deferred).length;

  int get failedCount =>
      stops.where((s) => s.status == StopStatus.failed).length;

  double get remainingCod => stops
      .where((s) => s.isActive)
      .fold(0.0, (sum, s) => sum + s.codAmount);

  double get collectedCash => stops
      .where((s) =>
          s.status == StopStatus.delivered &&
          (s.paymentMethod == PaymentMethod.cash ||
              (s.paymentMethod == PaymentMethod.none && s.codAmount > 0)))
      .fold(0.0, (sum, s) => sum + (s.codCollected > 0 ? s.codCollected : s.codAmount));

  double get collectedTransfer => stops
      .where((s) =>
          s.status == StopStatus.delivered &&
          s.paymentMethod == PaymentMethod.transfer)
      .fold(0.0, (sum, s) => sum + (s.codCollected > 0 ? s.codCollected : s.codAmount));

  double get totalCollectedCod => collectedCash + collectedTransfer;

  RiderState copyWith({
    bool? initialized,
    bool? busy,
    String? busyMessage,
    List<DeliveryStop>? stops,
    List<DeliveryRound>? history,
    List<SavedCustomer>? savedCustomers,
    RiderSettings? settings,
    LatLng? currentLocation,
    double? headingDegrees,
    double? speedKmh,
    List<LatLng>? roadPolyline,
    double? totalDistanceKm,
    int? totalDurationMinutes,
    bool? usedRealRoads,
    String? approachingStopId,
    bool clearApproaching = false,
    List<DeliveryStop>? undoStops,
    String? undoMessage,
    bool clearUndo = false,
    String? incomingNotice,
    bool clearIncomingNotice = false,
    DateTime? roundStartedAt,
  }) {
    return RiderState(
      initialized: initialized ?? this.initialized,
      busy: busy ?? this.busy,
      busyMessage: busyMessage ?? this.busyMessage,
      stops: stops ?? this.stops,
      history: history ?? this.history,
      savedCustomers: savedCustomers ?? this.savedCustomers,
      settings: settings ?? this.settings,
      currentLocation: currentLocation ?? this.currentLocation,
      headingDegrees: headingDegrees ?? this.headingDegrees,
      speedKmh: speedKmh ?? this.speedKmh,
      roadPolyline: roadPolyline ?? this.roadPolyline,
      totalDistanceKm: totalDistanceKm ?? this.totalDistanceKm,
      totalDurationMinutes: totalDurationMinutes ?? this.totalDurationMinutes,
      usedRealRoads: usedRealRoads ?? this.usedRealRoads,
      approachingStopId: clearApproaching
          ? null
          : (approachingStopId ?? this.approachingStopId),
      undoStops: clearUndo ? null : (undoStops ?? this.undoStops),
      undoMessage: clearUndo ? null : (undoMessage ?? this.undoMessage),
      incomingNotice: clearIncomingNotice
          ? null
          : (incomingNotice ?? this.incomingNotice),
      roundStartedAt: roundStartedAt ?? this.roundStartedAt,
    );
  }
}

final riderControllerProvider = NotifierProvider<RiderController, RiderState>(
  RiderController.new,
);

class RiderController extends Notifier<RiderState> {
  StreamSubscription<LivePositionSample>? _gpsSub;
  final Set<String> _announcedArrivalIds = {};
  bool _bootstrapped = false;

  @override
  RiderState build() {
    ref.onDispose(() {
      _gpsSub?.cancel();
    });
    return RiderState(roundStartedAt: DateTime.now());
  }

  RiderRepository get _repo => ref.read(riderRepositoryProvider);
  SettingsRepository get _settingsRepo => ref.read(settingsRepositoryProvider);

  Future<void> bootstrap({bool enableDeviceHooks = true}) async {
    if (_bootstrapped) return;
    _bootstrapped = true;

    final settings = await _settingsRepo.load();
    final stops = await _repo.loadActiveStops();
    final history = await _repo.loadHistoryRounds();
    final customers = await _repo.loadSavedCustomers();

    state = state.copyWith(
      initialized: true,
      settings: settings,
      stops: stops,
      history: history,
      savedCustomers: customers,
    );
    _recomputeFallbackSummary();

    if (enableDeviceHooks && !kIsWeb) {
      IntentBridge.listen(_onIncomingIntent);
      await _applyWakelock(settings.keepScreenOn);
      await refreshGpsOnce();
      _startLiveLocationStream();
    }
  }

  Future<void> _applyWakelock(bool enable) async {
    try {
      await WakelockPlus.toggle(enable: enable);
    } catch (_) {}
  }

  Future<void> _onIncomingIntent(String rawText) async {
    final result = await importRawText(rawText);
    if (result.addedCount > 0) {
      state = state.copyWith(
        incomingNotice: 'รับลิงก์เพิ่มอัตโนมัติ ${result.addedCount} จุดแล้ว',
      );
    } else if (result.mergedCount > 0) {
      state = state.copyWith(
        incomingNotice: 'รวมเข้าจุดส่งเดิม ${result.mergedCount} รายการ',
      );
    }
  }

  void clearIncomingNotice() {
    state = state.copyWith(clearIncomingNotice: true);
  }

  Future<void> refreshGpsOnce() async {
    final sample = await LiveLocationService.fetchOnce();
    if (sample == null) return;
    _handleGpsSample(sample);
  }

  Future<void> _startLiveLocationStream() async {
    final ok = await LiveLocationService.ensurePermission();
    if (!ok) return;
    await _gpsSub?.cancel();
    _gpsSub = LiveLocationService.positionStream().listen(
      _handleGpsSample,
      onError: (_) {},
    );
  }

  void _handleGpsSample(LivePositionSample sample) {
    final nextStop = state.nextPendingStop;
    String? approachingId;
    var shouldAlert = false;

    if (nextStop != null && nextStop.point != null) {
      final distMeters =
          RouteOptimizer.haversineKm(sample.point, nextStop.point!) * 1000.0;
      if (distMeters <= 100.0) {
        approachingId = nextStop.id;
        if (!_announcedArrivalIds.contains(nextStop.id)) {
          _announcedArrivalIds.add(nextStop.id);
          shouldAlert = true;
        }
      }
    }

    state = state.copyWith(
      currentLocation: sample.point,
      headingDegrees: sample.headingDegrees,
      speedKmh: sample.speedKmh,
      approachingStopId: approachingId,
      clearApproaching: approachingId == null,
    );

    if (shouldAlert && nextStop != null) {
      HapticFeedback.heavyImpact();
      if (state.settings.voiceEnabled) {
        RiderTtsService.announceArrival(nextStop);
      }
    }
  }

  Future<({int addedCount, int mergedCount, List<DeliveryStop> unresolved})>
      importRawText(String rawText) async {
    final blocks = SmartLinkParser.splitMultiCustomerBlocks(rawText);
    if (blocks.isEmpty) {
      return (addedCount: 0, mergedCount: 0, unresolved: const <DeliveryStop>[]);
    }

    state = state.copyWith(
      busy: true,
      busyMessage: 'กำลังแกะข้อมูลและพิกัด (${blocks.length} รายการ)...',
    );

    final refPoint =
        state.currentLocation ?? const LatLng(13.7563, 100.5018);
    final updated = List<DeliveryStop>.from(state.stops);
    final unresolved = <DeliveryStop>[];
    var added = 0;
    var merged = 0;

    try {
      for (var i = 0; i < blocks.length; i++) {
        if (updated.length >= 250) break;
        final parsed = await SmartLinkParser.parseAsync(
          blocks[i],
          referencePoint: refPoint,
          customerBook: state.savedCustomers,
        );
        final candidate = DeliveryStop(
          id: 'st_${DateTime.now().microsecondsSinceEpoch}_$i',
          customerName: parsed.name,
          address: parsed.address,
          phone: parsed.phone,
          codAmount: parsed.codAmount,
          parcelCode: parsed.parcelCode,
          parcelCount: parsed.parcelCount,
          parcelTags: parsed.parcelTags,
          priority: parsed.priority,
          note: parsed.note,
          lat: parsed.point?.latitude,
          lng: parsed.point?.longitude,
        );

        if (candidate.point == null) {
          unresolved.add(candidate);
          continue;
        }

        // Duplicate shield for batch import: merge automatically if exact same phone
        final dup = SmartLinkParser.findDuplicateStop(
          existingStops: updated,
          phone: candidate.phone,
          point: candidate.point,
        );
        if (dup != null &&
            candidate.phone.isNotEmpty &&
            dup.existingStop.phone == candidate.phone) {
          final idx = updated.indexWhere((s) => s.id == dup.existingStop.id);
          if (idx != -1) {
            updated[idx] = _mergeTwoStops(updated[idx], candidate);
            merged++;
            continue;
          }
        }

        updated.add(candidate);
        added++;
      }

      state = state.copyWith(
        busy: false,
        busyMessage: '',
        stops: updated,
        roadPolyline: const [],
      );
      _recomputeFallbackSummary();
      await _repo.saveActiveStops(state.stops);
    } catch (_) {
      state = state.copyWith(busy: false, busyMessage: '');
    }

    return (addedCount: added, mergedCount: merged, unresolved: unresolved);
  }

  DeliveryStop _mergeTwoStops(DeliveryStop target, DeliveryStop incoming) {
    final mergedCodes = [
      if (target.parcelCode.isNotEmpty) target.parcelCode,
      if (incoming.parcelCode.isNotEmpty &&
          incoming.parcelCode != target.parcelCode)
        incoming.parcelCode,
    ].join(', ');
    final mergedNote = [
      if (target.note.isNotEmpty) target.note,
      if (incoming.note.isNotEmpty && incoming.note != target.note)
        incoming.note,
    ].join(' • ');
    final mergedTags = <String>{
      ...target.parcelTags,
      ...incoming.parcelTags,
    }.toList();

    return target.copyWith(
      parcelCount: target.parcelCount + incoming.parcelCount,
      codAmount: target.codAmount + incoming.codAmount,
      parcelCode: mergedCodes,
      note: mergedNote,
      parcelTags: mergedTags,
    );
  }

  Future<void> addOrUpdateStop(
    DeliveryStop stop, {
    required bool isEditing,
  }) async {
    final list = List<DeliveryStop>.from(state.stops);
    if (isEditing) {
      final idx = list.indexWhere((s) => s.id == stop.id);
      if (idx != -1) {
        list[idx] = stop;
      } else {
        list.add(stop);
      }
    } else {
      list.add(stop);
    }

    state = state.copyWith(
      stops: list,
      roadPolyline: const [],
    );
    _recomputeFallbackSummary();
    await _repo.saveActiveStops(state.stops);
  }

  Future<void> mergeIntoExistingStop({
    required String targetStopId,
    required DeliveryStop incoming,
  }) async {
    final list = List<DeliveryStop>.from(state.stops);
    final idx = list.indexWhere((s) => s.id == targetStopId);
    if (idx == -1) return;

    state = state.copyWith(
      undoStops: List<DeliveryStop>.from(state.stops),
      undoMessage: 'รวมกล่องเข้าจุด "${list[idx].displayTitle}" แล้ว',
    );
    list[idx] = _mergeTwoStops(list[idx], incoming);
    state = state.copyWith(stops: list);
    await _repo.saveActiveStops(state.stops);
  }

  Future<void> deleteStop(String stopId) async {
    final target = state.stops.where((s) => s.id == stopId).firstOrNull;
    if (target == null) return;
    final list = List<DeliveryStop>.from(state.stops)
      ..removeWhere((s) => s.id == stopId);
    state = state.copyWith(
      undoStops: List<DeliveryStop>.from(state.stops),
      undoMessage: 'ลบจุด "${target.displayTitle}" แล้ว',
      stops: list,
      roadPolyline: const [],
    );
    _recomputeFallbackSummary();
    await _repo.saveActiveStops(state.stops);
  }

  Future<void> addMultipleStops(List<DeliveryStop> newStops) async {
    if (newStops.isEmpty) return;
    final list = List<DeliveryStop>.from(state.stops);
    for (final s in newStops) {
      if (list.length >= 250) break;
      list.add(s);
    }
    state = state.copyWith(
      stops: list,
      roadPolyline: const [],
    );
    _recomputeFallbackSummary();
    await _repo.saveActiveStops(state.stops);
  }

  Future<void> toggleLockOrder(String stopId) async {
    final list = state.stops
        .map((s) => s.id == stopId ? s.copyWith(lockedOrder: !s.lockedOrder) : s)
        .toList();
    state = state.copyWith(stops: list);
    await _repo.saveActiveStops(list);
  }

  Future<void> reorderActiveStops(int oldIndex, int newIndex) async {
    final active = state.stops.where((s) => s.isActive).toList();
    final finished = state.stops.where((s) => s.isFinished).toList();
    if (oldIndex < 0 ||
        oldIndex >= active.length ||
        newIndex < 0 ||
        newIndex > active.length) {
      return;
    }
    state = state.copyWith(
      undoStops: List<DeliveryStop>.from(state.stops),
      undoMessage: 'สลับลำดับจุดส่งแล้ว',
    );
    var adjNew = newIndex;
    if (adjNew > oldIndex) adjNew -= 1;
    final item = active.removeAt(oldIndex);
    active.insert(adjNew, item);
    state = state.copyWith(
      stops: [...active, ...finished],
      roadPolyline: const [],
    );
    _recomputeFallbackSummary();
    await _repo.saveActiveStops(state.stops);
  }

  Future<OptimizedRouteResult?> optimizeRoute({
    bool respectLockedPrefix = true,
  }) async {
    final active = state.stops.where((s) => s.isActive).toList();
    final finished = state.stops.where((s) => s.isFinished).toList();
    if (active.isEmpty) return null;
    if (active.any((s) => s.point == null)) return null;

    state = state.copyWith(
      busy: true,
      busyMessage: 'กำลังจัดเรียงเส้นทางถนนจริง...',
    );

    if (state.currentLocation == null) {
      await refreshGpsOnce();
    }
    final origin = state.currentLocation ?? active.first.point!;

    final result = await RouteOptimizer.optimizeWithRealRoads(
      origin: origin,
      activeStops: active,
      depot: state.settings.depotPoint,
      returnToDepot: state.settings.returnToDepot,
      vehicle: state.settings.vehicle,
      respectLockedPrefix: respectLockedPrefix,
    );

    state = state.copyWith(
      busy: false,
      busyMessage: '',
      stops: [...result.orderedStops, ...finished],
      roadPolyline: result.roadPolyline,
      totalDistanceKm: result.totalDistanceKm,
      totalDurationMinutes: result.totalDurationMinutes,
      usedRealRoads: result.usedRealRoads,
    );
    await _repo.saveActiveStops(state.stops);

    final next = state.nextPendingStop;
    if (next != null && state.settings.voiceEnabled) {
      await RiderTtsService.announceNextStop(next, 1);
    }

    return result;
  }

  Future<void> markDelivered({
    required String stopId,
    required PaymentMethod paymentMethod,
    required double codCollected,
    String photoPath = '',
    String signaturePath = '',
    String failOrNote = '',
  }) async {
    final idx = state.stops.indexWhere((s) => s.id == stopId);
    if (idx == -1) return;

    final list = List<DeliveryStop>.from(state.stops);
    final oldStop = list[idx];
    final updatedStop = oldStop.copyWith(
      status: StopStatus.delivered,
      paymentMethod: paymentMethod,
      codCollected: codCollected,
      photoPath: photoPath.isNotEmpty ? photoPath : oldStop.photoPath,
      signaturePath:
          signaturePath.isNotEmpty ? signaturePath : oldStop.signaturePath,
      note: failOrNote.isNotEmpty ? failOrNote : oldStop.note,
      failReason: '',
      completedAt: DateTime.now(),
    );
    list[idx] = updatedStop;

    // Move finished stops behind active stops while keeping relative order
    final active = list.where((s) => s.isActive).toList();
    final finished = list.where((s) => s.isFinished).toList();

    state = state.copyWith(
      undoStops: List<DeliveryStop>.from(state.stops),
      undoMessage: 'ส่ง "${oldStop.displayTitle}" สำเร็จแล้ว',
      stops: [...active, ...finished],
      clearApproaching: state.approachingStopId == stopId,
    );

    _recomputeFallbackSummary();
    await _repo.saveActiveStops(state.stops);
    await _repo.upsertCustomerFromStop(updatedStop);
    final customers = await _repo.loadSavedCustomers();
    state = state.copyWith(savedCustomers: customers);

    final next = state.nextPendingStop;
    if (next != null && state.settings.voiceEnabled) {
      await RiderTtsService.announceNextStop(next, 1);
    }
  }

  Future<void> markStatus(
    String stopId,
    StopStatus newStatus, {
    String failReason = '',
  }) async {
    final idx = state.stops.indexWhere((s) => s.id == stopId);
    if (idx == -1) return;

    final list = List<DeliveryStop>.from(state.stops);
    final oldStop = list[idx];
    list[idx] = oldStop.copyWith(
      status: newStatus,
      failReason: newStatus == StopStatus.failed ? failReason : '',
      completedAt: newStatus == StopStatus.pending ? null : DateTime.now(),
      clearCompletedAt: newStatus == StopStatus.pending,
    );

    final active = list.where((s) => s.isActive).toList();
    final finished = list.where((s) => s.isFinished).toList();

    final label = switch (newStatus) {
      StopStatus.pending => 'ย้ายกลับเป็นรอส่ง',
      StopStatus.delivered => 'ส่งสำเร็จ',
      StopStatus.deferred => 'พักไว้/เลื่อนส่ง',
      StopStatus.failed => 'บันทึกส่งไม่สำเร็จ',
    };

    state = state.copyWith(
      undoStops: List<DeliveryStop>.from(state.stops),
      undoMessage: '$label: "${oldStop.displayTitle}"',
      stops: [...active, ...finished],
    );
    _recomputeFallbackSummary();
    await _repo.saveActiveStops(state.stops);
  }

  Future<void> undoLastChange() async {
    final snapshot = state.undoStops;
    if (snapshot == null) return;
    state = state.copyWith(
      stops: snapshot,
      clearUndo: true,
      roadPolyline: const [],
    );
    _recomputeFallbackSummary();
    await _repo.saveActiveStops(snapshot);
  }

  void clearUndoBanner() {
    state = state.copyWith(clearUndo: true);
  }

  Future<DeliveryRound?> finishRound({
    double fuelCost = 0,
    double extraExpense = 0,
    String notes = '',
    String title = '',
  }) async {
    if (state.stops.isEmpty) return null;
    final round = DeliveryRound(
      id: 'rd_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      startedAt: state.roundStartedAt ?? DateTime.now(),
      finishedAt: DateTime.now(),
      stops: List<DeliveryStop>.from(state.stops),
      totalDistanceKm: state.totalDistanceKm,
      fuelCost: fuelCost,
      extraExpense: extraExpense,
      notes: notes,
    );

    await _repo.archiveRound(round);
    final history = await _repo.loadHistoryRounds();
    state = state.copyWith(
      history: history,
      stops: const [],
      roadPolyline: const [],
      totalDistanceKm: 0,
      totalDurationMinutes: 0,
      usedRealRoads: false,
      clearUndo: true,
      clearApproaching: true,
      roundStartedAt: DateTime.now(),
    );
    return round;
  }

  Future<void> updateRoundExpenses({
    required String roundId,
    required double fuelCost,
    required double extraExpense,
    required String notes,
  }) async {
    await _repo.updateRoundExpenses(
      roundId: roundId,
      fuelCost: fuelCost,
      extraExpense: extraExpense,
      notes: notes,
    );
    final history = await _repo.loadHistoryRounds();
    state = state.copyWith(history: history);
  }

  Future<int> reopenUnfinishedFromRound(DeliveryRound round) async {
    final candidates =
        round.stops.where((s) => s.status != StopStatus.delivered).toList();
    if (candidates.isEmpty) return 0;

    final current = List<DeliveryStop>.from(state.stops);
    final now = DateTime.now().microsecondsSinceEpoch;
    for (var i = 0; i < candidates.length; i++) {
      final s = candidates[i];
      current.add(
        s.copyWith(
          id: 're_${now}_$i',
          roundId: 'active',
          status: StopStatus.pending,
          paymentMethod: PaymentMethod.none,
          codCollected: 0,
          failReason: '',
          clearCompletedAt: true,
          clearEta: true,
        ),
      );
    }

    state = state.copyWith(
      stops: current,
      roadPolyline: const [],
    );
    _recomputeFallbackSummary();
    await _repo.saveActiveStops(current);
    return candidates.length;
  }

  Future<void> deleteRound(String roundId) async {
    await _repo.deleteRound(roundId);
    final history = await _repo.loadHistoryRounds();
    state = state.copyWith(history: history);
  }

  Future<void> clearHistory() async {
    await _repo.clearAllHistory();
    state = state.copyWith(history: const []);
  }

  Future<void> deleteSavedCustomer(String phone) async {
    await _repo.deleteSavedCustomer(phone);
    final customers = await _repo.loadSavedCustomers();
    state = state.copyWith(savedCustomers: customers);
  }

  Future<void> updateSettings(RiderSettings nextSettings) async {
    final prevKeepOn = state.settings.keepScreenOn;
    state = state.copyWith(settings: nextSettings);
    await _settingsRepo.save(nextSettings);
    if (prevKeepOn != nextSettings.keepScreenOn) {
      await _applyWakelock(nextSettings.keepScreenOn);
    }
    _recomputeFallbackSummary();
  }

  Future<Map<String, dynamic>> exportBackupJson() {
    return _repo.exportBackupJson(state.settings);
  }

  Future<void> restoreBackupJson(Map<String, dynamic> json) async {
    final restoredSettings = await _repo.restoreBackupJson(json);
    final stops = await _repo.loadActiveStops();
    final history = await _repo.loadHistoryRounds();
    final customers = await _repo.loadSavedCustomers();
    final settings = restoredSettings ?? state.settings;
    await _settingsRepo.save(settings);
    state = state.copyWith(
      stops: stops,
      history: history,
      savedCustomers: customers,
      settings: settings,
      roadPolyline: const [],
    );
    _recomputeFallbackSummary();
  }

  void _recomputeFallbackSummary() {
    final active =
        state.stops.where((s) => s.isActive && s.point != null).toList();
    if (active.isEmpty) {
      state = state.copyWith(totalDistanceKm: 0, totalDurationMinutes: 0);
      return;
    }

    var dist = 0.0;
    var prev = state.currentLocation ?? active.first.point!;
    for (final s in active) {
      dist += RouteOptimizer.haversineKm(prev, s.point!) *
          RouteOptimizer.urbanTortuosityFactor;
      prev = s.point!;
    }
    if (state.settings.returnToDepot && state.settings.depotPoint != null) {
      dist += RouteOptimizer.haversineKm(prev, state.settings.depotPoint!) *
          RouteOptimizer.urbanTortuosityFactor;
    }

    final speed = state.settings.vehicle == 'car' ? 24.0 : 30.0;
    state = state.copyWith(
      totalDistanceKm: dist,
      totalDurationMinutes: math.max(1, (dist / speed * 60).round()),
    );
  }
}
