import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../controllers/rider_providers.dart';
import '../../core/utils/formatters.dart';
import '../../models/delivery_stop.dart';
import '../../models/saved_customer.dart';
import '../../services/intake/csv_service.dart';
import '../../services/intake/smart_link_parser.dart';
import 'barcode_scanner_screen.dart';

class BatchIntakeScreen extends ConsumerStatefulWidget {
  const BatchIntakeScreen({
    super.key,
    required this.onDoneSwitchToMap,
  });

  final VoidCallback onDoneSwitchToMap;

  @override
  ConsumerState<BatchIntakeScreen> createState() => _BatchIntakeScreenState();
}

class _BatchIntakeScreenState extends ConsumerState<BatchIntakeScreen> {
  final TextEditingController _bulkCtrl = TextEditingController();
  final TextEditingController _csvCtrl = TextEditingController();
  final TextEditingController _custSearchCtrl = TextEditingController();
  List<ParsedPinResult> _preview = [];
  bool _analyzing = false;

  @override
  void dispose() {
    _bulkCtrl.dispose();
    _csvCtrl.dispose();
    _custSearchCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pasteToBulk() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _toast('ไม่พบข้อความในคลิปบอร์ด');
      return;
    }
    _bulkCtrl.text = text;
    await _previewBulk();
  }

  Future<void> _previewBulk() async {
    final raw = _bulkCtrl.text.trim();
    if (raw.isEmpty) return;
    final st = ref.read(riderControllerProvider);
    final blocks = SmartLinkParser.splitMultiCustomerBlocks(raw);
    setState(() => _analyzing = true);

    final results = <ParsedPinResult>[];
    final refPt = st.currentLocation ?? const LatLng(13.7563, 100.5018);
    for (final b in blocks) {
      results.add(
        await SmartLinkParser.parseAsync(
          b,
          referencePoint: refPt,
          customerBook: st.savedCustomers,
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      _analyzing = false;
      _preview = results;
    });
  }

  Future<void> _commitBulk() async {
    final res = await ref
        .read(riderControllerProvider.notifier)
        .importRawText(_bulkCtrl.text.trim());
    if (!mounted) return;
    _bulkCtrl.clear();
    setState(() => _preview = []);
    _toast(
      'นำเข้า ${res.addedCount} จุด'
      '${res.mergedCount > 0 ? ' • รวมซ้ำ ${res.mergedCount} รายการ' : ''}'
      '${res.unresolved.isNotEmpty ? ' • ข้าม ${res.unresolved.length} จุด (ไม่มีพิกัด)' : ''}',
    );
    if (res.addedCount > 0 || res.mergedCount > 0) {
      widget.onDoneSwitchToMap();
    }
  }

  Future<void> _importCsvText() async {
    final stops = CsvService.parseStopsFromCsv(_csvCtrl.text);
    if (stops.isEmpty) {
      _toast('ไม่พบแถวข้อมูล CSV ที่ถูกต้อง');
      return;
    }
    await ref.read(riderControllerProvider.notifier).addMultipleStops(stops);
    _csvCtrl.clear();
    _toast('นำเข้าจาก CSV แล้ว ${stops.length} จุด');
    widget.onDoneSwitchToMap();
  }

  Future<void> _scanParcelBatch() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const BarcodeScannerScreen(
          title: 'สแกนบาร์โค้ดขึ้นรถ / QR',
        ),
      ),
    );
    if (code == null || !mounted) return;
    if (code.contains('http') || code.contains('geo:')) {
      final res =
          await ref.read(riderControllerProvider.notifier).importRawText(code);
      if (!mounted) return;
      _toast('เพิ่มจุดจาก QR สำเร็จ ${res.addedCount} จุด');
      return;
    }

    await ref.read(riderControllerProvider.notifier).addMultipleStops([
      DeliveryStop(
        id: 'scan_${DateTime.now().microsecondsSinceEpoch}',
        customerName: 'พัสดุ $code',
        address: 'รอปักหมุด ($code)',
        parcelCode: code,
      ),
    ]);
    _toast('เพิ่มพัสดุ $code แล้ว — ไปที่แท็บแผนที่เพื่อระบุพิกัดหรือผูกกับลูกค้า');
  }

  Future<void> _addFromSavedCustomer(SavedCustomer c) async {
    await ref.read(riderControllerProvider.notifier).addOrUpdateStop(
          DeliveryStop(
            id: 'cust_${DateTime.now().microsecondsSinceEpoch}',
            customerName: c.customerName,
            phone: c.phone,
            address: c.address,
            note: c.defaultNote,
            lat: c.lat,
            lng: c.lng,
          ),
          isEditing: false,
        );
    _toast('เพิ่ม "${c.customerName}" เข้ารอบวันนี้แล้ว');
  }

  @override
  Widget build(BuildContext context) {
    final customers = ref.watch(
      riderControllerProvider.select((s) => s.savedCustomers),
    );
    final query = _custSearchCtrl.text.trim().toLowerCase();
    final filteredCustomers = query.isEmpty
        ? customers
        : customers
            .where(
              (c) =>
                  c.customerName.toLowerCase().contains(query) ||
                  c.phone.contains(query) ||
                  c.address.toLowerCase().contains(query),
            )
            .toList();

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'รับงานชุด & ลูกค้าประจำ',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          actions: [
            IconButton(
              tooltip: 'สแกนบาร์โค้ด / QR',
              onPressed: _scanParcelBatch,
              icon: const Icon(Icons.qr_code_scanner),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'วางแชทหลายคน'),
              Tab(text: 'สมุดลูกค้าประจำ'),
              Tab(text: 'นำเข้า CSV'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // Tab 1: Multi-customer bulk chat paste
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                const Text(
                  'วางข้อความแชทลูกค้าหลายรายพร้อมกัน (รองรับทั้งแบบเว้นบรรทัด, ใส่เลขข้อ 1. 2., ลิงก์ FB/LINE, Plus Codes, เบอร์โทร และ COD)',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _bulkCtrl,
                  maxLines: 7,
                  decoration: const InputDecoration(
                    hintText:
                        'ตัวอย่าง:\n1. คุณสมชาย 081-234-5678\nCOD 350 บาท ด่วน\nhttps://maps.app.goo.gl/...\n\n2. คุณนุ่น 089-999-8888\nQ242+JQ กรุงเทพ',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pasteToBulk,
                        icon: const Icon(Icons.content_paste),
                        label: const Text('วางจากคลิปบอร์ด'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _analyzing ? null : _previewBulk,
                        icon: _analyzing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.preview),
                        label: const Text('ตรวจตัวอย่าง'),
                      ),
                    ),
                  ],
                ),
                if (_preview.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(
                        'พบ ${_preview.length} รายการ (มีพิกัด ${_preview.where((p) => p.point != null).length})',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const Spacer(),
                      FilledButton.icon(
                        onPressed: _commitBulk,
                        icon: const Icon(Icons.playlist_add_check),
                        label: const Text('นำเข้าทั้งหมด'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < _preview.length; i++)
                    Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: _preview[i].point != null
                              ? Colors.green.withAlpha(35)
                              : Colors.red.withAlpha(35),
                          child: Icon(
                            _preview[i].point != null
                                ? Icons.location_on
                                : Icons.location_off,
                            color: _preview[i].point != null
                                ? Colors.green
                                : Colors.red,
                          ),
                        ),
                        title: Text(
                          '${i + 1}. ${_preview[i].name.isNotEmpty ? _preview[i].name : "ไม่ระบุชื่อ"}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            if (_preview[i].phone.isNotEmpty) _preview[i].phone,
                            if (_preview[i].codAmount > 0)
                              'COD ฿${Formatters.money(_preview[i].codAmount)}',
                            if (_preview[i].parcelCount > 1)
                              '${_preview[i].parcelCount} ชิ้น',
                            if (_preview[i].matchedFromCustomerBook)
                              'ดึงจากสมุดลูกค้าประจำ',
                            if (_preview[i].point == null) '⚠️ ไม่พบพิกัด',
                          ].join(' • '),
                        ),
                      ),
                    ),
                ],
              ],
            ),

            // Tab 2: Saved Customer Book
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    controller: _custSearchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'ค้นหาชื่อ เบอร์โทร หรือที่อยู่ลูกค้าประจำ...',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                Expanded(
                  child: filteredCustomers.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'เมื่อคุณส่งสำเร็จ ระบบจะบันทึกลูกค้าที่มีเบอร์โทรและพิกัดไว้ที่นี่อัตโนมัติ',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey),
                            ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: filteredCustomers.length,
                          itemBuilder: (_, i) {
                            final c = filteredCustomers[i];
                            return ListTile(
                              leading: const CircleAvatar(
                                child: Icon(Icons.person),
                              ),
                              title: Text(
                                '${c.customerName.isNotEmpty ? c.customerName : c.phone} (${c.deliveryCount} ครั้ง)',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                '${c.phone}${c.address.isNotEmpty ? " • ${c.address}" : ""}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: FilledButton.tonal(
                                onPressed: () => _addFromSavedCustomer(c),
                                child: const Text('+ เพิ่มวันนี้'),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),

            // Tab 3: CSV Import
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                const Text(
                  'วางข้อมูลจาก Excel/Google Sheets รูปแบบ CSV\nหัวตาราง: ชื่อ,เบอร์,ที่อยู่,lat,lng,cod,หมายเหตุ,รหัสพัสดุ',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _csvCtrl,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    hintText:
                        'ชื่อ,เบอร์,ที่อยู่,lat,lng,cod,หมายเหตุ\nสมชาย,0812345678,สุขุมวิท 50,13.7055,100.5998,350,ฝากป้อมยาม',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _importCsvText,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('นำเข้าจุดส่งจาก CSV'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
