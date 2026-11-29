// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/config/app_config.dart';
import '../../core/network/ollama_client.dart';
import '../../domain/models/household.dart';
import 'meal_plan_screen.dart' show showMessage;

/// Edits the synced household configuration and the per-device connection
/// settings (Ollama / Claude / optional server). Both apply as soon as they
/// are saved: the store swaps its AI and sync clients, no restart needed.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with AutomaticKeepAliveClientMixin {
  final _dietary = TextEditingController();
  final _onHand = TextEditingController();
  final _servings = TextEditingController();
  final _serverUrl = TextEditingController();
  final _ollamaUrl = TextEditingController();
  final _model = TextEditingController();
  final _apiKey = TextEditingController();
  String _provider = 'ollama';
  String _claudeModel = AppConfig.defaultClaudeModel;
  bool _showKey = false;
  final _members = <TextEditingController>[];
  String _aiMode = 'direct';
  bool _aiEnabled = true;
  bool _seededHousehold = false;
  bool _deviceLoaded = false;
  bool _testing = false;
  List<String>? _models;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = StoreProvider.of(context);
    if (!_seededHousehold) {
      _seededHousehold = true;
      final h = store.household ?? const HouseholdSettings(updatedAt: '0', version: 0);
      _dietary.text = h.dietary.join(', ');
      _onHand.text = h.onHand.join(', ');
      _servings.text = '${h.defaultServings}';
      for (final m in h.members) {
        _members.add(TextEditingController(text: m.name));
      }
    }
    if (!_deviceLoaded) {
      _deviceLoaded = true;
      _loadDevice(store.config);
    }
  }

  Future<void> _loadDevice(AppConfig config) async {
    try {
      final server = await config.getServerUrl();
      final url = await config.getOllamaUrl();
      final model = await config.getModel();
      final mode = await config.getAiMode();
      final enabled = await config.getAiEnabled();
      final provider = await config.getAiProvider();
      final key = await config.getAnthropicApiKey();
      final claudeModel = await config.getClaudeModel();
      if (!mounted) return;
      setState(() {
        _provider = provider;
        _apiKey.text = key ?? '';
        _claudeModel = AppConfig.claudeModels.containsKey(claudeModel)
            ? claudeModel
            : AppConfig.defaultClaudeModel;
        _serverUrl.text = server ?? '';
        _ollamaUrl.text = url;
        _model.text = model;
        _aiMode = mode == 'relay' ? 'relay' : 'direct';
        _aiEnabled = enabled;
      });
    } catch (_) {
      // Secure storage unavailable: keep the defaults in the fields.
      if (!mounted) return;
      setState(() {
        _ollamaUrl.text = AppConfig.defaultOllamaUrl;
        _model.text = AppConfig.defaultModel;
      });
    }
  }

  @override
  void dispose() {
    for (final c in [_dietary, _onHand, _servings, _serverUrl, _ollamaUrl, _model, _apiKey, ..._members]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final store = StoreProvider.of(context);
    final h1 = Theme.of(context).textTheme.titleLarge;
    final h2 = Theme.of(context).textTheme.titleSmall;
    const gap = SizedBox(height: 12);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Text('Šeima', style: h1),
        gap,
        TextField(
          controller: _dietary,
          decoration: const InputDecoration(
              labelText: 'Dietos apribojimai (atskirti kableliais)'),
        ),
        gap,
        TextField(
          controller: _servings,
          decoration: const InputDecoration(labelText: 'Numatytos porcijos'),
          keyboardType: TextInputType.number,
        ),
        gap,
        Text('Šeimos nariai (${_members.isEmpty ? 1 : _members.length} žm.)', style: h2),
        const SizedBox(height: 8),
        for (var i = 0; i < _members.length; i++)
          Padding(
            key: ObjectKey(_members[i]),
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _members[i],
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(labelText: 'Vardas ${i + 1}'),
                  ),
                ),
                IconButton(
                  tooltip: 'Pašalinti',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _members.removeAt(i).dispose()),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _members.add(TextEditingController())),
            icon: const Icon(Icons.person_add),
            label: const Text('Pridėti narį'),
          ),
        ),
        gap,
        TextField(
          controller: _onHand,
          decoration: const InputDecoration(
              labelText: 'Jau turimi ingredientai (atskirti kableliais)'),
        ),
        gap,
        FilledButton(
          onPressed: () => _saveHousehold(context, store),
          child: const Text('Išsaugoti šeimą'),
        ),
        const Divider(height: 40),
        Text('AI pagalba (nebūtina)', style: h1),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Naudoti AI'),
          subtitle: const Text('Išjungus programėlė veikia tik rankiniu režimu'),
          value: _aiEnabled,
          onChanged: (v) => setState(() => _aiEnabled = v),
        ),
        gap,
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'ollama', label: Text('Ollama (namuose)')),
            ButtonSegment(value: 'claude', label: Text('Claude')),
          ],
          selected: {_provider},
          showSelectedIcon: false,
          onSelectionChanged: _aiEnabled
              ? (v) => setState(() {
                    _provider = v.first;
                    _models = null;
                  })
              : null,
        ),
        gap,
        if (_provider == 'ollama') ...[
          TextField(
            controller: _ollamaUrl,
            enabled: _aiEnabled,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
                labelText: 'Ollama URL', hintText: AppConfig.defaultOllamaUrl),
          ),
          gap,
          TextField(
            controller: _model,
            enabled: _aiEnabled,
            decoration: const InputDecoration(
                labelText: 'Modelis', hintText: AppConfig.defaultModel),
          ),
        ] else ...[
          Text(
            'Anthropic Claude veikia per internetą. Reikia API rakto iš '
            'console.anthropic.com — užklausos apmokestinamos jūsų Anthropic '
            'paskyroje. Raktas saugomas tik šiame telefone, šifruotoje saugykloje.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          gap,
          TextField(
            controller: _apiKey,
            enabled: _aiEnabled,
            obscureText: !_showKey,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Claude API raktas',
              hintText: 'sk-ant-…',
              suffixIcon: IconButton(
                tooltip: _showKey ? 'Slėpti' : 'Rodyti',
                icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _showKey = !_showKey),
              ),
            ),
          ),
          gap,
          DropdownButtonFormField<String>(
            key: ValueKey('claude-$_claudeModel'),
            initialValue: _claudeModel,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Claude modelis'),
            items: [
              for (final e in AppConfig.claudeModels.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: _aiEnabled
                ? (v) => setState(() => _claudeModel = v ?? AppConfig.defaultClaudeModel)
                : null,
          ),
        ],
        gap,
        OutlinedButton.icon(
          onPressed: _aiEnabled && !_testing ? _testConnection : null,
          icon: _testing
              ? const SizedBox(
                  width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.wifi_find),
          label: const Text('Testuoti ryšį su AI'),
        ),
        gap,
        FilledButton(
          onPressed: () => _saveDevice(context, store),
          child: const Text('Išsaugoti AI nustatymus'),
        ),
        if (_models != null && _provider == 'ollama') ...[
          const SizedBox(height: 8),
          if (_models!.isEmpty)
            const Text('Serveris pasiekiamas, bet modelių nėra.')
          else ...[
            const Text('Rasti modeliai (paspauskite, kad pasirinktumėte):'),
            Wrap(
              spacing: 8,
              children: [
                for (final m in _models!)
                  ChoiceChip(
                    label: Text(m),
                    selected: _model.text.trim() == m,
                    onSelected: (_) => setState(() => _model.text = m),
                  ),
              ],
            ),
          ],
        ],
        const Divider(height: 40),
        Text('Sinchronizacija (nebūtina)', style: h1),
        const SizedBox(height: 4),
        const Text('Serveris reikalingas tik dalintis planais tarp įrenginių.'),
        gap,
        TextField(
          controller: _serverUrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
              labelText: 'Serverio URL (palikite tuščią, jei nėra)',
              hintText: 'http://192.168.8.109:8080'),
        ),
        gap,
        DropdownButtonFormField<String>(
          key: ValueKey('mode-$_aiMode'),
          initialValue: _aiMode,
          decoration: const InputDecoration(labelText: 'Ollama užklausų kelias'),
          items: const [
            DropdownMenuItem(value: 'direct', child: Text('Tiesiogiai į Ollamą')),
            DropdownMenuItem(value: 'relay', child: Text('Per serverį (relay)')),
          ],
          onChanged: (v) => setState(() => _aiMode = v ?? 'direct'),
        ),
        gap,
        FilledButton(
          onPressed: () => _saveDevice(context, store),
          child: const Text('Išsaugoti ryšį'),
        ),
        gap,
        OutlinedButton.icon(
          onPressed: () async {
            try {
              await store.syncNow();
              if (context.mounted) showMessage(context, 'Sinchronizuota');
            } catch (e) {
              if (context.mounted) showMessage(context, AppStore.describeError(e));
            }
          },
          icon: const Icon(Icons.sync),
          label: const Text('Sinchronizuoti dabar'),
        ),
      ],
    );
  }

  Future<void> _testConnection() async {
    if (_provider == 'claude') return _testClaude();
    final url = _ollamaUrl.text.trim().isEmpty
        ? AppConfig.defaultOllamaUrl
        : _ollamaUrl.text.trim();
    setState(() {
      _testing = true;
      _models = null;
    });
    try {
      final client = AiClient(ollamaUrl: url, model: _model.text.trim());
      final models = await client.listModels(timeout: const Duration(seconds: 8));
      if (!mounted) return;
      setState(() => _models = models);
      final model = _model.text.trim();
      showMessage(
        context,
        models.contains(model)
            ? 'Ryšys veikia. Modelis „$model“ rastas.'
            : 'Ryšys veikia, bet modelio „$model“ nėra. Pasirinkite iš sąrašo.',
      );
    } catch (e) {
      if (mounted) {
        showMessage(context, 'Negalima pasiekti $url. ${AppStore.describeError(e)}');
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  /// Checks the API key by listing models (no tokens are spent).
  Future<void> _testClaude() async {
    if (_apiKey.text.trim().isEmpty) {
      showMessage(context, 'Įrašykite Claude API raktą.');
      return;
    }
    setState(() => _testing = true);
    try {
      final client = AiClient(
        ollamaUrl: '',
        model: _claudeModel,
        mode: AiMode.claude,
        anthropicApiKey: _apiKey.text,
      );
      final models = await client.listModels(timeout: const Duration(seconds: 10));
      if (!mounted) return;
      showMessage(
        context,
        models.isEmpty || models.contains(_claudeModel)
            ? 'Ryšys su Claude veikia. Nepamirškite išsaugoti.'
            : 'Raktas tinka, bet modelis „$_claudeModel“ šiai paskyrai nepasiekiamas.',
      );
    } catch (e) {
      if (mounted) showMessage(context, AppStore.describeError(e));
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _saveHousehold(BuildContext context, AppStore store) async {
    final h = store.household ?? const HouseholdSettings(updatedAt: '0', version: 0);
    final members = <FamilyMember>[
      for (var i = 0; i < _members.length; i++)
        if (_members[i].text.trim().isNotEmpty)
          FamilyMember(id: 'member-$i', name: _members[i].text.trim()),
    ];
    final updated = h.copyWith(
      dietary: _split(_dietary.text),
      onHand: _split(_onHand.text),
      defaultServings: int.tryParse(_servings.text.trim()) ?? h.defaultServings,
      members: members,
    );
    await store.saveHousehold(updated);
    if (context.mounted) showMessage(context, 'Šeima išsaugota');
  }

  Future<void> _saveDevice(BuildContext context, AppStore store) async {
    try {
      await store.config.setServerUrl(_serverUrl.text);
      await store.config.setOllamaUrl(_ollamaUrl.text);
      await store.config.setModel(_model.text);
      await store.config.setAiMode(_aiMode);
      await store.config.setAiEnabled(_aiEnabled);
      await store.config.setAiProvider(_provider);
      await store.config.setAnthropicApiKey(_apiKey.text);
      await store.config.setClaudeModel(_claudeModel);
      await store.reloadConnections();
      if (context.mounted) showMessage(context, _savedMessage(store));
    } catch (e) {
      if (context.mounted) showMessage(context, 'Nepavyko išsaugoti: $e');
    }
  }

  /// What the user gets right after saving: the change is already live.
  String _savedMessage(AppStore store) {
    if (!_aiEnabled) return 'Išsaugota. AI išjungtas — veikia rankinis režimas.';
    if (!store.aiConfigured) {
      return 'Išsaugota, bet Claude neveiks be API rakto. Įrašykite raktą.';
    }
    final who = store.aiMode == AiMode.claude
        ? 'Claude (${store.aiModel})'
        : 'Ollama (${store.aiModel})';
    return 'Išsaugota. Nuo dabar naudojamas $who.';
  }

  List<String> _split(String s) =>
      s.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
}
