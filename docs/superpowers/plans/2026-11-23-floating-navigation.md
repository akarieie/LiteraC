# Floating navigation implementation plan

**Approved design:** The user approved the floating white navigation mockup. Apply it to teacher and student bottom navigation: 18 logical pixels of side spacing, 16 pixels above the system safe area, 28-pixel corners, a fine warm border and soft shadow. Keep existing destinations, labels, colors and navigation behavior. Reserve layout space so content stays accessible.

**Goal:** Match the approved bottom bar using existing Flutter widgets.

**Architecture:** Wrap HomeScreen's existing NavigationBar in SafeArea, padding and a rounded decorated container. Clip the navigation surface and ink effects to its corners. Use an 80-pixel bar and pill-shaped selection indicator. Work in the existing workspace because HomeScreen includes uncommitted user work required by this change.

**Tech stack:** Flutter Material, existing ReadingColors.

## Task

- [x] Update `lib/home_screen.dart` with the floating container; retain role selection and callbacks.
- [x] Format the change; run the existing narrow-screen and enlarged-text tests, full Flutter suite and analysis.
- [x] Build a connected debug APK and review the final diff.

## Review focus

Both roles retain their destinations and tap behavior. Labels remain visible at narrow widths and enlarged text. The bottom system inset stays outside the white bar. Scroll content remains reachable. No backend or account behavior changes.

Validation: 113 Flutter tests passed; analysis reported no issues; actual core screen previews rendered successfully; connected debug APK built. Existing end-to-end tests now scroll to Review/View result and settle before tapping because the inset bar reserves more vertical space.
