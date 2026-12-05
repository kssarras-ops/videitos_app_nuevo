// test/widget_test.dart
// Suite base de pruebas de widgets para Videitos App.
// Diseñada para no depender de servicios externos ni inicializaciones nativas
// frágiles durante el análisis/ejecución en CI o local, con logs detallados
// por paso y estructura lista para escalar a pruebas de componentes reales.

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void _logTest(String phase, String message) {
  debugPrint('🧪 [WidgetTest][$phase] $message');
}

/// Widget de prueba autocontenido para validar la infraestructura de
/// renderizado e interacción de Flutter sin acoplamiento a servicios externos.
class _SmokeTestHost extends StatefulWidget {
  const _SmokeTestHost();

  @override
  State<_SmokeTestHost> createState() => _SmokeTestHostState();
}

class _SmokeTestHostState extends State<_SmokeTestHost> {
  int _counter = 0;

  void _increment() {
    _logTest(
        'interaction', 'Incrementando contador: $_counter -> ${_counter + 1}');
    setState(() {
      _counter++;
    });
  }

  @override
  Widget build(BuildContext context) {
    _logTest('build', 'Construyendo _SmokeTestHost con counter=$_counter');
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        appBar: AppBar(title: const Text('Videitos App Test')),
        body: Center(
          child: Text(
            '$_counter',
            key: const Key('smoke_counter_text'),
            style: const TextStyle(fontSize: 32),
          ),
        ),
        floatingActionButton: FloatingActionButton(
          key: const Key('smoke_increment_button'),
          onPressed: _increment,
          child: const Icon(Icons.add),
        ),
      ),
    );
  }
}

void main() {
  setUpAll(() {
    _logTest(
        'setUpAll', '[Paso 0] Inicializando entorno de pruebas de widgets...');
  });

  tearDownAll(() {
    _logTest('tearDownAll', '[Final] Finalizando suite de pruebas de widgets.');
  });

  testWidgets(
    'Smoke test de renderizado e interacción de widgets en entorno aislado',
    (WidgetTester tester) async {
      _logTest('step-1',
          '[Paso 1/4] Montando _SmokeTestHost con tester.pumpWidget()...');
      await tester.pumpWidget(const _SmokeTestHost());
      await tester.pumpAndSettle();

      _logTest('step-2', '[Paso 2/4] Verificando estado inicial (0)...');
      expect(find.text('0'), findsOneWidget);
      expect(find.text('1'), findsNothing);

      _logTest('step-3', '[Paso 3/4] Simulando tap en botón de incremento...');
      final incrementButton = find.byIcon(Icons.add);
      expect(incrementButton, findsOneWidget);
      await tester.tap(incrementButton);
      await tester.pumpAndSettle();

      _logTest(
          'step-4', '[Paso 4/4] Verificando actualización de estado a 1...');
      expect(find.text('0'), findsNothing);
      expect(find.text('1'), findsOneWidget);

      _logTest('success', '✅ Smoke test completado sin errores.');
    },
  );
}
