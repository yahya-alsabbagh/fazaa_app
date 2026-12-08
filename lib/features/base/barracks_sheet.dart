import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/game_rules.dart';
import '../../core/models/resource_models.dart';
import '../../core/services/army_service.dart';
import '../../core/services/clan_service.dart';
import '../../core/services/player_base_service.dart';
import '../../core/services/resource_service.dart';
import '../../core/theme/app_theme.dart';
import 'base_ui.dart';

/// يفتح ورقة التدريب لمبنى يدرّب وحدات (الثكنة حالياً).
void showBarracksSheet(BuildContext context, BuildingDef building) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => BarracksSheet(building: building),
  );
}

/// ورقة التدريب: سعة الجيش، الجيش الجاهز، الطابور، والوحدات اللي يدرّبها
/// المبنى (كل وحدة `trainedIn` = هذا المبنى بالإعدادات). الوحدة المقفلة تظهر
/// مع سببها (`lockedReason`).
class BarracksSheet extends StatefulWidget {
  final BuildingDef building;
  const BarracksSheet({super.key, required this.building});

  @override
  State<BarracksSheet> createState() => _BarracksSheetState();
}

class _BarracksSheetState extends State<BarracksSheet> {
  Timer? _ticker;
  final Map<String, int> _counts = {};
  String? _message;
  bool _messageIsError = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  /// الدفعة تبين بالطابور ورسالة النجاح تطلع فوراً؛ لو السيرفر رفض، تختفي
  /// وتطلع رسالة الخطأ.
  Future<void> _train(UnitDef unit, int count, int buildingLevel) async {
    setState(() {
      _busy = true;
      _messageIsError = false;
      _message = 'بدأ تدريب $count ${unit.displayName}';
      _counts[unit.id] = 1;
    });
    final error = await context.read<ArmyService>().train(
          unit.id,
          count,
          buildingId: widget.building.id,
          secondsPerUnit: widget.building.trainSecondsAt(unit.trainSeconds, buildingLevel),
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error != null) {
        _messageIsError = true;
        _message = error;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = context.watch<ResourceService>().config;
    final army = context.watch<ArmyService>();
    final base = context.watch<PlayerBaseService>();
    final clan = context.watch<ClanService>();
    final building = widget.building;

    if (config == null) return const GameSheetFrame(child: SizedBox(height: 120));

    final now = DateTime.now();
    final units = config.units.values.where((u) => u.trainedIn == building.id).toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    final capacity = config.armyCapacity?.capacityAt(base.hqLevel) ?? 0;
    final used = army.usedStorage(config.units);
    final ready = army.unitsAt(now);
    final pending = army.pendingIn(building.id, now);

    return GameSheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(buildingIcon(building.icon), color: AppTheme.neonCyan, size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${building.displayName} — مستوى ${base.buildingLevel(building.id)}',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: AppTheme.neonCyan,
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_message != null) SheetMessage(text: _message!, isError: _messageIsError),
            _capacityBar(used, capacity),
            const SizedBox(height: 12),
            _readyArmy(ready, config),
            if (pending.isNotEmpty) ...[
              const SizedBox(height: 12),
              _queue(pending, config, now),
            ],
            const SizedBox(height: 14),
            const Text('الوحدات', style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
            const SizedBox(height: 8),
            for (final unit in units) _unitCard(unit, config, clan, base, capacity - used),
          ],
        ),
      ),
    );
  }

  Widget _capacityBar(int used, int capacity) {
    final fraction = capacity <= 0 ? 0.0 : (used / capacity).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('سعة الجيش', style: TextStyle(color: Colors.white, fontSize: 13))),
            Text('$used / $capacity',
                style: const TextStyle(color: AppTheme.neonCyan, fontWeight: FontWeight.bold, fontSize: 13)),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 8,
            backgroundColor: Colors.white.withValues(alpha: 0.08),
            valueColor: AlwaysStoppedAnimation(fraction >= 1 ? Colors.orangeAccent : AppTheme.neonCyan),
          ),
        ),
        const SizedBox(height: 4),
        const Text('تكبر السعة كل ما طوّرت مركز القيادة', style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5)),
      ],
    );
  }

  Widget _readyArmy(Map<String, int> ready, GameConfigModel config) {
    final entries = ready.entries.where((e) => e.value > 0).toList();
    return GameCard(
      child: entries.isEmpty
          ? const Text('ما عندك قوات بعد. درّب أول دفعة من تحت 👇',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 13))
          : Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                for (final e in entries)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(unitIcon(e.key), color: AppTheme.neonCyan, size: 18),
                      const SizedBox(width: 4),
                      Text('${config.units[e.key]?.displayName ?? e.key} × ${e.value}',
                          style: const TextStyle(color: Colors.white, fontSize: 13)),
                    ],
                  ),
              ],
            ),
    );
  }

  Widget _queue(List<({TrainingBatch batch, int remaining})> pending, GameConfigModel config, DateTime now) {
    final current = pending.first;
    final unitMs = (current.batch.secondsPerUnit * 1000).round();
    final elapsedInUnit =
        now.isAfter(current.batch.startAt) ? now.difference(current.batch.startAt).inMilliseconds % unitMs : 0;
    final unitStart = now.subtract(Duration(milliseconds: elapsedInUnit));
    final lastEnd = pending.last.batch.endAt;
    return GameCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TimedProgress(
            label: 'يتدرّب: ${config.units[current.batch.unitId]?.displayName ?? current.batch.unitId}',
            startedAt: now.isAfter(current.batch.startAt) ? unitStart : current.batch.startAt,
            completeAt: (now.isAfter(current.batch.startAt) ? unitStart : current.batch.startAt)
                .add(Duration(milliseconds: unitMs)),
          ),
          const SizedBox(height: 8),
          for (final p in pending)
            Text(
              '• ${config.units[p.batch.unitId]?.displayName ?? p.batch.unitId}: باقي ${p.remaining}',
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
            ),
          const SizedBox(height: 4),
          Text('الطابور يخلص بعد ${formatDuration(lastEnd.difference(now))}',
              style: const TextStyle(color: Colors.white, fontSize: 12.5)),
        ],
      ),
    );
  }

  Widget _unitCard(UnitDef unit, GameConfigModel config, ClanService clan, PlayerBaseService base, int freeStorage) {
    final buildingLevel = base.buildingLevel(unit.trainedIn);
    String? lockReason;
    if (!unit.enabled) {
      lockReason = unit.lockedReason ?? 'غير متاح حالياً';
    } else if (buildingLevel < unit.requiresBuildingLevel) {
      lockReason = 'يحتاج ${widget.building.displayName} مستوى ${unit.requiresBuildingLevel}';
    }

    var affordable = 1 << 30;
    unit.cost.forEach((resource, perUnit) {
      if (perUnit > 0) affordable = math.min(affordable, balanceOf(clan, resource) ~/ perUnit);
    });
    final fits = unit.storage > 0 ? math.max(0, freeStorage) ~/ unit.storage : 0;
    final maxCount = math.min(affordable, fits);
    final count = (_counts[unit.id] ?? 1).clamp(1, math.max(1, maxCount)).toInt();
    final total = unit.cost.map((k, v) => MapEntry(k, v * count));

    return GameCard(
      dimmed: lockReason != null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(unitIcon(unit.id), color: AppTheme.neonCyan, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(unit.displayName,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                    if (unit.role.isNotEmpty)
                      Text(unit.role, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            children: [
              _stat('هجوم', unit.attack),
              _stat('دفاع', unit.defense),
              _stat('صحة', unit.health),
              _stat('مساحة', unit.storage),
            ],
          ),
          const SizedBox(height: 10),
          if (lockReason != null)
            Row(
              children: [
                const Icon(Icons.lock, size: 16, color: AppTheme.textMuted),
                const SizedBox(width: 6),
                Expanded(child: Text(lockReason, style: const TextStyle(color: AppTheme.textMuted, fontSize: 13))),
              ],
            )
          else ...[
            CostChips(
              cost: total,
              config: config,
              clan: clan,
              duration: Duration(
                  milliseconds:
                      (widget.building.trainSecondsAt(unit.trainSeconds, buildingLevel) * 1000 * count).round()),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _stepButton(Icons.remove, count > 1 ? () => setState(() => _counts[unit.id] = count - 1) : null),
                SizedBox(
                  width: 44,
                  child: Text('$count',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                _stepButton(Icons.add, count < maxCount ? () => setState(() => _counts[unit.id] = count + 1) : null),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: maxCount > 1 ? () => setState(() => _counts[unit.id] = maxCount) : null,
                  child: const Text('الأقصى'),
                ),
                const Spacer(),
                ElevatedButton(
                  onPressed: _busy || maxCount < 1 ? null : () => _train(unit, count, buildingLevel),
                  child: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(maxCount < 1 ? (fits < 1 ? 'السعة ممتلئة' : 'الموارد ما تكفي') : 'درّب'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _stat(String label, int value) => Text.rich(
        TextSpan(children: [
          TextSpan(text: '$label ', style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
          TextSpan(
              text: '$value', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
        ]),
      );

  Widget _stepButton(IconData icon, VoidCallback? onTap) => IconButton(
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        color: AppTheme.neonCyan,
        disabledColor: AppTheme.textMuted.withValues(alpha: 0.4),
        style: IconButton.styleFrom(side: BorderSide(color: AppTheme.neonCyan.withValues(alpha: 0.4))),
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        padding: EdgeInsets.zero,
      );
}
