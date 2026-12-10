import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/utils/formatters.dart';
import '../../../services/payment/promptpay_qr_service.dart';

class PromptPayQrResult {
  const PromptPayQrResult({
    required this.confirmedPaid,
    this.updatedPromptPayId,
  });

  final bool confirmedPaid;
  final String? updatedPromptPayId;
}

class PromptPayQrDialog extends StatefulWidget {
  const PromptPayQrDialog({
    super.key,
    required this.initialPromptPayId,
    required this.amount,
    required this.customerTitle,
  });

  final String initialPromptPayId;
  final double amount;
  final String customerTitle;

  @override
  State<PromptPayQrDialog> createState() => _PromptPayQrDialogState();
}

class _PromptPayQrDialogState extends State<PromptPayQrDialog> {
  late final TextEditingController _idCtrl;
  String _currentId = '';

  @override
  void initState() {
    super.initState();
    _currentId = widget.initialPromptPayId.trim();
    _idCtrl = TextEditingController(text: _currentId);
  }

  @override
  void dispose() {
    _idCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final payload = PromptPayQrService.buildPayload(
      target: _currentId,
      amount: widget.amount > 0 ? widget.amount : null,
    );

    return AlertDialog(
      title: const Text(
        'รับโอน PromptPay QR',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.customerTitle,
              style: const TextStyle(fontWeight: FontWeight.w600),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.amber.withAlpha(55),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                widget.amount > 0
                    ? 'ยอดชำระ ฿${Formatters.moneyDecimal(widget.amount)}'
                    : 'QR พร้อมเพย์ (ผู้โอนระบุยอดเอง)',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (payload != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.black12),
                ),
                child: QrImageView(
                  data: payload,
                  version: QrVersions.auto,
                  size: 210,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'พร้อมเพย์: $_currentId',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ] else ...[
              const Text(
                'กรุณากรอกเบอร์พร้อมเพย์ 10 หลัก หรือเลขบัตร/ร้านค้า 13 หลัก เพื่อสร้าง QR รับเงิน:',
                style: TextStyle(fontSize: 13),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _idCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'เบอร์พร้อมเพย์ / เลขบัตร 13 หลัก',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () {
                  setState(() => _currentId = _idCtrl.text.trim());
                },
                child: const Text('สร้าง QR Code'),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(
            context,
            PromptPayQrResult(
              confirmedPaid: false,
              updatedPromptPayId:
                  _currentId != widget.initialPromptPayId ? _currentId : null,
            ),
          ),
          child: const Text('ปิด'),
        ),
        if (payload != null)
          FilledButton.icon(
            onPressed: () => Navigator.pop(
              context,
              PromptPayQrResult(
                confirmedPaid: true,
                updatedPromptPayId:
                    _currentId != widget.initialPromptPayId ? _currentId : null,
              ),
            ),
            icon: const Icon(Icons.check_circle),
            label: const Text('ได้รับยอดโอนแล้ว'),
          ),
      ],
    );
  }
}
