import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config/env.dart';
import '../core/services/bootstrap.dart';
import '../core/theme/app_theme.dart';

/// Where data comes from. `live` = Supabase; `demo` = built-in sample data
/// that works without internet (B2.15 showcase fallback).
enum DataMode { live, demo }

/// Overridden in main.dart.
final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPrefsProvider must be overridden'),
);

/// Overridden per app start by [AppRestarter]; switching modes rebuilds
/// the whole provider tree.
final dataModeProvider = Provider<DataMode>((ref) => DataMode.demo);

class DataModeStore {
  DataModeStore._();

  static const _key = 'data_mode';

  /// Without a configured Supabase project the app can only run on demo data.
  static DataMode read(SharedPreferences prefs) {
    if (!Env.hasBackend) return DataMode.demo;
    return prefs.getString(_key) == 'demo' ? DataMode.demo : DataMode.live;
  }

  static Future<void> write(SharedPreferences prefs, DataMode mode) =>
      prefs.setString(_key, mode.name);
}

/// Appearance chosen in Settings (B13), remembered on this phone.
final themeProvider = NotifierProvider<ThemeController, ThemeChoice>(ThemeController.new);

class ThemeController extends Notifier<ThemeChoice> {
  static const _key = 'theme_choice';

  @override
  ThemeChoice build() => ThemeChoice.fromName(ref.read(sharedPrefsProvider).getString(_key));

  Future<void> set(ThemeChoice choice) async {
    state = choice;
    await ref.read(sharedPrefsProvider).setString(_key, choice.name);
  }
}

/// Start-up work (spec 15.1) – shown behind the DIU gate splash.
final bootProvider = FutureProvider<BootReport>((ref) async {
  final mode = ref.watch(dataModeProvider);
  return Bootstrap.run(mode == DataMode.live);
});

/// Global navigator – used to open Event Details from a notification tap.
final navigatorKey = GlobalKey<NavigatorState>();

/// Rebuilds the app with a new [DataMode] (used by the Demo / Live switch).
class AppRestarter extends StatefulWidget {
  const AppRestarter({super.key, required this.prefs, required this.builder});

  final SharedPreferences prefs;
  final Widget Function(DataMode mode) builder;

  static Future<void> switchMode(BuildContext context, DataMode mode) async {
    final state = context.findAncestorStateOfType<_AppRestarterState>();
    if (state == null) return;
    await DataModeStore.write(state.widget.prefs, mode);
    state._restart(mode);
  }

  @override
  State<AppRestarter> createState() => _AppRestarterState();
}

class _AppRestarterState extends State<AppRestarter> {
  late DataMode _mode = DataModeStore.read(widget.prefs);
  Key _key = UniqueKey();

  void _restart(DataMode mode) => setState(() {
        _mode = mode;
        _key = UniqueKey();
      });

  @override
  Widget build(BuildContext context) => KeyedSubtree(key: _key, child: widget.builder(_mode));
}
