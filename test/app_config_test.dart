import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodplaner/core/config/app_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('defaults target the home-network Ollama and the live model', () async {
    final config = AppConfig();
    expect(await config.getOllamaUrl(), 'http://192.168.8.109:11434');
    expect(await config.getModel(), 'qwen3-coder:latest');
    expect(await config.getAiMode(), 'direct');
    expect(await config.getAiEnabled(), isTrue);
  });

  test('stored values override the defaults; blank falls back', () async {
    final config = AppConfig();
    await config.setOllamaUrl(' http://10.0.0.5:11434 ');
    await config.setModel('llama3:latest');
    await config.setAiEnabled(false);
    expect(await config.getOllamaUrl(), 'http://10.0.0.5:11434');
    expect(await config.getModel(), 'llama3:latest');
    expect(await config.getAiEnabled(), isFalse);

    await config.setOllamaUrl('');
    expect(await config.getOllamaUrl(), AppConfig.defaultOllamaUrl);
  });
}
