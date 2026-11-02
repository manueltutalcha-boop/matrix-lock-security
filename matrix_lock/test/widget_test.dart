import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:matrix_lock/main.dart';

void main() {
  testWidgets('shows the immersive matrix lock screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MatrixLockApp());

    expect(find.byType(MatrixLockScreen), findsOneWidget);
    expect(find.byType(MatrixEffect), findsOneWidget);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      Colors.black,
    );
  });

  testWidgets('closes after the volume-button passcode', (
    WidgetTester tester,
  ) async {
    var popRequested = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemNavigator.pop') {
            popRequested = true;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(const MatrixLockApp());
    for (final key in [
      LogicalKeyboardKey.audioVolumeUp,
      LogicalKeyboardKey.audioVolumeUp,
      LogicalKeyboardKey.audioVolumeDown,
      LogicalKeyboardKey.audioVolumeDown,
      LogicalKeyboardKey.audioVolumeDown,
    ]) {
      await tester.sendKeyDownEvent(key);
      await tester.sendKeyUpEvent(key);
    }

    expect(popRequested, isTrue);
  });
}
