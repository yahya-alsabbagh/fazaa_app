import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:provider/provider.dart';

import '../../core/models/combat.dart';
import '../../core/models/game_rules.dart';
import '../../core/services/army_service.dart';
import '../../core/services/combat_service.dart';
import '../../core/services/player_base_service.dart';
import '../../core/services/resource_service.dart';
import '../../core/theme/app_theme.dart';
import '../base/base_ui.dart';

/// ورقة قاعدة لاعب آخر: اسمه ومستواه ودرعه، ومنها يُرسل الهجوم (المواصفات 8.3،
/// 8.4، 10، 11). الوحدات تبدأ ممتلئة حتى سعة الجيش الواحد، ويعدّلها اللاعب.
class EnemyBaseSheet extends StatefulWidget {
  final OtherPlayerBase target;

  /// يُستدعى بعد انطلاق الجيش بوقت وصوله.
  final void Function(DateTime arriveAt) onSent;

  const EnemyBaseSheet({super.key, required this.target, required this.onSent});

  @override
  State<EnemyBaseSheet> createState() => _EnemyBaseSheetState();
}

class _EnemyBaseSheetState extends State<EnemyBaseSheet> {
  Timer? _ticker;
  Map<String, int>? _counts;
  bool _busy = false;
  bool _confirmShieldBreak = false;
  String? _error;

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

  /// ملء السعة: كل نوع بالترتيب، حتى تمتلئ سعة الجيش الواحد.
  Map<String, int> _fill(List<UnitDef> units, Map<String, int> ready, int capacity) {
    final out = <String, int>{};
    var room = capacity;
    for (final u in units) {
      if (u.storage <= 0) continue;
      final n = math.min(ready[u.id] ?? 0, room ~/ u.storage);
      if (n > 0) {
        out[u.id] = n;
        room -= n * u.storage;
      }
    }
    return out;
  }

  Future<void> _send({bool breakShield = false}) async {
    final counts = {...?_counts}..removeWhere((_, n) => n <= 0);
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await context.read<CombatService>().sendAttack(widget.target.ownerId, counts, breakShield: breakShield);
    if (!mounted) return;
    if (result.needsShieldBreak) {
      setState(() {
        _busy = false;
        _confirmShieldBreak = true;
      });
      return;
    }
    if (result.error != null) {
      setState(() {
        _busy = false;
        _error = result.error;
      });
      return;
    }
    Navigator.pop(context);
    widget.onSent(result.arriveAt ?? DateTime.now());
  }

  @override
  Widget build(BuildContext context) {
    final config = context.watch<ResourceService>().config;
    final battle = config?.battle;
    final army = context.watch<ArmyService>();
    final bases = context.watch<PlayerBaseService>();
    final target = widget.target;
    if (config == null || battle == null) return const GameSheetFrame(child: SizedBox(height: 120));

    final now = DateTime.now();
    final shield = target.shield.activeAt(battle, target.hqLevel, now);
    final myHq = bases.hqLevel;
    final myBase = bases.myBase;
    final units = config.units.values.where((u) => u.enabled).toList()..sort((a, b) => a.order.compareTo(b.order));
    final ready = army.unitsAt(now);
    final capacity = config.armyCapacity?.capacityAt(myHq) ?? 0;
    final counts = _counts ??= _fill(units, ready, capacity);
    final used = counts.entries.fold<int>(0, (a, e) => a + e.value * (config.units[e.key]?.storage ?? 0));
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    final away = army.awayAt(now).length;
    final maxArmies = battle.maxArmies(myHq);
    final penalty = battle.levelGapPenalty(myHq, target.hqLevel);

    final distanceKm = myBase == null
        ? null
        : geo.Geolocator.distanceBetween(
                myBase.latitude, myBase.longitude, target.position.latitude, target.position.longitude) /
            1000;
    double? speed;
    for (final e in counts.entries) {
      final s = config.units[e.key]?.speedKmh ?? 0;
      if (e.value > 0 && s > 0) speed = speed == null ? s : math.min(speed, s);
    }
    Duration? travel;
    if (distanceKm != null && speed != null) {
      final seconds = distanceKm * (config.convoyCircuityFactor ?? 1) / speed * 3600;
      travel = Duration(seconds: math.max(battle.minTravelSeconds.toDouble(), seconds).round());
    }
    final tooFar = distanceKm != null && distanceKm > battle.maxAttackDistanceKm;

    String? blocker;
    if (shield != null) {
      blocker = 'تحت الدرع';
    } else if (tooFar) {
      blocker = 'بعيد جداً';
    } else if (away >= maxArmies) {
      blocker = 'كل جيوشك خارج القاعدة';
    } else if (total == 0) {
      blocker = 'اختر وحدات';
    } else if (used > capacity) {
      blocker = 'تجاوزت السعة';
    }

    return GameSheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.fort, color: AppTheme.danger, size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(target.playerName,
                          style: AppTheme.heading(fontSize: 20, color: AppTheme.textPrimary)),
                      Text(
                        'مركز القيادة مستوى ${target.hqLevel}'
                        '${distanceKm == null ? '' : ' • يبعد ${distanceKm < 1 ? '${(distanceKm * 1000).round()} م' : '${distanceKm.toStringAsFixed(1)} كم'}'}',
                        style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (shield != null)
              _notice(Icons.shield, AppTheme.accent,
                  '${shield.label}: باقي ${formatDuration(shield.until.difference(now))}. ما ينهجم عليه حتى يخلص.'),
            if (_error != null) SheetMessage(text: _error!, isError: true),
            if (_confirmShieldBreak) _shieldBreakCard(bases, battle, now),
            if (shield == null) ...[
              _armyHeader(used, capacity, away, maxArmies, travel),
              if (penalty > 0)
                _notice(Icons.trending_down, AppTheme.warning,
                    'أنت أعلى منه بـ${myHq - target.hqLevel} مستوى، فقوة جيشك تنقص ${(penalty * 100).round()}% بهذا الهجوم.'),
              const SizedBox(height: 4),
              for (final u in units) _unitRow(u, ready[u.id] ?? 0, counts, capacity, used),
              const SizedBox(height: 6),
              Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() => _counts = _fill(units, ready, capacity)),
                    child: const Text('املأ السعة'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _counts = {}),
                    child: const Text('صفّر'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.dangerFill),
                  onPressed: _busy || blocker != null || _confirmShieldBreak ? null : () => _send(),
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.flag),
                  label: Text(blocker ?? 'هجوم بـ$total وحدة',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'المعركة تنحسب لحظة وصول جيشك، وتوصلك النتيجة بتقرير. الناجون يرجعون للقاعدة، والمباني ما تنهدم أبداً.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _armyHeader(int used, int capacity, int away, int maxArmies, Duration? travel) {
    return GameCard(
      child: Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          _stat(Icons.groups, 'السعة', '$used / $capacity', used > capacity ? AppTheme.danger : null),
          _stat(Icons.directions_walk, 'الجيوش الخارجة', '$away / $maxArmies', away >= maxArmies ? AppTheme.danger : null),
          if (travel != null) _stat(Icons.timer, 'الوصول خلال', formatDuration(travel), null),
        ],
      ),
    );
  }

  Widget _stat(IconData icon, String label, String value, Color? color) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color ?? AppTheme.accent),
          const SizedBox(width: 4),
          Text('$label ', style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
          Text(value,
              style: TextStyle(color: color ?? AppTheme.textPrimary, fontSize: 13, fontWeight: FontWeight.bold)),
        ],
      );

  Widget _unitRow(UnitDef u, int available, Map<String, int> counts, int capacity, int used) {
    final n = counts[u.id] ?? 0;
    final room = u.storage > 0 ? (capacity - used) ~/ u.storage : 0;
    final maxN = math.min<int>(available, n + math.max<int>(0, room));
    void set(int v) => setState(() => counts[u.id] = v.clamp(0, available));
    return GameCard(
      dimmed: available == 0,
      child: Row(
        children: [
          Icon(unitIcon(u.id), color: AppTheme.accent, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(u.displayName, style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold)),
                Text('عندك $available • ${u.speedKmh.round()} كم/س',
                    style: const TextStyle(color: AppTheme.textMuted, fontSize: 11)),
              ],
            ),
          ),
          _step(Icons.remove, n > 0 ? () => set(n - (n >= 100 ? 10 : 1)) : null),
          SizedBox(
            width: 48,
            child: Text('$n',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppTheme.textPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
          ),
          _step(Icons.add, n < maxN ? () => set(n + (maxN - n >= 100 ? 10 : 1)) : null),
          const SizedBox(width: 4),
          _step(Icons.keyboard_double_arrow_up, n < maxN ? () => set(maxN) : null),
        ],
      ),
    );
  }

  Widget _step(IconData icon, VoidCallback? onTap) => IconButton(
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        color: AppTheme.accent,
        disabledColor: AppTheme.textMuted.withValues(alpha: 0.4),
        style: IconButton.styleFrom(side: BorderSide(color: AppTheme.accent.withValues(alpha: 0.4))),
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        padding: EdgeInsets.zero,
      );

  Widget _shieldBreakCard(PlayerBaseService bases, BattleConfig battle, DateTime now) {
    final mine = bases.myShield.activeAt(battle, bases.hqLevel, now);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'قاعدتك تحت ${mine?.label ?? 'الدرع'}'
            '${mine == null ? '' : ' (باقي ${formatDuration(mine.until.difference(now))})'}. '
            'إذا هاجمت ينشال درعك فوراً، وتصير قاعدتك مكشوفة للهجوم.',
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.dangerFill),
                  onPressed: _busy
                      ? null
                      : () {
                          setState(() => _confirmShieldBreak = false);
                          _send(breakShield: true);
                        },
                  child: const Text('شيل الدرع وهاجم'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() => _confirmShieldBreak = false),
                  child: const Text('تراجع'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _notice(IconData icon, Color color, String text) => Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(color: color, fontSize: 13))),
        ],
      ),
    );

/// ورقة مسيرة على الخريطة: جيشي في طريقه أو راجع، أو هجوم قادم على قاعدتي.
class MarchSheet extends StatefulWidget {
  final String marchId;
  const MarchSheet({super.key, required this.marchId});

  @override
  State<MarchSheet> createState() => _MarchSheetState();
}

class _MarchSheetState extends State<MarchSheet> {
  Timer? _ticker;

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

  @override
  Widget build(BuildContext context) {
    final combat = context.watch<CombatService>();
    final config = context.watch<ResourceService>().config;
    final march = [...combat.myMarches, ...combat.incoming].where((m) => m.id == widget.marchId).firstOrNull;
    if (march == null || config == null) {
      return const GameSheetFrame(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('انتهت هذه المسيرة', textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textMuted)),
        ),
      );
    }
    final now = DateTime.now();
    final incoming = combat.incoming.any((m) => m.id == march.id);
    final left = march.dueAt.difference(now);
    final shown = march.isReturning ? march.survivors : march.units;
    final title = incoming
        ? 'هجوم قادم من ${march.ownerName}'
        : march.isReturning
            ? 'جيشك راجع من ${march.targetName}'
            : 'جيشك في طريقه إلى ${march.targetName}';
    final color = incoming ? AppTheme.danger : AppTheme.accent;
    return GameSheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(incoming ? Icons.warning_amber : Icons.flag, color: color, size: 28),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: AppTheme.heading(fontSize: 18, color: color))),
              ],
            ),
            const SizedBox(height: 12),
            GameCard(
              child: Row(
                children: [
                  const Icon(Icons.timer, color: AppTheme.accent, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    left.isNegative
                        ? (march.isReturning ? 'يوصل الآن' : 'المعركة تنحسم الآن...')
                        : '${march.isReturning ? 'يوصل القاعدة' : 'يصل'} خلال ${formatDuration(left)}',
                    style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
            if (!incoming)
              GameCard(
                child: Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    for (final e in shown.entries)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(unitIcon(e.key), size: 16, color: AppTheme.accent),
                        const SizedBox(width: 4),
                        Text('${config.units[e.key]?.displayName ?? e.key} × ${e.value}',
                            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13)),
                      ]),
                  ],
                ),
              ),
            if (incoming)
              const Text(
                'كل قواتك الموجودة بالقاعدة تدافع، وأبراج السور تطلق من أول جولة. '
                'نص القتلى من قواتك يرجعون جرحى خلال ساعات، ومبانيك ما تنمس.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
              ),
          ],
        ),
      ),
    );
  }
}
