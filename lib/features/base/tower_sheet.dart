import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/game_rules.dart';
import '../../core/models/resource_models.dart';
import '../../core/services/clan_service.dart';
import '../../core/services/player_base_service.dart';
import '../../core/services/resource_service.dart';
import '../../core/theme/app_theme.dart';
import 'base_ui.dart';

/// معرّف مسبك الدفاعات بالإعدادات: يفتح مواقع الأبراج ويطوّر تقنيتها.
const String kFoundryId = 'defenseFoundry';

/// عدد مواقع الأبراج المفتوحة الآن حسب مستوى مسبك الدفاعات.
int unlockedTowerSlots(GameConfigModel config, PlayerBaseService base) {
  final foundry = config.buildings.where((b) => b.id == kFoundryId).firstOrNull;
  if (foundry == null) return 0;
  return foundry.towerSlots[base.buildingLevel(kFoundryId)] ?? 0;
}

/// أقل مستوى للمسبك يفتح الموقع [slot]، أو null لو ما يفتحه أي مستوى.
int? foundryLevelForSlot(GameConfigModel config, int slot) {
  final foundry = config.buildings.where((b) => b.id == kFoundryId).firstOrNull;
  if (foundry == null) return null;
  final levels = foundry.towerSlots.keys.toList()..sort();
  for (final level in levels) {
    if ((foundry.towerSlots[level] ?? 0) > slot) return level;
  }
  return null;
}

/// يفتح ورقة موقع برج على السور: اختيار نوع للبناء، أو حالة البرج وتقنيته.
void showTowerSheet(BuildContext context, int slot) => _show(context, TowerSheet(slot: slot));

/// يفتح ورقة تقنية الأبراج في مسبك الدفاعات: كل الأنواع ومستوياتها.
void showTowerTechSheet(BuildContext context) => _show(context, const TowerSheet());

void _show(BuildContext context, Widget sheet) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => sheet,
  );
}

/// [slot] = موقع على السور، أو null لورقة التقنية في المسبك.
class TowerSheet extends StatefulWidget {
  final int? slot;
  const TowerSheet({super.key, this.slot});

  @override
  State<TowerSheet> createState() => _TowerSheetState();
}

class _TowerSheetState extends State<TowerSheet> {
  Timer? _ticker;
  String? _message;
  bool _messageIsError = false;
  String? _busyId;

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

  Future<void> _run(String id, Future<String?> Function() action, String success) async {
    setState(() {
      _busyId = id;
      _message = success;
      _messageIsError = false;
    });
    final error = await action();
    if (!mounted) return;
    setState(() {
      _busyId = null;
      _message = error ?? success;
      _messageIsError = error != null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final base = context.watch<PlayerBaseService>();
    final config = context.watch<ResourceService>().config;
    final clan = context.watch<ClanService>();
    if (config == null || config.towerTech == null) return const GameSheetFrame(child: SizedBox(height: 120));

    final slot = widget.slot;
    final children = <Widget>[
      _header(slot, base, config),
      const SizedBox(height: 10),
      ResourceBar(clan: clan),
      const SizedBox(height: 14),
      if (_message != null) SheetMessage(text: _message!, isError: _messageIsError),
    ];

    if (slot == null) {
      children.addAll(_techList(base, config, clan));
    } else {
      final tower = base.towerAt(slot);
      final unlocked = slot < unlockedTowerSlots(config, base);
      if (tower != null) {
        final def = config.towers.where((t) => t.id == tower.type).firstOrNull;
        if (def != null) children.add(_builtCard(def, tower, base, config, clan));
      } else if (!unlocked) {
        children.add(_lockedSlot(slot, base, config));
      } else {
        children.add(const Text('اختر نوع البرج لهذا الموقع',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 13)));
        children.add(const SizedBox(height: 8));
        for (final def in config.towers) {
          children.add(_buildCard(slot, def, base, config, clan));
        }
      }
    }

    return GameSheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
  }

  Widget _header(int? slot, PlayerBaseService base, GameConfigModel config) {
    final title = slot == null ? 'تقنية الأبراج' : 'موقع برج ${slot + 1}';
    final foundryLevel = base.buildingLevel(kFoundryId);
    final tower = slot == null ? null : base.towerAt(slot);
    return SheetTitle(
      leading: tower != null
          ? towerPortrait(tower.type, size: 54)
          : buildingPortrait('defenseFoundry', level: foundryLevel, size: 54),
      title: title,
      subtitle: foundryLevel > 0
          ? 'المسبك مستوى $foundryLevel · ${unlockedTowerSlots(config, base)} من 12 موقع مفتوح'
          : 'المسبك غير مبني',
    );
  }

  Widget _lockedSlot(int slot, PlayerBaseService base, GameConfigModel config) {
    final need = foundryLevelForSlot(config, slot);
    final foundryName = config.buildings.where((b) => b.id == kFoundryId).firstOrNull?.displayName ?? 'مسبك الدفاعات';
    final text = base.buildingLevel(kFoundryId) == 0
        ? 'ابنِ $foundryName أولاً لتفتح مواقع الأبراج'
        : need == null
            ? 'هذا الموقع غير متاح حالياً'
            : 'يُفتح هذا الموقع بمستوى $need من $foundryName';
    return GameCard(
      child: Row(
        children: [
          const Icon(Icons.lock, color: AppTheme.textMuted),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(color: AppTheme.textMuted, fontSize: 13))),
        ],
      ),
    );
  }

  /// أرقام البرج بمستوى التقنية [level]، ومعها أرقام المستوى التالي إن وُجد.
  Widget _stats(TowerDef def, TowerTechConfig tech, int level, {bool showNext = false}) {
    String n(double v) => v >= 100 ? v.round().toString() : v.toStringAsFixed(v % 1 == 0 ? 0 : 1);
    final next = level + 1;
    final hasNext = showNext && next <= tech.maxLevel;
    Widget stat(GameStat kind, double now, double later) =>
        StatPill(kind, n(now), next: hasNext && later != now ? n(later) : null);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        stat(GameStat.dps, tech.dpsAt(def, level), tech.dpsAt(def, next)),
        stat(GameStat.defense, tech.defenseAt(def, level), tech.defenseAt(def, next)),
        stat(GameStat.health, tech.healthAt(def, level), tech.healthAt(def, next)),
        stat(GameStat.range, def.range.toDouble(), def.range.toDouble()),
      ],
    );
  }

  Widget _title(TowerDef def, {int? techLevel}) {
    return Row(
      children: [
        towerPortrait(def.id, size: 70, level: techLevel, locked: !def.enabled),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(def.displayName,
                  style: AppTheme.heading(fontSize: 17, color: AppTheme.textPrimary).copyWith(height: 1.3)),
              Text(
                [if (def.damageType.isNotEmpty) def.damageType, if (def.role.isNotEmpty) def.role].join(' · '),
                style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              if (techLevel != null)
                Text('تقنية مستوى $techLevel',
                    style: AppTheme.heading(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.accent)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _lockedLine(String text) => Row(
        children: [
          const Icon(Icons.lock, size: 16, color: AppTheme.textMuted),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: const TextStyle(color: AppTheme.textMuted, fontSize: 13))),
        ],
      );

  Widget _buildCard(int slot, TowerDef def, PlayerBaseService base, GameConfigModel config, ClanService clan) {
    final tech = config.towerTech!;
    final level = base.towerTechLevel(def.id);
    final trial = trialWouldStart(base.activeConstructions, config, clan);
    final busy = base.activeConstructions >= buildersNow(config, clan) && !trial;
    final reason = !def.enabled
        ? null
        : busy
            ? 'العمّال مشغولون'
            : (!canAfford(clan, def.buildCost) ? 'الموارد لا تكفي' : null);
    final id = 'build_${def.id}';
    return GameCard(
      dimmed: !def.enabled,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(def, techLevel: def.enabled ? level : null),
          const SizedBox(height: 8),
          _stats(def, tech, level),
          const SizedBox(height: 10),
          if (!def.enabled)
            _lockedLine(def.lockedReason ?? 'غير متاح حالياً')
          else ...[
            CostChips(cost: def.buildCost, config: config, clan: clan, duration: def.buildDuration),
            if (trial)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('العامل الأول مشغول، فهذا البناء سيشغّل العامل الثاني مجاناً',
                    style: TextStyle(color: AppTheme.success, fontSize: 12)),
              ),
            const SizedBox(height: 10),
            ElevatedButton(
              onPressed: reason != null || _busyId != null
                  ? null
                  : () => _run(
                        id,
                        () => context.read<PlayerBaseService>().buildTower(slot, def.id, expected: def.buildDuration),
                        'بدأ بناء ${def.displayName}!',
                      ),
              child: _busyId == id
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(reason ?? 'ابنِ هنا'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _builtCard(TowerDef def, TowerState tower, PlayerBaseService base, GameConfigModel config, ClanService clan) {
    final tech = config.towerTech!;
    final level = base.towerTechLevel(def.id);
    return GameCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(def, techLevel: level),
          const SizedBox(height: 8),
          _stats(def, tech, level),
          const SizedBox(height: 10),
          if (!tower.isBuilt)
            TimedProgress(label: 'قيد البناء', startedAt: tower.startedAt, completeAt: tower.completeAt)
          else ...[
            const Text('قوة البرج من مستوى تقنية نوعه، والتطوير يشمل كل أبراج هذا النوع.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5)),
            const SizedBox(height: 8),
            _techAction(def, base, config, clan),
          ],
        ],
      ),
    );
  }

  List<Widget> _techList(PlayerBaseService base, GameConfigModel config, ClanService clan) {
    final tech = config.towerTech!;
    return [
      const Text('تطوير واحد في الوقت نفسه، ويشمل كل أبراج النوع. لا يشغل عامل بناء.',
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
      const SizedBox(height: 8),
      for (final def in config.towers)
        GameCard(
          dimmed: !def.enabled,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _title(def, techLevel: def.enabled ? base.towerTechLevel(def.id) : null),
              const SizedBox(height: 8),
              _stats(def, tech, base.towerTechLevel(def.id), showNext: def.enabled),
              const SizedBox(height: 10),
              if (!def.enabled) _lockedLine(def.lockedReason ?? 'غير متاح حالياً') else _techAction(def, base, config, clan),
            ],
          ),
        ),
    ];
  }

  /// تطوير تقنية النوع: التقدّم الجاري، أو الكلفة والشرط وزر التطوير.
  Widget _techAction(TowerDef def, PlayerBaseService base, GameConfigModel config, ClanService clan) {
    final tech = config.towerTech!;
    final level = base.towerTechLevel(def.id);
    final running = base.towerTechUpgrade();
    if (running != null && running.towerId == def.id) {
      return TimedProgress(
        label: 'تطوير لمستوى ${running.targetLevel}',
        startedAt: running.startedAt,
        completeAt: running.completeAt,
      );
    }
    final next = level + 1;
    final spec = tech.specFor(def, next);
    if (spec == null) {
      return const Text('أقصى مستوى تقنية', style: TextStyle(color: AppTheme.textMuted, fontSize: 13));
    }
    final needFoundry = tech.foundryLevelFor(next);
    final foundryLevel = base.buildingLevel(kFoundryId);
    final reason = foundryLevel < needFoundry
        ? 'يحتاج المسبك مستوى $needFoundry'
        : running != null
            ? 'يجري تطوير آخر'
            : (!canAfford(clan, spec.cost) ? 'الموارد لا تكفي' : null);
    final id = 'tech_${def.id}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CostChips(cost: spec.cost, config: config, clan: clan, duration: spec.duration),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: reason != null || _busyId != null
              ? null
              : () => _run(
                    id,
                    () => context.read<PlayerBaseService>().startTowerTech(def.id, expected: spec.duration),
                    'بدأ تطوير ${def.displayName} لمستوى $next!',
                  ),
          child: _busyId == id
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(reason ?? 'طوّر التقنية لمستوى $next'),
        ),
      ],
    );
  }
}
