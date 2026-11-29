// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'core/app_state.dart';
import 'core/config/app_config.dart';
import 'core/config/connections.dart';
import 'core/local/document_store.dart';
import 'core/network/sync_client.dart';
import 'ui/screens/home_screen.dart';
import 'ui/theme/app_theme.dart';

/// Re-export the store type so UI screens that import this file can refer to
/// [AppStore] without importing core/ directly.
export 'core/app_state.dart';

/// Root widget. Loads per-device config, builds the [AppStore] with a local
/// document store, optional sync client and AI client, and provides it to the
/// UI via [StoreProvider].
class FoodPlanerApp extends StatefulWidget {
  final String storePath;
  const FoodPlanerApp({super.key, required this.storePath});

  @override
  State<FoodPlanerApp> createState() => _FoodPlanerAppState();
}

class _FoodPlanerAppState extends State<FoodPlanerApp> {
  final _config = AppConfig();
  late Future<AppStore> _store;

  @override
  void initState() {
    super.initState();
    _store = _buildStore();
  }

  Future<AppStore> _buildStore() async {
    final docs = LocalDocumentStore();
    try {
      await docs.load(widget.storePath);
    } catch (e) {
      // A corrupt data file must not brick the app: start empty.
      debugPrint('Failed to load ${widget.storePath}: $e');
    }

    // AI client (Ollama directly or via the server relay, or Claude).
    // Optional: when disabled in Settings the app runs fully manually.
    // Settings rebuild it later through AppStore.reloadConnections.
    final ai = await buildAiClient(_config);

    // Sync client (only when a server URL is configured).
    final serverUrl = (await _config.getServerUrl())?.trim() ?? '';
    SyncClient? sync;
    if (serverUrl.isNotEmpty) {
      sync = SyncClient(baseUrl: serverUrl);
      try {
        sync.connect();
      } catch (e) {
        debugPrint('Sync connect failed: $e');
        sync = null;
      }
    }

    // The store listens to the sync client's remote changes itself.
    final store = AppStore(docs: docs, config: _config, sync: sync, ai: ai);

    await store.load();
    return store;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppStore>(
      future: _store,
      builder: (context, snap) {
        // Loading/error screens need their own MaterialApp: a Scaffold
        // requires Directionality/MediaQuery/Theme ancestors.
        if (snap.hasError) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Klaida: ${snap.error}'),
                ),
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(Brightness.light),
            darkTheme: buildTheme(Brightness.dark),
            home: const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        final store = snap.data!;
        return StoreProvider(
          store: store,
          child: MaterialApp(
            title: 'Savaitės stalas',
            debugShowCheckedModeBanner: false,
            theme: buildTheme(Brightness.light),
            darkTheme: buildTheme(Brightness.dark),
            themeMode: ThemeMode.system,
            home: const HomeScreen(),
          ),
        );
      },
    );
  }
}

/// Provides the [AppStore] and listens to it so dependents rebuild.
class StoreProvider extends InheritedNotifier<AppStore> {
  const StoreProvider({
    super.key,
    required AppStore store,
    required super.child,
  }) : super(notifier: store);

  static AppStore of(BuildContext context) {
    final p = context.dependOnInheritedWidgetOfExactType<StoreProvider>();
    if (p == null) {
      throw StateError('StoreProvider not found above this widget');
    }
    return p.notifier!;
  }
}
