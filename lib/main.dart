import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';

import 'app_controller.dart';
import 'ui/app.dart';

Future<void> main() => bootstrap();

Future<void> bootstrap({AppController? controller}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final appController = controller ?? AppController();
  await appController.initialize();
  runApp(_LifecycleHost(controller: appController));
}

class _LifecycleHost extends StatefulWidget {
  const _LifecycleHost({required this.controller});
  final AppController controller;

  @override
  State<_LifecycleHost> createState() => _LifecycleHostState();
}

class _LifecycleHostState extends State<_LifecycleHost> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) =>
          widget.controller.setActive(state == AppLifecycleState.resumed),
      onExitRequested: () async {
        await widget.controller.flush();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      MathCageApp(controller: widget.controller);
}
