package io.github.mswudy.evreadonly

import android.content.Intent
import android.os.Environment
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "evreadonly/diagnostics",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "documentsPath" -> result.success(documentsDirectory())
                "launchArguments" -> result.success(launchArguments())
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    /**
     * Writable, persistent app-specific external Documents directory so the
     * BLE test log can be pulled with `adb pull` without broad storage access.
     */
    private fun documentsDirectory(): String {
        val external = getExternalFilesDir(Environment.DIRECTORY_DOCUMENTS)
        return (external ?: filesDir).absolutePath
    }

    /**
     * QA-only launch extras, mapped to the same flag spellings the iOS native
     * side passes to Dart. Example:
     * `adb shell am start -n io.github.mswudy.evreadonly/.MainActivity \
     *   --es evStartTab cloud --es evSettingsPage cloud`.
     */
    private fun launchArguments(): List<String> {
        val arguments = mutableListOf<String>()
        val extras = intent?.extras ?: return arguments
        val flags = listOf(
            "evStartTab" to "-evStartTab",
            "evSettingsPage" to "-evSettingsPage",
            "evCloudTab" to "-evCloudTab",
            "evCloudScroll" to "-evCloudScroll",
        )
        for ((extra, flag) in flags) {
            val value = extras.getString(extra) ?: continue
            arguments.add(flag)
            arguments.add(value)
        }
        return arguments
    }
}
