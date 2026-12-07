import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../core/theme/app_theme.dart';
import '../../core/services/clan_service.dart';
import '../../core/services/account_service.dart';
import '../../shared_widgets/guest_banner.dart';

class ClanScreen extends StatefulWidget {
  const ClanScreen({super.key});

  @override
  State<ClanScreen> createState() => _ClanScreenState();
}

class _ClanScreenState extends State<ClanScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _glowAnimation;

  // Primary Player Mock Data for Active Clan
  final List<Map<String, dynamic>> _clanMembers = [
    {
      'name': 'الزعيم', // Will be overridden in build()
      'role': 'Leader',
      'isOnline': true,
      'territories': 0,
    },
  ];

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _glowAnimation = Tween<double>(begin: 2.0, end: 12.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clanService = context.watch<ClanService>();
    
    // Dynamically update the mock member name to the real player's name
    if (_clanMembers.isNotEmpty) {
      _clanMembers[0]['name'] = clanService.playerName;
    }

    if (clanService.hasClan) {
      return _buildActiveClanView(context, clanService);
    }

    // الضيف لا يؤسس عشيرة ولا ينضم لها (السيرفر يرفض أيضاً) — docs/guest_mode.md
    if (context.watch<AccountService>().isGuest) {
      return _buildGuestLockedView(context);
    }

    return _buildPortalView(context, clanService);
  }

  Widget _buildGuestLockedView(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: AppTheme.neonCyan),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'بوابة العشائر',
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
        ),
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, color: Colors.orangeAccent, size: 56),
                const SizedBox(height: 16),
                const Text(
                  'العشائر للحسابات المسجّلة',
                  style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'سجّل برقم هاتفك حتى تأسس عشيرة أو تنضم لوحدة. تقدمك الحالي يبقى محفوظ.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 15),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () => showGuestRegistration(context),
                  icon: const Icon(Icons.phone_android),
                  label: const Text('التسجيل برقم الهاتف'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.neonCyan,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── 1. ACTIVE CLAN VIEW ───────────────────────────────────────
  Widget _buildActiveClanView(BuildContext context, ClanService clanService) {
    final clanColor = clanService.clanColor;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new, color: clanColor),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.exit_to_app, color: AppTheme.cyberRed, size: 28),
            onPressed: () => _showLeaveClanDialog(context, clanService),
          ),
          IconButton(
            icon: const Icon(Icons.palette, color: AppTheme.neonCyan, size: 34),
            onPressed: () => _showColorPicker(clanService),
          ),
        ],
        title: Text(
          'واجهة العشيرة',
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),

              // ── Header: Clan Name ──
              Center(
                child: Text(
                  clanService.clanName,
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    color: clanColor,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.5,
                    shadows: [
                      BoxShadow(
                        color: clanColor.withValues(alpha: 0.8),
                        blurRadius: 20,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 32),

              // ── Clan Stats Row ──
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildStatCard('قوة الضلوع', '4500', Icons.flash_on, clanColor),
                  _buildStatCard('الأراضي المسيطر عليها', '47', Icons.map, clanColor),
                ],
              ),
              const SizedBox(height: 32),

              // ── Invite Action Button ──
              AnimatedBuilder(
                animation: _glowAnimation,
                builder: (context, child) {
                  return GestureDetector(
                    onTap: () {
                      // Handle invite logic
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceDark.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: clanColor,
                          width: 2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: clanColor.withValues(alpha: 0.4),
                            blurRadius: _glowAnimation.value,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.person_add, color: clanColor),
                          const SizedBox(width: 12),
                          Text(
                            'دعوة ضلع جديد',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  color: clanColor,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1,
                                ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 32),

              // ── The Roster Title ──
              Text(
                'قائمة الضلوع',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Colors.white70,
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 16),

              // ── The Roster ListView ──
              Expanded(
                child: ListView.separated(
                  itemCount: _clanMembers.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 16),
                  itemBuilder: (context, index) {
                    final member = _clanMembers[index];
                    return _buildMemberCard(member, clanColor);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 2. PORTAL VIEW (JOiN / CREATE) ───────────────────────────────────────
  Widget _buildPortalView(BuildContext context, ClanService clanService) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, color: AppTheme.neonCyan),
            onPressed: () => Navigator.pop(context),
          ),
          title: Text(
            'بوابة العشائر',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
          ),
          bottom: const TabBar(
            indicatorColor: AppTheme.neonCyan,
            labelColor: AppTheme.neonCyan,
            unselectedLabelColor: Colors.white54,
            tabs: [
              Tab(text: 'الانضمام لعشيرة'),
              Tab(text: 'تأسيس عشيرة'),
            ],
          ),
          actions: [
            // Display User Gold
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Text(
                    '${clanService.userGold}',
                    style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.monetization_on, color: Colors.amber),
                ],
              ),
            )
          ],
        ),
        body: TabBarView(
          children: [
            _buildJoinTab(clanService),
            _buildCreateTab(clanService),
          ],
        ),
      ),
    );
  }

  Widget _buildJoinTab(ClanService clanService) {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Search Bar ──
          Container(
            decoration: BoxDecoration(
              color: AppTheme.surfaceDark.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.neonCyan.withValues(alpha: 0.5)),
            ),
            child: const TextField(
              style: TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'ابحث عن عشيرة...',
                hintStyle: TextStyle(color: Colors.white54),
                prefixIcon: Icon(Icons.search, color: AppTheme.neonCyan),
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'العشائر القريبة',
            style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 18),
          ),
          const SizedBox(height: 12),
          // ── Clan List ──
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('clans').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator(color: AppTheme.neonCyan));
                }

                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(child: Text('لا توجد عشائر حالياً.', style: TextStyle(color: Colors.white54)));
                }

                final clanDocs = snapshot.data!.docs;

                return ListView.separated(
                  itemCount: clanDocs.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final clanData = clanDocs[index].data() as Map<String, dynamic>;
                    final docId = clanDocs[index].id;
                    
                    final String clanName = clanData['name'] ?? 'عشيرة مجهولة';
                    final int colorValue = clanData['color'] ?? AppTheme.cyberRed.toARGB32();
                    final Color clanColor = Color(colorValue);
                    final int territories = clanData['territories'] ?? 0;
                    
                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceDark.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(16),
                        border: Border(left: BorderSide(color: clanColor, width: 4)),
                      ),
                      child: Row(
                        children: [
                          // Clan Avatar
                          Container(
                            width: 50,
                            height: 50,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: clanColor, width: 2),
                              color: AppTheme.scaffoldBg,
                            ),
                            child: Icon(Icons.security, color: clanColor, size: 28),
                          ),
                          const SizedBox(width: 16),
                          // Clan Details
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  clanName,
                                  style: TextStyle(color: clanColor, fontSize: 18, fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '$territories منطقة مستولى عليها',
                                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          // Join Button
                          ElevatedButton(
                            onPressed: () {
                              clanService.joinClan(docId);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: clanColor.withValues(alpha: 0.2),
                              foregroundColor: clanColor,
                              side: BorderSide(color: clanColor),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            child: const Text('انضمام', style: TextStyle(fontWeight: FontWeight.bold)),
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
      ),
    );
  }

  Widget _buildCreateTab(ClanService clanService) {
    return _CreateClanTab(clanService: clanService);
  }

  // ── HELPER WIDGETS ──────────────────────────────────────────

  Widget _buildStatCard(String label, String value, IconData icon, Color clanColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: clanColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Icon(icon, color: clanColor, size: 28),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMemberCard(Map<String, dynamic> member, Color clanColor) {
    final bool isLeader = member['role'] == 'Leader';
    final bool isOnline = member['isOnline'];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(16),
        border: Border(
          left: BorderSide(color: clanColor, width: 4),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          // Avatar
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: clanColor, width: 1.5),
              color: AppTheme.scaffoldBg,
            ),
            child: Icon(Icons.person, color: clanColor, size: 28),
          ),
          const SizedBox(width: 16),

          // Details
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      member['name'],
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (isLeader) ...[
                      const SizedBox(width: 8),
                      const Text('👑', style: TextStyle(fontSize: 16)),
                    ]
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.circle,
                      color: isOnline ? Colors.greenAccent : Colors.redAccent,
                      size: 10,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isOnline ? 'متصل' : 'غير متصل',
                      style: TextStyle(
                        color: isOnline ? Colors.greenAccent : Colors.redAccent,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Territories
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text(
                'المناطق',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    '${member['territories']}',
                    style: TextStyle(
                      color: clanColor,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.location_on, color: clanColor, size: 16),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showColorPicker(ClanService clanService) {
    Color tempColor = clanService.clanColor;

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              backgroundColor: AppTheme.surfaceDark,
              title: const Text(
                'اختر لون العشيرة',
                style:
                    TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              content: SingleChildScrollView(
                child: ColorPicker(
                  pickerColor: tempColor,
                  onColorChanged: (Color color) {
                    setState(() {
                      tempColor = color;
                    });
                  },
                  colorPickerWidth: 300,
                  pickerAreaHeightPercent: 0.7,
                  enableAlpha: false,
                  displayThumbColor: true,
                  paletteType: PaletteType.hsvWithHue,
                  pickerAreaBorderRadius:
                      const BorderRadius.all(Radius.circular(10)),
                ),
              ),
              actions: <Widget>[
                TextButton(
                  child: const Text('إلغاء',
                      style: TextStyle(color: Colors.white54)),
                  onPressed: () {
                    Navigator.of(context).pop();
                  },
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor:
                        tempColor, // Use tempColor for the button preview
                  ),
                  child: const Text('موافق',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () {
                    clanService.updateClanColor(tempColor);
                    Navigator.of(context).pop();
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showLeaveClanDialog(BuildContext context, ClanService clanService) {
    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceDark,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppTheme.cyberRed, width: 2),
          ),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: AppTheme.cyberRed),
              SizedBox(width: 8),
              Text('تأكيد المغادرة', style: TextStyle(color: AppTheme.cyberRed, fontWeight: FontWeight.bold)),
            ],
          ),
          content: const Text(
            'هل أنت متأكد من مغادرة العشيرة؟ ستفقد تحالفك وتعود أراضيك مستقلة!',
            style: TextStyle(color: Colors.white70, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              onPressed: () {
                clanService.leaveClan();
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.cyberRed,
              ),
              child: const Text('تأكيد الخروج', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
            ),
          ],
        );
      },
    );
  }
}

// ── 3. CREATE CLAN TAB WIDGET ──────────────────────────────────────────

class _CreateClanTab extends StatefulWidget {
  final ClanService clanService;
  
  const _CreateClanTab({required this.clanService});

  @override
  State<_CreateClanTab> createState() => _CreateClanTabState();
}

class _CreateClanTabState extends State<_CreateClanTab> {
  final TextEditingController _nameController = TextEditingController();
  Color _selectedColor = AppTheme.cyberRed;
  
  final List<Color> _availableColors = [
    AppTheme.cyberRed,
    AppTheme.neonCyan,
    Colors.purpleAccent,
    Colors.greenAccent,
    Colors.orangeAccent,
    Colors.yellowAccent,
  ];

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _handleCreate() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى إدخال اسم العشيرة', style: TextStyle(color: Colors.white)), backgroundColor: Colors.red),
      );
      return;
    }

    final success = await widget.clanService.createClan(name, _selectedColor);
    
    if (!mounted) return;
    
    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم تأسيس عشيرة "$name" بنجاح!', style: const TextStyle(color: Colors.white)), backgroundColor: Colors.green),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا تملك ذهب كافي! (مطلوب 100)', style: TextStyle(color: Colors.white)), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.shield, size: 80, color: Colors.white24),
          const SizedBox(height: 24),
          
          // ── Name Input ──
          const Text('اسم العشيرة', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: AppTheme.surfaceDark.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _selectedColor.withValues(alpha: 0.5)),
            ),
            child: TextField(
              controller: _nameController,
              style: TextStyle(color: _selectedColor, fontWeight: FontWeight.bold, fontSize: 18),
              textAlign: TextAlign.center,
              decoration: const InputDecoration(
                hintText: 'أدخل اسم العشيرة...',
                hintStyle: TextStyle(color: Colors.white24),
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              ),
            ),
          ),
          
          const SizedBox(height: 32),
          
          // ── Color Selection ──
          const Text('لون نيون العشيرة', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 16,
            runSpacing: 16,
            children: _availableColors.map((color) {
              final isSelected = _selectedColor == color;
              return GestureDetector(
                onTap: () {
                  setState(() {
                    _selectedColor = color;
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: isSelected ? 50 : 40,
                  height: isSelected ? 50 : 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    border: isSelected ? Border.all(color: Colors.white, width: 3) : null,
                    boxShadow: isSelected
                        ? [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 12, spreadRadius: 2)]
                        : [],
                  ),
                ),
              );
            }).toList(),
          ),
          
          const SizedBox(height: 48),
          
          // ── Create Button ──
          ElevatedButton(
            onPressed: _handleCreate,
            style: ElevatedButton.styleFrom(
              backgroundColor: _selectedColor,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              elevation: 8,
              shadowColor: _selectedColor.withValues(alpha: 0.5),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('تأسيس العشيرة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                SizedBox(width: 8),
                Text('(100', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white70)),
                SizedBox(width: 4),
                Icon(Icons.monetization_on, color: Colors.amber, size: 18),
                Text(')', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white70)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
