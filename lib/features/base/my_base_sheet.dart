import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/game_rules.dart';
import '../../core/models/resource_models.dart';
import '../../core/services/clan_service.dart';
import '../../core/services/player_base_service.dart';
import '../../core/services/resource_service.dart';
import '../../core/theme/app_theme.dart';
import 'barracks_sheet.dart';
import 'base_ui.dart';

/// يفتح ورقة "قاعدتي": مركز القيادة + كل المباني المعرّفة بالإعدادات.
void showMyBaseSheet(BuildContext context) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => const MyBaseSheet(),
  );
}

/// ورقة "قاعدتي". قائمة المباني تُبنى بالكامل من `buildings` بـgame_core_config،
/// فمبنى جديد بالإعدادات يظهر هنا تلقائياً. مؤقت كل ثانية (وهي مفتوحة فقط)
/// يحدّث العدادات ويُظهر اكتمال البناء الكسول فوراً.
class MyBaseSheet extends StatefulWidget {
  const MyBaseSheet({super.key});

  @override
  State<MyBaseSheet> createState() => _MyBaseSheetState();
}

class _MyBaseSheetState extends State<MyBaseSheet> {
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
    setState(() => _busyId = id);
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

    return GameSheetFrame(
      child: config == null
          ? const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator(color: AppTheme.neonCyan)),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(context, base, config),
                  const SizedBox(height: 14),
                  if (_message != null) SheetMessage(text: _message!, isError: _messageIsError),
                  _hqCard(base, config, clan),
                  const SizedBox(height: 6),
                  const Text('المباني', style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
                  const SizedBox(height: 8),
                  for (final def in config.buildings) _buildingCard(def, base, config, clan),
                ],
              ),
            ),
    );
  }

  Widget _header(BuildContext context, PlayerBaseService base, GameConfigModel config) {
    final busy = base.activeConstructions;
    return Row(
      children: [
        const Icon(Icons.fort, color: AppTheme.neonCyan, size: 30),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'قاعدتي',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: AppTheme.neonCyan,
                  fontWeight: FontWeight.bold,
                ),
          ),
        ),
        Icon(Icons.engineering,
            size: 18, color: busy >= config.buildQueueSlots ? Colors.orangeAccent : AppTheme.textMuted),
        const SizedBox(width: 4),
        Text(
          'عمّال البناء $busy/${config.buildQueueSlots}',
          style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
        ),
      ],
    );
  }

  Widget _titleRow(IconData icon, String title, int level, {String? subtitle}) {
    return Row(
      children: [
        Icon(icon, color: AppTheme.neonCyan, size: 30),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
              if (subtitle != null && subtitle.isNotEmpty)
                Text(subtitle, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            ],
          ),
        ),
        if (level > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.neonCyan.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text('مستوى $level',
                style: const TextStyle(color: AppTheme.neonCyan, fontSize: 12, fontWeight: FontWeight.bold)),
          ),
      ],
    );
  }

  /// صف الكلفة + زر البناء/الترقية، أو سبب المنع.
  Widget _actionRow({
    required String id,
    required UpgradeSpec spec,
    required String label,
    required GameConfigModel config,
    required ClanService clan,
    required PlayerBaseService base,
    required Future<String?> Function() onTap,
    required String success,
    String? blockedReason,
  }) {
    final workersBusy = base.activeConstructions >= config.buildQueueSlots;
    final reason = blockedReason ??
        (workersBusy ? 'عمّال البناء مشغولين' : (!canAfford(clan, spec.cost) ? 'الموارد ما تكفي' : null));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CostChips(cost: spec.cost, config: config, clan: clan, duration: spec.duration),
        const SizedBox(height: 10),
        ElevatedButton(
          onPressed: reason != null || _busyId != null ? null : () => _run(id, onTap, success),
          child: _busyId == id
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(reason ?? label),
        ),
      ],
    );
  }

  Widget _hqCard(PlayerBaseService base, GameConfigModel config, ClanService clan) {
    final level = base.hqLevel;
    final upgrade = base.hqUpgrade;
    final spec = config.hqUpgrade?.specFor(level + 1);
    return GameCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _titleRow(buildingIcon('hq'), 'مركز القيادة', level, subtitle: 'يفتح المباني ويكبّر سعة الجيش'),
          const SizedBox(height: 12),
          if (upgrade != null)
            TimedProgress(
              label: 'ترقية لمستوى ${upgrade.targetLevel}',
              startedAt: upgrade.startedAt,
              completeAt: upgrade.completeAt,
            )
          else if (spec == null)
            const Text('أقصى مستوى متاح حالياً', style: TextStyle(color: AppTheme.textMuted))
          else
            _actionRow(
              id: 'hq',
              spec: spec,
              label: 'طوّر لمستوى ${level + 1}',
              config: config,
              clan: clan,
              base: base,
              onTap: () => context.read<PlayerBaseService>().startHqUpgrade(),
              success: 'بدأت ترقية مركز القيادة!',
            ),
        ],
      ),
    );
  }

  Widget _buildingCard(BuildingDef def, PlayerBaseService base, GameConfigModel config, ClanService clan) {
    final level = base.buildingLevel(def.id);
    final upgrade = base.buildingUpgrade(def.id);
    final locked = base.hqLevel < def.unlockHqLevel;
    final trains = config.units.values.any((u) => u.trainedIn == def.id);
    final next = level + 1;

    Widget body;
    if (locked) {
      body = Row(
        children: [
          const Icon(Icons.lock, size: 16, color: AppTheme.textMuted),
          const SizedBox(width: 6),
          Text('يفتح بمستوى ${def.unlockHqLevel} لمركز القيادة',
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 13)),
        ],
      );
    } else if (upgrade != null) {
      body = TimedProgress(
        label: level == 0 ? 'قيد البناء' : 'ترقية لمستوى ${upgrade.targetLevel}',
        startedAt: upgrade.startedAt,
        completeAt: upgrade.completeAt,
      );
    } else if (next > def.maxLevel) {
      body = const Text('أقصى مستوى متاح حالياً', style: TextStyle(color: AppTheme.textMuted, fontSize: 13));
    } else {
      body = _actionRow(
        id: def.id,
        spec: def.specFor(next),
        label: level == 0 ? 'ابنِ' : 'طوّر لمستوى $next',
        config: config,
        clan: clan,
        base: base,
        blockedReason: next > base.hqLevel ? 'طوّر مركز القيادة لمستوى $next أولاً' : null,
        onTap: () => context.read<PlayerBaseService>().startBuildingUpgrade(def.id),
        success: level == 0 ? 'بدأ بناء ${def.displayName}!' : 'بدأت ترقية ${def.displayName}!',
      );
    }

    return GameCard(
      dimmed: locked,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _titleRow(buildingIcon(def.icon), def.displayName, level, subtitle: def.description),
          const SizedBox(height: 12),
          body,
          if (trains && level > 0) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => showBarracksSheet(context, def),
              icon: const Icon(Icons.military_tech, size: 18),
              label: const Text('التدريب'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.neonCyan,
                side: const BorderSide(color: AppTheme.neonCyan),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
