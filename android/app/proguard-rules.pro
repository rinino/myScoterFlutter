# Regole ProGuard/R8 per la build release.
# Flutter e la maggior parte dei plugin includono già le proprie regole;
# qui teniamo solo i keep necessari alle librerie che usano reflection/JNI.

# Firebase / Google Play Services
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**

-keep class com.google.android.gms.** { *; }
-dontwarn com.google.android.gms.**

# Google Mobile Ads (usato in modalità reflection dal plugin Flutter)
-keep class com.google.android.gms.ads.** { *; }

# Flutter local notifications
-keep class com.dexterous.** { *; }

# Evita warning su annotazioni opzionali non incluse
-dontwarn javax.annotation.**
