import 'delivery_stop.dart';

class DeliveryRound {
  DeliveryRound({
    required this.id,
    this.title = '',
    required this.startedAt,
    required this.finishedAt,
    required this.stops,
    this.totalDistanceKm = 0,
    this.fuelCost = 0,
    this.extraExpense = 0,
    this.notes = '',
  });

  final String id;
  final String title;
  final DateTime startedAt;
  final DateTime finishedAt;
  final List<DeliveryStop> stops;
  final double totalDistanceKm;
  final double fuelCost;
  final double extraExpense;
  final String notes;

  int get totalCount => stops.length;

  int get totalParcels =>
      stops.fold<int>(0, (sum, s) => sum + s.parcelCount);

  int get deliveredCount =>
      stops.where((s) => s.status == StopStatus.delivered).length;

  int get failedCount =>
      stops.where((s) => s.status == StopStatus.failed).length;

  int get deferredCount =>
      stops.where((s) => s.status == StopStatus.deferred).length;

  double get cashCollected => stops
      .where((s) =>
          s.status == StopStatus.delivered &&
          (s.paymentMethod == PaymentMethod.cash ||
              (s.paymentMethod == PaymentMethod.none && s.codAmount > 0)))
      .fold(0.0, (sum, s) => sum + (s.codCollected > 0 ? s.codCollected : s.codAmount));

  double get transferCollected => stops
      .where((s) =>
          s.status == StopStatus.delivered &&
          s.paymentMethod == PaymentMethod.transfer)
      .fold(0.0, (sum, s) => sum + (s.codCollected > 0 ? s.codCollected : s.codAmount));

  double get totalCodCollected => cashCollected + transferCollected;

  double get totalExpenses => fuelCost + extraExpense;

  double get netCashOnHand => cashCollected - totalExpenses;

  DeliveryRound copyWith({
    String? title,
    double? totalDistanceKm,
    double? fuelCost,
    double? extraExpense,
    String? notes,
    List<DeliveryStop>? stops,
  }) {
    return DeliveryRound(
      id: id,
      title: title ?? this.title,
      startedAt: startedAt,
      finishedAt: finishedAt,
      totalDistanceKm: totalDistanceKm ?? this.totalDistanceKm,
      fuelCost: fuelCost ?? this.fuelCost,
      extraExpense: extraExpense ?? this.extraExpense,
      notes: notes ?? this.notes,
      stops: stops ?? this.stops,
    );
  }

  Map<String, Object?> toDbMap() => {
        'id': id,
        'title': title,
        'started_at': startedAt.millisecondsSinceEpoch,
        'finished_at': finishedAt.millisecondsSinceEpoch,
        'total_distance_km': totalDistanceKm,
        'fuel_cost': fuelCost,
        'extra_expense': extraExpense,
        'notes': notes,
      };

  factory DeliveryRound.fromDbMap(
    Map<String, Object?> map, {
    required List<DeliveryStop> stops,
  }) {
    return DeliveryRound(
      id: map['id'] as String,
      title: map['title'] as String? ?? '',
      startedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['started_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
      finishedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['finished_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
      totalDistanceKm: (map['total_distance_km'] as num?)?.toDouble() ?? 0,
      fuelCost: (map['fuel_cost'] as num?)?.toDouble() ?? 0,
      extraExpense: (map['extra_expense'] as num?)?.toDouble() ?? 0,
      notes: map['notes'] as String? ?? '',
      stops: stops,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'startedAt': startedAt.toIso8601String(),
        'finishedAt': finishedAt.toIso8601String(),
        'totalDistanceKm': totalDistanceKm,
        'fuelCost': fuelCost,
        'extraExpense': extraExpense,
        'notes': notes,
        'stops': stops.map((s) => s.toJson()).toList(),
      };

  factory DeliveryRound.fromJson(Map<String, dynamic> json) => DeliveryRound(
        id: json['id'] as String,
        title: json['title'] as String? ?? '',
        startedAt: DateTime.tryParse(json['startedAt'] as String? ?? '') ??
            DateTime.now(),
        finishedAt: DateTime.tryParse(json['finishedAt'] as String? ?? '') ??
            DateTime.now(),
        totalDistanceKm: (json['totalDistanceKm'] as num?)?.toDouble() ?? 0,
        fuelCost: (json['fuelCost'] as num?)?.toDouble() ?? 0,
        extraExpense: (json['extraExpense'] as num?)?.toDouble() ?? 0,
        notes: json['notes'] as String? ?? '',
        stops: (json['stops'] as List? ?? [])
            .map((e) => DeliveryStop.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}
