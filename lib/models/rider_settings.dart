import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

enum MapStyleOption {
  osmStandard,
  cartoVoyager,
  cartoDark,
}

extension MapStyleOptionX on MapStyleOption {
  String get label => switch (this) {
        MapStyleOption.osmStandard => 'OpenStreetMap มาตรฐาน',
        MapStyleOption.cartoVoyager => 'Carto ถนนชัด (อ่านซอยง่าย)',
        MapStyleOption.cartoDark => 'Carto กลางคืน (ถนอมสายตา)',
      };

  String get urlTemplate => switch (this) {
        MapStyleOption.osmStandard =>
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        MapStyleOption.cartoVoyager =>
          'https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png',
        MapStyleOption.cartoDark =>
          'https://basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png',
      };
}

class RiderSettings {
  const RiderSettings({
    this.riderName = '',
    this.promptPayId = '',
    this.vehicle = 'motorcycle',
    this.returnToDepot = false,
    this.depotLat,
    this.depotLng,
    this.depotAddress = '',
    this.themeMode = ThemeMode.system,
    this.highContrastDaylight = false,
    this.voiceEnabled = true,
    this.keepScreenOn = true,
    this.autoFollowGps = true,
    this.requireScanVerify = false,
    this.mapStyle = MapStyleOption.cartoVoyager,
    this.preArrivalTemplate =
        'สวัสดีครับ ไรเดอร์กำลังนำพัสดุไปส่งให้คุณ {name} อีกประมาณ {eta} นาทีถึงครับ{cod_text}',
  });

  final String riderName;
  final String promptPayId;
  final String vehicle;
  final bool returnToDepot;
  final double? depotLat;
  final double? depotLng;
  final String depotAddress;
  final ThemeMode themeMode;
  final bool highContrastDaylight;
  final bool voiceEnabled;
  final bool keepScreenOn;
  final bool autoFollowGps;
  final bool requireScanVerify;
  final MapStyleOption mapStyle;
  final String preArrivalTemplate;

  LatLng? get depotPoint =>
      (depotLat == null || depotLng == null) ? null : LatLng(depotLat!, depotLng!);

  RiderSettings copyWith({
    String? riderName,
    String? promptPayId,
    String? vehicle,
    bool? returnToDepot,
    double? depotLat,
    double? depotLng,
    bool clearDepot = false,
    String? depotAddress,
    ThemeMode? themeMode,
    bool? highContrastDaylight,
    bool? voiceEnabled,
    bool? keepScreenOn,
    bool? autoFollowGps,
    bool? requireScanVerify,
    MapStyleOption? mapStyle,
    String? preArrivalTemplate,
  }) {
    return RiderSettings(
      riderName: riderName ?? this.riderName,
      promptPayId: promptPayId ?? this.promptPayId,
      vehicle: vehicle ?? this.vehicle,
      returnToDepot: returnToDepot ?? this.returnToDepot,
      depotLat: clearDepot ? null : (depotLat ?? this.depotLat),
      depotLng: clearDepot ? null : (depotLng ?? this.depotLng),
      depotAddress: clearDepot ? '' : (depotAddress ?? this.depotAddress),
      themeMode: themeMode ?? this.themeMode,
      highContrastDaylight: highContrastDaylight ?? this.highContrastDaylight,
      voiceEnabled: voiceEnabled ?? this.voiceEnabled,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      autoFollowGps: autoFollowGps ?? this.autoFollowGps,
      requireScanVerify: requireScanVerify ?? this.requireScanVerify,
      mapStyle: mapStyle ?? this.mapStyle,
      preArrivalTemplate: preArrivalTemplate ?? this.preArrivalTemplate,
    );
  }

  Map<String, dynamic> toJson() => {
        'riderName': riderName,
        'promptPayId': promptPayId,
        'vehicle': vehicle,
        'returnToDepot': returnToDepot,
        'depotLat': depotLat,
        'depotLng': depotLng,
        'depotAddress': depotAddress,
        'themeMode': themeMode.name,
        'highContrastDaylight': highContrastDaylight,
        'voiceEnabled': voiceEnabled,
        'keepScreenOn': keepScreenOn,
        'autoFollowGps': autoFollowGps,
        'requireScanVerify': requireScanVerify,
        'mapStyle': mapStyle.name,
        'preArrivalTemplate': preArrivalTemplate,
      };

  factory RiderSettings.fromJson(Map<String, dynamic> json) {
    return RiderSettings(
      riderName: json['riderName'] as String? ?? '',
      promptPayId: json['promptPayId'] as String? ?? '',
      vehicle: json['vehicle'] as String? ?? 'motorcycle',
      returnToDepot: json['returnToDepot'] == true,
      depotLat: (json['depotLat'] as num?)?.toDouble(),
      depotLng: (json['depotLng'] as num?)?.toDouble(),
      depotAddress: json['depotAddress'] as String? ?? '',
      themeMode: ThemeMode.values.firstWhere(
        (m) => m.name == json['themeMode'],
        orElse: () => ThemeMode.system,
      ),
      highContrastDaylight: json['highContrastDaylight'] == true,
      voiceEnabled: json['voiceEnabled'] ?? true,
      keepScreenOn: json['keepScreenOn'] ?? true,
      autoFollowGps: json['autoFollowGps'] ?? true,
      requireScanVerify: json['requireScanVerify'] == true,
      mapStyle: MapStyleOption.values.firstWhere(
        (m) => m.name == json['mapStyle'],
        orElse: () => MapStyleOption.cartoVoyager,
      ),
      preArrivalTemplate: json['preArrivalTemplate'] as String? ??
          'สวัสดีครับ ไรเดอร์กำลังนำพัสดุไปส่งให้คุณ {name} อีกประมาณ {eta} นาทีถึงครับ{cod_text}',
    );
  }
}
