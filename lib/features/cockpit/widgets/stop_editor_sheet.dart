import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/delivery_stop.dart';
import '../../../models/saved_customer.dart';
import '../../../services/intake/smart_link_parser.dart';
import '../../intake/barcode_scanner_screen.dart';

class StopEditorResult {
  const StopEditorResult({
    this.stop,
    this.deleted = false,
    this.requestMapPick = false,
    this.draftStop,
  });

  final DeliveryStop? stop;
  final bool deleted;
  final bool requestMapPick;
  final DeliveryStop? draftStop;
}

class StopEditorSheet extends StatefulWidget {
  const StopEditorSheet({
    super.key,
    this.initialStop,
    this.isEditing = false,
    this.savedCustomers = const [],
    this.referencePoint = const LatLng(13.7563, 100.5018),
  });

  final DeliveryStop? initialStop;
  final bool isEditing;
  final List<SavedCustomer> savedCustomers;
  final LatLng referencePoint;

  @override
  State<StopEditorSheet> createState() => _StopEditorSheetState();
}

class _StopEditorSheetState extends State<StopEditorSheet> {
  late final TextEditingController _rawCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _codCtrl;
  late final TextEditingController _parcelCodeCtrl;
  late final TextEditingController _noteCtrl;

  double? _lat;
  double? _lng;
  int _parcelCount = 1;
  List<String> _parcelTags = [];
  StopPriority _priority = StopPriority.normal;
  StopStatus _status = StopStatus.pending;
  bool _parsing = false;
  SavedCustomer? _matchedCustomer;

  @override
  void initState() {
    super.initState();
    final s = widget.initialStop;
    _rawCtrl = TextEditingController();
    _nameCtrl = TextEditingController(text: s?.customerName ?? '');
    _phoneCtrl = TextEditingController(text: s?.phone ?? '');
    _addressCtrl = TextEditingController(text: s?.address ?? '');
    _codCtrl = TextEditingController(
      text: (s != null && s.codAmount > 0) ? s.codAmount.toStringAsFixed(0) : '',
    );
    _parcelCodeCtrl = TextEditingController(text: s?.parcelCode ?? '');
    _noteCtrl = TextEditingController(text: s?.note ?? '');
    _lat = s?.lat;
    _lng = s?.lng;
    _parcelCount = s?.parcelCount ?? 1;
    _parcelTags = List<String>.from(s?.parcelTags ?? const []);
    _priority = s?.priority ?? StopPriority.normal;
    _status = s?.status ?? StopStatus.pending;

    _phoneCtrl.addListener(_checkCustomerMatch);
    _checkCustomerMatch();
  }

  @override
  void dispose() {
    _phoneCtrl.removeListener(_checkCustomerMatch);
    _rawCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _codCtrl.dispose();
    _parcelCodeCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _checkCustomerMatch() {
    final norm = Formatters.normalizePhone(_phoneCtrl.text);
    if (norm.length < 9) {
      if (_matchedCustomer != null) setState(() => _matchedCustomer = null);
      return;
    }
    final found = widget.savedCustomers.where((c) => c.phone == norm).firstOrNull;
    if (found != _matchedCustomer) {
      setState(() => _matchedCustomer = found);
    }
  }

  void _applySavedCustomer(SavedCustomer c) {
    setState(() {
      if (_nameCtrl.text.trim().isEmpty && c.customerName.isNotEmpty) {
        _nameCtrl.text = c.customerName;
      }
      if (_addressCtrl.text.trim().isEmpty && c.address.isNotEmpty) {
        _addressCtrl.text = c.address;
      }
      if (_noteCtrl.text.trim().isEmpty && c.defaultNote.isNotEmpty) {
        _noteCtrl.text = c.defaultNote;
      }
      if (c.point != null) {
        _lat = c.lat;
        _lng = c.lng;
      }
    });
  }

  Future<void> _parseQuickText() async {
    final raw = _rawCtrl.text.trim();
    if (raw.isEmpty) return;
    setState(() => _parsing = true);
    final res = await SmartLinkParser.parseAsync(
      raw,
      referencePoint: widget.referencePoint,
      customerBook: widget.savedCustomers,
    );
    if (!mounted) return;
    setState(() {
      _parsing = false;
      if (res.point != null) {
        _lat = res.point!.latitude;
        _lng = res.point!.longitude;
      }
      if (res.name.isNotEmpty && _nameCtrl.text.trim().isEmpty) {
        _nameCtrl.text = res.name;
      }
      if (res.address.isNotEmpty && _addressCtrl.text.trim().isEmpty) {
        _addressCtrl.text = res.address;
      }
      if (res.phone.isNotEmpty && _phoneCtrl.text.trim().isEmpty) {
        _phoneCtrl.text = res.phone;
      }
      if (res.codAmount > 0) {
        _codCtrl.text = res.codAmount.toStringAsFixed(0);
      }
      if (res.parcelCode.isNotEmpty) {
        _parcelCodeCtrl.text = res.parcelCode;
      }
      if (res.parcelCount > 1) {
        _parcelCount = res.parcelCount;
      }
      if (res.parcelTags.isNotEmpty) {
        _parcelTags = {..._parcelTags, ...res.parcelTags}.toList();
      }
      if (res.priority != StopPriority.normal) {
        _priority = res.priority;
      }
      if (res.note.isNotEmpty && _noteCtrl.text.trim().isEmpty) {
        _noteCtrl.text = res.note;
      }
    });
  }

  Future<void> _scanParcelCode() async {
    final scanned = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const BarcodeScannerScreen(
          title: 'สแกนรหัสพัสดุ / QR พิกัด',
        ),
      ),
    );
    if (scanned == null || !mounted) return;
    if (scanned.contains('http') || scanned.contains('geo:')) {
      _rawCtrl.text = scanned;
      await _parseQuickText();
    } else {
      setState(() => _parcelCodeCtrl.text = scanned.trim());
    }
  }

  DeliveryStop _buildDraft() {
    final cod = double.tryParse(_codCtrl.text.replaceAll(',', '').trim()) ?? 0;
    final base = widget.initialStop;
    return DeliveryStop(
      id: base?.id ?? 'st_${DateTime.now().microsecondsSinceEpoch}',
      roundId: base?.roundId ?? 'active',
      sortOrder: base?.sortOrder ?? 0,
      customerName: _nameCtrl.text.trim(),
      phone: Formatters.normalizePhone(_phoneCtrl.text.trim()),
      address: _addressCtrl.text.trim(),
      note: _noteCtrl.text.trim(),
      lat: _lat,
      lng: _lng,
      parcelCode: _parcelCodeCtrl.text.trim(),
      parcelCount: _parcelCount,
      parcelTags: _parcelTags,
      codAmount: cod,
      paymentMethod: base?.paymentMethod ?? PaymentMethod.none,
      codCollected: base?.codCollected ?? 0,
      priority: _priority,
      status: _status,
      failReason: base?.failReason ?? '',
      photoPath: base?.photoPath ?? '',
      signaturePath: base?.signaturePath ?? '',
      etaMinutes: base?.etaMinutes,
      legDistanceKm: base?.legDistanceKm,
      zoneIndex: base?.zoneIndex ?? 0,
      lockedOrder: base?.lockedOrder ?? false,
      completedAt: base?.completedAt,
      createdAt: base?.createdAt,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 18,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.isEditing ? 'แก้ไขข้อมูลจุดส่ง' : 'เพิ่มจุดส่งใหม่',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _rawCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'วางลิงก์แผนที่ / Plus Code / ข้อความแชท FB-LINE',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _parsing ? null : _parseQuickText,
                  child: _parsing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('แกะข้อมูล'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อลูกค้า / ร้าน',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'เบอร์โทร',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            if (_matchedCustomer != null) ...[
              const SizedBox(height: 8),
              ActionChip(
                avatar: const Icon(Icons.person_pin_circle, size: 18),
                label: Text(
                  'ลูกค้าประจำ (${_matchedCustomer!.deliveryCount} ครั้ง) — แตะใช้พิกัดและโน้ตเดิม',
                ),
                onPressed: () => _applySavedCustomer(_matchedCustomer!),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _addressCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'ที่อยู่ / จุดสังเกต',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _codCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'ยอด COD (บาท)',
                      prefixText: '฿',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _parcelCodeCtrl,
                    decoration: InputDecoration(
                      labelText: 'เลขพัสดุ',
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.qr_code_scanner, size: 20),
                        onPressed: _scanParcelCode,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Text('จำนวนชิ้น:', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                IconButton.outlined(
                  visualDensity: VisualDensity.compact,
                  onPressed: _parcelCount > 1
                      ? () => setState(() => _parcelCount--)
                      : null,
                  icon: const Icon(Icons.remove, size: 18),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    '$_parcelCount',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton.outlined(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _parcelCount++),
                  icon: const Icon(Icons.add, size: 18),
                ),
                const Spacer(),
                Text(
                  _lat != null && _lng != null
                      ? 'พิกัด: ${_lat!.toStringAsFixed(4)}, ${_lng!.toStringAsFixed(4)}'
                      : 'ยังไม่มีพิกัด',
                  style: TextStyle(
                    fontSize: 12,
                    color: _lat != null ? Colors.green : Colors.red,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(
                  context,
                  StopEditorResult(
                    requestMapPick: true,
                    draftStop: _buildDraft(),
                  ),
                );
              },
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('แตะเลือกพิกัดบนแผนที่'),
            ),
            const SizedBox(height: 10),
            const Text(
              'แท็กสินค้า',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: ['แช่เย็น', 'แตกง่าย', 'อาหาร'].map((tag) {
                final selected = _parcelTags.contains(tag);
                return FilterChip(
                  label: Text(tag),
                  selected: selected,
                  onSelected: (v) {
                    setState(() {
                      if (v) {
                        _parcelTags.add(tag);
                      } else {
                        _parcelTags.remove(tag);
                      }
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            const Text(
              'ลำดับความสำคัญ (สำหรับจัดเรียงเส้นทาง)',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 6),
            SegmentedButton<StopPriority>(
              segments: const [
                ButtonSegment(value: StopPriority.urgent, label: Text('ด่วน')),
                ButtonSegment(value: StopPriority.morning, label: Text('ก่อนเที่ยง')),
                ButtonSegment(value: StopPriority.normal, label: Text('ปกติ')),
                ButtonSegment(value: StopPriority.last, label: Text('ท้ายสุด')),
              ],
              selected: {_priority},
              onSelectionChanged: (v) => setState(() => _priority = v.first),
            ),
            if (widget.isEditing) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: StopStatus.values.map((s) {
                  final label = switch (s) {
                    StopStatus.pending => 'รอส่ง',
                    StopStatus.delivered => 'ส่งแล้ว',
                    StopStatus.deferred => 'พักไว้',
                    StopStatus.failed => 'ไม่สำเร็จ',
                  };
                  return ChoiceChip(
                    label: Text(label),
                    selected: _status == s,
                    onSelected: (_) => setState(() => _status = s),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'หมายเหตุ (เช่น ฝากป้อมยาม, รหัสผ่านประตู)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (widget.isEditing) ...[
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                    onPressed: () =>
                        Navigator.pop(context, const StopEditorResult(deleted: true)),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('ลบ'),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(
                        context,
                        StopEditorResult(stop: _buildDraft()),
                      );
                    },
                    icon: const Icon(Icons.save),
                    label: const Text('บันทึกจุดส่ง'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
