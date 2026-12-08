import 'package:material_ui/material_ui.dart';

import '../features/recording/presentation/trail_screen.dart';

class RetraceApp extends StatelessWidget {
  const RetraceApp({super.key});

  static const _seed = Color(0xFF0F766E);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Retrace',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: _seed)),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seed,
          brightness: Brightness.dark,
        ),
      ),
      home: const TrailScreen(),
    );
  }
}
