package io.github.mswudy.evreadonly

import android.Manifest
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_POST_NOTIFICATIONS = 7301
    }

    private var pendingKeepAliveStart: MethodChannel.Result? = null
    private var pendingKeepAliveWithLocation = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Car-dashboard use: keep the screen awake while this foreground
        // activity is visible. The flag stops applying once the activity is no
        // longer in front, so normal system sleep still works elsewhere.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    /**
     * The Dart ride recorder lives in this activity's Flutter engine. When the
     * activity is destroyed (Back / finish(), or the system tearing it down),
     * that engine is gone too, so the foreground service must not keep a stale
     * "骑行记录中" notification alive. Home and screen-off only stop the
     * activity, so normal background recording is unaffected; rotations are
     * handled in place via android:configChanges.
     */
    override fun onDestroy() {
        stopService(Intent(this, RideKeepAliveService::class.java))
        super.onDestroy()
    }

    /**
     * Read-only identity for the diagnostic-log device label. The Android ID
     * is app-scoped on Android 8+ and is only sent (last 6 chars + model) to
     * the user's own N1, never to a third party and never into the BLE log.
     */
    private fun deviceIdentity(): Map<String, Any> {
        val androidId = try {
            Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: ""
        } catch (_: Exception) {
            ""
        }
        return mapOf(
            "androidId" to androidId,
            "model" to Build.MODEL,
            "manufacturer" to Build.MANUFACTURER,
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            messenger,
            "evreadonly/diagnostics",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "documentsPath" -> result.success(documentsDirectory())
                "launchArguments" -> result.success(launchArguments())
                "deviceIdentity" -> result.success(deviceIdentity())
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            messenger,
            "evreadonly/ride_keepalive",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> handleKeepAliveStart(
                    result,
                    call.argument<Boolean>("withLocation") == true,
                )
                "stop" -> {
                    stopService(Intent(this, RideKeepAliveService::class.java))
                    result.success(null)
                }
                "isRunning" -> result.success(RideKeepAliveService.isRunning)
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            messenger,
            "evreadonly/updater",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "updatesDir" -> result.success(updatesDirectory())
                "currentVersionCode" -> result.success(currentVersionCode())
                "canRequestPackageInstalls" -> result.success(canRequestPackageInstalls())
                "openInstallPermissionSettings" -> result.success(openInstallPermissionSettings())
                "installApk" -> result.success(installApk(call.argument<String>("path")))
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_POST_NOTIFICATIONS) return
        val pending = pendingKeepAliveStart ?: return
        pendingKeepAliveStart = null
        // Starting a foreground service does not require POST_NOTIFICATIONS:
        // when the user declines, the service still runs but Android simply
        // hides its ongoing notification. Background ride recording is more
        // valuable than the notification, so always start it.
        pending.success(startKeepAliveService(pendingKeepAliveWithLocation))
    }

    /**
     * Android 13+ requires POST_NOTIFICATIONS for a visible ongoing
     * notification. We request it before starting the service, but still start
     * the service if the user denies it (the notification is then hidden).
     */
    private fun handleKeepAliveStart(
        result: MethodChannel.Result,
        withLocation: Boolean,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            if (pendingKeepAliveStart != null) {
                result.error("busy", "Notification permission request already in progress", null)
                return
            }
            pendingKeepAliveStart = result
            pendingKeepAliveWithLocation = withLocation
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQUEST_POST_NOTIFICATIONS,
            )
            return
        }
        result.success(startKeepAliveService(withLocation))
    }

    private fun startKeepAliveService(withLocation: Boolean): Boolean {
        return try {
            val intent = Intent(this, RideKeepAliveService::class.java).apply {
                putExtra(RideKeepAliveService.EXTRA_WITH_LOCATION, withLocation)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
            true
        } catch (_: Exception) {
            // Android 12+ forbids starting an FGS from the background; the
            // Dart caller keeps recording in the foreground and shows status.
            false
        }
    }

    /**
     * Writable, persistent app-specific external Documents directory so the
     * BLE test log can be pulled with `adb pull` without broad storage access.
     */
    private fun documentsDirectory(): String {
        val external = getExternalFilesDir(Environment.DIRECTORY_DOCUMENTS)
        return (external ?: filesDir).absolutePath
    }

    private fun updatesDirectory(): String {
        val dir = File(filesDir, "updates")
        dir.mkdirs()
        return dir.absolutePath
    }

    private fun currentVersionCode(): Long {
        return try {
            val info = packageManager.getPackageInfo(packageName, 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
        } catch (_: Exception) {
            0L
        }
    }

    private fun canRequestPackageInstalls(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    private fun openInstallPermissionSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return try {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun signingCertSha256(info: PackageInfo): Set<String> {
        val signatures: Array<Signature> =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val signing = info.signingInfo
                val modern = if (signing != null) {
                    if (signing.hasMultipleSigners()) {
                        signing.apkContentsSigners
                    } else {
                        signing.signingCertificateHistory
                    }
                } else {
                    emptyArray()
                }
                if (modern.isNotEmpty()) {
                    modern
                } else {
                    // Android 9/10 only populate certificates for an APK
                    // archive when GET_SIGNATURES is requested. Some OEM
                    // builds also leave signingInfo null. Fall back to the
                    // legacy signatures instead of misreporting a mismatch.
                    @Suppress("DEPRECATION")
                    info.signatures ?: return emptySet()
                }
            } else {
                @Suppress("DEPRECATION")
                info.signatures ?: return emptySet()
            }
        return signatures.map { signature ->
            MessageDigest.getInstance("SHA-256")
                .digest(signature.toByteArray())
                .joinToString("") { "%02x".format(it.toInt() and 0xFF) }
        }.toSet()
    }

    /**
     * Opens the system package installer for an APK downloaded into
     * filesDir/updates. The package must be newer than this build, carry the
     * same application id and be signed by the same release certificate;
     * anything else is refused before the system installer is shown. Android
     * still asks the user to confirm the installation; nothing is silent.
     */
    private fun installApk(path: String?): String {
        if (path.isNullOrBlank()) return "invalid_path"
        val updatesDir = File(filesDir, "updates").canonicalFile
        val apk = File(path).canonicalFile
        if (!apk.path.startsWith(updatesDir.path + File.separator) || !apk.isFile) {
            return "invalid_path"
        }
        // API 28/29's getPackageArchiveInfo only parses certificates when
        // GET_SIGNATURES is requested; Android 11+ accepts either flag. Ask
        // for both so the archive check works on every Android version.
        @Suppress("DEPRECATION")
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES or PackageManager.GET_SIGNATURES
        } else {
            PackageManager.GET_SIGNATURES
        }
        val archive = try {
            packageManager.getPackageArchiveInfo(apk.absolutePath, flags)
        } catch (_: Exception) {
            null
        } ?: return "invalid_apk"
        if (archive.packageName != packageName) return "wrong_package"
        val archiveCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            archive.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            archive.versionCode.toLong()
        }
        if (archiveCode <= currentVersionCode()) return "not_newer"
        val currentCerts = try {
            signingCertSha256(packageManager.getPackageInfo(packageName, flags))
        } catch (_: Exception) {
            emptySet<String>()
        }
        val archiveCerts = signingCertSha256(archive)
        if (currentCerts.isEmpty() || archiveCerts != currentCerts) {
            return "signature_mismatch"
        }
        if (!canRequestPackageInstalls()) return "permission_required"
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", apk)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            "started"
        } catch (_: Exception) {
            "installer_unavailable"
        }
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
