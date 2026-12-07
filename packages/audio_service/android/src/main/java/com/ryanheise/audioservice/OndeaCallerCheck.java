package com.ryanheise.audioservice;

import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.os.Process;

import java.util.HashMap;
import java.util.Map;

/**
 * Ondéa: who may browse the library through the media browser and edit the
 * queue from outside the app.
 *
 * Trusted: the app itself, the Android system, system apps (Android Auto
 * on Android 10 and later, Android Automotive, the system media controls,
 * the phone maker's assistants) and apps signed with the same key as Google
 * Play services, itself a system app (Android Auto installed from the store
 * on Android 9 and older, Wear OS). Any other app still sees what is playing
 * and can use play, pause and skip, but gets an empty library.
 */
final class OndeaCallerCheck {
    private static final String GOOGLE_SERVICES = "com.google.android.gms";

    private final PackageManager packageManager;
    private final Map<String, Boolean> cache = new HashMap<>();

    OndeaCallerCheck(Context context) {
        packageManager = context.getApplicationContext().getPackageManager();
    }

    /** packageName may be a placeholder for legacy controllers: the uid decides. */
    synchronized boolean isTrusted(String packageName, int uid) {
        if (uid == Process.myUid() || uid == Process.SYSTEM_UID) return true;
        if (uid < 0) return false;
        final String key = packageName + ":" + uid;
        final Boolean known = cache.get(key);
        if (known != null) return known;
        boolean trusted = false;
        try {
            final String[] packages = packageManager.getPackagesForUid(uid);
            if (packages != null) {
                for (String candidate : packages) {
                    // A caller is judged by its own package when it names one
                    // of its uid's packages, otherwise by any of them.
                    if (packageName != null && !packageName.equals(candidate)
                            && contains(packages, packageName)) {
                        continue;
                    }
                    if (isTrustedPackage(candidate)) {
                        trusted = true;
                        break;
                    }
                }
            }
        } catch (SecurityException e) {
            trusted = false;
        }
        cache.put(key, trusted);
        return trusted;
    }

    private boolean isTrustedPackage(String packageName) {
        try {
            final ApplicationInfo info = packageManager.getApplicationInfo(packageName, 0);
            final int systemFlags = ApplicationInfo.FLAG_SYSTEM | ApplicationInfo.FLAG_UPDATED_SYSTEM_APP;
            if ((info.flags & systemFlags) != 0) return true;
            final ApplicationInfo services = packageManager.getApplicationInfo(GOOGLE_SERVICES, 0);
            if ((services.flags & ApplicationInfo.FLAG_SYSTEM) == 0) return false;
            return packageManager.checkSignatures(packageName, GOOGLE_SERVICES)
                    == PackageManager.SIGNATURE_MATCH;
        } catch (PackageManager.NameNotFoundException | SecurityException e) {
            return false;
        }
    }

    private static boolean contains(String[] values, String wanted) {
        for (String value : values) {
            if (value.equals(wanted)) return true;
        }
        return false;
    }
}
