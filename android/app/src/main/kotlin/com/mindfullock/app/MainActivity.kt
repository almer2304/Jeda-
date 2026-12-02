package com.mindfullock.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.provider.Settings.Secure
import android.text.TextUtils
import androidx.core.app.NotificationManagerCompat
import androidx.localbroadcastmanager.content.LocalBroadcastManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import java.io.ByteArrayOutputStream
import org.json.JSONArray
import org.json.JSONObject

import android.app.ActivityManager

class MainActivity : FlutterActivity() {
    companion object {
        @Volatile
        var isActivityVisible: Boolean = false
            private set
    }

    private val METHOD_CHANNEL = "com.mindfullock/control"
    private val EVENT_CHANNEL = "com.mindfullock/app_events"
    private val VPN_REQUEST_CODE = 1001
    
    private var eventSink: EventChannel.EventSink? = null
    private var isGlobalReceiverRegistered: Boolean = false

    private val blockEventReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == "APP_BLOCKED_EVENT") {
                val packageName = intent.getStringExtra("package_name")
                if (packageName != null) {
                    runOnUiThread {
                        eventSink?.success(packageName)
                    }
                }
            } else if (intent?.action == "JEDA_ADMIN_DISABLE_REQUESTED") {
                runOnUiThread {
                    eventSink?.success("ADMIN_DISABLE_REQUESTED")
                }
            } else if (intent?.action == "USE_EMERGENCY_TICKET") {
                val quotaId = intent.getStringExtra("quota_id") ?: ""
                val durationMinutes = intent.getIntExtra("duration_minutes", 5)
                runOnUiThread {
                    eventSink?.success("EMERGENCY_TICKET_USED:$quotaId:$durationMinutes")
                }
            } else if (intent?.action == "QUOTA_USAGE_TICK") {
                val packageName = intent.getStringExtra("package_name") ?: ""
                val seconds = intent.getIntExtra("seconds", 0)
                runOnUiThread {
                    eventSink?.success("QUOTA_USAGE:$packageName:$seconds")
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        checkAndSendAdminAttempt(intent)
    }

    override fun onStart() {
        super.onStart()
        isActivityVisible = true
    }

    override fun onResume() {
        super.onResume()
        isActivityVisible = true
        OverlayPermissionGuard.tick(this)
        checkAndSendAdminAttempt(intent)
    }

    override fun onStop() {
        isActivityVisible = false
        super.onStop()
    }

    private fun checkAndSendAdminAttempt(currIntent: Intent?) {
        if (currIntent?.getStringExtra("action") == "ADMIN_DISABLE_ATTEMPT" ||
            currIntent?.getStringExtra("route") == "/forced_uninstall_warning") {
            currIntent.removeExtra("action")
            currIntent.removeExtra("route")
            runOnUiThread {
                eventSink?.success("ADMIN_DISABLE_REQUESTED")
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        if (Build.VERSION.SDK_INT >= 33) {
            if (checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 1005)
            }
        }

        val filter = IntentFilter()
        filter.addAction("APP_BLOCKED_EVENT")
        filter.addAction("JEDA_ADMIN_DISABLE_REQUESTED")
        filter.addAction("USE_EMERGENCY_TICKET")
        filter.addAction("QUOTA_USAGE_TICK")
        LocalBroadcastManager.getInstance(this).registerReceiver(blockEventReceiver, filter)
        // Also register globally for the device admin broadcast with Android 14+ compatibility
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(blockEventReceiver, IntentFilter("JEDA_ADMIN_DISABLE_REQUESTED"), Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(blockEventReceiver, IntentFilter("JEDA_ADMIN_DISABLE_REQUESTED"))
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }

        // Pre-load rules and ensure AppMonitorService runs if rules are present
        BlockRulesManager.loadRules(this)
        val savedRulesJson = BlockRulesManager.getBlockedRulesJson(this)
        if (!savedRulesJson.isNullOrEmpty() && savedRulesJson != "[]") {
            try {
                val serviceIntent = Intent(this, AppMonitorService::class.java).apply {
                    putExtra("blocked_packages", savedRulesJson)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(serviceIntent)
                } else {
                    startService(serviceIntent)
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "startMonitoring" -> {
                        val args = call.arguments as? Map<*, *>
                        val blockedRules = args?.get("blocked_packages") as? List<Map<String, Any>>
                        val intent = Intent(this, AppMonitorService::class.java).apply {
                                }
                        if (blockedRules != null) {
                            val jsonArray = JSONArray()
                            for (map in blockedRules) {
                                val obj = JSONObject()
                                for ((k, v) in map) {
                                    if (v is List<*>) {
                                        val innerArray = JSONArray()
                                        for (item in v) innerArray.put(item)
                                        obj.put(k, innerArray)
                                    } else {
                                        obj.put(k, v)
                                    }
                                }
                                jsonArray.put(obj)
                            }
                            val jsonString = jsonArray.toString()
                            BlockRulesManager.updateRules(jsonString)
                            BlockRulesManager.saveBlockedRulesJson(this, jsonString)
                            intent.putExtra("blocked_packages", jsonString)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        BootReceiver.scheduleWatchdogAlarm(this, 120_000L)
                        result.success(null)
                    }
                    "stopMonitoring" -> {
                        BlockRulesManager.updateRules("[]")
                        BlockRulesManager.saveBlockedRulesJson(this, "[]")
                        OverlayPermissionGuard.clearNagNotifications(this)
                        JedaKeepAliveJobService.scheduleKeepAliveJobs(this)
                        stopService(Intent(this, AppMonitorService::class.java))
                        result.success(null)
                    }
                    "updateBlockedList" -> {
                        val args = call.arguments as? Map<*, *>
                        val blockedRules = args?.get("blocked_packages") as? List<Map<String, Any>>
                        if (blockedRules != null) {
                            val jsonArray = JSONArray()
                            for (map in blockedRules) {
                                val obj = JSONObject()
                                for ((k, v) in map) {
                                    if (v is List<*>) {
                                        val innerArray = JSONArray()
                                        for (item in v) innerArray.put(item)
                                        obj.put(k, innerArray)
                                    } else {
                                        obj.put(k, v)
                                    }
                                }
                                jsonArray.put(obj)
                            }
                            val jsonString = jsonArray.toString()
                            BlockRulesManager.updateRules(jsonString)
                            BlockRulesManager.saveBlockedRulesJson(this, jsonString)

                            val intent = Intent("UPDATE_BLOCKED_LIST")
                            intent.putExtra("blocked_packages", jsonString)
                            LocalBroadcastManager.getInstance(this).sendBroadcast(intent)
                            BootReceiver.scheduleWatchdogAlarm(this, 120_000L)
                        }
                        result.success(null)
                    }
                    "checkUsagePermission" -> {
                        result.success(UsageStatsHelper.isPermissionGranted(this))
                    }
                    "getAppUsageComparison" -> {
                        val packageName = call.argument<String>("package_name") ?: ""
                        val lockStartTime = call.argument<Number>("lock_start_time")?.toLong() ?: 0L
                        val stats = UsageStatsHelper.getAppUsageComparison(this, packageName, lockStartTime)
                        result.success(stats)
                    }
                    "openAppDetailsSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = android.net.Uri.fromParts("package", packageName, null)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                        } catch (e: Exception) {
                            e.printStackTrace()
                        }
                        result.success(null)
                    }
                    "openUsageSettings" -> {
                        startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
                        result.success(null)
                    }
                    "checkOverlayPermission" -> {
                        val overlayManager = OverlayManager.getInstance(this)
                        result.success(overlayManager.isPermissionGranted())
                    }
                    "openOverlaySettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            try {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                    android.net.Uri.parse("package:$packageName")
                                )
                                startActivity(intent)
                            } catch (_: Exception) {
                                startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION))
                            }
                        }
                        result.success(null)
                    }
                    "checkNotificationPermission" -> {
                        result.success(NotificationManagerCompat.from(this).areNotificationsEnabled())
                    }
                    "openNotificationSettings" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED
                        ) {
                            requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 1005)
                        } else {
                            try {
                                val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                }
                                startActivity(intent)
                            } catch (_: Exception) {
                                val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = android.net.Uri.fromParts("package", packageName, null)
                                }
                                startActivity(intent)
                            }
                        }
                        result.success(null)
                    }
                    "checkBatteryOptimization" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            result.success(pm.isIgnoringBatteryOptimizations(packageName))
                        } else {
                            result.success(true)
                        }
                    }
                    "openBatterySettings" -> {
                        // Direct battery-exemption prompt retained for competition/APK distribution UX.
                        // NOTE FOR PLAY STORE RELEASE: Replace ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS
                        // with Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS to comply with Play policy.
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val intent = Intent(
                                    Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                    android.net.Uri.parse("package:$packageName")
                                )
                                startActivity(intent)
                            } else {
                                startActivity(Intent(Settings.ACTION_BATTERY_SAVER_SETTINGS))
                            }
                        } catch (_: Exception) {
                            try {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                    startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                                }
                            } catch (e2: Exception) {
                                e2.printStackTrace()
                            }
                        }
                        result.success(null)
                    }
                    "getInstalledApps" -> {
                        // Query only launchable apps via <queries> (no QUERY_ALL_PACKAGES needed on Android 11+)
                        val pm = packageManager
                        val launcherIntent = Intent(Intent.ACTION_MAIN).apply {
                            addCategory(Intent.CATEGORY_LAUNCHER)
                        }
                        val resolveInfos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            pm.queryIntentActivities(
                                launcherIntent,
                                PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_ALL.toLong())
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            pm.queryIntentActivities(launcherIntent, PackageManager.MATCH_ALL)
                        }
                        val seenPackages = HashSet<String>()
                        val appList = mutableListOf<Map<String, String>>()
                        for (info in resolveInfos) {
                            val pkg = info.activityInfo?.packageName ?: continue
                            if (pkg == packageName || !seenPackages.add(pkg)) continue
                            val label = info.loadLabel(pm)?.toString()?.takeIf { it.isNotBlank() } ?: pkg
                            appList.add(
                                mapOf(
                                    "name" to label,
                                    "packageName" to pkg
                                )
                            )
                        }
                        appList.sortBy { it["name"]?.lowercase() }
                        result.success(appList)
                    }
                    "getAppIcon" -> {
                        val pkg = call.argument<String>("packageName")
                        if (pkg.isNullOrEmpty()) {
                            result.error("INVALID_ARGS", "Package name is null or empty", null)
                        } else {
                            try {
                                val pm = packageManager
                                val drawable = pm.getApplicationIcon(pkg)
                                val bitmap = if (drawable is BitmapDrawable && drawable.bitmap != null) {
                                    drawable.bitmap
                                } else {
                                    val width = if (drawable.intrinsicWidth > 0) drawable.intrinsicWidth else 128
                                    val height = if (drawable.intrinsicHeight > 0) drawable.intrinsicHeight else 128
                                    val bm = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                                    val canvas = Canvas(bm)
                                    drawable.setBounds(0, 0, canvas.width, canvas.height)
                                    drawable.draw(canvas)
                                    bm
                                }
                                val stream = ByteArrayOutputStream()
                                bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
                                result.success(stream.toByteArray())
                            } catch (e: Exception) {
                                result.success(null)
                            }
                        }
                    }
                    "startVpnService" -> {
                        val vpnIntent = VpnService.prepare(this)
                        if (vpnIntent != null) {
                            startActivityForResult(vpnIntent, VPN_REQUEST_CODE)
                        } else {
                            DnsFilterService.start(this)
                        }
                        result.success(null)
                    }
                    "stopVpnService" -> {
                        DnsFilterService.stop(this)
                        result.success(null)
                    }
                    "getVpnEnvironmentStatus" -> {
                        var hasOtherVpn = false
                        var isPrivateDnsActive = false
                        try {
                            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                            val activeNetwork = cm?.activeNetwork
                            if (activeNetwork != null) {
                                val caps = cm.getNetworkCapabilities(activeNetwork)
                                hasOtherVpn = (caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true) && !DnsFilterService.isRunning
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                    val lp = cm.getLinkProperties(activeNetwork)
                                    isPrivateDnsActive = lp?.isPrivateDnsActive == true
                                }
                            }
                        } catch (e: Exception) {
                            e.printStackTrace()
                        }
                        result.success(
                            mapOf(
                                "isRunning" to DnsFilterService.isRunning,
                                "hasOtherVpn" to hasOtherVpn,
                                "isPrivateDnsActive" to isPrivateDnsActive
                            )
                        )
                    }
                    "checkVpnStatus" -> {
                        result.success(DnsFilterService.isRunning)
                    }
                    "checkDeviceAdminPermission" -> {
                        val dpm = getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
                        val compName = ComponentName(this, JedaDeviceAdminReceiver::class.java)
                        result.success(dpm.isAdminActive(compName))
                    }
                    "requestDeviceAdminPermission" -> {
                        val compName = ComponentName(this, JedaDeviceAdminReceiver::class.java)
                        val intent = Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
                        intent.putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, compName)
                        intent.putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION, "Jeda membutuhkan ini agar tidak mudah dihapus saat Anda sedang terdistraksi.")
                        startActivity(intent)
                        result.success(null)
                    }
                    "checkAccessibilityPermission" -> {
                        var accessibilityEnabled = 0
                        val service = "$packageName/${JedaAccessibilityService::class.java.canonicalName}"
                        try {
                            accessibilityEnabled = Secure.getInt(contentResolver, android.provider.Settings.Secure.ACCESSIBILITY_ENABLED)
                        } catch (e: Exception) {
                            e.printStackTrace()
                        }
                        var isEnabled = false
                        if (accessibilityEnabled == 1) {
                            val settingValue = Secure.getString(contentResolver, Secure.ENABLED_ACCESSIBILITY_SERVICES)
                            if (settingValue != null) {
                                val splitter = TextUtils.SimpleStringSplitter(':')
                                splitter.setString(settingValue)
                                while (splitter.hasNext()) {
                                    val accessabilityService = splitter.next()
                                    if (accessabilityService.equals(service, ignoreCase = true)) {
                                        isEnabled = true
                                    }
                                }
                            }
                        }
                        result.success(isEnabled)
                    }
                    "requestAccessibilityPermission" -> {
                        startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                        result.success(null)
                    }
                    "setDemoMode" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        BlockRulesManager.saveDemoModeEnabled(this, enabled)
                        result.success(null)
                    }
                    "removeDeviceAdmin" -> {
                        val dpm = getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
                        val compName = ComponentName(this, JedaDeviceAdminReceiver::class.java)
                        if (dpm.isAdminActive(compName)) {
                            dpm.removeActiveAdmin(compName)
                        }
                        result.success(null)
                    }
                    "getNativeQuotaUsage" -> {
                        BlockRulesManager.checkAndResetDailyQuotas(this)
                        val jsonString = BlockRulesManager.getBlockedRulesJson(this)
                        val usageMap = mutableMapOf<String, Int>()
                        if (jsonString != null) {
                            try {
                                val array = JSONArray(jsonString)
                                for (i in 0 until array.length()) {
                                    val obj = array.getJSONObject(i)
                                    if (obj.optBoolean("isQuota", false)) {
                                        val pkg = obj.optString("packageName")
                                        val used = obj.optInt("usedTodaySeconds", 0)
                                        if (pkg.isNotEmpty()) {
                                            usageMap[pkg] = used
                                        }
                                    }
                                }
                            } catch (e: Exception) {
                                e.printStackTrace()
                            }
                        }
                        result.success(usageMap)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                e.printStackTrace()
                result.error("ERROR", e.message, null)
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VPN_REQUEST_CODE && resultCode == RESULT_OK) {
            DnsFilterService.start(this)
        }
    }

    override fun onDestroy() {
        isActivityVisible = false
        try {
            if (BlockRulesManager.hasAnyActiveRules(this)) {
                BootReceiver.scheduleWatchdogAlarm(this, 600L)
            }
        } catch (_: Exception) {}
        super.onDestroy()
        LocalBroadcastManager.getInstance(this).unregisterReceiver(blockEventReceiver)
        if (isGlobalReceiverRegistered) {
            try {
                unregisterReceiver(blockEventReceiver)
            } catch (_: Exception) {}
            isGlobalReceiverRegistered = false
        }
    }
}
