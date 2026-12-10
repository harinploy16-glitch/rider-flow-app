import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/delivery_stop.dart';

class NextStopCard extends StatelessWidget {
  const NextStopCard({
    super.key,
    required this.stop,
    required this.stopNumber,
    required this.isApproaching,
    this.liveDistanceKm,
    required this.onNavigate,
    required this.onCall,
    required this.onPreArrivalMessage,
    required this.onPromptPayQr,
    required this.onCompletePod,
    required this.onOpenMenu,
  });

  final DeliveryStop stop;
  final int stopNumber;
  final bool isApproaching;
  final double? liveDistanceKm;
  final VoidCallback onNavigate;
  final VoidCallback? onCall;
  final VoidCallback onPreArrivalMessage;
  final VoidCallback onPromptPayQr;
  final VoidCallback onCompletePod;
  final VoidCallback onOpenMenu;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final zoneColor = AppTheme.zoneColor(stop.zoneIndex);

    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(18),
      color: cs.surface,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: isApproaching
              ? Border.all(color: AppTheme.brandEmerald, width: 2.2)
              : null,
        ),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isApproaching)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppTheme.brandEmerald.withAlpha(38),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.notifications_active,
                      size: 16,
                      color: AppTheme.brandEmerald,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'เข้าใกล้จุดส่ง (<100 ม.) เตรียมโทรหาลูกค้าหรือส่งมอบได้เลย',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.brandEmerald,
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: zoneColor,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    'จุด #$stopNumber • ${stop.zoneLabel}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (stop.priority == StopPriority.urgent) ...[
                  const SizedBox(width: 6),
                  const _Badge(label: 'ด่วน', color: AppTheme.urgentRed),
                ] else if (stop.priority == StopPriority.morning) ...[
                  const SizedBox(width: 6),
                  const _Badge(label: 'ก่อนเที่ยง', color: AppTheme.morningOrange),
                ],
                if (stop.parcelCount > 1) ...[
                  const SizedBox(width: 6),
                  _Badge(
                    label: '${stop.parcelCount} ชิ้น',
                    color: Colors.indigo,
                  ),
                ],
                if (stop.codAmount > 0) ...[
                  const SizedBox(width: 6),
                  _Badge(
                    label: 'COD ฿${Formatters.money(stop.codAmount)}',
                    color: Colors.amber.shade800,
                  ),
                ],
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onOpenMenu,
                  icon: const Icon(Icons.more_horiz),
                  tooltip: 'ตัวเลือกเพิ่มเติม',
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              stop.displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
            Row(
              children: [
                if (liveDistanceKm != null)
                  Text(
                    'ห่าง ${Formatters.distance(liveDistanceKm!)}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                    ),
                  ),
                if (stop.etaMinutes != null) ...[
                  if (liveDistanceKm != null) const Text(' • '),
                  Text(
                    'ETA ~${stop.etaMinutes} นาที',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
                if (stop.note.isNotEmpty) ...[
                  const Text(' • '),
                  Expanded(
                    child: Text(
                      stop.note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: FilledButton.icon(
                    onPressed: onNavigate,
                    icon: const Icon(Icons.navigation, size: 18),
                    label: const Text('นำทาง'),
                  ),
                ),
                const SizedBox(width: 6),
                if (onCall != null) ...[
                  FilledButton.tonal(
                    onPressed: onCall,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: const Icon(Icons.phone, size: 20),
                  ),
                  const SizedBox(width: 6),
                ],
                FilledButton.tonal(
                  onPressed: onPreArrivalMessage,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: const Icon(Icons.chat_bubble_outline, size: 19),
                ),
                if (stop.codAmount > 0) ...[
                  const SizedBox(width: 6),
                  FilledButton.tonal(
                    onPressed: onPromptPayQr,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: const Icon(Icons.qr_code_2, size: 20),
                  ),
                ],
                const SizedBox(width: 6),
                Expanded(
                  flex: 3,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.brandEmerald,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: onCompletePod,
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text('ส่งแล้ว'),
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

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(32),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withAlpha(110)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}
