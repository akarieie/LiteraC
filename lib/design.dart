import 'package:flutter/material.dart';

abstract final class ReadingColors {
  static const paper = Color(0xFFFAF9F6);
  static const surface = Colors.white;
  static const raised = Color(0xFFF1EEE8);
  static const ink = Color(0xFF352B23);
  static const secondary = Color(0xFF655D54);
  static const muted = Color(0xFF756B60);
  static const line = Color(0xFFE3DED5);
  static const primary = Color(0xFF492E1E);
  static const amber = Color(0xFF866022);
  static const selection = Color(0xFFF3E7CB);
  static const error = Color(0xFFAC3630);
}

ThemeData readingTheme() {
  final colors = ColorScheme.fromSeed(
    seedColor: ReadingColors.primary,
    primary: ReadingColors.primary,
    onPrimary: Colors.white,
    primaryContainer: ReadingColors.selection,
    onPrimaryContainer: ReadingColors.ink,
    secondary: ReadingColors.amber,
    onSecondary: Colors.white,
    secondaryContainer: ReadingColors.selection,
    onSecondaryContainer: ReadingColors.ink,
    surface: ReadingColors.surface,
    onSurface: ReadingColors.ink,
    onSurfaceVariant: ReadingColors.secondary,
    outline: ReadingColors.muted,
    outlineVariant: ReadingColors.line,
    error: ReadingColors.error,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    fontFamily: 'Roboto',
  );
  final text = base.textTheme
      .copyWith(
        displayMedium: const TextStyle(
          fontSize: 48,
          height: 1.15,
          fontWeight: FontWeight.w500,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
        headlineLarge: const TextStyle(
          fontSize: 32,
          height: 1.2,
          fontWeight: FontWeight.w500,
        ),
        headlineMedium: const TextStyle(
          fontSize: 28,
          height: 1.25,
          fontWeight: FontWeight.w500,
        ),
        headlineSmall: const TextStyle(
          fontSize: 24,
          height: 1.3,
          fontWeight: FontWeight.w500,
        ),
        titleLarge: const TextStyle(
          fontSize: 20,
          height: 1.35,
          fontWeight: FontWeight.w500,
        ),
        titleMedium: const TextStyle(
          fontSize: 16,
          height: 1.4,
          fontWeight: FontWeight.w500,
        ),
        titleSmall: const TextStyle(
          fontSize: 14,
          height: 1.4,
          fontWeight: FontWeight.w500,
        ),
        bodyLarge: const TextStyle(fontSize: 16, height: 1.5),
        bodyMedium: const TextStyle(fontSize: 14, height: 1.5),
        bodySmall: const TextStyle(
          fontSize: 12,
          height: 1.5,
          color: ReadingColors.muted,
        ),
        labelLarge: const TextStyle(
          fontSize: 14,
          height: 1.3,
          fontWeight: FontWeight.w500,
        ),
        labelMedium: const TextStyle(
          fontSize: 12,
          height: 1.4,
          fontWeight: FontWeight.w500,
        ),
        labelSmall: const TextStyle(
          fontSize: 11,
          height: 1.4,
          fontWeight: FontWeight.w500,
        ),
      )
      .apply(
        fontFamily: 'Roboto',
        bodyColor: ReadingColors.ink,
        displayColor: ReadingColors.ink,
      )
      .copyWith(
        bodySmall: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 12,
          height: 1.5,
          color: ReadingColors.muted,
        ),
      );
  final controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(10),
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: ReadingColors.line),
  );
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: ReadingColors.paper,
    appBarTheme: AppBarTheme(
      backgroundColor: ReadingColors.paper,
      foregroundColor: ReadingColors.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
      iconTheme: const IconThemeData(size: 20, color: ReadingColors.secondary),
    ),
    iconTheme: const IconThemeData(size: 20, color: ReadingColors.secondary),
    cardTheme: CardThemeData(
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      color: ReadingColors.surface,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: ReadingColors.line),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      minLeadingWidth: 20,
      horizontalTitleGap: 12,
      iconColor: ReadingColors.secondary,
      titleTextStyle: text.titleMedium,
      subtitleTextStyle: text.bodySmall,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ReadingColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: ReadingColors.primary, width: 1.5),
      ),
      errorBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: ReadingColors.error),
      ),
      focusedErrorBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: ReadingColors.error, width: 1.5),
      ),
      disabledBorder: inputBorder,
      labelStyle: text.bodyMedium?.copyWith(color: ReadingColors.secondary),
      hintStyle: text.bodyMedium?.copyWith(color: ReadingColors.muted),
      errorMaxLines: 3,
      helperMaxLines: 3,
      prefixIconColor: ReadingColors.muted,
      suffixIconColor: ReadingColors.muted,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ReadingColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        elevation: 0,
        shape: controlShape,
        textStyle: text.labelLarge,
        iconSize: 20,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: ReadingColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 48),
        elevation: 0,
        shape: controlShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ReadingColors.primary,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: controlShape,
        textStyle: text.labelLarge,
        iconSize: 20,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ReadingColors.ink,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        side: const BorderSide(color: ReadingColors.line),
        shape: controlShape,
        textStyle: text.labelLarge,
        iconSize: 20,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      backgroundColor: ReadingColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: ReadingColors.selection,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
      ),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelMedium!.copyWith(
          color: states.contains(WidgetState.selected)
              ? ReadingColors.primary
              : ReadingColors.secondary,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 20,
          color: states.contains(WidgetState.selected)
              ? ReadingColors.primary
              : ReadingColors.muted,
        ),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: ReadingColors.primary,
      unselectedLabelColor: ReadingColors.secondary,
      labelStyle: text.labelLarge,
      unselectedLabelStyle: text.labelLarge,
      dividerColor: ReadingColors.line,
      indicatorColor: ReadingColors.amber,
      indicatorSize: TabBarIndicatorSize.label,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ReadingColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: text.headlineSmall,
      contentTextStyle: text.bodyMedium,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: ReadingColors.paper,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: ReadingColors.line,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: ReadingColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: text.bodyMedium,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: ReadingColors.amber,
      linearTrackColor: ReadingColors.raised,
      linearMinHeight: 6,
      borderRadius: BorderRadius.all(Radius.circular(4)),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: ReadingColors.primary,
      inactiveTrackColor: ReadingColors.line,
      thumbColor: ReadingColors.primary,
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: ReadingColors.surface,
      selectedColor: ReadingColors.selection,
      side: const BorderSide(color: ReadingColors.line),
      shape: controlShape,
      labelStyle: text.labelLarge,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: ReadingColors.ink,
      contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: controlShape,
    ),
    dividerTheme: const DividerThemeData(
      color: ReadingColors.line,
      thickness: 1,
    ),
  );
}

/// A small bookmark identifies reading content without decorating the chrome.
class ReadingLabel extends StatelessWidget {
  const ReadingLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Icon(Icons.bookmark_outline, color: ReadingColors.amber, size: 20),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
    ],
  );
}

class WorkNotice extends StatelessWidget {
  const WorkNotice({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: ReadingColors.raised,
      borderRadius: BorderRadius.circular(10),
    ),
    child: DefaultTextStyle.merge(
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: ReadingColors.secondary),
      child: child,
    ),
  );
}
