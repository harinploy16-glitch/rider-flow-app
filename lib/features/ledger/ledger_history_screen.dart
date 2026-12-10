import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../controllers/rider_providers.dart';
import '../../core/utils/formatters.dart';
import '../../models/delivery_round.dart';
import '../../models/delivery_stop.dart';
import '../../services/intake/csv_service.dart';

class LedgerHistoryScreen extends ConsumerWidget {
  const LedgerHistoryScreen({
    super.key,
    required this.onReopenSwitchToMap,
  });

  final VoidCallback onReopenSwitchToMap;

  String _buildLineSummary(DeliveryRound round) {
    final lines = <String>[
      '📦 สรุปรอบวิ่ง RiderFlow (${Formatters.thaiDateTime(round.finishedAt)})',
      '✅ ส่งสำเร็จ: ${round.deliveredCount}/${round.totalCount} จุด (${round.totalParcels} ชิ้น)',
      if (round.failedCount > 0) '❌ ไม่สำเร็จ: ${round.failedCount} จุด',
      if (round.deferredCount > 0) '⏸️ เลื่อนส่ง: ${round.deferredCount} จุด',
      '💵 เก็บเงินสด: ฿${Formatters.money(round.cashCollected)}',
      '📱 โอน/PromptPay: ฿${Formatters.money(round.transferCollected)}',
      '💰 รวม COD ทั้งหมด: ฿${Formatters.money(round.totalCodCollected)}',
      if (round.totalExpenses > 0) ...[
        '⛽ ค่าน้ำมัน/ค่าใช้จ่าย: -฿${Formatters.money(round.totalExpenses)}',
        '🧾 เงินสดสุทธิในมือ: ฿${Formatters.money(round.netCashOnHand)}',
      ],
      if (round.totalDistanceKm > 0)
        '🛣️ ระยะทาง: ${Formatters.distance(round.totalDistanceKm)}',
      '--- รายละเอียดจุดส่ง ---',
    ];
    for (var i = 0; i < round.stops.length; i++) {
      final s = round.stops[i];
      final icon = switch (s.status) {
        StopStatus.delivered => '✅',
        StopStatus.failed => '❌',
        StopStatus.deferred => '⏸️',
        StopStatus.pending => '🔵',
      };
      final pay = s.status == StopStatus.delivered && s.codAmount > 0
          ? ' (${s.paymentMethod == PaymentMethod.transfer ? "โอน" : "สด"} ฿${Formatters.money(s.codCollected > 0 ? s.codCollected : s.codAmount)})'
          : '';
      lines.add('${i + 1}. $icon ${s.displayTitle}$pay');
    }
    return lines.join('\n');
  }

  Future<void> _exportCsv(BuildContext context, DeliveryRound round) async {
    try {
      final csv = CsvService.exportRoundToCsv(round);
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, 'riderflow_${round.id}.csv'));
      await file.writeAsString(csv, flush: true);
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'รายงานรอบวิ่ง RiderFlow (${Formatters.thaiDateTime(round.finishedAt)})',
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ส่งออกไฟล์ CSV ไม่สำเร็จ')),
        );
      }
    }
  }

  Future<void> _editExpenses(
    BuildContext context,
    WidgetRef ref,
    DeliveryRound round,
  ) async {
    final fuelCtrl = TextEditingController(
      text: round.fuelCost > 0 ? round.fuelCost.toStringAsFixed(0) : '',
    );
    final extraCtrl = TextEditingController(
      text: round.extraExpense > 0 ? round.extraExpense.toStringAsFixed(0) : '',
    );
    final notesCtrl = TextEditingController(text: round.notes);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('แก้ไขค่าใช้จ่ายรอบวิ่ง'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: fuelCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'ค่าน้ำมัน (บาท)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: extraCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'ค่าใช้จ่ายอื่น (บาท)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(
                labelText: 'หมายเหตุ',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );

    if (ok == true) {
      await ref.read(riderControllerProvider.notifier).updateRoundExpenses(
            roundId: round.id,
            fuelCost: double.tryParse(fuelCtrl.text) ?? 0,
            extraExpense: double.tryParse(extraCtrl.text) ?? 0,
            notes: notesCtrl.text.trim(),
          );
    }
    fuelCtrl.dispose();
    extraCtrl.dispose();
    notesCtrl.dispose();
  }

  void _viewEvidence(BuildContext context, DeliveryStop stop) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('หลักฐานส่ง: ${stop.displayTitle}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (stop.photoPath.isNotEmpty && File(stop.photoPath).existsSync()) ...[
                const Text('ภาพถ่าย (พร้อมลายน้ำเวลา/GPS)',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(File(stop.photoPath)),
                ),
                const SizedBox(height: 12),
              ],
              if (stop.signaturePath.isNotEmpty &&
                  File(stop.signaturePath).existsSync()) ...[
                const Text('ลายเซ็นผู้รับ',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: Colors.black26),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Image.file(File(stop.signaturePath)),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (stop.photoPath.isNotEmpty && File(stop.photoPath).existsSync())
            TextButton.icon(
              onPressed: () async {
                await Share.shareXFiles(
                  [XFile(stop.photoPath)],
                  text: 'หลักฐานการจัดส่ง ${stop.displayTitle}',
                );
              },
              icon: const Icon(Icons.share),
              label: const Text('ส่งรูปหลักฐาน'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ปิด'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(riderControllerProvider.select((s) => s.history));
    final ctrl = ref.read(riderControllerProvider.notifier);

    final grandCash = history.fold<double>(0, (s, r) => s + r.cashCollected);
    final grandTransfer =
        history.fold<double>(0, (s, r) => s + r.transferCollected);
    final grandExpense = history.fold<double>(0, (s, r) => s + r.totalExpenses);
    final grandDelivered = history.fold<int>(0, (s, r) => s + r.deliveredCount);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'บัญชี & ประวัติรอบวิ่ง',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          if (history.isNotEmpty)
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('ล้างประวัติทั้งหมด?'),
                    content: const Text(
                        'ข้อมูลรอบวิ่งและบัญชีทั้งหมดจะถูกลบออกจากเครื่อง'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('ยกเลิก'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('ล้างทั้งหมด'),
                      ),
                    ],
                  ),
                );
                if (ok == true) await ctrl.clearHistory();
              },
              child: const Text('ล้างประวัติ'),
            ),
        ],
      ),
      body: history.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.account_balance_wallet_outlined,
                        size: 56, color: Colors.grey),
                    SizedBox(height: 12),
                    Text(
                      'ยังไม่มีประวัติรอบวิ่ง',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'เมื่อกด "ปิดรอบวิ่ง" ในหน้าแผนที่ ระบบจะแยกรายรับเงินสด โอน และค่าใช้จ่ายไว้ที่นี่',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'สรุปสะสม ${history.length} รอบ (ส่งสำเร็จ $grandDelivered จุด)',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _MetricTile(
                                label: 'เงินสดรวม',
                                value: '฿${Formatters.money(grandCash)}',
                                color: Colors.green,
                              ),
                            ),
                            Expanded(
                              child: _MetricTile(
                                label: 'โอน PromptPay',
                                value: '฿${Formatters.money(grandTransfer)}',
                                color: Colors.blue,
                              ),
                            ),
                            Expanded(
                              child: _MetricTile(
                                label: 'ค่าใช้จ่าย',
                                value: '฿${Formatters.money(grandExpense)}',
                                color: Colors.orange,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                for (final round in history)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ExpansionTile(
                      title: Text(
                        Formatters.thaiDateTime(round.finishedAt),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        'สำเร็จ ${round.deliveredCount}/${round.totalCount} • สด ฿${Formatters.money(round.cashCollected)} | โอน ฿${Formatters.money(round.transferCollected)}'
                        '${round.totalExpenses > 0 ? ' | จ่าย ฿${Formatters.money(round.totalExpenses)}' : ''}',
                      ),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      final txt = _buildLineSummary(round);
                                      Clipboard.setData(ClipboardData(text: txt));
                                      Share.share(txt);
                                    },
                                    icon: const Icon(Icons.share, size: 16),
                                    label: const Text('แชร์สรุป'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => _exportCsv(context, round),
                                    icon: const Icon(Icons.table_view, size: 16),
                                    label: const Text('ส่งออก CSV'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        _editExpenses(context, ref, round),
                                    icon: const Icon(Icons.local_gas_station,
                                        size: 16),
                                    label: const Text('ค่าน้ำมัน'),
                                  ),
                                  if (round.stops
                                      .any((s) => s.status != StopStatus.delivered))
                                    FilledButton.tonalIcon(
                                      onPressed: () async {
                                        final n = await ctrl
                                            .reopenUnfinishedFromRound(round);
                                        if (n > 0) onReopenSwitchToMap();
                                      },
                                      icon: const Icon(Icons.replay, size: 16),
                                      label: const Text('ดึงค้างส่งไปรอบใหม่'),
                                    ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline,
                                        color: Colors.red),
                                    onPressed: () => ctrl.deleteRound(round.id),
                                  ),
                                ],
                              ),
                              const Divider(),
                              for (var i = 0; i < round.stops.length; i++)
                                ListTile(
                                  dense: true,
                                  leading: Icon(
                                    switch (round.stops[i].status) {
                                      StopStatus.delivered => Icons.check_circle,
                                      StopStatus.failed => Icons.cancel,
                                      StopStatus.deferred => Icons.pause_circle,
                                      StopStatus.pending =>
                                        Icons.radio_button_unchecked,
                                    },
                                    color: switch (round.stops[i].status) {
                                      StopStatus.delivered => Colors.green,
                                      StopStatus.failed => Colors.red,
                                      StopStatus.deferred => Colors.orange,
                                      StopStatus.pending => Colors.blueGrey,
                                    },
                                  ),
                                  title: Text(
                                      '${i + 1}. ${round.stops[i].displayTitle}'),
                                  subtitle: Text(
                                    [
                                      if (round.stops[i].codAmount > 0)
                                        '${round.stops[i].paymentMethod == PaymentMethod.transfer ? "โอน" : "สด"} ฿${Formatters.money(round.stops[i].codCollected > 0 ? round.stops[i].codCollected : round.stops[i].codAmount)}',
                                      if (round.stops[i].failReason.isNotEmpty)
                                        round.stops[i].failReason,
                                    ].join(' • '),
                                  ),
                                  trailing: (round.stops[i].photoPath.isNotEmpty ||
                                          round.stops[i].signaturePath.isNotEmpty)
                                      ? IconButton(
                                          icon: const Icon(
                                              Icons.photo_library_outlined),
                                          onPressed: () => _viewEvidence(
                                              context, round.stops[i]),
                                        )
                                      : null,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: color,
          ),
        ),
      ],
    );
  }
}
