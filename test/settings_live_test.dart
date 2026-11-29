// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodplaner/app.dart';
import 'package:foodplaner/core/config/app_config.dart';
import 'package:foodplaner/core/config/connections.dart';
import 'package:foodplaner/core/local/document_store.dart';
import 'package:foodplaner/core/network/ollama_client.dart';
import 'package:foodplaner/ui/screens/home_screen.dart';
import 'package:foodplaner/ui/theme/app_theme.dart';

void main() {
  group('buildAiClient', () {
    test('AI switched off gives no client', () async {
      FlutterSecureStorage.setMockInitialValues({'ai_enabled': 'false'});
      expect(await buildAiClient(AppConfig()), isNull);
    });

    test('default is Ollama, directly', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final ai = await buildAiClient(AppConfig());
      expect(ai!.mode, AiMode.direct);
      expect(ai.model, AppConfig.defaultModel);
    });

    test('relay needs a server URL, otherwise it stays direct', () async {
      FlutterSecureStorage.setMockInitialValues({'ai_mode': 'relay'});
      expect((await buildAiClient(AppConfig()))!.mode, AiMode.direct);
      FlutterSecureStorage.setMockInitialValues(
          {'ai_mode': 'relay', 'server_url': 'http://192.168.8.109:8080'});
      final ai = await buildAiClient(AppConfig());
      expect(ai!.mode, AiMode.relay);
      expect(ai.relayUrl, 'http://192.168.8.109:8080');
    });

    test('Claude needs a key; with one it uses the chosen model', () async {
      FlutterSecureStorage.setMockInitialValues({'ai_provider': 'claude'});
      expect(await buildAiClient(AppConfig()), isNull);
      FlutterSecureStorage.setMockInitialValues({
        'ai_provider': 'claude',
        'anthropic_api_key': 'sk-ant-test',
        'claude_model': 'claude-haiku-5-5',
      });
      final ai = await buildAiClient(AppConfig());
      expect(ai!.mode, AiMode.claude);
      expect(ai.model, 'claude-haiku-5-5');
      expect(ai.anthropicApiKey, 'sk-ant-test');
    });
  });

  test('reloadConnections swaps the AI client without a restart', () async {
    FlutterSecureStorage.setMockInitialValues({'ai_enabled': 'false'});
    final config = AppConfig();
    final store = AppStore(docs: LocalDocumentStore(), config: config);
    await store.load();
    expect(store.aiConfigured, isFalse);

    var notified = 0;
    store.addListener(() => notified++);

    // Ollama → Claude with a key and a model.
    await config.setAiEnabled(true);
    await config.setAiProvider('claude');
    await config.setAnthropicApiKey('sk-ant-test');
    await config.setClaudeModel('claude-sonnet-5-5');
    await store.reloadConnections();
    expect(store.aiConfigured, isTrue);
    expect(store.aiMode, AiMode.claude);
    expect(store.aiModel, 'claude-sonnet-5-5');
    expect(notified, greaterThan(0));

    // Back to Ollama with another model.
    await config.setAiProvider('ollama');
    await config.setModel('llama3:8b');
    await store.reloadConnections();
    expect(store.aiMode, AiMode.direct);
    expect(store.aiModel, 'llama3:8b');

    // AI off: manual mode at once.
    await config.setAiEnabled(false);
    await store.reloadConnections();
    expect(store.aiConfigured, isFalse);
    expect(store.syncServerUrl, isNull);
  });

  testWidgets('saving AI settings turns AI on in the plan screen right away',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    FlutterSecureStorage.setMockInitialValues({'ai_enabled': 'false'});
    final store = AppStore(docs: LocalDocumentStore(), config: AppConfig());
    await store.load();
    await tester.pumpWidget(StoreProvider(
      store: store,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const HomeScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Sugeneruoti su AI'), findsNothing);

    await tester.tap(find.text('Nustatymai').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Naudoti AI'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Išsaugoti AI nustatymus'));
    await tester.pumpAndSettle();

    expect(store.aiConfigured, isTrue);
    expect(find.textContaining('Nuo dabar naudojamas Ollama'), findsOneWidget);

    await tester.tap(find.text('Planas'));
    await tester.pumpAndSettle();
    expect(find.text('Sugeneruoti su AI'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
