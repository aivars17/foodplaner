import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Per-device (non-synced) configuration: where the sync server and Ollama live.
class AppConfig {
  static const _serverUrlKey = 'server_url';
  static const _ollamaUrlKey = 'ollama_url';
  static const _modelKey = 'model';
  static const _aiModeKey = 'ai_mode'; // 'direct' | 'relay'
  static const _aiEnabledKey = 'ai_enabled'; // 'true' | 'false'
  static const _aiProviderKey = 'ai_provider'; // 'ollama' | 'claude'
  static const _anthropicKeyKey = 'anthropic_api_key';
  static const _claudeModelKey = 'claude_model';

  static const defaultClaudeModel = 'claude-opus-5-5';

  /// Claude models offered in Settings (id → label).
  static const claudeModels = {
    'claude-opus-5-5': 'Claude Opus 5.5 — geriausia kokybė',
    'claude-sonnet-5-5': 'Claude Sonnet 5.5 — greitesnis, pigesnis',
    'claude-haiku-5-5': 'Claude Haiku 5.5 — greičiausias, pigiausias',
  };

  /// The Ollama instance on the home network (a phone cannot use localhost).
  static const defaultOllamaUrl = 'http://192.168.8.109:11434';
  static const defaultModel = 'qwen3-coder:latest';

  final FlutterSecureStorage _storage;

  AppConfig({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  Future<String?> getServerUrl() => _storage.read(key: _serverUrlKey);
  Future<void> setServerUrl(String url) =>
      _storage.write(key: _serverUrlKey, value: url.trim());

  Future<String> getOllamaUrl() async =>
      _nonEmpty(await _storage.read(key: _ollamaUrlKey)) ?? defaultOllamaUrl;
  Future<void> setOllamaUrl(String url) =>
      _storage.write(key: _ollamaUrlKey, value: url.trim());

  Future<String> getModel() async =>
      _nonEmpty(await _storage.read(key: _modelKey)) ?? defaultModel;
  Future<void> setModel(String model) =>
      _storage.write(key: _modelKey, value: model.trim());

  /// 'direct' or 'relay'.
  Future<String> getAiMode() async =>
      (await _storage.read(key: _aiModeKey)) ?? 'direct';
  Future<void> setAiMode(String mode) =>
      _storage.write(key: _aiModeKey, value: mode);

  /// Whether AI helpers are offered at all. Manual planning works either way.
  Future<bool> getAiEnabled() async =>
      (await _storage.read(key: _aiEnabledKey)) != 'false';
  Future<void> setAiEnabled(bool enabled) =>
      _storage.write(key: _aiEnabledKey, value: enabled.toString());

  /// 'ollama' (home network) or 'claude' (Anthropic API, internet).
  Future<String> getAiProvider() async =>
      (await _storage.read(key: _aiProviderKey)) == 'claude' ? 'claude' : 'ollama';
  Future<void> setAiProvider(String provider) =>
      _storage.write(key: _aiProviderKey, value: provider);

  /// Kept in the platform's secure storage (Android Keystore / iOS Keychain).
  Future<String?> getAnthropicApiKey() async =>
      _nonEmpty(await _storage.read(key: _anthropicKeyKey));
  Future<void> setAnthropicApiKey(String key) =>
      _storage.write(key: _anthropicKeyKey, value: key.trim());

  Future<String> getClaudeModel() async =>
      _nonEmpty(await _storage.read(key: _claudeModelKey)) ?? defaultClaudeModel;
  Future<void> setClaudeModel(String model) =>
      _storage.write(key: _claudeModelKey, value: model.trim());

  static String? _nonEmpty(String? s) =>
      (s == null || s.trim().isEmpty) ? null : s;
}
