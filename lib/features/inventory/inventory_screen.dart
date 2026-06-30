import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

class InventoryScreen extends StatelessWidget {
  const InventoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      appBar: AppBar(
        title: const Text('Inventory', style: TextStyle(color: AppTheme.neonCyan)),
        backgroundColor: AppTheme.surfaceDark,
        iconTheme: const IconThemeData(color: AppTheme.neonCyan),
      ),
      body: const Center(
        child: Text(
          'Inventory / Bag PlaceHolder',
          style: TextStyle(color: AppTheme.neonCyan, fontSize: 24),
        ),
      ),
    );
  }
}
