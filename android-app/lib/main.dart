import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pages/home_shell.dart';
import 'services/bridge_controller.dart';
import 'theme/flclash_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final controller = BridgeController();
  await controller.initialize();

  runApp(LianJieApp(controller: controller));
}

class LianJieApp extends StatelessWidget {
  final BridgeController controller;

  const LianJieApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return DynamicColorBuilder(
          builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
            final ColorScheme? activeLightDynamic =
                controller.useDynamicColor ? lightDynamic : null;
            final ColorScheme? activeDarkDynamic =
                controller.useDynamicColor ? darkDynamic : null;

            return MaterialApp(
              title: 'LianJie',
              debugShowCheckedModeBanner: false,
              themeMode: controller.themeMode,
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
              home: HomeShell(controller: controller),
            );
          },
        );
      },
    );
  }
}
