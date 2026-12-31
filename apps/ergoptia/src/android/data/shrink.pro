# What R8 may do to the classes of the app (build-apk.cjs). It leaves out what
# nothing calls; it renames nothing, so that a report of a crash stays close to the
# sources before its mapping is applied (README).
-dontobfuscate
-keepattributes SourceFile,LineNumberTable

# The recent Android names classes of Java that the packaged platform lacks.
-dontwarn java.**
-dontwarn javax.**

# Android asks an enumeration for its values by the name of the method, for an EnumMap.
-keepclassmembers enum * {
	public static **[] values();
	public static ** valueOf(java.lang.String);
}

# The probe of the phones reads these by their name (Probe.java).
-keepclassmembers class keyboard.Clavier { java.lang.String surroundings; }
-keep class keyboard.Opening { java.lang.String told(); }
