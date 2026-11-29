import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodplaner/core/app_state.dart';
import 'package:foodplaner/core/network/ollama_client.dart';
import 'package:foodplaner/domain/services/prompt_builder.dart';

/// Answers every request with a canned payload, without any network I/O.
class _FakeAdapter implements HttpClientAdapter {
  final Object? Function(RequestOptions) handler;
  RequestOptions? last;
  _FakeAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    last = options;
    final result = handler(options);
    if (result is DioException) throw result;
    return ResponseBody.fromString(result as String, 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('listModels parses /api/tags', () async {
    final adapter = _FakeAdapter((_) =>
        '{"models":[{"name":"qwen3-coder:latest"},{"name":"llama3:8b"}]}');
    final dio = Dio()..httpClientAdapter = adapter;
    final client =
        AiClient(ollamaUrl: 'http://192.168.8.109:11434/', model: 'x', dio: dio);

    final models = await client.listModels();
    expect(models, ['qwen3-coder:latest', 'llama3:8b']);
    expect(adapter.last!.uri.toString(), 'http://192.168.8.109:11434/api/tags');
  });

  test('generate reads message.content from /api/chat', () async {
    final adapter =
        _FakeAdapter((_) => '{"message":{"role":"assistant","content":"{}"}}');
    final dio = Dio()..httpClientAdapter = adapter;
    final client = AiClient(
        ollamaUrl: 'http://192.168.8.109:11434', model: 'qwen3-coder:latest', dio: dio);
    final out = await client.generate(
        const Prompt(system: 'sys', user: 'hello', json: true));
    expect(out, '{}');
    expect(adapter.last!.uri.path, '/api/chat');
    final body = adapter.last!.data as Map;
    expect(body['model'], 'qwen3-coder:latest');
    expect(body['format'], 'json');
    expect(body['stream'], false);
  });

  test('describeError turns network failures into a friendly message', () {
    final e = DioException(
      requestOptions: RequestOptions(path: '/api/tags'),
      type: DioExceptionType.connectionError,
    );
    expect(AppStore.describeError(e), contains('Negalima pasiekti'));
    final t = DioException(
      requestOptions: RequestOptions(path: '/api/chat'),
      type: DioExceptionType.connectionTimeout,
    );
    expect(AppStore.describeError(t), contains('neatsako'));
  });

  group('Claude mode', () {
    AiClient claude(_FakeAdapter a) => AiClient(
          ollamaUrl: '',
          model: 'claude-opus-5-5',
          mode: AiMode.claude,
          anthropicApiKey: ' sk-ant-test ',
          dio: Dio()..httpClientAdapter = a,
        );

    test('posts to /v1/messages with key, version and fallbacks; joins text blocks',
        () async {
      final adapter = _FakeAdapter((_) => '{"stop_reason":"end_turn","content":['
          '{"type":"thinking","thinking":""},'
          '{"type":"text","text":"{\\"meals\\":"},{"type":"text","text":"[]}"}]}');
      final out = await claude(adapter)
          .generate(const Prompt(system: 'S', user: 'U', json: true));

      expect(out, '{"meals":[]}');
      final req = adapter.last!;
      expect(req.uri.toString(), 'https://api.anthropic.com/v1/messages');
      expect(req.headers['x-api-key'], 'sk-ant-test');
      expect(req.headers['anthropic-version'], AiClient.anthropicVersion);
      expect(req.headers['anthropic-beta'], 'server-side-fallback-2026-07-01');
      final body = req.data as Map<String, dynamic>;
      expect(body['model'], 'claude-opus-5-5');
      expect(body['fallbacks'], 'default');
      expect(body['messages'], [
        {'role': 'user', 'content': 'U'}
      ]);
      expect(body['system'], startsWith('S'));
      expect(body.containsKey('thinking'), isFalse);
    });

    test('a refusal becomes a friendly error', () async {
      final adapter = _FakeAdapter(
          (_) => '{"stop_reason":"refusal","content":[]}');
      expect(
        () => claude(adapter).generate(const Prompt(system: '', user: 'U')),
        throwsA(isA<AiRefusedError>()),
      );
    });

    test('missing key fails before any request', () async {
      final adapter = _FakeAdapter((_) => '{}');
      final client = AiClient(
          ollamaUrl: '', model: 'm', mode: AiMode.claude,
          dio: Dio()..httpClientAdapter = adapter);
      await expectLater(client.generate(const Prompt(system: '', user: 'U')),
          throwsA(isA<StateError>()));
      expect(adapter.last, isNull);
    });

    test('listModels reads /v1/models ids', () async {
      final adapter = _FakeAdapter((_) =>
          '{"data":[{"id":"claude-opus-5-5"},{"id":"claude-haiku-5-5"}]}');
      expect(await claude(adapter).listModels(),
          ['claude-opus-5-5', 'claude-haiku-5-5']);
      expect(adapter.last!.uri.toString(), 'https://api.anthropic.com/v1/models');
    });

    test('401 explains the API key', () {
      final e = DioException(
        requestOptions: RequestOptions(path: '/'),
        type: DioExceptionType.badResponse,
        response: Response(requestOptions: RequestOptions(path: '/'), statusCode: 401),
      );
      expect(AppStore.describeError(e), contains('API raktą'));
    });
  });


  group('structured outputs', () {
    const schema = <String, dynamic>{
      'type': 'object',
      'properties': {'meals': {'type': 'array', 'items': {'type': 'string'}}},
      'required': ['meals'],
      'additionalProperties': false,
    };

    test('Claude gets the schema in output_config.format', () async {
      final adapter = _FakeAdapter((_) =>
          '{"stop_reason":"end_turn","content":[{"type":"text","text":"{\\"meals\\":[]}"}]}');
      final client = AiClient(
          ollamaUrl: '', model: 'claude-opus-5-5', mode: AiMode.claude,
          anthropicApiKey: 'k', dio: Dio()..httpClientAdapter = adapter);
      await client.generate(const Prompt(system: 'S', user: 'U', schema: schema));
      final body = adapter.last!.data as Map<String, dynamic>;
      final cfg = body['output_config'] as Map;
      expect(cfg['effort'], 'medium');
      expect(cfg['format'], {'type': 'json_schema', 'schema': schema});
      expect(body['max_tokens'], AiClient.claudeMaxTokens);
    });

    test('Claude output cut by max_tokens is an error, not an empty day', () async {
      final adapter = _FakeAdapter((_) =>
          '{"stop_reason":"max_tokens","content":[{"type":"text","text":"{\\"meals\\":[{"}]}');
      final client = AiClient(
          ollamaUrl: '', model: 'claude-opus-5-5', mode: AiMode.claude,
          anthropicApiKey: 'k', dio: Dio()..httpClientAdapter = adapter);
      await expectLater(
          client.generate(const Prompt(system: 'S', user: 'U', schema: schema)),
          throwsA(isA<StateError>()));
    });

    test('Ollama gets the schema as format', () async {
      final adapter =
          _FakeAdapter((_) => '{"message":{"role":"assistant","content":"{}"}}');
      final client = AiClient(
          ollamaUrl: 'http://h:11434', model: 'm', dio: Dio()..httpClientAdapter = adapter);
      await client.generate(const Prompt(system: 'S', user: 'U', schema: schema));
      expect((adapter.last!.data as Map)['format'], schema);
    });
  });
}
