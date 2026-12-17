import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/models/chat_models.dart';
import '../../core/services/account_service.dart';
import '../../core/services/chat_service.dart';
import '../../core/theme/app_theme.dart';
import '../../shared_widgets/game_widgets.dart';
import '../../shared_widgets/guest_banner.dart';
import 'chat_stickers.dart';
import 'player_sheet.dart';

/// غرفة دردشة: الرسائل (الأحدث تحت)، و"دا يكتب"، وشريط الكتابة والملصقات.
/// [dmOther] للمحادثة الخاصة: يظهر "شافها" تحت آخر رسالة مني.
class ChatRoomView extends StatefulWidget {
  final String room;
  final String? dmOther;
  final String emptyHint;

  const ChatRoomView({super.key, required this.room, this.dmOther, this.emptyHint = 'ماكو رسائل بعد. اكتب أول رسالة!'});

  @override
  State<ChatRoomView> createState() => _ChatRoomViewState();
}

class _ChatRoomViewState extends State<ChatRoomView> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late ChatService _chat;
  StreamSubscription<List<ChatMessage>>? _sub;
  List<ChatMessage> _live = const [];
  List<ChatMessage> _older = const [];
  bool _loaded = false;
  bool _loadingOlder = false;
  bool _noMoreOlder = false;
  bool _stickers = false;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _chat = context.read<ChatService>();
    _listen();
    _scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(ChatRoomView old) {
    super.didUpdateWidget(old);
    if (old.room != widget.room) {
      _older = const [];
      _noMoreOlder = false;
      _loaded = false;
      _listen();
    }
  }

  void _listen() {
    _sub?.cancel();
    _sub = _chat.messages(widget.room).listen((list) {
      if (!mounted) return;
      setState(() {
        _live = list;
        _loaded = true;
      });
      _chat.markRead(widget.room);
    }, onError: (e) {
      if (mounted) setState(() => _loaded = true);
    });
  }

  /// القائمة معكوسة: آخر القائمة (فوق) = أقدم الرسائل.
  void _onScroll() {
    if (_loadingOlder || _noMoreOlder || !_scroll.hasClients) return;
    if (_scroll.position.pixels < _scroll.position.maxScrollExtent - 200) return;
    final all = [..._older, ..._live];
    if (all.length < 40) return;
    _loadingOlder = true;
    _chat.olderMessages(widget.room, all.first.id).then((more) {
      if (!mounted) return;
      setState(() {
        _older = [...more, ..._older];
        _noMoreOlder = more.isEmpty;
      });
    }).whenComplete(() => _loadingOlder = false);
  }

  Future<void> _send({ChatKind kind = ChatKind.text, String? ref}) async {
    if (_sending) return;
    final text = kind == ChatKind.text ? _input.text : '';
    if (kind == ChatKind.text && text.trim().isEmpty) return;
    setState(() => _sending = true);
    final err = await _chat.send(widget.room, kind: kind, text: text, ref: ref);
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (err == null) {
        if (kind == ChatKind.text) _input.clear();
        _stickers = false;
      }
    });
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    } else if (_scroll.hasClients) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = context.select<ChatService, String?>((c) => c.uid);
    final blocked = context.select<ChatService, Set<String>>((c) => c.blocked);
    final all = [..._older, ..._live].where((m) => !blocked.contains(m.uid)).toList();
    final isGuest = context.watch<AccountService>().isGuest;

    return Column(
      children: [
        Expanded(
          child: !_loaded
              ? const Center(child: CircularProgressIndicator())
              : all.isEmpty
                  ? _EmptyRoom(hint: widget.emptyHint)
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      itemCount: all.length,
                      itemBuilder: (context, i) {
                        final m = all[all.length - 1 - i];
                        final prev = i + 1 < all.length ? all[all.length - 2 - i] : null;
                        final grouped = prev != null && prev.uid == m.uid && m.at.difference(prev.at).inMinutes < 3;
                        final mine = m.uid == me;
                        final lastMine = mine && i == 0 && widget.dmOther != null;
                        return _MessageRow(
                          message: m,
                          mine: mine,
                          grouped: grouped,
                          room: widget.room,
                          seenFooter: lastMine ? widget.dmOther : null,
                        );
                      },
                    ),
        ),
        _TypingLine(room: widget.room),
        if (isGuest)
          const _GuestComposer()
        else ...[
          if (_stickers) _StickerPicker(onPick: (s) => _send(kind: ChatKind.sticker, ref: s.key)),
          _Composer(
            controller: _input,
            sending: _sending,
            stickersOpen: _stickers,
            onToggleStickers: () => setState(() => _stickers = !_stickers),
            onSend: () => _send(),
            onTyping: () => _chat.markTyping(widget.room),
          ),
        ],
      ],
    );
  }
}

class _EmptyRoom extends StatelessWidget {
  final String hint;
  const _EmptyRoom({required this.hint});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const GameEmblem(icon: Icons.forum, size: 56),
            const SizedBox(height: 12),
            Text(hint, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textMuted, fontSize: 14)),
          ],
        ),
      ),
    );
  }
}

String _hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// رسالة وحدة. رسائلي على جهة النهاية (يسار بالعربي) بلون رملي، ورسائل
/// غيري على جهة البداية ويّا صورة واسم ومستوى. الضغط المطوّل يفتح الخيارات.
class _MessageRow extends StatelessWidget {
  final ChatMessage message;
  final bool mine;
  final bool grouped;
  final String room;
  final String? seenFooter;

  const _MessageRow({required this.message, required this.mine, required this.grouped, required this.room, this.seenFooter});

  @override
  Widget build(BuildContext context) {
    final chat = context.read<ChatService>();
    final cfg = context.select<ChatService, ChatConfig?>((c) => c.config);
    final player = chat.cachedPlayer(message.uid);

    Widget body;
    switch (message.kind) {
      case ChatKind.sticker:
        final s = stickerByKey(message.ref);
        body = s == null ? const SizedBox.shrink() : _StickerBody(sticker: s);
      case ChatKind.report:
        body = _Bubble(
          mine: mine,
          time: message.at,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.military_tech, color: AppTheme.gold, size: 22),
              const SizedBox(width: 6),
              Flexible(child: Text(cfg?.clean(message.text) ?? message.text, style: const TextStyle(color: AppTheme.textPrimary, fontSize: 14))),
            ],
          ),
        );
      case ChatKind.text:
        body = _Bubble(
          mine: mine,
          time: message.at,
          child: Text(cfg?.clean(message.text) ?? message.text, style: const TextStyle(color: AppTheme.textPrimary, fontSize: 15, height: 1.35)),
        );
    }

    final avatar = mine
        ? const SizedBox.shrink()
        : SizedBox(
            width: 38,
            child: grouped
                ? null
                : GestureDetector(
                    onTap: () => showPlayerSheet(context, message.uid),
                    child: const _Avatar(size: 36),
                  ),
          );

    final header = (mine || grouped)
        ? null
        : FutureBuilder<ChatPlayer>(
            future: chat.player(message.uid),
            initialData: player,
            builder: (context, snap) {
              final p = snap.data;
              return GestureDetector(
                onTap: () => showPlayerSheet(context, message.uid),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 3, right: 4, left: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(p?.name ?? '...',
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.heading(fontSize: 13, color: AppTheme.goldLight)),
                      ),
                      if (p != null) ...[const SizedBox(width: 5), LevelBadge(p.level, fontSize: 10)],
                    ],
                  ),
                ),
              );
            },
          );

    return GestureDetector(
      onLongPress: () => _showMessageActions(context, message, room, mine),
      child: Padding(
        padding: EdgeInsets.only(top: grouped ? 2 : 10),
        child: Row(
          mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            avatar,
            if (!mine) const SizedBox(width: 6),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.74),
                child: Column(
                  crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    if (header != null) header,
                    body,
                    if (seenFooter != null) _SeenLine(room: room, other: seenFooter!, after: message.at),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final double size;
  const _Avatar({this.size = 36});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(colors: [AppTheme.portraitGlow, AppTheme.portraitEdge]),
        border: Border.all(color: AppTheme.accent, width: 1.5),
      ),
      child: Icon(Icons.person, color: AppTheme.goldLight, size: size * 0.6),
    );
  }
}

class _Bubble extends StatelessWidget {
  final bool mine;
  final Widget child;
  final DateTime time;
  const _Bubble({required this.mine, required this.child, required this.time});

  @override
  Widget build(BuildContext context) {
    const r = Radius.circular(14);
    const tight = Radius.circular(4);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: mine
              ? [AppTheme.successFill, AppTheme.successFillDark]
              : [AppTheme.panelTop, AppTheme.panelBottom],
        ),
        borderRadius: BorderRadiusDirectional.only(
          topStart: mine ? r : tight,
          topEnd: mine ? tight : r,
          bottomStart: r,
          bottomEnd: r,
        ),
        border: Border.all(color: AppTheme.frameDark, width: 1.2),
        boxShadow: const [BoxShadow(color: AppTheme.shadow, blurRadius: 4, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          const SizedBox(height: 2),
          Text(_hhmm(time), style: TextStyle(color: AppTheme.textPrimary.withValues(alpha: 0.55), fontSize: 10.5)),
        ],
      ),
    );
  }
}

class _StickerBody extends StatelessWidget {
  final ChatSticker sticker;
  const _StickerBody({required this.sticker});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 120,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(sticker.image, height: 92, fit: BoxFit.contain),
          Transform.translate(
            offset: const Offset(0, -6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: AppTheme.frameDark,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: AppTheme.accent, width: 1.4),
              ),
              child: Text(sticker.caption, style: AppTheme.heading(fontSize: 14, color: AppTheme.goldLight)),
            ),
          ),
        ],
      ),
    );
  }
}

class _SeenLine extends StatelessWidget {
  final String room;
  final String other;
  final DateTime after;
  const _SeenLine({required this.room, required this.other, required this.after});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DateTime?>(
      stream: context.read<ChatService>().seenBy(room, other),
      builder: (context, snap) {
        final seen = snap.data != null && !snap.data!.isBefore(after);
        return Padding(
          padding: const EdgeInsets.only(top: 2, left: 4, right: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.done_all, size: 14, color: seen ? AppTheme.statDefense : AppTheme.textMuted),
              const SizedBox(width: 3),
              Text(seen ? 'شافها' : 'وصلت', style: const TextStyle(color: AppTheme.textMuted, fontSize: 11)),
            ],
          ),
        );
      },
    );
  }
}

class _TypingLine extends StatelessWidget {
  final String room;
  const _TypingLine({required this.room});

  @override
  Widget build(BuildContext context) {
    final chat = context.read<ChatService>();
    return StreamBuilder<List<String>>(
      stream: chat.typing(room),
      builder: (context, snap) {
        final who = snap.data ?? const [];
        if (who.isEmpty) return const SizedBox.shrink();
        return FutureBuilder<ChatPlayer>(
          future: chat.player(who.first),
          builder: (context, p) {
            final name = p.data?.name ?? 'أحد';
            final more = who.length > 1 ? ' و${who.length - 1} غيره' : '';
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text('$name$more يكتب...', style: const TextStyle(color: AppTheme.accent, fontSize: 12, fontStyle: FontStyle.italic)),
              ),
            );
          },
        );
      },
    );
  }
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final bool sending;
  final bool stickersOpen;
  final VoidCallback onToggleStickers;
  final VoidCallback onSend;
  final VoidCallback onTyping;

  const _Composer({
    required this.controller,
    required this.sending,
    required this.stickersOpen,
    required this.onToggleStickers,
    required this.onSend,
    required this.onTyping,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(8, 8, 8, 8 + MediaQuery.of(context).padding.bottom),
      decoration: const BoxDecoration(
        color: AppTheme.panelBottom,
        border: Border(top: BorderSide(color: AppTheme.frameDark, width: 1.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(
            width: 44,
            height: 44,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(44, 44)),
              onPressed: onToggleStickers,
              child: Icon(stickersOpen ? Icons.keyboard : Icons.emoji_emotions_outlined, size: 24),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: controller,
              minLines: 1,
              maxLines: 4,
              maxLength: 500,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              onChanged: (_) => onTyping(),
              inputFormatters: [LengthLimitingTextInputFormatter(500)],
              decoration: const InputDecoration(
                hintText: 'اكتب رسالة...',
                counterText: '',
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              ),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 48,
            height: 44,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(48, 44)),
              onPressed: sending ? null : onSend,
              child: sending
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send, textDirection: TextDirection.rtl, size: 22),
            ),
          ),
        ],
      ),
    );
  }
}

class _StickerPicker extends StatelessWidget {
  final void Function(ChatSticker) onPick;
  const _StickerPicker({required this.onPick});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 200,
      decoration: const BoxDecoration(
        color: AppTheme.surfaceDark,
        border: Border(top: BorderSide(color: AppTheme.frameDark, width: 1.5)),
      ),
      child: GridView.count(
        crossAxisCount: 3,
        padding: const EdgeInsets.all(8),
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        children: [
          for (final s in kChatStickers)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onPick(s),
              child: Column(
                children: [
                  Expanded(child: Image.asset(s.image, fit: BoxFit.contain)),
                  Text(s.caption, style: AppTheme.heading(fontSize: 12.5, color: AppTheme.goldLight)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _GuestComposer extends StatelessWidget {
  const _GuestComposer();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.of(context).padding.bottom),
      color: AppTheme.panelBottom,
      child: Row(
        children: [
          const Icon(Icons.lock_outline, color: AppTheme.warning, size: 20),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('تگدر تقرأ كضيف. سجّل برقمك حتى تكتب.', style: TextStyle(color: AppTheme.textPrimary, fontSize: 13)),
          ),
          ElevatedButton(onPressed: () => showGuestRegistration(context), child: const Text('تسجيل')),
        ],
      ),
    );
  }
}

/// خيارات الرسالة بالضغط المطوّل: نسخ، ورسالة خاصة، وإبلاغ، وحظر.
void _showMessageActions(BuildContext context, ChatMessage m, String room, bool mine) {
  final chat = context.read<ChatService>();
  final messenger = ScaffoldMessenger.of(context);
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (sheet) => Directionality(
      textDirection: TextDirection.rtl,
      child: GamePanel(
        margin: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.text.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy, color: AppTheme.accent),
                title: const Text('نسخ'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: m.text));
                  Navigator.pop(sheet);
                  messenger.showSnackBar(const SnackBar(content: Text('انسخت')));
                },
              ),
            if (!mine) ...[
              ListTile(
                leading: const Icon(Icons.person, color: AppTheme.accent),
                title: const Text('صفحة اللاعب'),
                onTap: () {
                  Navigator.pop(sheet);
                  showPlayerSheet(context, m.uid);
                },
              ),
              ListTile(
                leading: const Icon(Icons.flag_outlined, color: AppTheme.warning),
                title: const Text('إبلاغ عن الرسالة'),
                onTap: () async {
                  Navigator.pop(sheet);
                  await chat.report(target: m.uid, room: room, message: m);
                  messenger.showSnackBar(const SnackBar(content: Text('وصل البلاغ للإدارة. شكراً إلك')));
                },
              ),
              ListTile(
                leading: const Icon(Icons.block, color: AppTheme.danger),
                title: const Text('حظر اللاعب', style: TextStyle(color: AppTheme.danger)),
                subtitle: const Text('ما تشوف رسائله، وما يگدر يراسلك'),
                onTap: () async {
                  Navigator.pop(sheet);
                  await chat.setBlocked(m.uid, true);
                  messenger.showSnackBar(const SnackBar(content: Text('انحظر')));
                },
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
