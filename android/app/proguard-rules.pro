# Disable multi-pass bytecode optimization (keeps shrinking & obfuscation enabled).
# Prevents R8 from spending 15+ minutes optimizing ML Kit & Play Services dependencies.
-dontoptimize

# Flutter wrapper & core
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# Play Store Core (Deferred Components referenced by Flutter engine)
-dontwarn com.google.android.play.core.**

# Google ML Kit Text Recognition
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.**

# Camera & CameraX
-keep class androidx.camera.** { *; }
-dontwarn androidx.camera.**

# Local Auth & Biometrics
-keep class androidx.biometric.** { *; }
-keep class io.flutter.plugins.localauth.** { *; }

# Secure Storage & Cryptography
-keep class androidx.security.crypto.** { *; }
-keep class com.it_nomads.fluttersecurestorage.** { *; }

# Receive Sharing Intent
-keep class com.kasem.receive_sharing_intent.** { *; }

# File Picker & OpenFileX & SharePlus
-keep class com.mr.flutter.plugin.filepicker.** { *; }
-keep class com.crazecoder.openfile.** { *; }
-dontwarn com.crazecoder.openfile.**
-keep class dev.fluttercommunity.plus.share.** { *; }
-dontwarn dev.fluttercommunity.plus.share.**

# Apache Tika & XML streaming (referenced by open_filex / Tika mime detector)
-dontwarn org.apache.tika.**
-dontwarn javax.xml.stream.**
-dontwarn javax.xml.**
-dontwarn org.w3c.dom.**

# JNI, annotations, native methods & clean stack trace deobfuscation
-keepattributes *Annotation*,Signature,Exceptions,SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
-keepclassmembers class * {
    native <methods>;
}
-dontwarn javax.annotation.**
-dontwarn com.google.errorprone.annotations.**

# Application Host
-keep class com.purefile.toolbox.** { *; }

# AndroidX & AppCompat
-keep class androidx.appcompat.** { *; }
-keep class androidx.fragment.** { *; }
-keep class androidx.lifecycle.** { *; }
-keep class com.google.android.material.** { *; }


# Google Play In-App Purchase / Billing
-keep class com.android.billingclient.** { *; }
-keep class com.android.billingclient.api.** { *; }
-keep public class com.android.vending.billing.** { *; }
-dontwarn com.android.billingclient.**
-keep class io.flutter.plugins.inapppurchase.** { *; }

# PDFx & Pigeon Platform Channels
-keep class io.scer.pdfx.** { *; }
-keep class dev.flutter.pigeon.** { *; }

# Dart JNI Plugins
-keep class com.github.dart_lang.jni.** { *; }
-keep class com.github.dart_lang.jni_flutter.** { *; }

# Google ML Kit Commons
-keep class com.google_mlkit_commons.** { *; }

# Google Mobile Ads (AdMob) & User Messaging Platform (UMP)
-keep class com.google.android.gms.ads.** { *; }
-dontwarn com.google.android.gms.ads.**
-keep class com.google.android.ump.** { *; }
-dontwarn com.google.android.ump.**

# Tink Crypto (used by flutter_secure_storage / EncryptedSharedPreferences)
-keep class com.google.crypto.tink.** { *; }
-dontwarn com.google.crypto.tink.**

# Connectivity Plus
-keep class dev.fluttercommunity.plus.connectivity.** { *; }
-dontwarn dev.fluttercommunity.plus.connectivity.**

# Google Play In-App Review
-keep class com.google.android.play.core.review.** { *; }
-keep class dev.britannio.in_app_review.** { *; }
-dontwarn com.google.android.play.core.review.**

# AndroidX Room, WorkManager & Startup (R8 full mode strips reflection-invoked <init>() on WorkDatabase_Impl)
-keep class * extends androidx.room.RoomDatabase { *; }
-keep class androidx.work.** { *; }
-keep class androidx.startup.** { *; }

# Package Info Plus (dynamic runtime app version)
-keep class dev.fluttercommunity.plus.packageinfo.** { *; }
-dontwarn dev.fluttercommunity.plus.packageinfo.**
