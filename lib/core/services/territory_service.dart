import 'package:flutter/material.dart';

class TerritoryService extends ChangeNotifier {
  int _ownedCount = 0;

  int get ownedCount => _ownedCount;

  void updateCount(int count) {
    if (_ownedCount != count) {
      _ownedCount = count;
      notifyListeners();
    }
  }
}
