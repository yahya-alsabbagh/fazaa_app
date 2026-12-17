import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/chat_models.dart';
import '../../core/models/combat.dart';
import '../../core/services/account_service.dart';
import '../../core/services/chat_service.dart';
import '../../core/services/combat_service.dart';
import '../../core/services/resource_service.dart';
import '../../core/theme/app_theme.dart';
import '../base/base_ui.dart';

/// قائمة تقارير المعارك (المواصفات 11.1): الأحدث أولاً، وغير المقروء مميّز.
class BattleReportsList extends StatelessWidget {
  const BattleReportsList({super.key});

  @override
  Widget build(BuildContext context) {
    final combat = context.watch<CombatService>();
    final reports = combat.reports;
    if (reports.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'ما عندك معارك بعد.\nاضغط على قاعدة لاعب ثاني بالخريطة حتى تهاجمه.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textMuted, height: 1.6),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: reports.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final r = reports[i];
        final color = !r.isBattle ? AppTheme.textMuted : (r.won ? AppTheme.success : AppTheme.danger);
        return GestureDetector(
          onTap: () => openBattleReport(context, r),
          child: GamePanel(
              rim: r.seen ? null : color,
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black.withValues(alpha: 0.35),
                      border: Border.all(color: color.withValues(alpha: 0.8), width: 1.5),
                    ),
                    child: Icon(
                      !r.isBattle ? Icons.undo : (r.side == 'attacker' ? Icons.flag : Icons.shield),
                      color: color,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.title,
                            style: AppTheme.heading(
                                fontSize: 14.5,
                                fontWeight: r.seen ? FontWeight.w500 : FontWeight.w700,
                                color: AppTheme.textPrimary)),
                        const SizedBox(height: 2),
                        Text(_ago(r.at), style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                      ],
                    ),
                  ),
                  if (!r.seen)
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                ],
              ),
          ),
        );
      },
    );
  }
}

String _ago(DateTime at) {
  final d = DateTime.now().difference(at);
  if (d.inMinutes < 1) return 'قبل لحظات';
  return 'قبل ${formatDuration(d)}';
}

/// يفتح التقرير ويعلّمه مقروءاً.
void openBattleReport(BuildContext context, BattleReport report) {
  if (!report.seen) context.read<CombatService>().markSeen(report.id);
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => BattleReportSheet(report: report),
  );
}

/// تفاصيل تقرير معركة: النتيجة، وخسائر كل طرف بالوحدة، والأبراج، والجرحى،
/// والدرع الممنوح للمدافع.
class BattleReportSheet extends StatelessWidget {
  final BattleReport report;
  const BattleReportSheet({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final config = context.watch<ResourceService>().config;
    final r = report;
    String unitName(String id) => config?.units[id]?.displayName ?? id;
    String towerName(String id) =>
        config?.towers.where((t) => t.id == id).map((t) => t.displayName).firstOrNull ?? id;

    return GameSheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ResultBanner(
              text: !r.isBattle ? 'رجع الجيش' : (r.won ? 'انتصار' : 'هزيمة'),
              color: !r.isBattle ? AppTheme.steel : (r.won ? AppTheme.successFill : AppTheme.dangerFill),
              icon: !r.isBattle ? Icons.undo : (r.won ? Icons.emoji_events : Icons.heart_broken),
            ),
            const SizedBox(height: 8),
            const SizedBox(height: 4),
            Text(r.title, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textPrimary)),
            const SizedBox(height: 4),
            Text(
              '${_ago(r.at)}${r.isBattle ? ' • ${r.rounds} جولة' : ''}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 14),
            if (r.penalty > 0)
              _line(Icons.trending_down, AppTheme.warning,
                  'فارق المستوى نقّص قوة المهاجم ${(r.penalty * 100).round()}%'),
            _side(
              'المهاجم: ${r.attackerName} (مستوى ${r.attackerLevel})',
              r.attackerUnits,
              unitName,
              highlight: r.side == 'attacker',
            ),
            if (r.isBattle) ...[
              _side(
                'المدافع: ${r.defenderName}${r.defenderLevel == null ? '' : ' (مستوى ${r.defenderLevel})'}',
                r.defenderUnits,
                unitName,
                highlight: r.side == 'defender',
                emptyText: 'ما چان بالقاعدة جيش',
              ),
              if (r.towers.isNotEmpty)
                GameCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('أبراج السور', style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        children: [
                          for (final t in r.towers)
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              towerPortrait(t.type, size: 34),
                              const SizedBox(width: 5),
                              Text('${towerName(t.type)} ت${t.tech} ${t.fell ? '• سكت' : '• صمد'}',
                                  style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12)),
                            ]),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text('الأبراج ترجع تشتغل بعد المعركة مباشرة، وما تنهدم.',
                          style: TextStyle(color: AppTheme.textMuted, fontSize: 11)),
                    ],
                  ),
                ),
              if (r.wounded.isNotEmpty)
                _line(
                  Icons.healing,
                  AppTheme.success,
                  'رجعوا جرحى للمستوصف: ${r.wounded.entries.map((e) => '${e.value} ${unitName(e.key)}').join('، ')}'
                  '${r.woundedAt == null ? '' : '، يتعافون ${_until(r.woundedAt!)}'}',
                ),
              if (r.shieldUntil != null)
                _line(Icons.shield, AppTheme.accent,
                    'المدافع ماخذ درع حتى ${_until(r.shieldUntil!)} حتى يرتاح.'),
            ],
            if (r.isBattle) _ShareToClan(report: r),
          ],
        ),
      ),
    );
  }

  static String _until(DateTime t) {
    final d = t.difference(DateTime.now());
    return d.isNegative ? 'الآن' : 'خلال ${formatDuration(d)}';
  }

  Widget _line(IconData icon, Color color, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(color: color, fontSize: 13))),
          ],
        ),
      );

  Widget _side(String title, Map<String, UnitOutcome> units, String Function(String) unitName,
      {required bool highlight, String? emptyText}) {
    return GameCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title,
              style: TextStyle(
                  color: highlight ? AppTheme.accent : AppTheme.textPrimary, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (units.isEmpty && emptyText != null)
            Text(emptyText, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
          if (units.isNotEmpty)
            Table(
              columnWidths: const {0: FlexColumnWidth(2.6)},
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                const TableRow(children: [
                  _Cell('الوحدة', muted: true),
                  _Cell('أُرسل', muted: true),
                  _Cell('سقط', muted: true),
                  _Cell('نجا', muted: true),
                ]),
                for (final e in units.entries)
                  TableRow(decoration: null, children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        unitPortrait(e.key, size: 30),
                        const SizedBox(width: 6),
                        Expanded(child: _Cell(unitName(e.key))),
                      ]),
                    ),
                    _Cell('${e.value.sent}'),
                    _Cell('${e.value.lost}', color: e.value.lost > 0 ? AppTheme.danger : null),
                    _Cell('${e.value.survived}', color: AppTheme.success),
                  ]),
              ],
            ),
        ],
      ),
    );
  }
}

/// يشارك خلاصة المعركة بدردشة العشيرة (رسالة نوع "تقرير").
class _ShareToClan extends StatelessWidget {
  final BattleReport report;
  const _ShareToClan({required this.report});

  String _summary() {
    final r = report;
    final enemy = r.side == 'attacker' ? r.defenderName : r.attackerName;
    final mine = r.side == 'attacker' ? r.attackerUnits : r.defenderUnits;
    final theirs = r.side == 'attacker' ? r.defenderUnits : r.attackerUnits;
    final lost = mine.values.fold<int>(0, (a, u) => a + u.lost);
    final killed = theirs.values.fold<int>(0, (a, u) => a + u.lost);
    final verb = r.side == 'attacker'
        ? (r.won ? 'هجمت على $enemy وانتصرت' : 'هجمت على $enemy وانكسرت')
        : (r.won ? 'صدّيت هجوم $enemy' : '$enemy هجم عليّ وغلبني');
    return '$verb. سقط منهم $killed ومنّا $lost.';
  }

  @override
  Widget build(BuildContext context) {
    final room = context.select<ChatService, String?>((c) => c.clanRoom);
    final guest = context.select<AccountService, bool>((a) => a.isGuest);
    if (room == null || guest) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: OutlinedButton.icon(
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          final err = await context.read<ChatService>().send(room, kind: ChatKind.report, text: _summary(), ref: report.id);
          messenger.showSnackBar(SnackBar(content: Text(err ?? 'انشارك بدردشة العشيرة')));
        },
        icon: const Icon(Icons.forum),
        label: const Text('شارك بدردشة العشيرة'),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  final String text;
  final bool muted;
  final Color? color;
  const _Cell(this.text, {this.muted = false, this.color});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text(
          text,
          style: TextStyle(
            color: color ?? (muted ? AppTheme.textMuted : AppTheme.textPrimary),
            fontSize: muted ? 11 : 13,
            fontWeight: muted ? FontWeight.normal : FontWeight.w600,
          ),
        ),
      );
}


/// شريط النتيجة أعلى التقرير: لوح ملوّن بحد داكن وعنوان كبير بظل.
class _ResultBanner extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;
  const _ResultBanner({required this.text, required this.color, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.frameDark, width: 2),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(color, Colors.white, 0.25)!, color, Color.lerp(color, Colors.black, 0.35)!],
        ),
        boxShadow: const [BoxShadow(color: AppTheme.shadow, blurRadius: 8, offset: Offset(0, 3))],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: AppTheme.goldLight, size: 30),
          const SizedBox(width: 10),
          Text(
            text,
            style: AppTheme.heading(fontSize: 28, color: Colors.white).copyWith(
              height: 1.2,
              shadows: const [Shadow(color: Colors.black, blurRadius: 6, offset: Offset(0, 2))],
            ),
          ),
        ],
      ),
    );
  }
}
