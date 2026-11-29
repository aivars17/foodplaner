import 'package:dio/dio.dart';

import '../../domain/services/prompt_builder.dart';

/// Where AI requests go: directly to Ollama, relayed through the server, or
/// to Anthropic's Claude API (needs an API key and internet).
enum AiMode { direct, relay, claude }

/// Thrown when Claude declines a request (`stop_reason: "refusal"`).
class AiRefusedError extends StateError {
  AiRefusedError()
      : super('Claude atsisakė atsakyti į šią užklausą. Pabandykite '
            'perrašyti pageidavimus kitaip.');
}

/// Sends [Prompt]s to Ollama and returns the raw text response.
class AiClient {
  final Dio _dio;
  final String ollamaUrl; // e.g. http://192.168.1.10:11434
  final String model;
  final String? relayUrl; // server URL, used when mode == relay
  final AiMode mode;

  /// Anthropic API key, used when [mode] is [AiMode.claude].
  final String? anthropicApiKey;

  static const claudeUrl = 'https://api.anthropic.com/v1';
  static const anthropicVersion = '2026-10-21';

  AiClient({
    required this.ollamaUrl,
    required this.model,
    this.relayUrl,
    this.mode = AiMode.direct,
    this.anthropicApiKey,
    Dio? dio,
  }) : _dio = dio ?? Dio() {
    // Fail fast when the LAN host is unreachable; generation itself can be slow.
    _dio.options.connectTimeout = const Duration(seconds: 10);
    _dio.options.receiveTimeout = const Duration(minutes: 5);
  }

  Future<String> generate(Prompt p) async {
    if (mode == AiMode.claude) return _claude(p);
    if (mode == AiMode.relay && relayUrl != null) {
      return _relay(p);
    }
    return _direct(p);
  }

  Future<String> _direct(Prompt p) async {
    final url = '${ollamaUrl.trim().replaceAll(RegExp(r'/+$'), '')}/api/chat';
    final body = <String, dynamic>{
      'model': model,
      'stream': false,
      if (p.json) 'format': p.schema ?? 'json',
      'messages': [
        if (p.system.isNotEmpty) {'role': 'system', 'content': p.system},
        {'role': 'user', 'content': p.user},
      ],
    };
    final resp = await _dio.post<Map<String, dynamic>>(url, data: body);
    final data = resp.data;
    if (data == null) return '';
    final msg = data['message'];
    if (msg is Map) {
      final content = msg['content'];
      return content?.toString() ?? '';
    }
    return data['response']?.toString() ?? '';
  }

  Future<String> _relay(Prompt p) async {
    final url =
        '${relayUrl!.trim().replaceAll(RegExp(r'/+$'), '')}/api/ai/relay';
    final resp = await _dio.post<Map<String, dynamic>>(
      url,
      data: {
        'model': model,
        'system': p.system,
        'prompt': p.user,
        'json': p.json,
      },
    );
    final data = resp.data;
    return data?['content']?.toString() ?? '';
  }

  Map<String, String> get _claudeHeaders => {
        'x-api-key': anthropicApiKey?.trim() ?? '',
        'anthropic-version': anthropicVersion,
      };

  /// Room for adaptive thinking (always on for Claude 5.5 models and counted
  /// in max_tokens) plus a full day of recipes in Lithuanian.
  static const claudeMaxTokens = 32000;

  /// One Messages API call. With [Prompt.schema] the answer is constrained
  /// by structured outputs; otherwise the prompt asks for JSON in plain text.
  /// The text blocks of the reply are joined and handed to [AiParser].
  Future<String> _claude(Prompt p) async {
    final key = anthropicApiKey?.trim() ?? '';
    if (key.isEmpty) {
      throw StateError('Nėra Claude API rakto. Įrašykite jį Nustatymuose.');
    }
    final body = <String, dynamic>{
      'model': model,
      'max_tokens': claudeMaxTokens,
      if (p.system.isNotEmpty)
        'system': p.json
            ? '${p.system}\nAtsakyk tik JSON — jokio teksto prieš ar po jo, jokių ``` žymių.'
            : p.system,
      'messages': [
        {'role': 'user', 'content': p.user},
      ],
      'output_config': {
        'effort': 'medium',
        if (p.json && p.schema != null)
          'format': {'type': 'json_schema', 'schema': p.schema},
      },
      // If a safety classifier declines, the API retries on a fallback
      // model inside the same call.
      'fallbacks': 'default',
    };
    final resp = await _dio.post<Map<String, dynamic>>(
      '$claudeUrl/messages',
      data: body,
      options: Options(headers: {
        ..._claudeHeaders,
        'anthropic-beta': 'server-side-fallback-2026-07-01',
      }),
    );
    final data = resp.data;
    if (data == null) return '';
    final stop = data['stop_reason'];
    if (stop == 'refusal') throw AiRefusedError();
    // Cut-off output is half a JSON document: say so instead of letting the
    // parser report "no meals".
    if (stop == 'max_tokens') {
      throw StateError('Claude atsakymas nutrūko (per ilgas). Bandykite dar '
          'kartą arba Nustatymuose pasirinkite kitą Claude modelį.');
    }
    final content = data['content'];
    if (content is! List) return '';
    return content
        .whereType<Map>()
        .where((b) => b['type'] == 'text')
        .map((b) => b['text']?.toString() ?? '')
        .join();
  }

  /// List available models: Ollama's `/api/tags`, or Anthropic's
  /// `/v1/models` in Claude mode (also checks the API key; costs nothing).
  Future<List<String>> listModels({Duration? timeout}) async {
    if (mode == AiMode.claude) {
      final resp = await _dio.get<dynamic>(
        '$claudeUrl/models',
        options: Options(
          headers: _claudeHeaders,
          sendTimeout: timeout,
          receiveTimeout: timeout,
        ),
      );
      final data = resp.data;
      if (data is Map && data['data'] is List) {
        return (data['data'] as List)
            .map((e) => (e is Map ? e['id'] : e)?.toString() ?? '')
            .where((n) => n.isNotEmpty)
            .toList();
      }
      return const [];
    }
    final url =
        '${ollamaUrl.trim().replaceAll(RegExp(r'/+$'), '')}/api/tags';
    final resp = await _dio.get<dynamic>(
      url,
      options: timeout == null
          ? null
          : Options(sendTimeout: timeout, receiveTimeout: timeout),
    );
    final data = resp.data;
    if (data is Map && data['models'] is List) {
      return (data['models'] as List)
          .map((e) => (e is Map ? e['name'] : e)?.toString() ?? '')
          .where((n) => n.isNotEmpty)
          .toList();
    }
    return const [];
  }
}
