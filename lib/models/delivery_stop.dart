import 'dart:convert';
import 'package:latlong2/latlong.dart';

enum StopStatus { pending, delivered, deferred, failed }

enum StopPriority { urgent, morning, normal, last }

enum PaymentMethod { none, cash, transfer }

class DeliveryStop {
  DeliveryStop({
    required this.id,
    this.roundId = 'active',
    this.sortOrder = 0,
    required this.address,
    this.customerName = '',
    this.phone = '',
    this.note = '',
    this.lat,
    this.lng,
    this.parcelCode = '',
    this.parcelCount = 1,
    this.parcelTags = const [],
    this.codAmount = 0,
    this.paymentMethod = PaymentMethod.none,
    this.codCollected = 0,
    this.priority = StopPriority.normal,
    this.status = StopStatus.pending,
    this.failReason = '',
    this.photoPath = '',
    this.signaturePath = '',
    this.etaMinutes,
    this.legDistanceKm,
    this.zoneIndex = 0,
    this.lockedOrder = false,
    this.completedAt,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  final String roundId;
  final int sortOrder;
  final String customerName;
  final String phone;
  final String address;
  final String note;
  final double? lat;
  final double? lng;
  final String parcelCode;
  final int parcelCount;
  final List<String> parcelTags;
  final double codAmount;
  final PaymentMethod paymentMethod;
  final double codCollected;
  final StopPriority priority;
  final StopStatus status;
  final String failReason;
  final String photoPath;
  final String signaturePath;
  final int? etaMinutes;
  final double? legDistanceKm;
  final int zoneIndex;
  final bool lockedOrder;
  final DateTime? completedAt;
  final DateTime createdAt;

  LatLng? get point =>
      (lat == null || lng == null) ? null : LatLng(lat!, lng!);

  bool get isFinished =>
      status == StopStatus.delivered || status == StopStatus.failed;

  bool get isActive =>
      status == StopStatus.pending || status == StopStatus.deferred;

  String get displayTitle {
    if (customerName.trim().isNotEmpty) return customerName.trim();
    if (address.trim().isNotEmpty) return address.trim();
    if (point != null) {
      return 'พิกัด ${lat!.toStringAsFixed(4)}, ${lng!.toStringAsFixed(4)}';
    }
    return 'จุดส่งใหม่';
  }

  String get zoneLabel {
    const letters = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'];
    return 'โซน ${letters[zoneIndex.abs() % letters.length]}';
  }

  DeliveryStop copyWith({
    String? id,
    String? roundId,
    int? sortOrder,
    String? customerName,
    String? phone,
    String? address,
    String? note,
    double? lat,
    double? lng,
    bool clearCoords = false,
    String? parcelCode,
    int? parcelCount,
    List<String>? parcelTags,
    double? codAmount,
    PaymentMethod? paymentMethod,
    double? codCollected,
    StopPriority? priority,
    StopStatus? status,
    String? failReason,
    String? photoPath,
    String? signaturePath,
    int? etaMinutes,
    bool clearEta = false,
    double? legDistanceKm,
    int? zoneIndex,
    bool? lockedOrder,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    DateTime? createdAt,
  }) {
    return DeliveryStop(
      id: id ?? this.id,
      roundId: roundId ?? this.roundId,
      sortOrder: sortOrder ?? this.sortOrder,
      customerName: customerName ?? this.customerName,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      note: note ?? this.note,
      lat: clearCoords ? null : (lat ?? this.lat),
      lng: clearCoords ? null : (lng ?? this.lng),
      parcelCode: parcelCode ?? this.parcelCode,
      parcelCount: parcelCount ?? this.parcelCount,
      parcelTags: parcelTags ?? this.parcelTags,
      codAmount: codAmount ?? this.codAmount,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      codCollected: codCollected ?? this.codCollected,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      failReason: failReason ?? this.failReason,
      photoPath: photoPath ?? this.photoPath,
      signaturePath: signaturePath ?? this.signaturePath,
      etaMinutes: clearEta ? null : (etaMinutes ?? this.etaMinutes),
      legDistanceKm: clearEta ? null : (legDistanceKm ?? this.legDistanceKm),
      zoneIndex: zoneIndex ?? this.zoneIndex,
      lockedOrder: lockedOrder ?? this.lockedOrder,
      completedAt:
          clearCompletedAt ? null : (completedAt ?? this.completedAt),
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toDbMap() => {
        'id': id,
        'round_id': roundId,
        'sort_order': sortOrder,
        'customer_name': customerName,
        'phone': phone,
        'address': address,
        'note': note,
        'lat': lat,
        'lng': lng,
        'parcel_code': parcelCode,
        'parcel_count': parcelCount,
        'parcel_tags': jsonEncode(parcelTags),
        'cod_amount': codAmount,
        'payment_method': paymentMethod.name,
        'cod_collected': codCollected,
        'priority': priority.name,
        'status': status.name,
        'fail_reason': failReason,
        'photo_path': photoPath,
        'signature_path': signaturePath,
        'eta_minutes': etaMinutes,
        'leg_distance_km': legDistanceKm,
        'zone_index': zoneIndex,
        'locked_order': lockedOrder ? 1 : 0,
        'completed_at': completedAt?.millisecondsSinceEpoch,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory DeliveryStop.fromDbMap(Map<String, Object?> map) {
    List<String> tags = const [];
    final rawTags = map['parcel_tags'] as String?;
    if (rawTags != null && rawTags.isNotEmpty) {
      try {
        tags = (jsonDecode(rawTags) as List).map((e) => e.toString()).toList();
      } catch (_) {}
    }
    return DeliveryStop(
      id: map['id'] as String,
      roundId: map['round_id'] as String? ?? 'active',
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      customerName: map['customer_name'] as String? ?? '',
      phone: map['phone'] as String? ?? '',
      address: map['address'] as String? ?? '',
      note: map['note'] as String? ?? '',
      lat: (map['lat'] as num?)?.toDouble(),
      lng: (map['lng'] as num?)?.toDouble(),
      parcelCode: map['parcel_code'] as String? ?? '',
      parcelCount: (map['parcel_count'] as num?)?.toInt() ?? 1,
      parcelTags: tags,
      codAmount: (map['cod_amount'] as num?)?.toDouble() ?? 0,
      paymentMethod: PaymentMethod.values.firstWhere(
        (m) => m.name == map['payment_method'],
        orElse: () => PaymentMethod.none,
      ),
      codCollected: (map['cod_collected'] as num?)?.toDouble() ?? 0,
      priority: StopPriority.values.firstWhere(
        (p) => p.name == map['priority'],
        orElse: () => StopPriority.normal,
      ),
      status: StopStatus.values.firstWhere(
        (s) => s.name == map['status'],
        orElse: () => StopStatus.pending,
      ),
      failReason: map['fail_reason'] as String? ?? '',
      photoPath: map['photo_path'] as String? ?? '',
      signaturePath: map['signature_path'] as String? ?? '',
      etaMinutes: (map['eta_minutes'] as num?)?.toInt(),
      legDistanceKm: (map['leg_distance_km'] as num?)?.toDouble(),
      zoneIndex: (map['zone_index'] as num?)?.toInt() ?? 0,
      lockedOrder: (map['locked_order'] as num?)?.toInt() == 1,
      completedAt: map['completed_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(
              (map['completed_at'] as num).toInt(),
            )
          : null,
      createdAt: map['created_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(
              (map['created_at'] as num).toInt(),
            )
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'roundId': roundId,
        'sortOrder': sortOrder,
        'customerName': customerName,
        'phone': phone,
        'address': address,
        'note': note,
        'lat': lat,
        'lng': lng,
        'parcelCode': parcelCode,
        'parcelCount': parcelCount,
        'parcelTags': parcelTags,
        'codAmount': codAmount,
        'paymentMethod': paymentMethod.name,
        'codCollected': codCollected,
        'priority': priority.name,
        'status': status.name,
        'failReason': failReason,
        'photoPath': photoPath,
        'signaturePath': signaturePath,
        'etaMinutes': etaMinutes,
        'legDistanceKm': legDistanceKm,
        'zoneIndex': zoneIndex,
        'lockedOrder': lockedOrder,
        'completedAt': completedAt?.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
      };

  factory DeliveryStop.fromJson(Map<String, dynamic> json) => DeliveryStop(
        id: json['id'] as String,
        roundId: json['roundId'] as String? ?? 'active',
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
        customerName: json['customerName'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
        address: json['address'] as String? ?? '',
        note: json['note'] as String? ?? '',
        lat: (json['lat'] as num?)?.toDouble(),
        lng: (json['lng'] as num?)?.toDouble(),
        parcelCode: json['parcelCode'] as String? ?? '',
        parcelCount: (json['parcelCount'] as num?)?.toInt() ?? 1,
        parcelTags: (json['parcelTags'] as List? ?? [])
            .map((e) => e.toString())
            .toList(),
        codAmount: (json['codAmount'] as num?)?.toDouble() ?? 0,
        paymentMethod: PaymentMethod.values.firstWhere(
          (m) => m.name == json['paymentMethod'],
          orElse: () => PaymentMethod.none,
        ),
        codCollected: (json['codCollected'] as num?)?.toDouble() ?? 0,
        priority: StopPriority.values.firstWhere(
          (p) => p.name == json['priority'],
          orElse: () => StopPriority.normal,
        ),
        status: StopStatus.values.firstWhere(
          (s) => s.name == json['status'],
          orElse: () => StopStatus.pending,
        ),
        failReason: json['failReason'] as String? ?? '',
        photoPath: json['photoPath'] as String? ?? '',
        signaturePath: json['signaturePath'] as String? ?? '',
        etaMinutes: (json['etaMinutes'] as num?)?.toInt(),
        legDistanceKm: (json['legDistanceKm'] as num?)?.toDouble(),
        zoneIndex: (json['zoneIndex'] as num?)?.toInt() ?? 0,
        lockedOrder: json['lockedOrder'] == true,
        completedAt: json['completedAt'] != null
            ? DateTime.tryParse(json['completedAt'] as String)
            : null,
        createdAt: json['createdAt'] != null
            ? DateTime.tryParse(json['createdAt'] as String)
            : null,
      );
}
