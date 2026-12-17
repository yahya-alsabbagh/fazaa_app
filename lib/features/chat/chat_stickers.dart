/// ملصقات الدردشة: رسمة من رسومات اللعبة وعبارة عراقية. الرسالة تحمل المفتاح
/// بس (`ref`)، فأي مفتاح مو بالقائمة ما ينعرض.
class ChatSticker {
  final String key;
  final String image;
  final String caption;
  const ChatSticker(this.key, this.image, this.caption);
}

const List<ChatSticker> kChatStickers = [
  ChatSticker('hala', 'assets/images/base/base_256.png', 'هلا بالضلع'),
  ChatSticker('fazaa', 'assets/images/towers/tower_4.png', 'فزعة!'),
  ChatSticker('eashat', 'assets/images/ui/gem.png', 'عاشت إيدك'),
  ChatSticker('yalla', 'assets/images/types/truck.png', 'يلا نطلع'),
  ChatSticker('rich', 'assets/images/rss/gold.png', 'صرنا أغنياء'),
  ChatSticker('fire', 'assets/images/towers/tower_2.png', 'ولّعت!'),
  ChatSticker('target', 'assets/images/base/enemy_base_256.png', 'هدف جديد'),
  ChatSticker('shield', 'assets/images/towers/tower_5.png', 'تحصّنوا'),
  ChatSticker('iron', 'assets/images/rss/iron.png', 'حديد للضلوع'),
];

ChatSticker? stickerByKey(String? key) {
  for (final s in kChatStickers) {
    if (s.key == key) return s;
  }
  return null;
}
