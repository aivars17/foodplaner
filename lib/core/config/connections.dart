import '../network/ollama_client.dart';
import 'app_config.dart';

/// Builds the AI client from the saved per-device settings, or null when AI
/// is off (or Claude is picked without an API key). Used at start-up and
/// every time Settings are saved, so a change needs no restart.
Future<AiClient?> buildAiClient(AppConfig config) async {
  if (!await config.getAiEnabled()) return null;
  if (await config.getAiProvider() == 'claude') {
    final key = await config.getAnthropicApiKey();
    if (key == null) return null;
    return AiClient(
      ollamaUrl: '',
      model: await config.getClaudeModel(),
      mode: AiMode.claude,
      anthropicApiKey: key,
    );
  }
  final mode = await config.getAiMode();
  final serverUrl = (await config.getServerUrl())?.trim() ?? '';
  final relay = mode == 'relay' && serverUrl.isNotEmpty;
  return AiClient(
    ollamaUrl: await config.getOllamaUrl(),
    model: await config.getModel(),
    relayUrl: relay ? serverUrl : null,
    mode: relay ? AiMode.relay : AiMode.direct,
  );
}
