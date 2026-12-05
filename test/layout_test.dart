import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semaforo_app/main.dart';

void main() {
  // Lenovo TB-X306F: 800x1280 px, ~1.33 de densidad.
  for (final size in const [Size(600, 960), Size(960, 600), Size(390, 800)]) {
    testWidgets('sin desbordes en ${size.width}x${size.height}', (t) async {
      t.view.physicalSize = size * 1.33;
      t.view.devicePixelRatio = 1.33;
      addTearDown(t.view.reset);

      await t.pumpWidget(const SemaforoApp());
      await t.pump(const Duration(milliseconds: 700));
      expect(t.takeException(), isNull);
      expect(find.text('VERDE'), findsOneWidget);
      expect(find.text('Portón Norte'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }
}
