import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/presentation/widgets/whatsapp_icon.dart';

void main() {
  testWidgets('WhatsAppIcon renders cleanly without errors', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: WhatsAppIcon(size: 24, color: Colors.green),
          ),
        ),
      ),
    );
    expect(find.byType(WhatsAppIcon), findsOneWidget);
  });
}
