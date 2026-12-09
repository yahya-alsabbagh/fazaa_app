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
import 'tower_sheet.dart';

/// يفتح ورقة "قاعدتي". بدون [focus]: مركز القيادة + كل المباني المعرّفة
/// بالإعدادات. مع [focus] (`'hq'` أو معرّف مبنى): بطاقة هذا المبنى بس، وهي
/// اللي تنفتح بالضغط على المبنى بشاشة القاعدة.
void showMyBaseSheet(BuildContext context, {String? focus}) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => MyBaseSheet(focus: focus),
  );
}

/// ورقة "قاعدتي". قائمة المباني تُبنى بالكامل من `buildings` بـgame_core_config،
/// فمبنى جديد بالإعدادات يظهر هنا تلقائياً. مؤقت كل ثانية (وهي مفتوحة فقط)
/// يحدّث العدادات ويُظهر اكتمال البناء الكسول فوراً.
class MyBaseSheet extends StatefulWidget {
  final String? focus;
  const MyBaseSheet({super.key, this.focus});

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

  /// [optimistic]: الواجهة تبيّن النتيجة فوراً (البناء يبدي بوقته المتوقع)،
  /// ورسالة النجاح تطلع هسه. لو السيرفر رفض، ترجع الحالة وتطلع رسالة الخطأ.
  Future<void> _run(String id, Future<String?> Function() action, String success, {bool optimistic = false}) async {
    setState(() {
      _busyId = id;
      if (optimistic) {
        _message = success;
        _messageIsError = false;
      }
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
                  _header(context, base, config, clan),
                  const SizedBox(height: 10),
                  ResourceBar(clan: clan),
                  const SizedBox(height: 14),
                  if (_message != null) SheetMessage(text: _message!, isError: _messageIsError),
                  ..._cards(base, config, clan),
                ],
              ),
            ),
    );
  }

  List<Widget> _cards(PlayerBaseService base, GameConfigModel config, ClanService clan) {
    final focus = widget.focus;
    if (focus == null) {
      return [
        _buildersCard(base, config, clan),
        _hqCard(base, config, clan),
        const SizedBox(height: 6),
        const Text('المباني', style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
        const SizedBox(height: 8),
        for (final def in config.buildings) _buildingCard(def, base, config, clan),
      ];
    }
    // ورقة مبنى واحد: بطاقة العمّال تظهر بس لما يكونون كلهم مشغولين.
    final workersFull = base.activeConstructions >= _slotsNow(config, clan);
    final def = config.buildings.where((d) => d.id == focus).firstOrNull;
    return [
      if (workersFull) _buildersCard(base, config, clan),
      if (focus == 'hq') _hqCard(base, config, clan),
      if (def != null) _buildingCard(def, base, config, clan),
    ];
  }

  /// العمّال المتاحين الآن: الدائمين + العامل الثاني لو فعّال.
  int _slotsNow(GameConfigModel config, ClanService clan) =>
      config.buildQueueSlots + (clan.builders.secondActiveAt(DateTime.now()) ? 1 : 0);

  /// هل البناء الجاي راح يفعّل التجربة المجانية؟ (نفس شرط reserveBuilder بالسيرفر)
  bool _trialWouldStart(PlayerBaseService base, GameConfigModel config, ClanService clan) =>
      config.secondBuilder != null &&
      !clan.builders.secondActiveAt(DateTime.now()) &&
      !clan.builders.trialUsed &&
      base.activeConstructions == config.buildQueueSlots;

  Widget _header(BuildContext context, PlayerBaseService base, GameConfigModel config, ClanService clan) {
    final busy = base.activeConstructions;
    final slots = _slotsNow(config, clan);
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
        const Icon(Icons.diamond, size: 16, color: Color(0xFFB47CFF)),
        const SizedBox(width: 3),
        Text('${clan.gems}', style: const TextStyle(color: Colors.white, fontSize: 12.5)),
        const SizedBox(width: 12),
        Icon(Icons.engineering, size: 18, color: busy >= slots ? Colors.orangeAccent : AppTheme.textMuted),
        const SizedBox(width: 4),
        Text('$busy/$slots', style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
      ],
    );
  }

  /// بطاقة العمّال: الأول دائم، والثاني تجربة/إيجار/دائم (المواصفات 17.1).
  Widget _buildersCard(PlayerBaseService base, GameConfigModel config, ClanService clan) {
    final second = config.secondBuilder;
    if (second == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final b = clan.builders;
    final active = b.secondActiveAt(now);
    final rentDays = (second.rentHours / 24).round();

    String status;
    if (b.secondPermanent) {
      status = 'دائم';
    } else if (active) {
      final onTrial = b.trialUsed &&
          b.secondUntil!.difference(b.secondTrialStartedAt!).inMinutes == (second.trialHours * 60).round();
      status = '${onTrial ? 'تجربة مجانية' : 'مستأجر'} — باقي ${formatDuration(b.secondUntil!.difference(now))}';
    } else if (!b.trialUsed) {
      status = 'جرّبه مجاناً ${second.trialHours.round()} ساعة: يتفعّل أول ما تبني والعامل الأول مشغول';
    } else {
      status = 'مقفل';
    }

    Widget row(String title, String text, {Color color = Colors.white}) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.engineering, size: 18, color: color),
              const SizedBox(width: 6),
              Text('$title: ', style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.bold)),
              Expanded(child: Text(text, style: const TextStyle(color: AppTheme.textMuted, fontSize: 13))),
            ],
          ),
        );

    return GameCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row('العامل الأول', 'دائم', color: AppTheme.neonCyan),
          row('العامل الثاني', status, color: active ? AppTheme.neonCyan : AppTheme.textMuted),
          if (!b.secondPermanent && (b.trialUsed || active)) ...[
            const SizedBox(height: 4),
            OutlinedButton.icon(
              onPressed: _busyId != null || clan.gems < second.rentGemPrice
                  ? null
                  : () => _run('rent', () => context.read<PlayerBaseService>().rentSecondBuilder(),
                      'العامل الثاني صار وياك لمدة $rentDays أيام!'),
              icon: const Icon(Icons.diamond, size: 16),
              label: Text(clan.gems < second.rentGemPrice
                  ? 'تحتاج ${second.rentGemPrice} جوهرة للإيجار ($rentDays أيام)'
                  : '${active ? 'مدّد' : 'استأجر'} $rentDays أيام بـ${second.rentGemPrice} جوهرة'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFB47CFF),
                side: const BorderSide(color: Color(0xFFB47CFF)),
              ),
            ),
            const SizedBox(height: 4),
            const Text('الجواهر تنكسب من المسابقات والفعاليات. وعرض العامل الدائم قريباً.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5)),
          ],
        ],
      ),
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
    final trial = _trialWouldStart(base, config, clan);
    final workersBusy = base.activeConstructions >= _slotsNow(config, clan) && !trial;
    final reason =
        blockedReason ?? (workersBusy ? 'العمّال مشغولين' : (!canAfford(clan, spec.cost) ? 'الموارد ما تكفي' : null));
    final message =
        trial ? '$success وتفعّل العامل الثاني مجاناً لمدة ${config.secondBuilder!.trialHours.round()} ساعة!' : success;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CostChips(cost: spec.cost, config: config, clan: clan, duration: spec.duration),
        if (trial && blockedReason == null)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('العامل الأول مشغول، فهذا البناء راح يشغّل العامل الثاني مجاناً',
                style: TextStyle(color: Colors.greenAccent, fontSize: 12)),
          ),
        const SizedBox(height: 10),
        ElevatedButton(
          onPressed: reason != null || _busyId != null ? null : () => _run(id, onTap, message, optimistic: true),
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
              onTap: () => context.read<PlayerBaseService>().startHqUpgrade(expected: spec.duration),
              success: 'بدأت ترقية مركز القيادة!',
            ),
        ],
      ),
    );
  }

  String _rate(double perHour) => perHour >= 100 ? perHour.round().toString() : perHour.toStringAsFixed(1);

  /// لوحة مبنى الإنتاج: المعدل والمدخلات، والمتجمّع وزر الجمع.
  Widget _productionPanel(BuildingDef def, ProductionDef p, int level, PlayerBaseService base,
      GameConfigModel config, ClanService clan) {
    final out = config.resourceName(p.output);
    final inputs = p.inputs.entries
        .map((e) => '${e.value % 1 == 0 ? e.value.toInt() : e.value} ${config.resourceName(e.key)}')
        .join(' + ');
    final next = level + 1;
    final rateLine = level == 0
        ? 'ينتج ${_rate(p.ratePerHour(1))} $out بالساعة'
        : 'ينتج ${_rate(p.ratePerHour(level))} $out بالساعة'
            '${next <= def.maxLevel ? '  ←  ${_rate(p.ratePerHour(next))} بالمستوى $next' : ''}';

    final children = <Widget>[
      Row(
        children: [
          ResourceIcon(p.output, size: 16),
          const SizedBox(width: 6),
          Expanded(child: Text(rateLine, style: const TextStyle(color: Colors.greenAccent, fontSize: 12.5))),
        ],
      ),
      if (inputs.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text('كل 1 $out يحتاج $inputs، وتنخصم لما تجمع',
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 11.5)),
        ),
    ];

    if (level > 0) {
      final now = DateTime.now();
      final accrued = p.accrued(level, base.productionSince(def.id), now);
      final cap = p.capacity(level);
      final collectable = p.collectable(accrued, (r) => balanceOf(clan, r));
      final missing = p.inputs.keys.where((r) => balanceOf(clan, r) < p.inputs[r]!).map(config.resourceName);
      String label;
      if (accrued < 1) {
        label = 'بعد ما تجمّع شي';
      } else if (collectable < 1) {
        label = 'ينقصك ${missing.join(' و')}';
      } else if (collectable < accrued) {
        label = 'اجمع $collectable $out (المدخلات تكفي لهذا بس)';
      } else {
        label = 'اجمع $accrued $out';
      }
      children.addAll([
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: cap <= 0 ? 0 : (accrued / cap).clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  valueColor: AlwaysStoppedAnimation(accrued >= cap ? Colors.orangeAccent : Colors.greenAccent),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text('$accrued / $cap',
                style: TextStyle(color: accrued >= cap ? Colors.orangeAccent : Colors.white, fontSize: 12)),
          ],
        ),
        if (accrued >= cap)
          const Padding(
            padding: EdgeInsets.only(top: 3),
            child: Text('المخزن مليان، اجمع حتى يرجع ينتج', style: TextStyle(color: Colors.orangeAccent, fontSize: 11.5)),
          ),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          onPressed: collectable < 1 || _busyId != null
              ? null
              : () => _run(
                    'collect_${def.id}',
                    () => context.read<PlayerBaseService>().collectProduction(def.id, partial: collectable < accrued),
                    'جمعت $collectable $out',
                    optimistic: true,
                  ),
          icon: ResourceIcon(p.output, size: 16),
          label: Text(label),
          style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade700, foregroundColor: Colors.white),
        ),
      ]);
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.25)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }

  /// مضاعف السرعة → نسبة الزيادة المئوية (1.15 → 15).
  String _pct(double speed) => ((speed - 1) * 100).round().toString();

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
        onTap: () => context.read<PlayerBaseService>().startBuildingUpgrade(def.id, expected: def.specFor(next).duration),
        success: level == 0 ? 'بدأ بناء ${def.displayName}!' : 'بدأت ترقية ${def.displayName}!',
      );
    }

    return GameCard(
      dimmed: locked,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _titleRow(buildingIcon(def.icon), def.displayName, level, subtitle: def.description),
          if (def.trainingSpeedBonusPerLevel > 0 && level > 0) ...[
            const SizedBox(height: 8),
            Text(
              'سرعة التدريب +${_pct(def.trainingSpeedAt(level))}%'
              '${next <= def.maxLevel ? '  ←  +${_pct(def.trainingSpeedAt(next))}% بالمستوى $next' : ''}',
              style: const TextStyle(color: Colors.greenAccent, fontSize: 12.5),
            ),
          ],
          if (def.production != null) ...[
            const SizedBox(height: 10),
            _productionPanel(def, def.production!, level, base, config, clan),
          ],
          const SizedBox(height: 12),
          body,
          if (def.id == kFoundryId && level > 0) ...[
            const SizedBox(height: 8),
            Text('مواقع الأبراج المفتوحة: ${def.towerSlots[level] ?? 0} من 12'
                '${next <= def.maxLevel && (def.towerSlots[next] ?? 0) > (def.towerSlots[level] ?? 0) ? '  ←  ${def.towerSlots[next]} بالمستوى $next' : ''}',
                style: const TextStyle(color: Colors.greenAccent, fontSize: 12.5)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => showTowerTechSheet(context),
              icon: const Icon(Icons.shield, size: 18),
              label: const Text('تقنية الأبراج'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.neonCyan,
                side: const BorderSide(color: AppTheme.neonCyan),
              ),
            ),
          ],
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
