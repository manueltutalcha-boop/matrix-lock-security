# Flutter wrapper & native classes
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Flutter embedding optionally references Play Core deferred components
-dontwarn com.google.android.play.core.**

# Keep app Activities, Services, Receivers, and WorkManager Workers
-keep class com.example.matrix_lock.** { *; }

# Room & WorkManager generated Database and DAO implementations (required under R8 full mode)
-keep class * extends androidx.room.RoomDatabase {
    public <init>();
    *;
}
-keep class androidx.work.impl.WorkDatabase { *; }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keep class androidx.work.impl.WorkDatabase_Impl$* { *; }
-keep class androidx.work.impl.model.** { *; }
-keep class androidx.work.impl.background.** { *; }
-keep class androidx.work.WorkerParameters { *; }
-keep class androidx.work.OverwritingInputMerger {
    public <init>();
}
-keep class androidx.work.ArrayCreatingInputMerger {
    public <init>();
}
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class * extends androidx.work.CoroutineWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class * extends androidx.work.Worker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}

# AndroidX App Startup initializers instantiated via reflection
-keep class * implements androidx.startup.Initializer {
    public <init>();
    *;
}

# AndroidX Biometric internal fragments & ViewModel
-keep class androidx.biometric.** { *; }
