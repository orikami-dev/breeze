package com.ryanheise.audioservice;

import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.content.pm.SigningInfo;
import android.os.Build;
import android.os.Process;

import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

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
 *
 * Breeze 3.1: also the known media clients signed with their maker's
 * release key ({@link #PINNED}), so that Android Auto installed from the
 * store on Android 9 and older is trusted even where its key is not Google
 * Play services' one. One rule with the artwork provider: the same table is
 * in packages/ongaku_android/.../CarArtTrust.kt (the provider serves those
 * clients only; this service also trusts the system and Google-signed
 * apps, as before). test/breeze_caller_trust_test.dart fails when the two
 * tables differ: change both.
 */
final class OndeaCallerCheck {
    private static final String GOOGLE_SERVICES = "com.google.android.gms";

    /**
     * Breeze 3.1: known media clients and the SHA-256 of their release
     * keys (lower-case hex). A client with no key is trusted only as part
     * of the system. Same table as CarArtTrust.kt's RELEASE_KEYS.
     */
    private static final String[][] PINNED = {
        // Android Auto (and its rotated key)
        {"com.google.android.projection.gearhead",
            "fdb00c43dbde8b51cb312aa81d3b5fa17713adb94b28f598d77f8eb89daceedf",
            "1ca8dcc0bed3cbd872d2cb791200c0292ca9975768a82d676b8b424fb65b5295"},
        // Android Automotive OS: only ever part of the system
        {"com.android.car.media"},
        {"com.google.android.carassistant",
            "74b6fbf710e8d90d44d340125889b42306a62c4379d0e5a66220e3a68abf90e2"},
        // Media controls, media resumption: only ever part of the system
        {"com.android.systemui"},
        // Assistant
        {"com.google.android.googlequicksearchbox",
            "f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83"},
        // Wear OS companion
        {"com.google.android.wearable.app",
            "85cd5973541be6f477d847a0bcc6aa2527684b819cd5968529664cb07157b6fe"},
    };

    private static final Map<String, Set<String>> PINNED_KEYS = pinnedKeys();

    private static Map<String, Set<String>> pinnedKeys() {
        final Map<String, Set<String>> keys = new HashMap<>();
        for (String[] row : PINNED) {
            keys.put(row[0], Collections.unmodifiableSet(
                    new HashSet<>(Arrays.asList(row).subList(1, row.length))));
        }
        return Collections.unmodifiableMap(keys);
    }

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
            if (signedLikeGoogleServices(packageName)) return true;
            // Breeze 3.1: a known media client with its maker's key.
            return hasPinnedKey(packageName);
        } catch (PackageManager.NameNotFoundException | SecurityException e) {
            return false;
        }
    }

    private boolean signedLikeGoogleServices(String packageName) {
        try {
            final ApplicationInfo services = packageManager.getApplicationInfo(GOOGLE_SERVICES, 0);
            if ((services.flags & ApplicationInfo.FLAG_SYSTEM) == 0) return false;
            return packageManager.checkSignatures(packageName, GOOGLE_SERVICES)
                    == PackageManager.SIGNATURE_MATCH;
        } catch (PackageManager.NameNotFoundException | SecurityException e) {
            return false;
        }
    }

    /** Breeze 3.1: signed with a release key of {@link #PINNED}. */
    @SuppressWarnings("deprecation")
    private boolean hasPinnedKey(String packageName) {
        final Set<String> keys = PINNED_KEYS.get(packageName);
        if (keys == null || keys.isEmpty()) return false;
        try {
            final Signature[] signatures;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                final PackageInfo info = packageManager.getPackageInfo(
                        packageName, PackageManager.GET_SIGNING_CERTIFICATES);
                final SigningInfo signing = info.signingInfo;
                if (signing == null) return false;
                // Several signers: all of them. One: it and the keys it had
                // before (a rotated key carries its history).
                signatures = signing.hasMultipleSigners()
                        ? signing.getApkContentsSigners()
                        : signing.getSigningCertificateHistory();
            } else {
                signatures = packageManager.getPackageInfo(
                        packageName, PackageManager.GET_SIGNATURES).signatures;
            }
            if (signatures == null) return false;
            final MessageDigest digest = MessageDigest.getInstance("SHA-256");
            for (Signature signature : signatures) {
                if (keys.contains(hex(digest.digest(signature.toByteArray())))) return true;
            }
            return false;
        } catch (PackageManager.NameNotFoundException | NoSuchAlgorithmException
                | SecurityException e) {
            return false;
        }
    }

    private static String hex(byte[] bytes) {
        final StringBuilder out = new StringBuilder(bytes.length * 2);
        for (byte b : bytes) out.append(String.format("%02x", b & 0xff));
        return out.toString();
    }

    private static boolean contains(String[] values, String wanted) {
        for (String value : values) {
            if (value.equals(wanted)) return true;
        }
        return false;
    }
}
