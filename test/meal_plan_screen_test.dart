// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodplaner/app.dart';
import 'package:foodplaner/core/config/app_config.dart';
import 'package:foodplaner/core/local/document_store.dart';
import 'package:foodplaner/ui/screens/home_screen.dart';

Widget _wrap(AppStore store) => StoreProvider(
      store: store,
      child: const MaterialApp(home: HomeScreen()),
    );

void main() {
  testWidgets('no plan + no AI: manual "Sukurti planą" creates a week',
      (tester) async {
    final store = AppStore(docs: LocalDocumentStore(), config: AppConfig());
    await store.load();
    await tester.pumpWidget(_wrap(store));

    expect(find.text('Sukurti planą'), findsOneWidget);
    // AI is not configured, so the AI button is not offered.
    expect(find.text('Sugeneruoti su AI'), findsNothing);

    await tester.tap(find.text('Sukurti planą'));
    await tester.pumpAndSettle();

    expect(store.activePlan, isNotNull);
    expect(store.activePlan!.meals.length, 21);
    expect(find.text('Pirmadienis'), findsOneWidget);
  });

  testWidgets('AI menu entry shows a hint instead of crashing when AI is off',
      (tester) async {
    final store = AppStore(docs: LocalDocumentStore(), config: AppConfig());
    await store.load();
    await tester.pumpWidget(_wrap(store));

    await tester.tap(find.byTooltip('Planai'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sugeneruoti su AI'));
    await tester.pumpAndSettle();

    expect(find.text(AppStore.aiNotConfiguredMessage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
