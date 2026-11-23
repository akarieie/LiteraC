import 'package:flutter/material.dart';
import 'design.dart';

const authInk = ReadingColors.primary;

class AuthLayout extends StatelessWidget {
  const AuthLayout({
    super.key,
    required this.title,
    required this.child,
    this.onBack,
  });
  final String title;
  final Widget child;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight,
              minWidth: constraints.maxWidth,
            ),
            child: Column(
              children: [
                SizedBox(
                  height: 112,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Center(
                        child: Image.asset(
                          'assets/branding/logo.png',
                          width: 64,
                          height: 64,
                          semanticLabel: 'LiteraC logo',
                        ),
                      ),
                      if (onBack != null)
                        Positioned(
                          left: 12,
                          child: IconButton(
                            tooltip: 'Back',
                            onPressed: onBack,
                            icon: const Icon(Icons.arrow_back),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const ReadingLabel('LiteraC / Reading practice'),
                        const SizedBox(height: 16),
                        Text(
                          title,
                          style: Theme.of(context).textTheme.headlineLarge,
                        ),
                        const SizedBox(height: 24),
                        child,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class WelcomeStart extends StatefulWidget {
  const WelcomeStart({
    super.key,
    required this.onContinue,
    required this.restoring,
  });
  final VoidCallback onContinue;
  final bool restoring;
  @override
  State<WelcomeStart> createState() => _WelcomeStartState();
}

class _WelcomeStartState extends State<WelcomeStart> {
  double _drag = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: GestureDetector(
      key: const Key('welcome-swipe'),
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: (_) => _drag = 0,
      onVerticalDragUpdate: (details) => _drag += details.delta.dy,
      onVerticalDragEnd: (details) {
        if (!widget.restoring &&
            (_drag < -48 || (details.primaryVelocity ?? 0) < -250)) {
          widget.onContinue();
        }
      },
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight,
                minWidth: constraints.maxWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Image.asset(
                      'assets/branding/logo.png',
                      width: 128,
                      height: 128,
                      semanticLabel: 'LiteraC logo',
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'LiteraC',
                      style: TextStyle(
                        color: ReadingColors.primary,
                        fontSize: 40,
                        height: 1.2,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Read a passage. Find your next chapter.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: ReadingColors.secondary,
                        fontSize: 16,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 40),
                    if (widget.restoring)
                      const CircularProgressIndicator()
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: TextButton(
                          key: const Key('welcome-continue'),
                          onPressed: widget.onContinue,
                          style: TextButton.styleFrom(
                            backgroundColor: ReadingColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.all(16),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  'Swipe up to log in',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              SizedBox(width: 12),
                              Icon(Icons.arrow_upward, size: 20),
                            ],
                          ),
                        ),
                      ),
                    if (!widget.restoring) ...[
                      const SizedBox(height: 12),
                      Text(
                        'or tap to continue',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
