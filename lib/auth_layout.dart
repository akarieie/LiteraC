import 'package:flutter/material.dart';

const authInk = Color(0xFF492E1E);
const authPeach = Color(0xFFFFB77D);

class AuthLayout extends StatelessWidget {
  const AuthLayout({
    super.key,
    required this.title,
    required this.child,
    this.onBack,
    this.backgroundColor = Colors.white,
    this.panelColor = authPeach,
    this.buttonColor = authInk,
  });
  final String title;
  final Widget child;
  final VoidCallback? onBack;
  final Color backgroundColor;
  final Color panelColor;
  final Color buttonColor;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(28),
      borderSide: BorderSide.none,
    );
    return Theme(
      data: base.copyWith(
        colorScheme: base.colorScheme.copyWith(
          primary: const Color(0xFF9A3F0D),
          onPrimary: Colors.white,
          surface: Colors.white,
          onSurface: authInk,
        ),
        textTheme: base.textTheme.apply(
          bodyColor: authInk,
          displayColor: authInk,
        ),
        inputDecorationTheme: InputDecorationTheme(
          helperMaxLines: 3,
          errorMaxLines: 3,
          filled: true,
          fillColor: Colors.white,
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: const BorderSide(color: Color(0xFF9A3F0D), width: 2),
          ),
          errorBorder: border.copyWith(
            borderSide: const BorderSide(color: Color(0xFFB3261E)),
          ),
          focusedErrorBorder: border.copyWith(
            borderSide: const BorderSide(color: Color(0xFFB3261E), width: 2),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 22,
            vertical: 17,
          ),
          labelStyle: const TextStyle(color: authInk),
          floatingLabelBehavior: FloatingLabelBehavior.never,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: buttonColor,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(52),
            elevation: 3,
            shape: const StadiumBorder(),
            textStyle: TextStyle(
              fontSize: 16,
              fontFamily: base.textTheme.labelLarge?.fontFamily,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: authInk,
            minimumSize: const Size(48, 52),
          ),
        ),
      ),
      child: Scaffold(
        backgroundColor: backgroundColor,
        body: SafeArea(
          bottom: false,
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
                      height: 88,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Center(
                            child: Image.asset(
                              'assets/branding/logo.png',
                              width: 76,
                              height: 76,
                              semanticLabel: 'LiteraC logo',
                            ),
                          ),
                          if (onBack != null)
                            Positioned(
                              left: 8,
                              child: IconButton(
                                tooltip: 'Back',
                                onPressed: onBack,
                                icon: const Icon(Icons.arrow_back_rounded),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Container(
                      width: double.infinity,
                      constraints: BoxConstraints(
                        minHeight: (constraints.maxHeight > 88
                            ? constraints.maxHeight - 88
                            : 0),
                      ),
                      decoration: BoxDecoration(
                        color: panelColor,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(48),
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x33000000),
                            blurRadius: 9,
                            offset: Offset(0, -2),
                          ),
                        ],
                      ),
                      padding: EdgeInsets.fromLTRB(
                        24,
                        26,
                        24,
                        24 + MediaQuery.paddingOf(context).bottom,
                      ),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 400),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 25,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1,
                                ),
                              ),
                              const SizedBox(height: 28),
                              child,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
    backgroundColor: Colors.white,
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
            physics: const NeverScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight,
                minWidth: constraints.maxWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Image.asset(
                      'assets/branding/logo.png',
                      width: constraints.maxHeight < 720 ? 120 : 180,
                      height: constraints.maxHeight < 720 ? 120 : 180,
                      semanticLabel: 'LiteraC logo',
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'LiteraC',
                      style: TextStyle(
                        color: authInk,
                        fontSize: 42,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'A new chapter starts with you.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: authInk, fontSize: 17),
                    ),
                    SizedBox(height: constraints.maxHeight < 720 ? 24 : 40),
                    if (widget.restoring)
                      const CircularProgressIndicator()
                    else
                      TextButton(
                        key: const Key('welcome-continue'),
                        onPressed: widget.onContinue,
                        style: TextButton.styleFrom(
                          backgroundColor: authInk,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.all(16),
                        ),
                        child: const Column(
                          children: [
                            Icon(
                              Icons.keyboard_double_arrow_up_rounded,
                              size: 32,
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Swipe up to log in',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text('or tap to continue'),
                          ],
                        ),
                      ),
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
