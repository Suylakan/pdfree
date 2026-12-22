import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Gerçek pencerede çalışan testleri pencerenin odağından bağımsız kılar.
///
/// Test sırasında başka bir pencere öne geçerse işletim sistemi "arka planda" bildirir;
/// Flutter klavye odağını askıya alır ve o anda gönderilen Ctrl+Z / Ctrl+Y kaybolur.
/// Testler tuşları kendileri gönderdiği için bu bildirimler yok sayılır.
void ignoreWindowFocusChanges(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  SystemChannels.lifecycle.setMessageHandler((_) async => null);
  tester.binding.platformDispatcher.onViewFocusChange = (_) {};
  addTearDown(tester.binding.platformDispatcher.clearAllTestValues);
}
