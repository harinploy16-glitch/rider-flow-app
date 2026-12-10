import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/delivery_stop.dart';
import '../../../services/media/pod_media_service.dart';
import '../../intake/barcode_scanner_screen.dart';
import 'promptpay_qr_dialog.dart';

class PodCompletionResult {
  const PodCompletionResult({
    required this.paymentMethod,
    required this.codCollected,
    required this.photoPath,
    required this.signaturePath,
    this.updatedPromptPayId,
  });

  final PaymentMethod paymentMethod;
  final double codCollected;
  final String photoPath;
  final String signaturePath;
  final String? updatedPromptPayId;
}

class PodCompletionSheet extends StatefulWidget {
  const PodCompletionSheet({
    super.key,
    required this.stop,
    required this.promptPayId,
    required this.requireScanVerify,
    this.currentLat,
    this.currentLng,
  });

  final DeliveryStop stop;
  final String promptPayId;
  final bool requireScanVerify;
  final double? currentLat;
  final double? currentLng;

  @override
  State<PodCompletionSheet> createState() => _PodCompletionSheetState();
}

class _PodCompletionSheetState extends State<PodCompletionSheet> {
  late PaymentMethod _paymentMethod;
  late final TextEditingController _codCtrl;
  String _photoPath = '';
  String? _updatedPromptPayId;
  bool _parcelVerified = false;
  bool _saving = false;
  final List<List<Offset>> _strokes = [];
  Size _sigCanvasSize = const Size(340, 140);

  @override
  void initState() {
    super.initState();
    _photoPath = widget.stop.photoPath;
    _paymentMethod = widget.stop.codAmount > 0
        ? (widget.stop.paymentMethod == PaymentMethod.none
            ? PaymentMethod.cash
            : widget.stop.paymentMethod)
        : PaymentMethod.none;
    _codCtrl = TextEditingController(
      text: widget.stop.codAmount > 0
          ? widget.stop.codAmount.toStringAsFixed(0)
          : '0',
    );
    _parcelVerified = widget.stop.parcelCode.isEmpty || !widget.requireScanVerify;
  }

  @override
  void dispose() {
    _codCtrl.dispose();
    super.dispose();
  }

  Future<void> _takeWatermarkedPhoto() async {
    final picker = ImagePicker();
    final xfile = await picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
      maxWidth: 1600,
    );
    if (xfile == null || !mounted) return;

    setState(() => _saving = true);
    final cod = double.tryParse(_codCtrl.text.replaceAll(',', '')) ?? 0;
    final watermarked = await PodMediaService.saveWatermarkedPhoto(
      sourcePath: xfile.path,
      stopId: widget.stop.id,
      customerLabel: widget.stop.displayTitle,
      lat: widget.currentLat ?? widget.stop.lat,
      lng: widget.currentLng ?? widget.stop.lng,
      codCollected: cod,
    );
    if (!mounted) return;
    setState(() {
      _photoPath = watermarked;
      _saving = false;
    });
  }

  Future<void> _openPromptPayQr() async {
    final cod = double.tryParse(_codCtrl.text.replaceAll(',', '')) ??
        widget.stop.codAmount;
    final res = await showDialog<PromptPayQrResult>(
      context: context,
      builder: (_) => PromptPayQrDialog(
        initialPromptPayId: _updatedPromptPayId ?? widget.promptPayId,
        amount: cod,
        customerTitle: widget.stop.displayTitle,
      ),
    );
    if (res == null || !mounted) return;
    if (res.updatedPromptPayId != null) {
      _updatedPromptPayId = res.updatedPromptPayId;
    }
    if (res.confirmedPaid) {
      setState(() => _paymentMethod = PaymentMethod.transfer);
    }
  }

  Future<void> _scanToVerifyParcel() async {
    final scanned = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => BarcodeScannerScreen(
          title: 'สแกนทวนรหัสพัสดุ (${widget.stop.parcelCode})',
        ),
      ),
    );
    if (scanned == null || !mounted) return;
    final expected = widget.stop.parcelCode.trim().toUpperCase();
    final actual = scanned.trim().toUpperCase();
    if (expected.isNotEmpty && !actual.contains(expected) && actual != expected) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red,
          content: Text('รหัสไม่ตรง! สแกนได้ "$actual" (ของจุดนี้คือ "$expected")'),
        ),
      );
      return;
    }
    setState(() => _parcelVerified = true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('ยืนยันรหัสพัสดุถูกต้อง!')),
    );
  }

  Future<void> _confirmComplete() async {
    if (!_parcelVerified) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรุณาสแกนยืนยันรหัสพัสดุก่อนส่งมอบ')),
      );
      return;
    }
    setState(() => _saving = true);

    final sigPath = await PodMediaService.saveSignatureStrokes(
      strokes: _strokes,
      canvasSize: _sigCanvasSize,
      stopId: widget.stop.id,
    );

    final cod = double.tryParse(_codCtrl.text.replaceAll(',', '')) ?? 0;
    if (!mounted) return;
    Navigator.pop(
      context,
      PodCompletionResult(
        paymentMethod: cod > 0 ? _paymentMethod : PaymentMethod.none,
        codCollected: cod,
        photoPath: _photoPath,
        signaturePath: sigPath ?? widget.stop.signaturePath,
        updatedPromptPayId: _updatedPromptPayId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasCod = widget.stop.codAmount > 0;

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
              'ปิดงานส่ง: ${widget.stop.displayTitle}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            if (widget.stop.parcelCode.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Chip(
                    avatar: Icon(
                      _parcelVerified ? Icons.verified : Icons.qr_code_2,
                      size: 16,
                      color: _parcelVerified ? Colors.green : null,
                    ),
                    label: Text(
                      'พัสดุ ${widget.stop.parcelCode} (${widget.stop.parcelCount} ชิ้น)',
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _scanToVerifyParcel,
                    icon: const Icon(Icons.qr_code_scanner, size: 16),
                    label: Text(_parcelVerified ? 'ตรวจแล้ว' : 'สแกนทวนกล่อง'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            if (hasCod) ...[
              Text(
                'การเก็บเงินปลายทาง (ยอดบิล ฿${Formatters.moneyDecimal(widget.stop.codAmount)})',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              SegmentedButton<PaymentMethod>(
                segments: const [
                  ButtonSegment(
                    value: PaymentMethod.cash,
                    label: Text('เงินสด'),
                    icon: Icon(Icons.payments_outlined, size: 18),
                  ),
                  ButtonSegment(
                    value: PaymentMethod.transfer,
                    label: Text('โอน / PromptPay'),
                    icon: Icon(Icons.qr_code_2, size: 18),
                  ),
                ],
                selected: {_paymentMethod},
                onSelectionChanged: (s) =>
                    setState(() => _paymentMethod = s.first),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _codCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'ยอดเงินที่เก็บได้จริง (บาท)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _openPromptPayQr,
                    icon: const Icon(Icons.qr_code),
                    label: const Text('เปิด QR รับโอน'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            const Text(
              'หลักฐานการส่ง (ถ่ายรูปประทับเวลา + GPS)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _saving ? null : _takeWatermarkedPhoto,
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: Text(
                      _photoPath.isEmpty
                          ? 'ถ่ายรูปส่งของ (ติดลายน้ำ GPS)'
                          : 'ถ่ายรูปใหม่',
                    ),
                  ),
                ),
                if (_photoPath.isNotEmpty && File(_photoPath).existsSync()) ...[
                  const SizedBox(width: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(_photoPath),
                      width: 60,
                      height: 60,
                      fit: BoxFit.cover,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text(
                  'ลายเซ็นผู้รับ (ไม่บังคับ)',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (_strokes.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() => _strokes.clear()),
                    child: const Text('ล้างลายเซ็น'),
                  ),
              ],
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                _sigCanvasSize = Size(constraints.maxWidth, 130);
                return Container(
                  height: 130,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.black26),
                  ),
                  child: GestureDetector(
                    onPanStart: (d) {
                      setState(() {
                        _strokes.add([d.localPosition]);
                      });
                    },
                    onPanUpdate: (d) {
                      if (_strokes.isEmpty) return;
                      setState(() {
                        _strokes.last.add(d.localPosition);
                      });
                    },
                    child: CustomPaint(
                      painter: _SignaturePainter(_strokes),
                      child: _strokes.isEmpty
                          ? const Center(
                              child: Text(
                                'ให้ลูกค้าเซ็นชื่อตรงนี้',
                                style: TextStyle(color: Colors.black38),
                              ),
                            )
                          : null,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _confirmComplete,
              icon: const Icon(Icons.check_circle),
              label: Text(
                _saving ? 'กำลังบันทึกหลักฐาน...' : 'ยืนยันส่งมอบสำเร็จ',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignaturePainter extends CustomPainter {
  _SignaturePainter(this.strokes);

  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF0D1B2A)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in strokes) {
      if (stroke.length < 2) continue;
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (var i = 1; i < stroke.length; i++) {
        path.lineTo(stroke[i].dx, stroke[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}
