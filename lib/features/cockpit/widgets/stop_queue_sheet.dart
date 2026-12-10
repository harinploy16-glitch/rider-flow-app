import 'package:flutter/material.dart';
import '../../../controllers/rider_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/delivery_stop.dart';
import '../../../services/routing/route_optimizer.dart';

enum QueueViewMode { deliveryOrder, loadBoxOrder }

enum QueueFilter { all, active, delivered, failedOrDeferred }

class StopQueueSheet extends StatefulWidget {
  const StopQueueSheet({
    super.key,
    required this.state,
    required this.onOptimize,
    required this.onNavigateBatch,
    required this.onFinishRound,
    required this.onTapStop,
    required this.onToggleLock,
    required this.onReorderActive,
  });

  final RiderState state;
  final VoidCallback onOptimize;
  final void Function(int batchIndex) onNavigateBatch;
  final VoidCallback onFinishRound;
  final void Function(DeliveryStop stop) onTapStop;
  final void Function(String stopId) onToggleLock;
  final void Function(int oldIndex, int newIndex) onReorderActive;

  @override
  State<StopQueueSheet> createState() => _StopQueueSheetState();
}

class _StopQueueSheetState extends State<StopQueueSheet> {
  QueueViewMode _mode = QueueViewMode.deliveryOrder;
  QueueFilter _filter = QueueFilter.all;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final stops = widget.state.stops;
    final activeStops = stops.where((s) => s.isActive).toList();
    final totalParcels = activeStops.fold<int>(0, (sum, s) => sum + s.parcelCount);
    final batchCount = (activeStops.length / 10).ceil();

    final displayStops = _mode == QueueViewMode.loadBoxOrder
        ? RouteOptimizer.buildLoadSequence(stops)
        : stops.where((s) {
            return switch (_filter) {
              QueueFilter.all => true,
              QueueFilter.active => s.isActive,
              QueueFilter.delivered => s.status == StopStatus.delivered,
              QueueFilter.failedOrDeferred =>
                s.status == StopStatus.deferred || s.status == StopStatus.failed,
            };
          }).toList();

    final canReorder = _mode == QueueViewMode.deliveryOrder &&
        (_filter == QueueFilter.all || _filter == QueueFilter.active);

    return DraggableScrollableSheet(
      initialChildSize: 0.20,
      minChildSize: 0.14,
      maxChildSize: 0.86,
      snap: true,
      snapSizes: const [0.20, 0.50, 0.86],
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 16,
                offset: Offset(0, -3),
              ),
            ],
          ),
          child: CustomScrollView(
            controller: scrollController,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.withAlpha(110),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              stops.isEmpty
                                  ? 'ยังไม่มีจุดส่งในรอบนี้'
                                  : 'คิวส่ง ${activeStops.length}/${stops.length} จุด ($totalParcels ชิ้น)',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (widget.state.totalDistanceKm > 0)
                            Text(
                              '${Formatters.distance(widget.state.totalDistanceKm)} • ${Formatters.durationMinutes(widget.state.totalDurationMinutes)}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: cs.primary,
                              ),
                            ),
                        ],
                      ),
                      if (widget.state.totalCollectedCod > 0 ||
                          widget.state.remainingCod > 0) ...[
                        const SizedBox(height: 4),
                        Text(
                          'เก็บแล้ว: เงินสด ฿${Formatters.money(widget.state.collectedCash)} | โอน ฿${Formatters.money(widget.state.collectedTransfer)} • ค้างเก็บ ฿${Formatters.money(widget.state.remainingCod)}',
                          style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed:
                                  activeStops.isEmpty ? null : widget.onOptimize,
                              icon: const Icon(Icons.auto_fix_high, size: 18),
                              label: const Text('เรียงเส้นทาง'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: activeStops.isEmpty
                                  ? null
                                  : () => _pickBatchAndNavigate(
                                        context,
                                        batchCount,
                                      ),
                              icon: const Icon(Icons.alt_route, size: 18),
                              label: Text(
                                batchCount <= 1
                                    ? 'Maps 1-10'
                                    : 'Maps ($batchCount ชุด)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            onPressed:
                                stops.isEmpty ? null : widget.onFinishRound,
                            tooltip: 'ปิดรอบวิ่ง',
                            icon: const Icon(Icons.flag_outlined),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            ChoiceChip(
                              avatar: const Icon(Icons.route, size: 16),
                              label: const Text('ลำดับส่ง'),
                              selected: _mode == QueueViewMode.deliveryOrder,
                              onSelected: (_) => setState(
                                () => _mode = QueueViewMode.deliveryOrder,
                              ),
                            ),
                            const SizedBox(width: 6),
                            ChoiceChip(
                              avatar: const Icon(Icons.inventory_2_outlined, size: 16),
                              label: const Text('จัดของขึ้นรถ'),
                              selected: _mode == QueueViewMode.loadBoxOrder,
                              onSelected: (_) => setState(
                                () => _mode = QueueViewMode.loadBoxOrder,
                              ),
                            ),
                            if (_mode == QueueViewMode.deliveryOrder) ...[
                              const SizedBox(width: 10),
                              _filterChip('ทั้งหมด', QueueFilter.all),
                              const SizedBox(width: 6),
                              _filterChip('รอส่ง', QueueFilter.active),
                              const SizedBox(width: 6),
                              _filterChip('ส่งแล้ว', QueueFilter.delivered),
                              const SizedBox(width: 6),
                              _filterChip('เลื่อน/พลาด', QueueFilter.failedOrDeferred),
                            ],
                          ],
                        ),
                      ),
                      if (_mode == QueueViewMode.loadBoxOrder &&
                          displayStops.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer.withAlpha(110),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            'ลำดับจัดของขึ้นรถ/กระเป๋า: วางชิ้นบนสุดของรายการนี้ลงก้นกระเป๋าก่อน เพื่อให้จุดส่ง #1 อยู่ด้านบนสุดหยิบง่ายทันที!',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (displayStops.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        'แตะแผนที่ ค้นหาสถานที่ กด "วาง FB" หรือสแกนบาร์โค้ด เพื่อเพิ่มจุดส่ง',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
                  ),
                )
              else if (canReorder && _filter == QueueFilter.active)
                SliverReorderableList(
                  itemCount: displayStops.length,
                  onReorder: widget.onReorderActive,
                  itemBuilder: (context, index) {
                    final stop = displayStops[index];
                    return _StopTile(
                      key: ValueKey(stop.id),
                      stop: stop,
                      orderLabel: '${index + 1}',
                      reorderIndex: index,
                      showLockButton: true,
                      onTap: () => widget.onTapStop(stop),
                      onToggleLock: () => widget.onToggleLock(stop.id),
                    );
                  },
                )
              else
                SliverList.builder(
                  itemCount: displayStops.length,
                  itemBuilder: (context, index) {
                    final stop = displayStops[index];
                    final label = _mode == QueueViewMode.loadBoxOrder
                        ? 'ขึ้นรถ ${index + 1} (ส่ง#${displayStops.length - index})'
                        : '${index + 1}';
                    return _StopTile(
                      key: ValueKey(stop.id),
                      stop: stop,
                      orderLabel: label,
                      showLockButton:
                          _mode == QueueViewMode.deliveryOrder && stop.isActive,
                      onTap: () => widget.onTapStop(stop),
                      onToggleLock: () => widget.onToggleLock(stop.id),
                    );
                  },
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 28)),
            ],
          ),
        );
      },
    );
  }

  Widget _filterChip(String label, QueueFilter filter) {
    return ChoiceChip(
      label: Text(label),
      selected: _filter == filter,
      onSelected: (_) => setState(() => _filter = filter),
    );
  }

  Future<void> _pickBatchAndNavigate(
    BuildContext context,
    int batchCount,
  ) async {
    if (batchCount <= 1) {
      widget.onNavigateBatch(0);
      return;
    }
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('เลือกชุดนำทาง Google Maps (สูงสุดชุดละ 10 จุด)'),
        children: List.generate(batchCount, (b) {
          final start = b * 10 + 1;
          final end = (b + 1) * 10;
          return SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, b),
            child: Text('ชุดที่ ${b + 1}: จุดที่ $start - $end'),
          );
        }),
      ),
    );
    if (chosen != null) {
      widget.onNavigateBatch(chosen);
    }
  }
}

class _StopTile extends StatelessWidget {
  const _StopTile({
    super.key,
    required this.stop,
    required this.orderLabel,
    this.reorderIndex,
    this.showLockButton = false,
    required this.onTap,
    required this.onToggleLock,
  });

  final DeliveryStop stop;
  final String orderLabel;
  final int? reorderIndex;
  final bool showLockButton;
  final VoidCallback onTap;
  final VoidCallback onToggleLock;

  @override
  Widget build(BuildContext context) {
    final color = switch (stop.status) {
      StopStatus.delivered => Colors.green,
      StopStatus.failed => Colors.red,
      StopStatus.deferred => Colors.orange,
      StopStatus.pending => AppTheme.zoneColor(stop.zoneIndex),
    };

    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: color.withAlpha(35),
        foregroundColor: color,
        child: Text(
          orderLabel.length <= 2 ? orderLabel : '#',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        ),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              orderLabel.length > 2
                  ? '$orderLabel • ${stop.displayTitle}'
                  : stop.displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                decoration: stop.status == StopStatus.delivered
                    ? TextDecoration.lineThrough
                    : null,
              ),
            ),
          ),
          if (stop.codAmount > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.amber.withAlpha(55),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                '฿${Formatters.money(stop.codAmount)}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      ),
      subtitle: Text(
        [
          stop.zoneLabel,
          if (stop.parcelCount > 1) '${stop.parcelCount} ชิ้น',
          if (stop.parcelCode.isNotEmpty) stop.parcelCode,
          if (stop.etaMinutes != null && stop.isActive) '~${stop.etaMinutes} น.',
          if (stop.phone.isNotEmpty) stop.phone,
          if (stop.failReason.isNotEmpty) stop.failReason,
        ].join(' • '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showLockButton)
            IconButton(
              icon: Icon(
                stop.lockedOrder ? Icons.lock : Icons.lock_open_outlined,
                size: 18,
                color: stop.lockedOrder ? Colors.amber.shade700 : Colors.grey,
              ),
              tooltip: stop.lockedOrder ? 'ปลดล็อกลำดับ' : 'ล็อกลำดับไม่ให้จัดใหม่',
              onPressed: onToggleLock,
            ),
          if (reorderIndex != null)
            ReorderableDragStartListener(
              index: reorderIndex!,
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(Icons.drag_handle, color: Colors.grey),
              ),
            ),
        ],
      ),
    );
  }
}
