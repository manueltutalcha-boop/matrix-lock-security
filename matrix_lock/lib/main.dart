import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/config_screen.dart';
import 'screens/lock_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MatrixLockApp());
}

class MatrixLockApp extends StatelessWidget {
  const MatrixLockApp({super.key, this.initialRouteOverride});

  final String? initialRouteOverride;

  static ThemeData _buildTheme() {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: Colors.black,
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFF00FF41),
        secondary: Color(0xFF00C832),
        surface: Color(0xFF111611),
      ),
      useMaterial3: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final defaultRoute =
        initialRouteOverride ??
        WidgetsBinding.instance.platformDispatcher.defaultRouteName;

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(),
      initialRoute: defaultRoute == '/' ? '/config' : defaultRoute,
      onGenerateInitialRoutes: (String initialRoute) {
        return [_buildRoute(RouteSettings(name: initialRoute))];
      },
      onGenerateRoute: _buildRoute,
    );
  }

  static Route<void> _buildRoute(RouteSettings settings) {
    final name = settings.name ?? '/config';
    if (name.startsWith('/lock')) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => const MatrixLockScreen(),
      );
    }

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final openUpdates = name.contains('updates=true');
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => ConfigScreen(openUpdatesOnStart: openUpdates),
    );
  }
}
