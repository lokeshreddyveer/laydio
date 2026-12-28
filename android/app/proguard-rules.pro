# The Swift engine calls into these by name through JNI, so their names and members must stay as written.
-keep class com.laydio.music.Native { *; }
-keep interface com.laydio.music.Reply { *; }
-keepclassmembers class * implements com.laydio.music.Reply { public void reply(boolean, byte[]); }

# Stack traces from release builds stay readable with the mapping file that the build writes next to the APK.
-keepattributes SourceFile,LineNumberTable
