import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/tracking_models.dart';
import '../../recording/application/trail_controller.dart';

/// Three short pages: what Retrace is for, how it works, and why it needs
/// location. The last page asks for location access.
class OnboardingFlow extends ConsumerStatefulWidget {
  const OnboardingFlow({super.key, required this.onFinished});

  /// Called once the user leaves the last page, whether or not they allowed
  /// location access.
  final VoidCallback onFinished;

  @override
  ConsumerState<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends ConsumerState<OnboardingFlow> {
  static const _pageCount = 3;
  static const _pageDuration = Duration(milliseconds: 300);

  final _pages = PageController();
  int _page = 0;
  bool _busy = false;

  /// Unknown until checked; true when precise location is already allowed.
  bool? _locationAllowed;

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _checkPermission() async {
    try {
      final device = await ref.read(trackingPlatformProvider).getDeviceStatus();
      if (!mounted) return;
      setState(
        () => _locationAllowed =
            device.permission == LocationPermissionState.granted,
      );
    } on TrackingException {
      if (mounted) setState(() => _locationAllowed = false);
    }
  }

  void _goTo(int page) => _pages.animateToPage(
    page,
    duration: _pageDuration,
    curve: Curves.easeOut,
  );

  Future<void> _allowLocation() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Shows Android's prompts. Whatever the answer, the home screen and
      // "Start trail" explain what's still missing.
      await ref.read(trackingPlatformProvider).requestPermissions();
    } on TrackingException {
      // E.g. a prompt is already showing; "Start trail" asks again.
    }
    if (!mounted) return;
    setState(() => _busy = false);
    widget.onFinished();
  }

  @override
  Widget build(BuildContext context) {
    final lastPage = _page == _pageCount - 1;
    return PopScope(
      // Back goes to the previous page before leaving onboarding.
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _page > 0) _goTo(_page - 1);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: PageView(
                  controller: _pages,
                  onPageChanged: (page) => setState(() => _page = page),
                  children: const [
                    _ExplorePage(),
                    _HowItWorksPage(),
                    _LocationPage(),
                  ],
                ),
              ),
              _PageDots(count: _pageCount, current: _page),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                child: lastPage
                    ? _LocationActions(
                        locationAllowed: _locationAllowed,
                        busy: _busy,
                        onAllow: _allowLocation,
                        onDone: widget.onFinished,
                      )
                    : Row(
                        children: [
                          TextButton(
                            // Skips to the location page, which still
                            // explains what Retrace does with location.
                            onPressed: () => _goTo(_pageCount - 1),
                            child: const Text('Skip'),
                          ),
                          const Spacer(),
                          FilledButton(
                            onPressed: () => _goTo(_page + 1),
                            child: const Text('Next'),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocationActions extends StatelessWidget {
  const _LocationActions({
    required this.locationAllowed,
    required this.busy,
    required this.onAllow,
    required this.onDone,
  });

  final bool? locationAllowed;
  final bool busy;
  final VoidCallback onAllow;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    const size = Size.fromHeight(52);
    if (locationAllowed ?? false) {
      return FilledButton(
        onPressed: onDone,
        style: FilledButton.styleFrom(minimumSize: size),
        child: const Text('Continue'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          // Disabled until the current permission is known.
          onPressed: busy || locationAllowed == null ? null : onAllow,
          style: FilledButton.styleFrom(minimumSize: size),
          child: const Text('Allow location'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: busy ? null : onDone,
          child: const Text('Not now'),
        ),
      ],
    );
  }
}

class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Page ${current + 1} of $count',
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              width: i == current ? 20 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i == current ? scheme.primary : scheme.outlineVariant,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
        ],
      ),
    );
  }
}

/// Icon, title and content, scrollable on small screens.
class _OnboardingPage extends StatelessWidget {
  const _OnboardingPage({
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
      children: [
        Icon(icon, size: 56, color: theme.colorScheme.primary),
        const SizedBox(height: 24),
        Text(
          title,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 16),
        ...children,
      ],
    );
  }
}

class _ExplorePage extends StatelessWidget {
  const _ExplorePage();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return _OnboardingPage(
      icon: Icons.route,
      title: 'Explore freely. Your way back is saved.',
      children: [
        Text(
          'Retrace records the way you came, so you can always find your '
          'way back: in a busy market, a new neighbourhood or anywhere you '
          'could get lost.',
          style: textTheme.bodyLarge,
        ),
      ],
    );
  }
}

class _HowItWorksPage extends StatelessWidget {
  const _HowItWorksPage();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _OnboardingPage(
      icon: Icons.directions_walk,
      title: 'How it works',
      children: [
        const _Step(
          number: 1,
          title: 'Start a trail',
          text: 'Where you are now. Name the spot if you like.',
        ),
        const _Step(
          number: 2,
          title: 'Put your phone away',
          text: 'Retrace keeps recording with the screen off.',
        ),
        const _Step(
          number: 3,
          title: 'Add landmarks',
          text: 'Mark things you’ll recognise, like “Blue gate”.',
        ),
        const _Step(
          number: 4,
          title: 'Tap Take me back',
          text: 'Follow your trail back to where you started.',
        ),
        const SizedBox(height: 8),
        Text(
          'GPS works best under open sky. Under roofs it can be less '
          'accurate, which is when landmarks help most.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.title, required this.text});

  final int number;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: theme.colorScheme.primaryContainer,
            foregroundColor: theme.colorScheme.onPrimaryContainer,
            child: Text('$number', style: theme.textTheme.labelLarge),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(text, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LocationPage extends StatelessWidget {
  const _LocationPage();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return _OnboardingPage(
      icon: Icons.location_on,
      title: 'Location while you explore',
      children: [
        Text(
          'Retrace needs your precise location to record your trail. It '
          'uses it only while a trail is recording, including when the '
          'screen is off or you’re using other apps.',
          style: textTheme.bodyLarge,
        ),
        const SizedBox(height: 16),
        const _Point(
          icon: Icons.phone_android,
          text: 'Your trails are saved only on this phone.',
        ),
        const _Point(
          icon: Icons.notifications_none,
          text:
              'A notification shows while a trail is recording, so you '
              'always know. Android may ask about notifications too.',
        ),
        const _Point(
          icon: Icons.tune,
          text: 'You can change this any time in your phone’s settings.',
        ),
      ],
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: theme.textTheme.bodyLarge)),
        ],
      ),
    );
  }
}
