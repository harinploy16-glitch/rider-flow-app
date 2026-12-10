import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../controllers/rider_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/delivery_stop.dart';
import '../../models/rider_settings.dart';
import '../../services/intake/smart_link_parser.dart';
import '../../services/routing/route_optimizer.dart';
import '../intake/barcode_scanner_screen.dart';
import 'widgets/next_stop_card.dart';
import 'widgets/pod_completion_sheet.dart';
import 'widgets/promptpay_qr_dialog.dart';
import 'widgets/stop_editor_sheet.dart';
import 'widgets/stop_queue_sheet.dart';

class MapCockpitScreen extends ConsumerStatefulWidget {
  const MapCockpitScreen({
    super.key,
    required this.onRequestTabSwitch,
    this.enableMapTiles = true,
  });

  final void Function(int tabIndex) onRequestTabSwitch;
  final bool enableMapTiles;

  @override
  ConsumerState<MapCockpitScreen> createState() => _MapCockpitScreenState();
}

class _MapCockpitScreenState extends ConsumerState<MapCockpitScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _searchCtrl = TextEditingController();
  List<PlaceSearchHit> _searchHits = [];
  bool _searching = false;
  DeliveryStop? _pendingMapPickDraft;
  bool _pendingMapPickIsEditing = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  void _moveMap(LatLng pt, double zoom) {
    try {
      _mapController.move(pt, zoom);
    } catch (_) {}
  }

  void _fitAllPoints(RiderState st) {
    final pts = <LatLng>[
      if (st.currentLocation != null) st.currentLocation!,
      if (st.settings.returnToDepot && st.settings.depotPoint != null)
        st.settings.depotPoint!,
      ...st.stops.where((s) => s.point != null).map((s) => s.point!),
    ];
    if (pts.isEmpty) return;
    if (pts.length == 1) {
      _moveMap(pts.first, 15);
      return;
    }
    try {
      final bounds = LatLngBounds.fromPoints(pts);
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.fromLTRB(48, 120, 48, 300),
        ),
      );
    } catch (_) {}
  }

  Future<void> _pasteClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _toast('ไม่พบข้อความในคลิปบอร์ด — เปิดหน้าเพิ่มจุดให้ครับ');
      await _openStopEditor();
      return;
    }

    final ctrl = ref.read(riderControllerProvider.notifier);
    final blocks = SmartLinkParser.splitMultiCustomerBlocks(text);
    if (blocks.length == 1) {
      final st = ref.read(riderControllerProvider);
      final parsed = await SmartLinkParser.parseAsync(
        blocks.first,
        referencePoint:
            st.currentLocation ?? const LatLng(13.7563, 100.5018),
        customerBook: st.savedCustomers,
      );
      if (!mounted) return;
      final draft = DeliveryStop(
        id: 'st_${DateTime.now().microsecondsSinceEpoch}',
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
      if (draft.point == null) {
        _toast('ไม่พบพิกัดในข้อความ กรุณาแตะเลือกบนแผนที่ครับ');
        await _openStopEditor(initial: draft, isEditing: false);
        return;
      }
      await _handleAddWithDuplicateShield(draft, isEditing: false);
      if (draft.point != null) _moveMap(draft.point!, 15);
      return;
    }

    final res = await ctrl.importRawText(text);
    if (!mounted) return;
    if (res.addedCount > 0 || res.mergedCount > 0) {
      _fitAllPoints(ref.read(riderControllerProvider));
      _toast(
        'เพิ่ม ${res.addedCount} จุด'
        '${res.mergedCount > 0 ? ' • รวมกล่องซ้ำ ${res.mergedCount} รายการ' : ''}'
        '${res.unresolved.isNotEmpty ? ' • ไม่มีพิกัด ${res.unresolved.length}' : ''}',
      );
    } else {
      _toast('ไม่พบพิกัดที่ใช้งานได้ ลองวางในแท็บ "รับงานชุด" ได้ครับ');
    }
  }

  Future<void> _scanFromCockpit() async {
    final scanned = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const BarcodeScannerScreen(
          title: 'สแกนบาร์โค้ดพัสดุ / QR พิกัด',
        ),
      ),
    );
    if (scanned == null || !mounted) return;

    if (scanned.contains('http') || scanned.contains('geo:')) {
      final res = await ref
          .read(riderControllerProvider.notifier)
          .importRawText(scanned);
      if (!mounted) return;
      if (res.addedCount > 0) {
        _fitAllPoints(ref.read(riderControllerProvider));
        _toast('สแกนเพิ่มพิกัดเรียบร้อย');
      }
    } else {
      await _openStopEditor(
        initial: DeliveryStop(
          id: 'st_${DateTime.now().microsecondsSinceEpoch}',
          address: '',
          parcelCode: scanned.trim(),
        ),
      );
    }
  }

  Future<void> _searchPlaces() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) {
      setState(() => _searchHits = []);
      return;
    }
    setState(() => _searching = true);
    final hits = await SmartLinkParser.searchPlaces(q, limit: 6);
    if (!mounted) return;
    setState(() {
      _searching = false;
      _searchHits = hits;
    });
    if (hits.isEmpty) {
      _toast('ไม่พบสถานที่ "$q"');
    }
  }

  Future<void> _onMapTap(LatLng point) async {
    if (_pendingMapPickDraft != null) {
      final draft = _pendingMapPickDraft!.copyWith(
        lat: point.latitude,
        lng: point.longitude,
      );
      final isEdit = _pendingMapPickIsEditing;
      setState(() {
        _pendingMapPickDraft = null;
        _pendingMapPickIsEditing = false;
      });
      await _openStopEditor(initial: draft, isEditing: isEdit);
      return;
    }

    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add_location_alt, color: Colors.blue),
              title: const Text('ปักหมุดเพิ่มจุดส่งตรงนี้'),
              subtitle: Text(
                '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}',
              ),
              onTap: () => Navigator.pop(ctx, 'add_stop'),
            ),
            ListTile(
              leading: const Icon(Icons.home_work_outlined, color: Colors.teal),
              title: const Text('ตั้งเป็นจุดตั้งต้น / ร้าน / จุดกลับบ้าน'),
              onTap: () => Navigator.pop(ctx, 'set_depot'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || action == null) return;
    if (action == 'add_stop') {
      final addr = await SmartLinkParser.reverseGeocode(point);
      if (!mounted) return;
      final stop = DeliveryStop(
        id: 'st_${DateTime.now().microsecondsSinceEpoch}',
        customerName: addr.isNotEmpty ? addr.split(',').first.trim() : '',
        address: addr,
        lat: point.latitude,
        lng: point.longitude,
      );
      await _openStopEditor(initial: stop, isEditing: false);
    } else if (action == 'set_depot') {
      final addr = await SmartLinkParser.reverseGeocode(point);
      final settings = ref.read(riderControllerProvider).settings;
      await ref.read(riderControllerProvider.notifier).updateSettings(
            settings.copyWith(
              depotLat: point.latitude,
              depotLng: point.longitude,
              depotAddress: addr.isNotEmpty ? addr : 'หมุดตั้งต้นที่เลือก',
              returnToDepot: true,
            ),
          );
      _toast('บันทึกจุดตั้งต้น/จุดกลับบ้านแล้ว');
    }
  }

  Future<void> _handleAddWithDuplicateShield(
    DeliveryStop draft, {
    required bool isEditing,
  }) async {
    final st = ref.read(riderControllerProvider);
    final ctrl = ref.read(riderControllerProvider.notifier);

    if (!isEditing) {
      final dup = SmartLinkParser.findDuplicateStop(
        existingStops: st.stops,
        phone: draft.phone,
        point: draft.point,
      );
      if (dup != null) {
        final choice = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('พบจุดส่งที่อาจซ้ำกัน!'),
            content: Text(
              '${dup.reason}\n\nต้องการ "รวมกล่อง/บวก COD" เข้ากับจุดเดิม หรือเพิ่มเป็นจุดแยกใหม่?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'separate'),
                child: const Text('เพิ่มแยกจุด'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, 'merge'),
                child: const Text('รวมกล่องเข้าจุดเดิม'),
              ),
            ],
          ),
        );
        if (choice == null) return;
        if (choice == 'merge') {
          await ctrl.mergeIntoExistingStop(
            targetStopId: dup.existingStop.id,
            incoming: draft,
          );
          return;
        }
      }
    }

    await ctrl.addOrUpdateStop(draft, isEditing: isEditing);
  }

  Future<void> _openStopEditor({
    DeliveryStop? initial,
    bool isEditing = false,
  }) async {
    final st = ref.read(riderControllerProvider);
    final result = await showModalBottomSheet<StopEditorResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => StopEditorSheet(
        initialStop: initial,
        isEditing: isEditing,
        savedCustomers: st.savedCustomers,
        referencePoint:
            st.currentLocation ?? const LatLng(13.7563, 100.5018),
      ),
    );
    if (result == null || !mounted) return;

    if (result.requestMapPick) {
      setState(() {
        _pendingMapPickDraft = result.draftStop;
        _pendingMapPickIsEditing = isEditing;
      });
      _toast('แตะตำแหน่งบนแผนที่เพื่อปักหมุดได้เลยครับ');
      return;
    }

    if (result.deleted && initial != null) {
      await ref.read(riderControllerProvider.notifier).deleteStop(initial.id);
      return;
    }

    if (result.stop != null) {
      await _handleAddWithDuplicateShield(
        result.stop!,
        isEditing: isEditing,
      );
      if (result.stop!.point != null) {
        _moveMap(result.stop!.point!, 14.5);
      }
    }
  }

  Future<void> _navigateSingle(DeliveryStop stop) async {
    final dest = stop.point;
    if (dest == null) {
      _toast('จุดหมายนี้ยังไม่มีพิกัด');
      return;
    }
    final st = ref.read(riderControllerProvider);
    final mode = st.settings.vehicle == 'car' ? 'driving' : 'two-wheeler';
    final originPart = st.currentLocation != null
        ? '&origin=${st.currentLocation!.latitude},${st.currentLocation!.longitude}'
        : '';
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&destination=${dest.latitude},${dest.longitude}'
      '&travelmode=$mode$originPart',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      _toast('ไม่สามารถเปิด Google Maps ได้');
    }
  }

  Future<void> _navigateBatch(int batchIndex) async {
    final st = ref.read(riderControllerProvider);
    final active =
        st.stops.where((s) => s.isActive && s.point != null).toList();
    if (active.isEmpty) return;

    final startIdx = batchIndex * 10;
    if (startIdx >= active.length) return;
    final batch = active.skip(startIdx).take(10).toList();
    final mode = st.settings.vehicle == 'car' ? 'driving' : 'two-wheeler';
    final dest = batch.last.point!;
    final waypoints = batch
        .take(batch.length - 1)
        .map((s) => '${s.lat},${s.lng}')
        .join('|');
    final originPart = st.currentLocation != null
        ? '&origin=${st.currentLocation!.latitude},${st.currentLocation!.longitude}'
        : '';
    final wpPart =
        waypoints.isNotEmpty ? '&waypoints=${Uri.encodeComponent(waypoints)}' : '';

    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1$originPart'
      '&destination=${dest.latitude},${dest.longitude}'
      '$wpPart&travelmode=$mode',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      _toast('ไม่สามารถเปิด Google Maps ได้');
    }
  }

  Future<void> _callPhone(String phone) async {
    final uri = Uri.parse('tel:${Formatters.normalizePhone(phone)}');
    if (!await launchUrl(uri)) {
      _toast('ไม่สามารถโทรออกได้');
    }
  }

  Future<void> _sendPreArrivalMessage(DeliveryStop stop) async {
    final st = ref.read(riderControllerProvider);
    final eta = stop.etaMinutes ?? 10;
    final codPart = stop.codAmount > 0
        ? ' ยอดเก็บปลายทาง ฿${Formatters.money(stop.codAmount)} บาท'
        : '';
    final text = st.settings.preArrivalTemplate
        .replaceAll('{name}', stop.displayTitle)
        .replaceAll('{eta}', '$eta')
        .replaceAll('{cod_text}', codPart);
    await Clipboard.setData(ClipboardData(text: text));
    await Share.share(text);
  }

  Future<void> _openPromptPayForStop(DeliveryStop stop) async {
    final st = ref.read(riderControllerProvider);
    final res = await showDialog<PromptPayQrResult>(
      context: context,
      builder: (_) => PromptPayQrDialog(
        initialPromptPayId: st.settings.promptPayId,
        amount: stop.codAmount,
        customerTitle: stop.displayTitle,
      ),
    );
    if (res == null || !mounted) return;
    if (res.updatedPromptPayId != null) {
      await ref.read(riderControllerProvider.notifier).updateSettings(
            st.settings.copyWith(promptPayId: res.updatedPromptPayId),
          );
    }
    if (res.confirmedPaid) {
      await ref.read(riderControllerProvider.notifier).markDelivered(
            stopId: stop.id,
            paymentMethod: PaymentMethod.transfer,
            codCollected: stop.codAmount,
          );
    }
  }

  Future<void> _openPodCompletion(DeliveryStop stop) async {
    final st = ref.read(riderControllerProvider);
    final res = await showModalBottomSheet<PodCompletionResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PodCompletionSheet(
        stop: stop,
        promptPayId: st.settings.promptPayId,
        requireScanVerify: st.settings.requireScanVerify,
        currentLat: st.currentLocation?.latitude,
        currentLng: st.currentLocation?.longitude,
      ),
    );
    if (res == null || !mounted) return;
    if (res.updatedPromptPayId != null) {
      await ref.read(riderControllerProvider.notifier).updateSettings(
            st.settings.copyWith(promptPayId: res.updatedPromptPayId),
          );
    }
    await ref.read(riderControllerProvider.notifier).markDelivered(
          stopId: stop.id,
          paymentMethod: res.paymentMethod,
          codCollected: res.codCollected,
          photoPath: res.photoPath,
          signaturePath: res.signaturePath,
        );
  }

  Future<void> _openStopMenu(DeliveryStop stop) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  stop.displayTitle,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  [
                    stop.zoneLabel,
                    if (stop.phone.isNotEmpty) stop.phone,
                    if (stop.codAmount > 0)
                      'COD ฿${Formatters.money(stop.codAmount)}',
                  ].join(' • '),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.edit_outlined, color: Colors.amber),
                title: const Text('แก้ไขข้อมูลจุดส่ง / ปักหมุดใหม่'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openStopEditor(initial: stop, isEditing: true);
                },
              ),
              ListTile(
                leading: const Icon(Icons.navigation, color: Colors.blue),
                title: const Text('นำทาง Google Maps'),
                onTap: () {
                  Navigator.pop(ctx);
                  _navigateSingle(stop);
                },
              ),
              if (stop.phone.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.phone, color: Colors.green),
                  title: Text('โทรหาลูกค้า (${stop.phone})'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _callPhone(stop.phone);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.check_circle, color: Colors.green),
                title: const Text('ปิดงานส่งสำเร็จ / ถ่ายรูป POD / ลายเซ็น'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openPodCompletion(stop);
                },
              ),
              ListTile(
                leading: const Icon(Icons.pause_circle, color: Colors.orange),
                title: const Text('พักไว้ / เลื่อนส่ง'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await ref
                      .read(riderControllerProvider.notifier)
                      .markStatus(stop.id, StopStatus.deferred);
                },
              ),
              ListTile(
                leading: const Icon(Icons.cancel, color: Colors.red),
                title: const Text('ส่งไม่สำเร็จ / ติดต่อไม่ได้'),
                onTap: () {
                  Navigator.pop(ctx);
                  _askFailReason(stop);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _askFailReason(DeliveryStop stop) async {
    final reasons = [
      'ติดต่อลูกค้าไม่ได้',
      'ลูกค้าขอเลื่อนนัดวันอื่น',
      'ไม่พบบ้าน / พิกัดคลาดเคลื่อน',
      'ปฏิเสธรับสินค้า / ยกเลิกออเดอร์',
    ];
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('ระบุสาเหตุที่ส่งไม่สำเร็จ'),
        children: reasons
            .map(
              (r) => SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, r),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(r),
                ),
              ),
            )
            .toList(),
      ),
    );
    if (chosen != null && mounted) {
      await ref.read(riderControllerProvider.notifier).markStatus(
            stop.id,
            StopStatus.failed,
            failReason: chosen,
          );
    }
  }

  Future<void> _finishRoundDialog() async {
    final st = ref.read(riderControllerProvider);
    if (st.stops.isEmpty) return;

    final fuelCtrl = TextEditingController();
    final extraCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ปิดรอบวิ่ง & บันทึกบัญชี'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ส่งสำเร็จ ${st.deliveredCount}/${st.stops.length} จุด\n'
                '• เงินสดที่เก็บได้: ฿${Formatters.money(st.collectedCash)}\n'
                '• เงินโอน PromptPay: ฿${Formatters.money(st.collectedTransfer)}',
              ),
              if (st.pendingCount > 0) ...[
                const SizedBox(height: 6),
                Text(
                  '⚠️ ยังมีค้างส่ง ${st.pendingCount} จุด (สามารถดึงไปรอบใหม่ได้ภายหลัง)',
                  style: const TextStyle(color: Colors.orange, fontSize: 12),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: fuelCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'ค่าน้ำมันรอบนี้ (บาท)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: extraCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'ค่าใช้จ่ายอื่น ๆ / ทางด่วน (บาท)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'หมายเหตุรอบวิ่ง',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ยืนยันปิดรอบ'),
          ),
        ],
      ),
    );

    if (ok == true && mounted) {
      final fuel = double.tryParse(fuelCtrl.text.replaceAll(',', '')) ?? 0;
      final extra = double.tryParse(extraCtrl.text.replaceAll(',', '')) ?? 0;
      await ref.read(riderControllerProvider.notifier).finishRound(
            fuelCost: fuel,
            extraExpense: extra,
            notes: notesCtrl.text.trim(),
          );
      widget.onRequestTabSwitch(2);
      _toast('บันทึกรอบวิ่งเข้าบัญชีแล้ว');
    }

    fuelCtrl.dispose();
    extraCtrl.dispose();
    notesCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(riderControllerProvider);
    final ctrl = ref.read(riderControllerProvider.notifier);
    final cs = Theme.of(context).colorScheme;
    final nextStop = st.nextPendingStop;

    // Follow rider GPS automatically when enabled
    ref.listen<LatLng?>(
      riderControllerProvider.select((s) => s.currentLocation),
      (prev, next) {
        if (next != null &&
            ref.read(riderControllerProvider).settings.autoFollowGps) {
          _moveMap(next, 15);
        }
      },
    );

    // Show 5-second Undo SnackBar on status/reorder/delete/merge
    ref.listen<String?>(
      riderControllerProvider.select((s) => s.undoMessage),
      (prev, msg) {
        if (msg == null || !mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 5),
              content: Text(msg),
              action: SnackBarAction(
                label: 'ย้อนกลับ',
                onPressed: () => ctrl.undoLastChange(),
              ),
            ),
          ).closed.then((_) => ctrl.clearUndoBanner());
      },
    );

    final activeList = st.stops.where((s) => s.isActive).toList();
    final nextNumber =
        nextStop != null ? (activeList.indexOf(nextStop) + 1).clamp(1, 999) : 1;
    final liveDistToNext = (st.currentLocation != null && nextStop?.point != null)
        ? RouteOptimizer.haversineKm(st.currentLocation!, nextStop!.point!)
        : nextStop?.legDistanceKm;

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter:
                st.currentLocation ?? const LatLng(13.7563, 100.5018),
            initialZoom: 12.5,
            onTap: (_, pt) => _onMapTap(pt),
          ),
          children: [
            if (widget.enableMapTiles)
              TileLayer(
                urlTemplate: st.settings.mapStyle.urlTemplate,
                userAgentPackageName: 'com.riderflow.app',
                tileProvider: NetworkTileProvider(
                  cachingProvider:
                      BuiltInMapCachingProvider.getOrCreateInstance(
                    maxCacheSize: 256 * 1024 * 1024,
                  ),
                ),
              ),
            if (st.roadPolyline.length >= 2)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: st.roadPolyline,
                    strokeWidth: 5.5,
                    color: AppTheme.brandBlue.withAlpha(220),
                  ),
                ],
              )
            else if (activeList.where((s) => s.point != null).length >= 2)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: [
                      if (st.currentLocation != null) st.currentLocation!,
                      ...activeList
                          .where((s) => s.point != null)
                          .map((s) => s.point!),
                    ],
                    strokeWidth: 3.5,
                    color: Colors.blueGrey.withAlpha(170),
                  ),
                ],
              ),
            MarkerLayer(markers: _buildMarkers(st, nextStop)),
          ],
        ),

        // Top Search + Paste FB + Scan Bar
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_pendingMapPickDraft != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppTheme.brandBlue,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.touch_app, color: Colors.white),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'แตะตำแหน่งบนแผนที่เพื่อเลือกพิกัด',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              setState(() => _pendingMapPickDraft = null),
                          child: const Text(
                            'ยกเลิก',
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                Material(
                  elevation: 5,
                  borderRadius: BorderRadius.circular(16),
                  color: cs.surface,
                  child: Row(
                    children: [
                      const SizedBox(width: 10),
                      const Icon(Icons.search, size: 20),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          textInputAction: TextInputAction.search,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _searchPlaces(),
                          decoration: const InputDecoration(
                            hintText: 'ค้นหาสถานที่ในไทย...',
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                      if (_searchCtrl.text.isNotEmpty)
                        IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _searchHits = []);
                          },
                        ),
                      IconButton(
                        icon: _searching
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.search),
                        onPressed: _searchPlaces,
                      ),
                      IconButton(
                        tooltip: 'สแกนบาร์โค้ด / QR',
                        icon: const Icon(Icons.qr_code_scanner),
                        onPressed: _scanFromCockpit,
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilledButton.tonalIcon(
                          onPressed: _pasteClipboard,
                          icon: const Icon(Icons.content_paste, size: 16),
                          label: const Text('วางแชท'),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_searchHits.isNotEmpty)
                  Card(
                    margin: const EdgeInsets.only(top: 6),
                    elevation: 6,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _searchHits.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final h = _searchHits[i];
                          return ListTile(
                            dense: true,
                            leading: const Icon(Icons.place_outlined),
                            title: Text(h.title,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(h.subtitle,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            onTap: () async {
                              setState(() {
                                _searchHits = [];
                                _searchCtrl.clear();
                              });
                              final stop = DeliveryStop(
                                id: 'st_${DateTime.now().microsecondsSinceEpoch}',
                                customerName: h.title,
                                address: '${h.title} ${h.subtitle}'.trim(),
                                lat: h.point.latitude,
                                lng: h.point.longitude,
                              );
                              await _handleAddWithDuplicateShield(
                                stop,
                                isEditing: false,
                              );
                              _moveMap(h.point, 15);
                            },
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Right-side Map Floating Action Buttons
        Positioned(
          right: 12,
          top: 128,
          child: Column(
            children: [
              FloatingActionButton.small(
                heroTag: 'gps_follow',
                tooltip: st.settings.autoFollowGps
                    ? 'กำลังตาม GPS อัตโนมัติ'
                    : 'จับตำแหน่งปัจจุบัน',
                backgroundColor:
                    st.settings.autoFollowGps ? AppTheme.brandEmerald : null,
                foregroundColor:
                    st.settings.autoFollowGps ? Colors.white : null,
                onPressed: () async {
                  await ctrl.refreshGpsOnce();
                  final loc = ref.read(riderControllerProvider).currentLocation;
                  if (loc != null) _moveMap(loc, 15.5);
                },
                child: const Icon(Icons.my_location),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'fit_all',
                tooltip: 'ดูทั้งหมดในแมพ',
                onPressed: () => _fitAllPoints(st),
                child: const Icon(Icons.zoom_out_map),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'add_manual',
                tooltip: 'เพิ่มจุดส่งเอง',
                onPressed: () => _openStopEditor(),
                child: const Icon(Icons.add_location_alt),
              ),
            ],
          ),
        ),

        // Next Stop Cockpit Card above Queue Drawer
        if (nextStop != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: MediaQuery.of(context).size.height * 0.21,
            child: NextStopCard(
              stop: nextStop,
              stopNumber: nextNumber,
              isApproaching: st.approachingStopId == nextStop.id,
              liveDistanceKm: liveDistToNext,
              onNavigate: () => _navigateSingle(nextStop),
              onCall: nextStop.phone.isNotEmpty
                  ? () => _callPhone(nextStop.phone)
                  : null,
              onPreArrivalMessage: () => _sendPreArrivalMessage(nextStop),
              onPromptPayQr: () => _openPromptPayForStop(nextStop),
              onCompletePod: () => _openPodCompletion(nextStop),
              onOpenMenu: () => _openStopMenu(nextStop),
            ),
          ),

        // Draggable Stop Queue & Load Order Drawer
        StopQueueSheet(
          state: st,
          onOptimize: () async {
            final res = await ctrl.optimizeRoute();
            if (!mounted) return;
            if (res == null) {
              _toast('กรุณาเพิ่มจุดส่งที่มีพิกัดครบก่อนเรียงเส้นทางครับ');
            } else {
              _fitAllPoints(ref.read(riderControllerProvider));
              _toast(
                res.usedRealRoads
                    ? 'เรียงตามถนนจริงแล้ว (${Formatters.distance(res.totalDistanceKm)} • ${Formatters.durationMinutes(res.totalDurationMinutes)})'
                    : 'เรียงเส้นทางออฟไลน์แล้ว (${Formatters.distance(res.totalDistanceKm)})',
              );
            }
          },
          onNavigateBatch: _navigateBatch,
          onFinishRound: _finishRoundDialog,
          onTapStop: (stop) {
            if (stop.point != null) _moveMap(stop.point!, 15.5);
            _openStopMenu(stop);
          },
          onToggleLock: ctrl.toggleLockOrder,
          onReorderActive: ctrl.reorderActiveStops,
        ),

        if (st.busy)
          Container(
            color: Colors.black54,
            child: Center(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text(
                        st.busyMessage,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  List<Marker> _buildMarkers(RiderState st, DeliveryStop? nextStop) {
    final markers = <Marker>[];

    // Depot Marker
    if (st.settings.depotPoint != null) {
      markers.add(
        Marker(
          point: st.settings.depotPoint!,
          width: 38,
          height: 38,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.teal,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
            ),
            child: const Icon(Icons.home_work, color: Colors.white, size: 18),
          ),
        ),
      );
    }

    // Delivery Stop Markers
    var activeOrder = 0;
    for (final stop in st.stops) {
      if (stop.isActive) activeOrder++;
      if (stop.point == null) continue;

      final isNext = nextStop?.id == stop.id;
      final color = switch (stop.status) {
        StopStatus.delivered => Colors.green,
        StopStatus.failed => Colors.red,
        StopStatus.deferred => Colors.orange,
        StopStatus.pending => AppTheme.zoneColor(stop.zoneIndex),
      };

      final label = stop.isActive ? '$activeOrder' : '✓';

      markers.add(
        Marker(
          point: stop.point!,
          width: isNext ? 46 : 36,
          height: isNext ? 46 : 36,
          child: GestureDetector(
            onTap: () => _openStopMenu(stop),
            child: Container(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isNext ? Colors.amber : Colors.white,
                  width: isNext ? 3.5 : 2,
                ),
                boxShadow: const [
                  BoxShadow(color: Colors.black38, blurRadius: 5),
                ],
              ),
              alignment: Alignment.center,
              child: Text(
                label,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: isNext ? 16 : 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Live Rider GPS Arrow
    if (st.currentLocation != null) {
      markers.add(
        Marker(
          point: st.currentLocation!,
          width: 44,
          height: 44,
          child: Transform.rotate(
            angle: st.headingDegrees * math.pi / 180.0,
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.brandEmerald,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: const [
                  BoxShadow(color: Colors.black45, blurRadius: 6),
                ],
              ),
              child: const Icon(
                Icons.navigation,
                color: Colors.white,
                size: 22,
              ),
            ),
          ),
        ),
      );
    }

    return markers;
  }
}
