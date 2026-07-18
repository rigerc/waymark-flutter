import 'package:flutter/widgets.dart';

import 'app/app_dependencies.dart';
import 'app/waymark_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dependencies = await AppDependencies.open();
  runApp(WaymarkApp(dependencies: dependencies));
}
