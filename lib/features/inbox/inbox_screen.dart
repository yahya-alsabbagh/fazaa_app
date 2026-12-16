import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart' as intl;
import '../../core/services/inbox_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/models/inbox_message.dart';
import '../combat/battle_reports.dart';

class InboxScreen extends StatelessWidget {
  const InboxScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Text(
            'الرسائل',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontFamily: 'Cairo',
            ),
          ),
          centerTitle: true,
          actions: [
            IconButton(
              icon: const Icon(Icons.done_all, color: AppTheme.accent),
              tooltip: 'تحديد الكل كمقروء',
              onPressed: () {
                context.read<InboxService>().markAllAsRead();
              },
            ),
            IconButton(
              icon: const Icon(Icons.delete_sweep, color: AppTheme.danger),
              tooltip: 'مسح كل الرسائل',
              onPressed: () {
                _confirmDeleteAll(context);
              },
            ),
          ],
          bottom: const TabBar(
            indicatorColor: AppTheme.accent,
            labelColor: AppTheme.accent,
            unselectedLabelColor: Colors.white54,
            labelStyle: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
            isScrollable: true,
            tabAlignment: TabAlignment.center,
            tabs: [
              Tab(text: 'المعارك'),
              Tab(text: 'رسائل النظام'),
              Tab(text: 'صندوق الوارد'),
              Tab(text: 'الرسائل المرسلة'),
            ],
          ),
        ),
        body: Consumer<InboxService>(
          builder: (context, inboxService, child) {
            final systemMessages = inboxService.messages.where((m) => m.type == 'system').toList();
            final inboxMessages = inboxService.messages.where((m) => m.type == 'user').toList();
            final sentMessages = inboxService.messages.where((m) => m.type == 'sent').toList();

            return TabBarView(
              children: [
                const BattleReportsList(),
                _buildMessageList(context, inboxService, systemMessages),
                _buildMessageList(context, inboxService, inboxMessages),
                _buildMessageList(context, inboxService, sentMessages),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildMessageList(BuildContext context, InboxService inboxService, List<InboxMessage> messages) {
    if (messages.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inbox_outlined, size: 64, color: Colors.white54),
            SizedBox(height: 16),
            Text(
              'لا توجد رسائل حالياً',
              style: TextStyle(color: Colors.white54, fontSize: 18, fontFamily: 'Cairo'),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: messages.length,
      itemBuilder: (context, index) {
        final message = messages[index];
        final dateFormat = intl.DateFormat('yyyy-MM-dd HH:mm');

        return Card(
          color: message.isRead 
              ? AppTheme.surfaceDark 
              : AppTheme.accent.withValues(alpha: 0.1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: message.isRead 
                  ? Colors.white10 
                  : AppTheme.accent.withValues(alpha: 0.5),
            ),
          ),
          margin: const EdgeInsets.only(bottom: 12),
          child: ExpansionTile(
            onExpansionChanged: (expanded) {
              if (expanded && !message.isRead) {
                inboxService.markAsRead(message.id);
              }
            },
            leading: Icon(
              message.isRead ? Icons.mark_email_read_outlined : Icons.mark_email_unread,
              color: message.isRead ? Colors.white54 : AppTheme.accent,
            ),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline, color: AppTheme.danger),
              onPressed: () {
                inboxService.deleteMessage(message.id);
              },
            ),
            title: Text(
              message.title,
              style: TextStyle(
                color: message.isRead ? Colors.white70 : Colors.white,
                fontWeight: message.isRead ? FontWeight.normal : FontWeight.bold,
                fontFamily: 'Cairo',
              ),
            ),
            subtitle: Text(
              dateFormat.format(message.createdAt),
              style: const TextStyle(color: Colors.white38, fontSize: 12),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    message.body,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      height: 1.5,
                      fontFamily: 'Cairo',
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _confirmDeleteAll(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceDark,
          title: const Text('تأكيد الحذف', style: TextStyle(color: AppTheme.danger, fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
          content: const Text('هل أنت متأكد من مسح جميع الرسائل من صندوق الوارد؟', style: TextStyle(color: Colors.white, fontFamily: 'Cairo')),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء', style: TextStyle(color: Colors.white54, fontFamily: 'Cairo')),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.danger),
              onPressed: () {
                context.read<InboxService>().deleteAllMessages();
                Navigator.of(ctx).pop();
              },
              child: const Text('حذف الكل', style: TextStyle(color: Colors.white, fontFamily: 'Cairo')),
            ),
          ],
        );
      },
    );
  }
}
