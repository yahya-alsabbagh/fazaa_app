import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/chat_models.dart';
import '../../core/services/chat_service.dart';
import '../../core/theme/app_theme.dart';
import '../../shared_widgets/game_widgets.dart';
import '../base/base_ui.dart' show GameSheetFrame;
import '../clan/clan_screen.dart';
import 'chat_room_view.dart';
import 'player_sheet.dart';

/// شاشة الدردشة: العشيرة، ومجلس المدينة، والخاص، والمتصلين بمنطقتك.
class ChatHubScreen extends StatelessWidget {
  final int initialTab;
  const ChatHubScreen({super.key, this.initialTab = 0});

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatService>();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 4,
        initialIndex: initialTab,
        child: Scaffold(
          backgroundColor: AppTheme.scaffoldBg,
          appBar: AppBar(
            title: const Text('الدردشة'),
            actions: [
              IconButton(
                tooltip: 'الخصوصية',
                icon: const Icon(Icons.shield_outlined),
                onPressed: () => showPrivacySheet(context),
              ),
            ],
            bottom: TabBar(
              tabs: [
                _TabLabel('العشيرة', dot: chat.clanUnread),
                const _TabLabel('المدينة'),
                _TabLabel('الخاص', count: chat.unreadDms),
                const _TabLabel('القريبين'),
              ],
            ),
          ),
          body: const TabBarView(
            children: [_ClanTab(), _CityTab(), _DmListTab(), _NearbyTab()],
          ),
        ),
      ),
    );
  }
}

class _TabLabel extends StatelessWidget {
  final String text;
  final bool dot;
  final int count;
  const _TabLabel(this.text, {this.dot = false, this.count = 0});

  @override
  Widget build(BuildContext context) {
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text),
          if (count > 0) ...[
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(color: AppTheme.dangerFill, borderRadius: BorderRadius.circular(9)),
              child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
            ),
          ] else if (dot) ...[
            const SizedBox(width: 4),
            Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppTheme.dangerFill, shape: BoxShape.circle)),
          ],
        ],
      ),
    );
  }
}

/// رسالة بمكان المحتوى لما الغرفة مو متاحة (بلا عشيرة، بلا قاعدة...).
class _Placeholder extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;
  const _Placeholder({required this.icon, required this.title, required this.body, this.action});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: GamePanel(
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GameEmblem(icon: icon, size: 52),
            const SizedBox(height: 10),
            Text(title, style: AppTheme.heading(fontSize: 18, color: AppTheme.goldLight)),
            const SizedBox(height: 6),
            Text(body, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textMuted, fontSize: 13.5)),
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      ),
    );
  }
}

class _RoomHeader extends StatelessWidget {
  final IconData icon;
  final String text;
  const _RoomHeader({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: const BoxDecoration(
        color: AppTheme.surfaceDark,
        border: Border(bottom: BorderSide(color: AppTheme.frameDark)),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.accent, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5))),
        ],
      ),
    );
  }
}

class _ClanTab extends StatelessWidget {
  const _ClanTab();

  @override
  Widget build(BuildContext context) {
    final room = context.select<ChatService, String?>((c) => c.clanRoom);
    if (room == null) {
      return _Placeholder(
        icon: Icons.shield,
        title: 'ماعندك عشيرة',
        body: 'انضم لعشيرة أو أسّس وحدة حتى تحچي ويا ضلوعك.',
        action: ElevatedButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ClanScreen())),
          child: const Text('العشائر'),
        ),
      );
    }
    return Column(
      children: [
        const _RoomHeader(icon: Icons.lock_outline, text: 'غرفة ضلوع العشيرة بس. محد غيركم يقرأها.'),
        Expanded(child: ChatRoomView(room: room, emptyHint: 'اكتب لضلوعك أول رسالة!')),
      ],
    );
  }
}

class _CityTab extends StatelessWidget {
  const _CityTab();

  @override
  Widget build(BuildContext context) {
    final city = context.select<ChatService, ChatCity?>((c) => c.city);
    if (city == null) {
      return const _Placeholder(
        icon: Icons.location_city,
        title: 'مجلس المدينة',
        body: 'ثبّت قاعدتك على الخريطة حتى تدخل مجلس مدينتك.',
      );
    }
    return Column(
      children: [
        _RoomHeader(icon: Icons.location_city, text: 'مجلس ${city.name}: غرفة عامة لكل لاعبين المدينة. الرسائل تنمسح بعد 3 أيام.'),
        Expanded(child: ChatRoomView(room: 'city_${city.id}', emptyHint: 'مجلس ${city.name} ينتظر أول سالفة!')),
      ],
    );
  }
}

class _DmListTab extends StatelessWidget {
  const _DmListTab();

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatService>();
    final me = chat.uid;
    final threads = chat.threads.where((t) => !chat.blocked.contains(t.otherUid)).toList();
    if (threads.isEmpty || me == null) {
      return const _Placeholder(
        icon: Icons.chat_bubble_outline,
        title: 'ماكو محادثات بعد',
        body: 'اضغط على اسم أي لاعب بالدردشة أو بقائمة القريبين وراسله.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: threads.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final t = threads[i];
        final unread = t.unreadFor(me);
        return _PlayerTile(
          uid: t.otherUid,
          rim: unread ? AppTheme.accent : null,
          subtitle: '${t.from == me ? 'انت: ' : ''}${chat.config?.clean(t.last) ?? t.last}',
          trailing: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(_ago(t.at), style: TextStyle(color: unread ? AppTheme.accent : AppTheme.textMuted, fontSize: 11)),
              if (unread) ...[
                const SizedBox(height: 4),
                Container(width: 10, height: 10, decoration: const BoxDecoration(color: AppTheme.dangerFill, shape: BoxShape.circle)),
              ],
            ],
          ),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DmScreen(otherUid: t.otherUid))),
        );
      },
    );
  }
}

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'هسه';
  if (d.inMinutes < 60) return 'قبل ${d.inMinutes} د';
  if (d.inHours < 24) return 'قبل ${d.inHours} س';
  return 'قبل ${d.inDays} يوم';
}

class _NearbyTab extends StatelessWidget {
  const _NearbyTab();

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatService>();
    if (chat.zone == null) {
      return const _Placeholder(
        icon: Icons.near_me,
        title: 'المتصلين بمنطقتك',
        body: 'نحتاج موقعك حتى نعرف منطقتك. شغّل الموقع وارجع.',
      );
    }
    return Column(
      children: [
        _RoomHeader(
          icon: Icons.privacy_tip_outlined,
          text: chat.hideOnline
              ? 'انت مخفي: الناس ما تشوفك هنا. تگدر تغيرها من زر الخصوصية فوگ.'
              : 'المتصلين هسه بمنطقتك (حوالي 7 كم). ما نعرض مكان أحد ولا مسافته.',
        ),
        Expanded(
          child: StreamBuilder<List<String>>(
            stream: chat.zonePlayers(),
            builder: (context, snap) {
              final list = snap.data;
              if (list == null) return const Center(child: CircularProgressIndicator());
              if (list.isEmpty) {
                return const _Placeholder(
                  icon: Icons.groups,
                  title: 'محد متصل بمنطقتك هسه',
                  body: 'ارجع بعدين، أو احچي بمجلس المدينة.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: list.length + 1,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return SectionLabel('${list.length} متصل');
                  }
                  final uid = list[i - 1];
                  return _PlayerTile(
                    uid: uid,
                    online: true,
                    trailing: const Icon(Icons.chat_bubble_outline, color: AppTheme.accent),
                    onTap: () => showPlayerSheet(context, uid),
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

/// سطر لاعب: صورة، واسم ومستوى، ووصف اختياري.
class _PlayerTile extends StatelessWidget {
  final String uid;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback onTap;
  final Color? rim;
  final bool online;

  const _PlayerTile({required this.uid, required this.onTap, this.subtitle, this.trailing, this.rim, this.online = false});

  @override
  Widget build(BuildContext context) {
    final chat = context.read<ChatService>();
    return GestureDetector(
      onTap: onTap,
      child: GamePanel(
        rim: rim,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: FutureBuilder<ChatPlayer>(
          future: chat.player(uid),
          initialData: chat.cachedPlayer(uid),
          builder: (context, snap) {
            final p = snap.data;
            return Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    GamePortrait(image: null, fallbackIcon: Icons.person, size: 46),
                    Positioned(
                      left: -2,
                      bottom: -2,
                      child: online
                          ? const _StaticOnlineDot()
                          : OnlineDot(uid: uid),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(p?.name ?? '...',
                                overflow: TextOverflow.ellipsis, style: AppTheme.heading(fontSize: 15.5, color: AppTheme.goldLight)),
                          ),
                          if (p != null) ...[const SizedBox(width: 6), LevelBadge(p.level)],
                        ],
                      ),
                      if (subtitle != null || (p?.clanName.isNotEmpty ?? false))
                        Text(
                          subtitle ?? 'عشيرة ${p!.clanName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StaticOnlineDot extends StatelessWidget {
  const _StaticOnlineDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: AppTheme.success,
        shape: BoxShape.circle,
        border: Border.all(color: AppTheme.frameDark, width: 2),
      ),
    );
  }
}

/// محادثة خاصة ويّا لاعب.
class DmScreen extends StatelessWidget {
  final String otherUid;
  const DmScreen({super.key, required this.otherUid});

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatService>();
    final me = chat.uid;
    if (me == null) return const SizedBox.shrink();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBg,
        appBar: AppBar(
          centerTitle: false,
          titleSpacing: 0,
          title: GestureDetector(
            onTap: () => showPlayerSheet(context, otherUid),
            child: FutureBuilder<ChatPlayer>(
              future: chat.player(otherUid),
              initialData: chat.cachedPlayer(otherUid),
              builder: (context, snap) => Row(
                children: [
                  Flexible(child: Text(snap.data?.name ?? '...', overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 8),
                  StreamBuilder<bool>(
                    stream: chat.isOnline(otherUid),
                    builder: (context, s) => s.data == true
                        ? const Text('متصل', style: TextStyle(color: AppTheme.success, fontSize: 12.5))
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ),
        body: chat.blocked.contains(otherUid)
            ? _Placeholder(
                icon: Icons.block,
                title: 'حاظر هذا اللاعب',
                body: 'شيل الحظر من صفحته حتى ترجعون تحچون.',
                action: OutlinedButton(onPressed: () => showPlayerSheet(context, otherUid), child: const Text('صفحة اللاعب')),
              )
            : ChatRoomView(room: dmRoomId(me, otherUid), dmOther: otherUid, emptyHint: 'سلّم عليه!'),
      ),
    );
  }
}

/// إعدادات الخصوصية: أظهرني متصل، ومنو يراسلني، والمحظورين.
Future<void> showPrivacySheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const GameSheetFrame(child: _PrivacySheet()),
  );
}

class _PrivacySheet extends StatelessWidget {
  const _PrivacySheet();

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatService>();
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 22, 16, 16 + MediaQuery.of(context).padding.bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetTitle(
            leading: GameEmblem(icon: Icons.shield_outlined, size: 40),
            title: 'الخصوصية',
            subtitle: 'مكان قاعدتك ومكانك ما ينعرضون بالدردشة أبداً.',
          ),
          const SizedBox(height: 8),
          GamePanel(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: !chat.hideOnline,
              activeThumbColor: AppTheme.goldLight,
              activeTrackColor: AppTheme.success,
              title: const Text('أظهرني متصل'),
              subtitle: const Text('إذا طفيتها، محد يشوفك متصل ولا تطلع بقائمة القريبين.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
              onChanged: (v) => chat.setHideOnline(!v),
            ),
          ),
          const SizedBox(height: 12),
          const SectionLabel('منو يگدر يراسلني خاص'),
          Row(
            children: [
              for (final p in DmPolicy.values) ...[
                Expanded(
                  child: p == chat.dmPolicy
                      ? ElevatedButton(onPressed: () {}, style: _policyPad, child: _PolicyLabel(p))
                      : OutlinedButton(onPressed: () => chat.setDmPolicy(p), style: _policyPad, child: _PolicyLabel(p)),
                ),
                if (p != DmPolicy.values.last) const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 14),
          SectionLabel('المحظورين (${chat.blocked.length})'),
          if (chat.blocked.isEmpty)
            const Text('ماكو أحد محظور.', style: TextStyle(color: AppTheme.textMuted))
          else
            for (final uid in chat.blocked)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FutureBuilder<ChatPlayer>(
                  future: chat.player(uid),
                  initialData: chat.cachedPlayer(uid),
                  builder: (context, snap) => GamePanel(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(
                      children: [
                        Expanded(child: Text(snap.data?.name ?? '...', style: AppTheme.heading(fontSize: 15, color: AppTheme.goldLight))),
                        OutlinedButton(onPressed: () => chat.setBlocked(uid, false), child: const Text('شيل الحظر')),
                      ],
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

final _policyPad = ButtonStyle(padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 6, vertical: 12)));

/// عنوان زر سياسة الخاص بسطر واحد يصغر إذا ضاق الزر.
class _PolicyLabel extends StatelessWidget {
  final DmPolicy policy;
  const _PolicyLabel(this.policy);

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(dmPolicyLabel(policy), maxLines: 1, softWrap: false));
}
