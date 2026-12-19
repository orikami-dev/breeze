# Breeze 3.1: Musify's `-keep class io.flutter.util.** { *; }` is gone. It was
# for path_provider_android 2.2.x, whose JNI bindings called
# io.flutter.util.PathUtils by name. Since 2.3.0 the bindings only name
# android.content.Context, java.io.File and android.os.Environment (framework
# classes, see its lib/src/path_provider.g.dart), and no native library of the
# APK names an io/flutter/util class (scripts/release_checks.sh looks).
