import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/main.dart';

void main() {
  testWidgets('app launches and shows the home screen', (tester) async {
    await tester.pumpWidget(const PoseCamApp());

    expect(find.text('PoseCam'), findsOneWidget);
    expect(find.textContaining('Recreate any photo'), findsOneWidget);
    expect(find.byKey(const Key('openCamera')), findsOneWidget);
  });
}
