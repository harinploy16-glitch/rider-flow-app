import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../controllers/rider_providers.dart';
import '../../models/rider_settings.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _promptPayCtrl = TextEditingController();
  final TextEditingController _templateCtrl = TextEditingController();
  bool _syncedControllers = false;

  @override
  void dispose() {
    _promptPayCtrl.dispose();
    _templateCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _exportJsonBackup() async {
    try {
      final data =
          await ref.read(riderControllerProvider.notifier).exportBackupJson();
      final jsonStr = const JsonEncoder.withIndent('  ').convert(data);
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, 'riderflow_backup.json'));
      await file.writeAsString(jsonStr, flush: true);
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'สำรองข้อมูล RiderFlow ส่งไว',
      );
    } catch (_) {
      _toast('สำรองข้อมูลไม่สำเร็จ');
    }
  }

  Future<void> _restoreFromClipboardJson() async {
    final ctrl = TextEditingController();
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (clip?.text != null) ctrl.text = clip!.text!;
    if (!mounted) {
      ctrl.dispose();
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('กู้คืนข้อมูลจาก JSON Backup'),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: 'วางเนื้อหาไฟล์ riderflow_backup.json ที่นี่',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('กู้คืนข้อมูล'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        final decoded = jsonDecode(ctrl.text.trim()) as Map<String, dynamic>;
        await ref
            .read(riderControllerProvider.notifier)
            .restoreBackupJson(decoded);
        _toast('กู้คืนข้อมูลทั้งหมดเรียบร้อยแล้ว');
      } catch (_) {
        _toast('รูปแบบ JSON ไม่ถูกต้อง');
      }
    }
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(
      riderControllerProvider.select((s) => s.settings),
    );
    final ctrl = ref.read(riderControllerProvider.notifier);

    if (!_syncedControllers) {
      _promptPayCtrl.text = settings.promptPayId;
      _templateCtrl.text = settings.preArrivalTemplate;
      _syncedControllers = true;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'ตั้งค่า RiderFlow',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const _SectionHeader('การรับเงินพร้อมเพย์ (PromptPay QR หน้าบ้าน)'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _promptPayCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'เบอร์พร้อมเพย์ / เลขบัตร 13 หลัก',
                      hintText: 'เช่น 0812345678',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: () {
                      ctrl.updateSettings(
                        settings.copyWith(
                          promptPayId: _promptPayCtrl.text.trim(),
                        ),
                      );
                      _toast('บันทึกเลขพร้อมเพย์แล้ว');
                    },
                    child: const Text('บันทึกพร้อมเพย์'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const _SectionHeader('พาหนะ & จุดตั้งต้น (Depot)'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'motorcycle',
                        label: Text('มอเตอร์ไซค์'),
                        icon: Icon(Icons.two_wheeler),
                      ),
                      ButtonSegment(
                        value: 'car',
                        label: Text('รถยนต์'),
                        icon: Icon(Icons.directions_car),
                      ),
                    ],
                    selected: {settings.vehicle},
                    onSelectionChanged: (v) =>
                        ctrl.updateSettings(settings.copyWith(vehicle: v.first)),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('เรียงเส้นทางแบบวนกลับจุดตั้งต้น/ร้าน'),
                    subtitle: Text(
                      settings.depotAddress.isNotEmpty
                          ? settings.depotAddress
                          : 'แตะแผนที่เพื่อเลือกจุดตั้งต้นได้',
                    ),
                    value: settings.returnToDepot,
                    onChanged: (v) => ctrl
                        .updateSettings(settings.copyWith(returnToDepot: v)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const _SectionHeader('โหมดหน้างานขับขี่ (Cockpit & Safety)'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('เปิดหน้าจอค้างไว้ระหว่างวิ่งงาน (Wakelock)'),
                  value: settings.keepScreenOn,
                  onChanged: (v) =>
                      ctrl.updateSettings(settings.copyWith(keepScreenOn: v)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: const Text('ขยับแผนที่ตามตำแหน่ง GPS อัตโนมัติ'),
                  value: settings.autoFollowGps,
                  onChanged: (v) =>
                      ctrl.updateSettings(settings.copyWith(autoFollowGps: v)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: const Text('เสียงพูดภาษาไทยแจ้งจุดถัดไปและเมื่อใกล้ถึง'),
                  value: settings.voiceEnabled,
                  onChanged: (v) =>
                      ctrl.updateSettings(settings.copyWith(voiceEnabled: v)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: const Text('บังคับสแกนบาร์โค้ดทวนกล่องก่อนส่ง (ถ้ามีรหัส)'),
                  value: settings.requireScanVerify,
                  onChanged: (v) => ctrl.updateSettings(
                      settings.copyWith(requireScanVerify: v)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: const Text('โหมดกลางวันคอนทราสต์สูง (สู้แดดจ้า)'),
                  value: settings.highContrastDaylight,
                  onChanged: (v) => ctrl.updateSettings(
                      settings.copyWith(highContrastDaylight: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const _SectionHeader('ธีมสี & สไตล์แผนที่'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                          value: ThemeMode.system, label: Text('ตามเครื่อง')),
                      ButtonSegment(
                          value: ThemeMode.light, label: Text('สว่าง')),
                      ButtonSegment(
                          value: ThemeMode.dark, label: Text('มืด OLED')),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (v) => ctrl
                        .updateSettings(settings.copyWith(themeMode: v.first)),
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.layers_outlined),
                    title: const Text('รูปแบบแผนที่ (แคชอัตโนมัติในเครื่อง)'),
                    subtitle: Text(settings.mapStyle.label),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      final chosen = await showDialog<MapStyleOption>(
                        context: context,
                        builder: (ctx) => SimpleDialog(
                          title: const Text('เลือกรูปแบบแผนที่'),
                          children: MapStyleOption.values
                              .map(
                                (m) => SimpleDialogOption(
                                  onPressed: () => Navigator.pop(ctx, m),
                                  child: Row(
                                    children: [
                                      Icon(
                                        settings.mapStyle == m
                                            ? Icons.radio_button_checked
                                            : Icons.radio_button_off,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(m.label)),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      );
                      if (chosen != null) {
                        ctrl.updateSettings(
                          settings.copyWith(mapStyle: chosen),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const _SectionHeader('เทมเพลตข้อความแจ้งลูกค้าก่อนถึง'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _templateCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'ตัวแปรที่ใช้ได้: {name}, {eta}, {cod_text}',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: () {
                      ctrl.updateSettings(
                        settings.copyWith(
                          preArrivalTemplate: _templateCtrl.text.trim(),
                        ),
                      );
                      _toast('บันทึกข้อความเทมเพลตแล้ว');
                    },
                    child: const Text('บันทึกข้อความ'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const _SectionHeader('สำรอง & กู้คืนข้อมูลทั้งระบบ (JSON)'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _exportJsonBackup,
                      icon: const Icon(Icons.backup_outlined),
                      label: const Text('สำรองข้อมูล'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _restoreFromClipboardJson,
                      icon: const Icon(Icons.restore),
                      label: const Text('กู้คืนข้อมูล'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 28),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
