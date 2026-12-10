import 'package:latlong2/latlong.dart';

class SavedCustomer {
  SavedCustomer({
    required this.phone,
    required this.customerName,
    required this.address,
    this.lat,
    this.lng,
    this.defaultNote = '',
    this.deliveryCount = 1,
    DateTime? lastDeliveredAt,
  }) : lastDeliveredAt = lastDeliveredAt ?? DateTime.now();

  final String phone;
  final String customerName;
  final String address;
  final double? lat;
  final double? lng;
  final String defaultNote;
  final int deliveryCount;
  final DateTime lastDeliveredAt;

  LatLng? get point =>
      (lat == null || lng == null) ? null : LatLng(lat!, lng!);

  Map<String, Object?> toDbMap() => {
        'phone': phone,
        'customer_name': customerName,
        'address': address,
        'lat': lat,
        'lng': lng,
        'default_note': defaultNote,
        'delivery_count': deliveryCount,
        'last_delivered_at': lastDeliveredAt.millisecondsSinceEpoch,
      };

  factory SavedCustomer.fromDbMap(Map<String, Object?> map) => SavedCustomer(
        phone: map['phone'] as String,
        customerName: map['customer_name'] as String? ?? '',
        address: map['address'] as String? ?? '',
        lat: (map['lat'] as num?)?.toDouble(),
        lng: (map['lng'] as num?)?.toDouble(),
        defaultNote: map['default_note'] as String? ?? '',
        deliveryCount: (map['delivery_count'] as num?)?.toInt() ?? 1,
        lastDeliveredAt: DateTime.fromMillisecondsSinceEpoch(
          (map['last_delivered_at'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
        ),
      );

  Map<String, dynamic> toJson() => {
        'phone': phone,
        'customerName': customerName,
        'address': address,
        'lat': lat,
        'lng': lng,
        'defaultNote': defaultNote,
        'deliveryCount': deliveryCount,
        'lastDeliveredAt': lastDeliveredAt.toIso8601String(),
      };

  factory SavedCustomer.fromJson(Map<String, dynamic> json) => SavedCustomer(
        phone: json['phone'] as String,
        customerName: json['customerName'] as String? ?? '',
        address: json['address'] as String? ?? '',
        lat: (json['lat'] as num?)?.toDouble(),
        lng: (json['lng'] as num?)?.toDouble(),
        defaultNote: json['defaultNote'] as String? ?? '',
        deliveryCount: (json['deliveryCount'] as num?)?.toInt() ?? 1,
        lastDeliveredAt:
            DateTime.tryParse(json['lastDeliveredAt'] as String? ?? '') ??
                DateTime.now(),
      );
}
