import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';

import '../../core/services/army_service.dart';
import '../../core/services/clan_service.dart';
import '../../core/services/player_base_service.dart';
import '../../core/services/resource_service.dart';
import 'settings_screen.dart';

import 'package:firebase_auth/firebase_auth.dart';

class StatusCard extends StatefulWidget {
  final String playerName;
  final int powerLevel;

  const StatusCard({
    super.key,
    required this.playerName,
    required this.powerLevel,
  });

  @override
  State<StatusCard> createState() => _StatusCardState();
}

class _StatusCardState extends State<StatusCard> {
  Uint8List? _profileImageBytes;
  late String _currentName;
  bool _isCopied = false;

  @override
  void initState() {
    super.initState();
    _currentName = widget.playerName;
  }

  @override
  void didUpdateWidget(covariant StatusCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playerName != oldWidget.playerName) {
      setState(() {
        _currentName = widget.playerName;
      });
    }
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,       // Compress to prevent memory overflow on web
      maxHeight: 512,
      imageQuality: 75,
    );
    if (pickedFile != null) {
      final bytes = await pickedFile.readAsBytes();
      setState(() {
        _profileImageBytes = bytes;
      });
    }
  }

  Future<void> _editName() async {
    final TextEditingController controller = TextEditingController(text: _currentName);
    
    final newName = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: AppTheme.scaffoldBg.withValues(alpha: 0.9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppTheme.neonCyan, width: 2),
          ),
          title: Text(
            'تغيير الاسم',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: AppTheme.neonCyan,
                  fontWeight: FontWeight.bold,
                ),
            textAlign: TextAlign.center,
          ),
          content: Directionality(
            textDirection: TextDirection.rtl,
            child: TextField(
              controller: controller,
              style: const TextStyle(color: Colors.white),
              textDirection: TextDirection.rtl,
              decoration: InputDecoration(
                enabledBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: AppTheme.neonCyan),
                ),
                focusedBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: AppTheme.neonCyan, width: 2),
                ),
                hintText: 'أدخل الاسم الجديد',
                hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
              ),
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceEvenly,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء', style: TextStyle(color: AppTheme.cyberRed)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('حفظ', style: TextStyle(color: AppTheme.neonCyan, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );

    if (newName != null && newName.trim().isNotEmpty) {
      final finalName = newName.trim();
      
      // Update globally via ClanService
      final error = await context.read<ClanService>().updatePlayerName(finalName);
      
      if (error == null) {
        setState(() {
          _currentName = finalName;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم حفظ الاسم بنجاح'), backgroundColor: Colors.green),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('فشل الحفظ: $error'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  void _showProfileSheet() {
    bool isCopiedId = false;
    showDialog(
      context: context,
      builder: (context) {
        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(16),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 400),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppTheme.scaffoldBg.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppTheme.neonCyan, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.neonCyan.withValues(alpha: 0.2),
                    blurRadius: 20,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
              children: [
                // Header Row
                Directionality(
                  textDirection: TextDirection.rtl,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Avatar
                      GestureDetector(
                        onTap: () async {
                          Navigator.pop(context); // Close sheet before picking
                          await _pickImage();
                          if (mounted) _showProfileSheet(); // Reopen after picking
                        },
                        child: Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: AppTheme.cyberRed, width: 3),
                            color: AppTheme.surfaceDark,
                            image: _profileImageBytes != null
                                ? DecorationImage(
                                    image: MemoryImage(_profileImageBytes!),
                                    fit: BoxFit.cover,
                                  )
                                : null,
                          ),
                          child: _profileImageBytes == null
                              ? const Icon(Icons.person, color: AppTheme.cyberRed, size: 40)
                              : null,
                        ),
                      ),
                      const SizedBox(width: 16),
                      // Info Column
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Name & Edit Icon
                            InkWell(
                              onTap: () async {
                                Navigator.pop(context);
                                await _editName();
                                if (mounted) _showProfileSheet();
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4.0),
                                child: Row(
                                  children: [
                                    Text(
                                      _currentName,
                                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                                            color: AppTheme.neonCyan,
                                            fontWeight: FontWeight.bold,
                                          ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Icon(Icons.edit, color: AppTheme.neonCyan, size: 18),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            // Energy Bar
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: widget.powerLevel / 100,
                                      backgroundColor: AppTheme.surfaceDark,
                                      color: widget.powerLevel > 50
                                          ? AppTheme.neonCyan
                                          : AppTheme.cyberRed,
                                      minHeight: 8,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${widget.powerLevel}%',
                                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            // ID & Clan
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'ID: ${FirebaseAuth.instance.currentUser?.uid.substring(0, 8) ?? "Unknown"}',
                                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                        color: Colors.white70,
                                      ),
                                ),
                                const SizedBox(width: 4),
                                StatefulBuilder(
                                  builder: (context, setLocalState) {
                                    return GestureDetector(
                                      onTap: () {
                                        final uid = FirebaseAuth.instance.currentUser?.uid;
                                        if (uid != null) {
                                          // Copy only the first 8 characters
                                          final shortId = uid.substring(0, 8);
                                          Clipboard.setData(ClipboardData(text: shortId));
                                          setLocalState(() {
                                            isCopiedId = true;
                                          });
                                          Future.delayed(const Duration(seconds: 2), () {
                                            if (mounted) {
                                              setLocalState(() {
                                                isCopiedId = false;
                                              });
                                            }
                                          });
                                        }
                                      },
                                      child: Icon(
                                        isCopiedId ? Icons.check : Icons.copy,
                                        size: 16,
                                        color: isCopiedId ? Colors.green : AppTheme.neonCyan,
                                      ),
                                    );
                                  },
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  '|  العشيرة: ${context.watch<ClanService>().clanName.isNotEmpty ? context.watch<ClanService>().clanName : "غير محدد"}',
                                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                        color: Colors.white70,
                                      ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Currency & Resources Row — كلها حية من Firestore عبر
                // ClanService (لا نص وهمي/ثابت — راجع resources.js).
                Directionality(
                  textDirection: TextDirection.rtl,
                  child: Consumer<ClanService>(
                    builder: (context, clan, child) {
                      final resources = clan.resources;
                      return Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _buildCurrencyItem(icon: Icons.monetization_on, label: 'ذهب: ${clan.userGold}', color: Colors.amber),
                          _buildResourceItem(
                            assetPath: 'assets/images/rss/iron.png',
                            label: 'حديد: ${resources['iron'] ?? 0}',
                            color: const Color(0xFF9AA5B1),
                          ),
                          _buildResourceItem(
                            assetPath: 'assets/images/rss/oil.png',
                            label: 'نفط: ${resources['oil'] ?? 0}',
                            color: const Color(0xFF3A2E1F),
                          ),
                          _buildResourceItem(
                            assetPath: 'assets/images/rss/scrap.png',
                            label: 'خردة: ${resources['electronicScrap'] ?? 0}',
                            color: const Color(0xFF00E5B0),
                          ),
                          _buildCurrencyItem(icon: Icons.bolt, label: 'طاقة: ${resources['energy'] ?? 0}', color: const Color(0xFFFFD54F)),
                          _buildCurrencyItem(icon: Icons.view_in_ar, label: 'فولاذ: ${resources['steel'] ?? 0}', color: const Color(0xFF90A4AE)),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 24),

                // Stats Grid
                Directionality(
                  textDirection: TextDirection.rtl,
                  child: GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 2.5,
                    // أرقام حية بس: مركز القيادة والمباني من القاعدة، والجيش من
                    // ArmyService، والجواهر من وثيقة اللاعب.
                    children: [
                      _buildStatCard('مركز القيادة', 'مستوى ${context.watch<PlayerBaseService>().hqLevel}',
                          Icons.location_city, AppTheme.neonCyan),
                      Builder(builder: (context) {
                        final base = context.watch<PlayerBaseService>();
                        final defs = context.watch<ResourceService>().config?.buildings ?? const [];
                        final built = defs.where((d) => base.buildingLevel(d.id) > 0).length;
                        return _buildStatCard('المباني', '$built من ${defs.length}', Icons.apartment, Colors.greenAccent);
                      }),
                      Builder(builder: (context) {
                        final units = context.watch<ArmyService>().unitsAt(DateTime.now());
                        final total = units.values.fold<int>(0, (a, b) => a + b);
                        return _buildStatCard('الجيش', '$total', Icons.groups_2, AppTheme.cyberRed);
                      }),
                      _buildStatCard('الجواهر', '${context.watch<ClanService>().gems}', Icons.diamond,
                          const Color(0xFFB47CFF)),
                    ],
                  ),
                ),
                const SizedBox(height: 32),

                // Action Buttons
                Directionality(
                  textDirection: TextDirection.rtl,
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildActionButton(
                          label: 'لوحة المتصدرين 🏆',
                          icon: Icons.leaderboard,
                          color: Colors.amber,
                          onTap: () {},
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _buildActionButton(
                          label: 'الإعدادات',
                          icon: Icons.settings,
                          color: AppTheme.neonCyan,
                          onTap: () {
                            Navigator.pop(context); // Close bottomsheet
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (context) => const SettingsScreen()),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            ),
          ),
        ));
      },
    );
  }

  Widget _buildResourceItem({required String assetPath, required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(assetPath, width: 20, height: 20),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrencyItem({required IconData icon, required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                Text(
                  value,
                  style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({required String label, required IconData icon, required Color color, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.surfaceDark.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.2),
              blurRadius: 10,
              spreadRadius: 1,
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(color: color, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: _showProfileSheet,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.scaffoldBg.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.neonCyan, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: AppTheme.neonCyan.withValues(alpha: 0.25),
              blurRadius: 16,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Row(
          children: [
            // Avatar
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.cyberRed, width: 2),
                color: AppTheme.surfaceDark,
                image: _profileImageBytes != null
                    ? DecorationImage(
                        image: MemoryImage(_profileImageBytes!),
                        fit: BoxFit.cover,
                      )
                    : null,
              ),
              child: _profileImageBytes == null
                  ? const Icon(Icons.person, color: AppTheme.cyberRed, size: 24)
                  : null,
            ),
            const SizedBox(width: 12),

            // Player info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Directionality(
                    textDirection: TextDirection.rtl,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _currentName,
                          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                                color: AppTheme.neonCyan,
                              ),
                        ),
                        Row(
                          children: [
                            Text(
                              'الأراضي المحتلة: 0',
                              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: Colors.white70,
                                  fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.map, size: 14, color: AppTheme.neonCyan),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: widget.powerLevel / 100,
                            backgroundColor: AppTheme.surfaceDark,
                            color: widget.powerLevel > 50
                                ? AppTheme.neonCyan
                                : AppTheme.cyberRed,
                            minHeight: 6,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${widget.powerLevel}%',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Signal icon
            const SizedBox(width: 8),
            Icon(
              Icons.signal_cellular_alt,
              color: AppTheme.neonCyan.withValues(alpha: 0.8),
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}
