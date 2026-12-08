import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/trail_controller.dart';
import 'active_trail_view.dart';
import 'completed_view.dart';
import 'idle_view.dart';
import 'return_view.dart';

/// Retrace's single screen for the Sprint 0 prototype. Shows the view for the
/// current phase of the trail.
class TrailScreen extends ConsumerStatefulWidget {
  const TrailScreen({super.key});

  @override
  ConsumerState<TrailScreen> createState() => _TrailScreenState();
}

class _TrailScreenState extends ConsumerState<TrailScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(trailControllerProvider.notifier).onAppResumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(trailControllerProvider.select((state) => state.message), (
      previous,
      next,
    ) {
      if (next == null || identical(next, previous)) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(next.text)));
    });

    final state = ref.watch(trailControllerProvider);
    final trail = state.trail;
    final showAppBar = state.phase != TrailPhase.loading &&
        state.phase != TrailPhase.idle &&
        trail != null;

    return Scaffold(
      appBar: showAppBar
          ? AppBar(
              title: Text(switch (state.phase) {
                TrailPhase.returning => 'Going back',
                TrailPhase.completed => 'Your trail',
                _ => 'Exploring',
              }),
            )
          : null,
      body: switch (state.phase) {
        TrailPhase.loading => const Center(child: CircularProgressIndicator()),
        TrailPhase.idle => IdleView(state: state),
        TrailPhase.recording || TrailPhase.paused => ActiveTrailView(state: state),
        TrailPhase.returning => ReturnView(state: state),
        TrailPhase.completed => CompletedView(state: state),
      },
    );
  }
}
