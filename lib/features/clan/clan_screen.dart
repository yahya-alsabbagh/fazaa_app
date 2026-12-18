import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/account_service.dart';
import '../../core/services/chat_service.dart';
import '../../core/services/clan_service.dart';
import '../../core/theme/app_theme.dart';
import '../../shared_widgets/game_widgets.dart';
import '../../shared_widgets/guest_banner.dart';
import '../base/base_ui.dart' show GameSheetFrame, ResourceAmount;
import '../chat/chat_screen.dart';
import '../chat/player_sheet.dart';

/// شاشة العشيرة (المواصفات 14). ثلاث حالات: الضيف (مقفلة)، وبلا عشيرة
/// (الانضمام والتأسيس)، وعضو (رأس العشيرة والإحصائيات والدردشة والأعضاء).
class ClanScreen extends StatelessWidget {
  const ClanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final clan = context.watch<ClanService>();
    final Widget body;
    if (clan.hasClan) {
      body = const _ClanHome();
    } else if (context.watch<AccountService>().isGuest) {
      // الضيف لا يؤسس عشيرة ولا ينضم لها (القواعد ترفض أيضاً) — docs/guest_mode.md
      body = const _GuestLocked();
    } else {
      body = const _ClanPortal();
    }
    return Directionality(textDirection: TextDirection.rtl, child: body);
  }
}

AppBar _clanAppBar(BuildContext context, String title, {List<Widget>? actions, PreferredSizeWidget? bottom}) {
  return AppBar(
    backgroundColor: AppTheme.scaffoldBg,
    elevation: 0,
    centerTitle: true,
    leading: IconButton(
      icon: const Icon(Icons.arrow_forward, color: AppTheme.accent),
      onPressed: () => Navigator.pop(context),
    ),
    title: Text(title, style: AppTheme.heading(fontSize: 22, color: AppTheme.goldLight)),
    actions: actions,
    bottom: bottom,
  );
}

void _toast(BuildContext context, String text, {bool ok = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(text),
    backgroundColor: ok ? AppTheme.successFill : AppTheme.dangerFill,
  ));
}

// ── الضيف ──────────────────────────────────────────────────────────

class _GuestLocked extends StatelessWidget {
  const _GuestLocked();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      appBar: _clanAppBar(context, 'العشائر'),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: GamePanel(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ClanCrest(color: AppTheme.steel, size: 84, icon: Icons.lock),
                const SizedBox(height: 14),
                Text('العشائر للحسابات المسجّلة', style: AppTheme.heading(fontSize: 20, color: AppTheme.goldLight)),
                const SizedBox(height: 8),
                const Text(
                  'سجّل برقم هاتفك حتى تأسس عشيرة أو تنضم لوحدة. تقدمك الحالي يبقى محفوظ.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textMuted, height: 1.5),
                ),
                const SizedBox(height: 18),
                ElevatedButton.icon(
                  onPressed: () => showGuestRegistration(context),
                  icon: const Icon(Icons.phone_android),
                  label: const Text('التسجيل برقم الهاتف'),
                  style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── شعار العشيرة ──────────────────────────────────────────────────

/// راية العشيرة: درع بلون العشيرة بتدرج معدني، وبوسطه أول حرف من اسمها
/// (أو أيقونة).
class ClanCrest extends StatelessWidget {
  final Color color;
  final double size;
  final String? name;
  final IconData? icon;
  const ClanCrest({super.key, required this.color, this.size = 64, this.name, this.icon});

  @override
  Widget build(BuildContext context) {
    final light = Color.lerp(color, AppTheme.textPrimary, 0.28)!;
    final dark = Color.lerp(color, AppTheme.frameDark, 0.55)!;
    final letter = (name ?? '').trim().isEmpty ? null : name!.trim().characters.first;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // الحافة الداكنة
          Icon(Icons.shield, size: size, color: AppTheme.frameDark),
          // الخط الرملي
          Icon(Icons.shield, size: size * 0.92, color: AppTheme.accent.withValues(alpha: 0.75)),
          // جسم الدرع
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (r) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [light, color, dark],
              stops: const [0, 0.45, 1],
            ).createShader(r),
            child: Icon(Icons.shield, size: size * 0.86, color: AppTheme.textPrimary),
          ),
          Padding(
            padding: EdgeInsets.only(bottom: size * 0.08),
            child: letter != null
                ? Text(
                    letter,
                    style: AppTheme.heading(fontSize: size * 0.36, color: AppTheme.goldLight).copyWith(
                      height: 1,
                      shadows: const [Shadow(color: AppTheme.frameDark, blurRadius: 3, offset: Offset(0, 1.5))],
                    ),
                  )
                : Icon(icon ?? Icons.groups, size: size * 0.34, color: AppTheme.goldLight),
          ),
        ],
      ),
    );
  }
}

/// مربعات ألوان الراية.
class _ColorSwatches extends StatelessWidget {
  final Color selected;
  final ValueChanged<Color> onPick;
  const _ColorSwatches({required this.selected, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      alignment: WrapAlignment.center,
      children: [
        for (final c in AppTheme.clanColors)
          GestureDetector(
            onTap: () => onPick(c),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: c,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: c.toARGB32() == selected.toARGB32() ? AppTheme.goldLight : AppTheme.frameDark,
                  width: c.toARGB32() == selected.toARGB32() ? 3 : 2,
                ),
                boxShadow: const [BoxShadow(color: AppTheme.shadow, blurRadius: 4, offset: Offset(0, 2))],
              ),
              child: c.toARGB32() == selected.toARGB32()
                  ? const Icon(Icons.check, color: AppTheme.textPrimary, size: 22)
                  : null,
            ),
          ),
      ],
    );
  }
}

// ── العضو: واجهة العشيرة ──────────────────────────────────────────

class _ClanHome extends StatefulWidget {
  const _ClanHome();

  @override
  State<_ClanHome> createState() => _ClanHomeState();
}

class _ClanHomeState extends State<_ClanHome> {
  String _membersKey = '';
  Future<List<ChatPlayer>>? _players;

  /// بيانات الأعضاء (الاسم والمستوى) من ذاكرة الدردشة، تُطلب مرة لكل تغيير بالقائمة.
  Future<List<ChatPlayer>> _playersFor(List<String> members) {
    final key = members.join(',');
    if (key != _membersKey || _players == null) {
      _membersKey = key;
      final chat = context.read<ChatService>();
      _players = Future.wait(members.map(chat.player));
    }
    return _players!;
  }

  @override
  Widget build(BuildContext context) {
    final clan = context.watch<ClanService>();
    final members = clan.memberIds;
    final me = context.read<ChatService>().uid;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      appBar: _clanAppBar(context, 'العشيرة', actions: [
        if (clan.isLeader)
          IconButton(
            tooltip: 'تعديل العشيرة',
            icon: const Icon(Icons.tune, color: AppTheme.accent),
            onPressed: () => _showClanSettings(context),
          ),
      ]),
      body: FutureBuilder<List<ChatPlayer>>(
        future: _playersFor(members),
        builder: (context, snap) {
          final players = snap.data;
          final byUid = {for (final p in players ?? const <ChatPlayer>[]) p.uid: p};
          // القائد، ثم النواب بترتيب تعيينهم، ثم البقية حسب المستوى.
          int order(String uid) {
            if (uid == clan.leaderId) return -1;
            final d = clan.deputyIds.indexOf(uid);
            return d >= 0 ? d : kClanMaxDeputies;
          }
          final sorted = [...members]..sort((a, b) {
              final byRank = order(a).compareTo(order(b));
              if (byRank != 0) return byRank;
              return (byUid[b]?.level ?? 0).compareTo(byUid[a]?.level ?? 0);
            });
          final successor = clan.deputyIds.isEmpty ? null : byUid[clan.deputyIds.first]?.name;
          final avgHq = players == null || players.isEmpty
              ? null
              : (players.fold<int>(0, (s, p) => s + p.level) / players.length).round();

          return ListView(
            padding: EdgeInsets.fromLTRB(14, 6, 14, 24 + MediaQuery.of(context).padding.bottom),
            children: [
              _ClanBanner(leaderName: byUid[clan.leaderId]?.name),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      icon: Icons.groups,
                      value: '${members.length}/${clan.memberCap}',
                      label: 'الأعضاء',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: _OnlineCountTile(members: members)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatTile(
                      icon: Icons.fort,
                      value: avgHq == null ? '—' : '$avgHq',
                      label: 'متوسط المركز',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const _ClanChatButton(),
              const SizedBox(height: 14),
              SectionLabel('الأعضاء (${members.length})'),
              if (clan.isLeader && members.length > 1) ...[
                const Text(
                  'عيّن حتى 3 نواب من زر الإدارة جنب العضو. النائب الأول يستلم القيادة إذا طلعت أو انحذف حسابك.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, height: 1.5),
                ),
                const SizedBox(height: 8),
              ],
              for (final uid in sorted) ...[
                _MemberCard(
                  uid: uid,
                  player: byUid[uid],
                  rank: uid == clan.leaderId
                      ? _Rank.leader
                      : clan.isDeputy(uid)
                          ? _Rank.deputy
                          : _Rank.member,
                  isMe: uid == me,
                  canManage: clan.isLeader && uid != me,
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 14),
              _LeaveButton(successorName: successor),
            ],
          );
        },
      ),
    );
  }
}

class _ClanBanner extends StatelessWidget {
  final String? leaderName;
  const _ClanBanner({required this.leaderName});

  @override
  Widget build(BuildContext context) {
    final clan = context.watch<ClanService>();
    return GamePanel(
      rim: clan.clanColor,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClanCrest(color: clan.clanColor, size: 86, name: clan.clanName),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      clan.clanName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.heading(fontSize: 25, color: AppTheme.goldLight).copyWith(
                        height: 1.2,
                        shadows: const [Shadow(color: AppTheme.frameDark, blurRadius: 4, offset: Offset(0, 2))],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.workspace_premium, color: AppTheme.gold, size: 17),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'القائد: ${leaderName ?? '...'}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (clan.description.isNotEmpty || clan.isLeader) ...[
            const SizedBox(height: 12),
            const GoldDivider(),
            const SizedBox(height: 10),
            Text(
              clan.description.isNotEmpty ? clan.description : 'ماكو وصف بعد. اكتب كلمة لجماعتك من زر التعديل فوگ.',
              style: TextStyle(
                color: clan.description.isNotEmpty ? AppTheme.textPrimary : AppTheme.textMuted,
                fontSize: 13.5,
                height: 1.55,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String value;
  final String label;
  const _StatTile({required this.icon, required this.value, required this.label, this.color = AppTheme.accent});

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: AppTheme.heading(fontSize: 20, color: AppTheme.textPrimary).copyWith(height: 1.1)),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, style: const TextStyle(color: AppTheme.textMuted, fontSize: 11.5)),
          ),
        ],
      ),
    );
  }
}

/// عدد المتصلين هسه من الأعضاء (من حضور الدردشة).
class _OnlineCountTile extends StatefulWidget {
  final List<String> members;
  const _OnlineCountTile({required this.members});

  @override
  State<_OnlineCountTile> createState() => _OnlineCountTileState();
}

class _OnlineCountTileState extends State<_OnlineCountTile> {
  final Map<String, StreamSubscription<bool>> _subs = {};
  final Set<String> _online = {};

  void _sync() {
    final chat = context.read<ChatService>();
    for (final uid in _subs.keys.toList()) {
      if (!widget.members.contains(uid)) {
        _subs.remove(uid)?.cancel();
        _online.remove(uid);
      }
    }
    for (final uid in widget.members) {
      _subs[uid] ??= chat.isOnline(uid).listen((on) {
        if (!mounted) return;
        setState(() => on ? _online.add(uid) : _online.remove(uid));
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _sync() : null);
  }

  @override
  void didUpdateWidget(covariant _OnlineCountTile old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    for (final s in _subs.values) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _StatTile(icon: Icons.wifi_tethering, color: AppTheme.success, value: '${_online.length}', label: 'متصلين هسه');
}

class _ClanChatButton extends StatelessWidget {
  const _ClanChatButton();

  @override
  Widget build(BuildContext context) {
    final unread = context.select<ChatService, bool>((c) => c.clanUnread);
    return ElevatedButton(
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChatHubScreen())),
      style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.forum, size: 24),
          const SizedBox(width: 10),
          Text('دردشة العشيرة', style: AppTheme.heading(fontSize: 18)),
          if (unread) ...[
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              decoration: BoxDecoration(
                color: AppTheme.dangerFill,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.frameDark, width: 1.5),
              ),
              child: const Text('جديد',
                  style: TextStyle(color: AppTheme.textPrimary, fontSize: 11.5, fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      ),
    );
  }
}

enum _Rank { leader, deputy, member }

class _MemberCard extends StatelessWidget {
  final String uid;
  final ChatPlayer? player;
  final _Rank rank;
  final bool isMe;

  /// القائد يشوف زر إدارة على بقية الأعضاء (تعيين النائب وعزله).
  final bool canManage;
  const _MemberCard({
    required this.uid,
    required this.player,
    required this.rank,
    required this.isMe,
    required this.canManage,
  });

  @override
  Widget build(BuildContext context) {
    final chat = context.read<ChatService>();
    return GestureDetector(
      onTap: isMe ? null : () => showPlayerSheet(context, uid),
      child: GamePanel(
        rim: isMe ? AppTheme.accent : null,
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 11),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                GamePortrait(image: null, fallbackIcon: Icons.person, size: 52, level: player?.level),
                Positioned(top: -3, left: -3, child: OnlineDot(uid: uid, size: 13)),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          player?.name ?? '...',
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.heading(fontSize: 16.5, color: AppTheme.goldLight),
                        ),
                      ),
                      if (isMe) const Text('  (انت)', style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      _RankChip(rank: rank),
                      const SizedBox(width: 8),
                      StreamBuilder<bool>(
                        stream: chat.isOnline(uid),
                        builder: (context, s) => Text(
                          s.data == true ? 'متصل' : 'غير متصل',
                          style: TextStyle(
                            color: s.data == true ? AppTheme.success : AppTheme.textMuted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (canManage)
              IconButton(
                tooltip: 'إدارة العضو',
                icon: const Icon(Icons.manage_accounts, color: AppTheme.accent),
                onPressed: () => _showMemberActions(context, uid, player?.name ?? '', rank),
              )
            else if (!isMe)
              const Icon(Icons.chevron_left, color: AppTheme.textMuted),
          ],
        ),
      ),
    );
  }
}

class _RankChip extends StatelessWidget {
  final _Rank rank;
  const _RankChip({required this.rank});

  @override
  Widget build(BuildContext context) {
    final (color, icon, label) = switch (rank) {
      _Rank.leader => (AppTheme.gold, Icons.workspace_premium, 'القائد'),
      _Rank.deputy => (AppTheme.accent, Icons.military_tech, 'نائب'),
      _Rank.member => (AppTheme.textMuted, Icons.shield_outlined, 'عضو'),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 1, 7, 2),
      decoration: BoxDecoration(
        color: AppTheme.frameDark.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 3),
          Text(label, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// ورقة إدارة العضو للقائد: ورقة اللاعب، وتعيين النائب أو عزله.
void _showMemberActions(BuildContext context, String uid, String name, _Rank rank) {
  final clan = context.read<ClanService>();
  final deputy = rank == _Rank.deputy;
  final full = !deputy && clan.deputyIds.length >= kClanMaxDeputies;
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => GameSheetFrame(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(
              leading: const GameEmblem(icon: Icons.manage_accounts, size: 40),
              title: name.isEmpty ? 'عضو' : name,
              subtitle: deputy ? 'نائب القائد' : 'عضو',
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: full
                  ? null
                  : () async {
                      Navigator.pop(ctx);
                      final err = await clan.setDeputy(uid, !deputy);
                      if (context.mounted) {
                        _toast(context, err ?? (deputy ? 'انعزل من النيابة' : 'صار نائب'));
                      }
                    },
              icon: Icon(deputy ? Icons.remove_moderator : Icons.military_tech),
              label: Text(deputy ? 'اعزله من النيابة' : 'عيّنه نائب'),
              style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            ),
            if (full) ...[
              const SizedBox(height: 6),
              const Text(
                'عندك 3 نواب. اعزل واحد أول.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                showPlayerSheet(context, uid);
              },
              icon: const Icon(Icons.person),
              label: const Text('ورقة اللاعب'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LeaveButton extends StatelessWidget {
  /// اسم أول نائب، اللي يستلم القيادة إذا طلع القائد.
  final String? successorName;
  const _LeaveButton({required this.successorName});

  @override
  Widget build(BuildContext context) {
    final clan = context.watch<ClanService>();
    final alone = clan.memberIds.length <= 1;
    if (clan.isLeader && !alone && clan.deputyIds.isEmpty) {
      return const Text(
        'انت قائد العشيرة: عيّن نائب حتى تگدر تطلع، والقيادة تنتقل له.',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
      );
    }
    final dissolve = clan.isLeader && alone;
    final handover = clan.isLeader && !alone;
    return OutlinedButton.icon(
      onPressed: () => _confirmLeave(context, dissolve, handover),
      icon: Icon(dissolve ? Icons.flag_outlined : Icons.logout, color: AppTheme.danger),
      label: Text(dissolve ? 'حل العشيرة' : 'مغادرة العشيرة', style: const TextStyle(color: AppTheme.danger)),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        side: BorderSide(color: AppTheme.danger.withValues(alpha: 0.6)),
      ),
    );
  }

  Future<void> _confirmLeave(BuildContext context, bool dissolve, bool handover) async {
    final yes = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GameSheetFrame(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetTitle(
                leading: const GameEmblem(icon: Icons.warning_amber_rounded, size: 40),
                title: dissolve ? 'تحل العشيرة؟' : 'تطلع من العشيرة؟',
                subtitle: dissolve
                    ? 'انت آخر واحد بيها، فراح تنحذف.'
                    : handover
                        ? 'القيادة تنتقل لنائبك ${successorName ?? ''}.'
                        : 'تقدر تنضم لعشيرة ثانية بعدين.',
              ),
              const SizedBox(height: 12),
              const Text(
                'تخسر دردشة العشيرة وفزعة جماعتك. قاعدتك وجيشك ومواردك تبقى مثل ما هي.',
                style: TextStyle(color: AppTheme.textPrimary, height: 1.5),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      child: const Text('لا، أبقى'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        backgroundColor: AppTheme.dangerFill,
                        foregroundColor: AppTheme.textPrimary,
                      ),
                      child: Text(dissolve ? 'احلها' : 'اطلع'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (yes != true || !context.mounted) return;
    final err = await context.read<ClanService>().leaveClan();
    if (err != null && context.mounted) _toast(context, err);
  }
}

void _showClanSettings(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const GameSheetFrame(child: _ClanSettingsSheet()),
  );
}

class _ClanSettingsSheet extends StatefulWidget {
  const _ClanSettingsSheet();

  @override
  State<_ClanSettingsSheet> createState() => _ClanSettingsSheetState();
}

class _ClanSettingsSheetState extends State<_ClanSettingsSheet> {
  late Color _color;
  late final TextEditingController _desc;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final clan = context.read<ClanService>();
    _color = clan.clanColor;
    _desc = TextEditingController(text: clan.description);
  }

  @override
  void dispose() {
    _desc.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final err = await context.read<ClanService>().updateClanProfile(color: _color, description: _desc.text);
    if (!mounted) return;
    setState(() => _saving = false);
    if (err != null) {
      _toast(context, err);
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final clan = context.read<ClanService>();
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 24, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(
            leading: ClanCrest(color: _color, size: 64, name: clan.clanName),
            title: 'تعديل العشيرة',
            subtitle: 'القائد وحده يغيّر الراية والوصف',
          ),
          const SizedBox(height: 10),
          const SectionLabel('لون الراية'),
          _ColorSwatches(selected: _color, onPick: (c) => setState(() => _color = c)),
          const SizedBox(height: 12),
          const SectionLabel('وصف العشيرة'),
          TextField(
            controller: _desc,
            maxLength: 140,
            maxLines: 3,
            minLines: 2,
            decoration: const InputDecoration(hintText: 'منو احنا وشنو نريد...'),
          ),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: _saving ? null : _save,
            style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            child: Text(_saving ? 'دا يحفظ...' : 'احفظ'),
          ),
        ],
      ),
    );
  }
}

// ── بلا عشيرة: الانضمام والتأسيس ─────────────────────────────────

class _ClanPortal extends StatelessWidget {
  const _ClanPortal();

  @override
  Widget build(BuildContext context) {
    final gold = context.select<ClanService, int>((c) => c.userGold);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBg,
        appBar: _clanAppBar(
          context,
          'العشائر',
          actions: [
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Center(child: ResourceAmount(resource: 'gold', amount: gold)),
            ),
          ],
          bottom: TabBar(
            indicatorColor: AppTheme.accent,
            labelColor: AppTheme.goldLight,
            unselectedLabelColor: AppTheme.textMuted,
            labelStyle: AppTheme.heading(fontSize: 16),
            tabs: const [Tab(text: 'انضم لعشيرة'), Tab(text: 'أسّس عشيرة')],
          ),
        ),
        body: const TabBarView(children: [_JoinTab(), _CreateTab()]),
      ),
    );
  }
}

class _JoinTab extends StatefulWidget {
  const _JoinTab();

  @override
  State<_JoinTab> createState() => _JoinTabState();
}

class _JoinTabState extends State<_JoinTab> {
  String _query = '';
  String? _joining;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _clans =
      FirebaseFirestore.instance.collection('clans').limit(100).snapshots();

  Future<void> _join(String id, String name) async {
    setState(() => _joining = id);
    final err = await context.read<ClanService>().joinClan(id);
    if (!mounted) return;
    setState(() => _joining = null);
    _toast(context, err ?? 'هلا بيك بعشيرة $name', ok: err == null);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: TextField(
            onChanged: (v) => setState(() => _query = v.trim()),
            decoration: const InputDecoration(
              hintText: 'دوّر على عشيرة بالاسم...',
              prefixIcon: Icon(Icons.search, color: AppTheme.accent),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'الانضمام بلا شرط مكان: تگدر تدخل أي عشيرة بالعراق.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _clans,
            builder: (context, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: AppTheme.accent));
              final docs = snap.data!.docs.where((d) {
                final name = (d.data()['name'] ?? '').toString();
                return _query.isEmpty || name.contains(_query);
              }).toList()
                ..sort((a, b) => ((b.data()['memberIds'] as List?)?.length ?? 0)
                    .compareTo((a.data()['memberIds'] as List?)?.length ?? 0));
              if (docs.isEmpty) {
                return Center(
                  child: Text(_query.isEmpty ? 'ماكو عشائر بعد. أسّس أول وحدة!' : 'ماكو عشيرة بهذا الاسم.',
                      style: const TextStyle(color: AppTheme.textMuted)),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                itemCount: docs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final d = docs[i].data();
                  final id = docs[i].id;
                  final name = (d['name'] ?? 'عشيرة').toString();
                  final color = Color((d['color'] as num?)?.toInt() ?? AppTheme.clanColors.first.toARGB32());
                  final count = (d['memberIds'] as List?)?.length ?? 0;
                  final cap = (d['memberCap'] as num?)?.toInt() ?? kClanMemberCapStart;
                  final desc = (d['description'] ?? '').toString();
                  final full = count >= cap;
                  return GamePanel(
                    rim: color,
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                    child: Row(
                      children: [
                        ClanCrest(color: color, size: 54, name: name),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.heading(fontSize: 17, color: AppTheme.goldLight)),
                              if (desc.isNotEmpty)
                                Text(desc,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Icon(Icons.groups, size: 15, color: full ? AppTheme.danger : AppTheme.accent),
                                  const SizedBox(width: 4),
                                  Text('$count/$cap عضو',
                                      style: TextStyle(
                                          color: full ? AppTheme.danger : AppTheme.textPrimary,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: full || _joining != null ? null : () => _join(id, name),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(78, 42),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: Text(full ? 'ممتلئة' : (_joining == id ? '...' : 'انضم')),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CreateTab extends StatefulWidget {
  const _CreateTab();

  @override
  State<_CreateTab> createState() => _CreateTabState();
}

class _CreateTabState extends State<_CreateTab> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  Color _color = AppTheme.clanColors.first;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    final name = _name.text.trim();
    final err = await context.read<ClanService>().createClan(name, _color, description: _desc.text);
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(context, err ?? 'تأسست عشيرة $name. انت قائدها!', ok: err == null);
  }

  @override
  Widget build(BuildContext context) {
    final gold = context.select<ClanService, int>((c) => c.userGold);
    final short = gold < kClanCreateGoldCost;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GamePanel(
            rim: _color,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
            child: Column(
              children: [
                ClanCrest(color: _color, size: 96, name: _name.text),
                const SizedBox(height: 8),
                Text(
                  _name.text.trim().isEmpty ? 'اسم عشيرتك' : _name.text.trim(),
                  style: AppTheme.heading(
                    fontSize: 22,
                    color: _name.text.trim().isEmpty ? AppTheme.textMuted : AppTheme.goldLight,
                  ),
                ),
                const Text('تصير قائدها، وتبدي بـ20 مقعد للأعضاء',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const SectionLabel('اسم العشيرة'),
          TextField(
            controller: _name,
            maxLength: 24,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'مثلاً: ولد الشعب'),
          ),
          const SectionLabel('الوصف (اختياري)'),
          TextField(
            controller: _desc,
            maxLength: 140,
            maxLines: 2,
            decoration: const InputDecoration(hintText: 'منو احنا وشنو نريد...'),
          ),
          const SectionLabel('لون الراية'),
          _ColorSwatches(selected: _color, onPick: (c) => setState(() => _color = c)),
          const SizedBox(height: 18),
          Row(
            children: [
              const Text('الكلفة', style: TextStyle(color: AppTheme.textMuted)),
              const SizedBox(width: 8),
              ResourceAmount(resource: 'gold', amount: kClanCreateGoldCost, iconSize: 22),
              if (short) ...[
                const SizedBox(width: 8),
                Text('عندك $gold', style: const TextStyle(color: AppTheme.danger, fontSize: 12.5)),
              ],
            ],
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: _busy || short || _name.text.trim().length < 2 ? null : _create,
            icon: const Icon(Icons.flag),
            label: Text(_busy ? 'دا يأسس...' : 'أسّس العشيرة'),
            style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(54)),
          ),
        ],
      ),
    );
  }
}
