import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/account_service.dart';
import '../../core/services/chat_service.dart';
import '../../core/models/chat_models.dart';
import '../../core/theme/app_theme.dart';
import '../../shared_widgets/game_widgets.dart';
import '../base/base_ui.dart' show GameSheetFrame;
import 'chat_screen.dart' show DmScreen;

/// صفحة لاعب مختصرة: الاسم والمستوى والعشيرة وهل هو متصل، ورسالة خاصة
/// وحظر وإبلاغ. ما بيها مكان قاعدته ولا زر "اعرضه على الخريطة" أبداً.
Future<void> showPlayerSheet(BuildContext context, String uid) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => GameSheetFrame(child: _PlayerSheet(uid: uid)),
  );
}

class _PlayerSheet extends StatelessWidget {
  final String uid;
  const _PlayerSheet({required this.uid});

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatService>();
    final me = chat.uid;
    final isMe = uid == me;
    final blocked = chat.blocked.contains(uid);
    final isGuest = context.watch<AccountService>().isGuest;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 22, 16, 16 + MediaQuery.of(context).padding.bottom),
      child: FutureBuilder<ChatPlayer>(
        future: chat.player(uid),
        initialData: chat.cachedPlayer(uid),
        builder: (context, snap) {
          final p = snap.data;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetTitle(
                leading: GamePortrait(image: null, fallbackIcon: Icons.person, size: 72, level: p?.level),
                title: p?.name ?? '...',
                subtitle: (p?.clanName.isNotEmpty ?? false) ? 'عشيرة ${p!.clanName}' : 'بلا عشيرة',
                trailing: StreamBuilder<bool>(
                  stream: chat.isOnline(uid),
                  builder: (context, s) => _OnlineChip(online: s.data == true),
                ),
              ),
              const SizedBox(height: 14),
              if (!isMe) ...[
                ElevatedButton.icon(
                  onPressed: blocked || isGuest
                      ? null
                      : () {
                          Navigator.pop(context);
                          Navigator.push(context, MaterialPageRoute(builder: (_) => DmScreen(otherUid: uid)));
                        },
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: Text(isGuest ? 'سجّل حتى تراسل' : 'رسالة خاصة'),
                  style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await chat.setBlocked(uid, !blocked);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(blocked ? 'انشال الحظر' : 'انحظر: ما تشوف رسائله وما يگدر يراسلك')),
                            );
                          }
                        },
                        icon: Icon(blocked ? Icons.lock_open : Icons.block),
                        label: Text(blocked ? 'شيل الحظر' : 'حظر'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await chat.report(target: uid, room: 'player');
                          if (context.mounted) {
                            Navigator.pop(context);
                            ScaffoldMessenger.of(context)
                                .showSnackBar(const SnackBar(content: Text('وصل البلاغ للإدارة. شكراً إلك')));
                          }
                        },
                        icon: const Icon(Icons.flag_outlined),
                        label: const Text('إبلاغ'),
                      ),
                    ),
                  ],
                ),
              ] else
                const Text('هذا انت.', textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textMuted)),
            ],
          );
        },
      ),
    );
  }
}

class _OnlineChip extends StatelessWidget {
  final bool online;
  const _OnlineChip({required this.online});

  @override
  Widget build(BuildContext context) {
    final color = online ? AppTheme.success : AppTheme.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.frameDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 9, color: color),
          const SizedBox(width: 5),
          Text(online ? 'متصل' : 'غير متصل', style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// نقطة "متصل" صغيرة فوق الصورة.
class OnlineDot extends StatelessWidget {
  final String uid;
  final double size;
  const OnlineDot({super.key, required this.uid, this.size = 11});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: context.read<ChatService>().isOnline(uid),
      builder: (context, s) => s.data == true
          ? Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: AppTheme.success,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.frameDark, width: 2),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// ألقاب سياسة الرسائل الخاصة.
String dmPolicyLabel(DmPolicy p) => switch (p) {
      DmPolicy.all => 'الكل',
      DmPolicy.clan => 'عشيرتي بس',
      DmPolicy.none => 'ماكو أحد',
    };
