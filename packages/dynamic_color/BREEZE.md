# dynamic_color 2.1.0, Breeze copy

Copy of [dynamic_color](https://pub.dev/packages/dynamic_color) 2.1.0
(Apache 2.0, see LICENSE), used through `dependency_overrides` in the app's
`pubspec.yaml`, for one change (Breeze 3.0.3, léger):

- Android: no dependency on Material Components (`com.google.android.material`,
  which brings AppCompat, Fragment, RecyclerView...). The plugin only called
  `DynamicColors.isDynamicColorAvailable()`; that check (Android 13+, or
  Android 12 on the makers listed by Material Components 1.7.0, Samsung from
  One UI 4.1) is copied in `DynamicColorPlugin.kt`. The Android release APK
  loses the AppCompat and Material code and resources that nothing else used.

Dart, Linux, macOS and Windows code are unchanged. The example, the tests and
the screenshots of the original package are left out. To update: copy the new
version over this folder and re-apply the `Breeze:` lines of
`android/build.gradle.kts` and `DynamicColorPlugin.kt`.
