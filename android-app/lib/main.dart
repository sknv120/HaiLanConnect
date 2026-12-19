import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pages/home_shell.dart';
import 'services/bridge_controller.dart';
import 'theme/flclash_theme.dart';
import 'widgets/fl_toast.dart';
import 'widgets/liquid_glass.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );

  final controller = BridgeController();
  await controller.initialize();

  runApp(HaiLanConnectApp(controller: controller));
}

class HaiLanConnectApp extends StatelessWidget {
  final BridgeController controller;

  const HaiLanConnectApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.appearanceRevision,
      builder: (context, _) {
        return DynamicColorBuilder(
          builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
            final ColorScheme? activeLightDynamic =
                controller.effectiveUseDynamicColor ? lightDynamic : null;
            final ColorScheme? activeDarkDynamic =
                controller.effectiveUseDynamicColor ? darkDynamic : null;

            return LiquidGlassScope(
              enabled: controller.liquidGlassEnabled,
              highQuality: controller.liquidGlassHighQuality,
              child: MaterialApp(
                title: 'HaiLanConnect',
                debugShowCheckedModeBanner: false,
                themeMode: controller.themeMode,
                themeAnimationDuration: const Duration(milliseconds: 240),
                themeAnimationCurve: Curves.easeOutCubic,
                theme: FlClashTheme.buildTheme(
                  brightness: Brightness.light,
                  seedColor: controller.seedColor,
                  dynamicScheme: activeLightDynamic,
                ),
                darkTheme: FlClashTheme.buildTheme(
                  brightness: Brightness.dark,
                  seedColor: controller.seedColor,
                  dynamicScheme: activeDarkDynamic,
                  pureBlack: controller.pureBlack,
                ),
                builder: (context, child) => FlToastHost(
                  child: child ?? const SizedBox.shrink(),
                ),
                home: HomeShell(controller: controller),
              ),
            );
          },
        );
      },
    );
  }
}
