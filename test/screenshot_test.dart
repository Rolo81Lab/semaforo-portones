@Tags(['screenshot'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semaforo_app/main.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    final b = File(f).readAsBytesSync();
    l.addFont(Future.value(ByteData.view(b.buffer)));
  }
  await l.load();
}

final _k = GlobalKey();

void main() {
  const dir = '/opt/flutter/bin/cache/artifacts/material_fonts';
  setUpAll(() async {
    await _font('Roboto', ['$dir/Roboto-Regular.ttf', '$dir/Roboto-Bold.ttf', '$dir/Roboto-Medium.ttf']);
    await _font('MaterialIcons', ['$dir/MaterialIcons-Regular.otf']);
  });
  if (!Directory(dir).existsSync()) return; // sólo para generar capturas localmente
  for (final e in {'vertical': const Size(600, 960), 'horizontal': const Size(960, 600)}.entries) {
    testWidgets('captura ${e.key}', (t) async {
      t.view.physicalSize = e.value * 1.33;
      t.view.devicePixelRatio = 1.33;
      addTearDown(t.view.reset);
      controller.lightPower = true;
      controller.lightGreen = true;
      controller.lightRed = false;
      controller.lightError = null;
      controller.greenUntil = DateTime.now().add(const Duration(seconds: 24));
      await t.pumpWidget(RepaintBoundary(key: _k, child: const SemaforoApp()));
      await t.pump(const Duration(milliseconds: 100));
      await t.runAsync(() async {
        final ro = _k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await ro.toImage(pixelRatio: 1.33);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File('/home/user/shots/${e.key}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      await t.pumpWidget(const SizedBox());
    });
  }
}
