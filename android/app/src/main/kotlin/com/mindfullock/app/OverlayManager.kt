package com.mindfullock.app

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Build
import android.os.CountDownTimer
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewTreeObserver
import android.view.WindowManager
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONObject

class OverlayManager private constructor(context: Context) {
    private val appContext = context.applicationContext
    private val windowManager = appContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val mainHandler = Handler(Looper.getMainLooper())
    
    private var overlayView: View? = null
    @Volatile
    private var isOverlayShowing = false
    private var reminderOverlayView: View? = null
    @Volatile
    private var isReminderShowing = false
    @Volatile
    var reminderPackageName = ""
        private set
    private var countDownTimer: CountDownTimer? = null
    private var pendingHomeHideRunnable: Runnable? = null

    @Volatile
    var lastHomeClickTime = 0L
        private set
    @Volatile
    var lastOverlayShownTime = 0L
        private set
    @Volatile
    var lastBlockedPackageName = ""
        private set

    companion object {
        @Volatile
        private var instance: OverlayManager? = null

        fun getInstance(context: Context): OverlayManager {
            return instance ?: synchronized(this) {
                instance ?: OverlayManager(context.applicationContext).also { instance = it }
            }
        }
    }

    fun notifyHomeClicked() {
        lastHomeClickTime = System.currentTimeMillis()
    }

    fun clearHomeClickState() {
        lastHomeClickTime = 0L
        lastBlockedPackageName = ""
    }

    fun isExitingBlockedApp(packageName: String): Boolean {
        return System.currentTimeMillis() - lastHomeClickTime < 1800L &&
            packageName.isNotEmpty() &&
            packageName == lastBlockedPackageName
    }

    fun showOverlay(packageName: String) {
        if (LauncherHelper.isLauncherOrSystem(appContext, packageName)) {
            hideOverlay()
            return
        }
        if (isExitingBlockedApp(packageName)) {
            return
        }

        if (Looper.myLooper() == Looper.getMainLooper()) {
            showOverlayInternal(packageName)
        } else {
            mainHandler.post {
                showOverlayInternal(packageName)
            }
        }
    }

    private fun showOverlayInternal(packageName: String) {
        if (LauncherHelper.isLauncherOrSystem(appContext, packageName)) {
            hideOverlayInternal()
            return
        }
        if (isExitingBlockedApp(packageName)) {
            return
        }

        pendingHomeHideRunnable?.let {
            mainHandler.removeCallbacks(it)
            pendingHomeHideRunnable = null
        }

        // Hard block always supersedes any soft session reminder
        hideReminderOverlayInternal()

        // Sync state: if view is gone but flag is stale, reset
        if (isOverlayShowing && overlayView == null) {
            isOverlayShowing = false
        }

        if (isOverlayShowing) return
        if (!isPermissionGranted()) {
            OverlayPermissionGuard.tick(appContext)
            return
        }

        lastBlockedPackageName = packageName
        lastOverlayShownTime = System.currentTimeMillis()
        val overlayStartMs = SystemClock.elapsedRealtime()

        val ruleInfo = BlockRulesManager.getRuleForPackage(packageName)
        val isQuota = ruleInfo?.optBoolean("isQuota", false) ?: false
        val isScheduled = ruleInfo?.optBoolean("isScheduled", false) ?: false
        val isChallenge = ruleInfo?.optBoolean("isChallenge", false) ?: false
        val isDetox = !isQuota && !isScheduled
        val lockId = ruleInfo?.optString("quotaId")?.takeIf { it.isNotEmpty() }
            ?: ruleInfo?.optString("intervalId")?.takeIf { it.isNotEmpty() }
            ?: packageName
        val expiredIntent = TemporaryPassManager.consumeExpiredPassIntent(appContext, packageName)
        val grantedToday = TemporaryPassManager.getGrantedPassesToday(appContext)
        val remainingPasses = TemporaryPassLogic.remainingPassesToday(grantedToday)
        val streakLabel = TemporaryPassLogic.streakStatusLabel(grantedToday)

        try {
            val windowLayoutParams = WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.MATCH_PARENT,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                    WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                else
                    @Suppress("DEPRECATION")
                    WindowManager.LayoutParams.TYPE_PHONE,
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                        WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                        WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON,
                PixelFormat.TRANSLUCENT
            )
            windowLayoutParams.gravity = Gravity.CENTER

            val rootLayout = LinearLayout(appContext).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER
                setBackgroundColor(Color.parseColor("#F5F0E8"))
            }

            val isProtectedSystemPkg = StrictModeGuard
                .getProtectedSystemPackages(appContext)
                .contains(packageName)
            val isCommitmentMode = BlockRulesManager.getSafePrefs(appContext)
                ?.getBoolean("is_commitment_mode", false) ?: false

            if (isProtectedSystemPkg) {
                val noticeEmoji = TextView(appContext).apply {
                    text = if (isCommitmentMode) "🛡️" else "🔒"
                    textSize = 56f
                    gravity = Gravity.CENTER
                }

                val noticeTitle = TextView(appContext).apply {
                    text = if (isCommitmentMode)
                        "Jeda Dilindungi Mode Komitmen"
                    else
                        "Pengaturan & Penghapusan Ditahan"
                    textSize = 20f
                    setTextColor(Color.parseColor("#2D2D2D"))
                    paint.isFakeBoldText = true
                    gravity = Gravity.CENTER
                    textAlignment = View.TEXT_ALIGNMENT_CENTER
                    setPadding(40, 24, 40, 12)
                }

                val noticeBanner = LinearLayout(appContext).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER
                    setBackgroundColor(Color.parseColor("#FCEAD9"))
                    setPadding(40, 28, 40, 28)
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        setMargins(64, 8, 64, 24)
                    }
                    addView(TextView(appContext).apply {
                        text = if (isCommitmentMode) "PEMBERITAHUAN" else "KUNCI KETAT AKTIF"
                        textSize = 12f
                        setTextColor(Color.parseColor("#8C4A1F"))
                        paint.isFakeBoldText = true
                        gravity = Gravity.CENTER
                        textAlignment = View.TEXT_ALIGNMENT_CENTER
                        setPadding(0, 0, 0, 8)
                    })
                    addView(TextView(appContext).apply {
                        text = if (isCommitmentMode)
                            "Anda sedang berada di Mode Komitmen. Anda tidak dapat menghapus atau menonaktifkan Jeda secara langsung. Jika ingin menghapus Jeda, harus melalui persetujuan Orang Terpercaya."
                        else
                            "Detoks Penuh (Kunci Ketat) sedang berlangsung. Selesaikan sesi fokus terlebih dahulu sebelum membuka Pengaturan atau menghapus aplikasi."
                        textSize = 14f
                        setTextColor(Color.parseColor("#2D2D2D"))
                        gravity = Gravity.CENTER
                        textAlignment = View.TEXT_ALIGNMENT_CENTER
                    })
                }

                val systemBtnContainer = LinearLayout(appContext).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        setMargins(64, 0, 64, 0)
                    }
                }

                val systemBackButton = Button(appContext).apply {
                    text = "Kembali ke Beranda"
                    setBackgroundColor(Color.parseColor("#87A878"))
                    setTextColor(Color.WHITE)
                    setOnClickListener {
                        notifyHomeClicked()
                        UsageStatsHelper.resetCache()
                        val sentHome = JedaAccessibilityService.sendUserToHome()
                        if (!sentHome) {
                            val homeIntent = Intent(Intent.ACTION_MAIN).apply {
                                addCategory(Intent.CATEGORY_HOME)
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                            }
                            appContext.startActivity(homeIntent)
                        }
                        pendingHomeHideRunnable?.let { mainHandler.removeCallbacks(it) }
                        val hideRunnable = Runnable {
                            hideOverlayInternal()
                            pendingHomeHideRunnable = null
                        }
                        pendingHomeHideRunnable = hideRunnable
                        mainHandler.postDelayed(hideRunnable, 350)
                    }
                }
                systemBtnContainer.addView(systemBackButton)

                if (isCommitmentMode) {
                    val requestUninstallBtn = Button(appContext).apply {
                        text = "Minta Persetujuan Orang Terpercaya"
                        setBackgroundColor(Color.parseColor("#EAE3D5"))
                        setTextColor(Color.parseColor("#2D2D2D"))
                        layoutParams = LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT,
                            LinearLayout.LayoutParams.WRAP_CONTENT
                        ).apply {
                            setMargins(0, 14, 0, 0)
                        }
                        setOnClickListener {
                            val launchIntent = Intent(appContext, UnlockRequestActivity::class.java).apply {
                                addFlags(
                                    Intent.FLAG_ACTIVITY_NEW_TASK or
                                        Intent.FLAG_ACTIVITY_CLEAR_TASK or
                                        Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
                                )
                                putExtra(UnlockRequestActivity.EXTRA_PACKAGE_NAME, appContext.packageName)
                                putExtra(UnlockRequestActivity.EXTRA_APP_LABEL, "Hapus Aplikasi Jeda")
                                putExtra(UnlockRequestActivity.EXTRA_LOCK_ID, "uninstall_jeda")
                                putExtra(UnlockRequestActivity.EXTRA_RESTRICTION_KIND, "uninstall_jeda")
                                putExtra(UnlockRequestActivity.EXTRA_IS_CHALLENGE, false)
                                putExtra(UnlockRequestActivity.EXTRA_IS_COMMITMENT, true)
                                putExtra(
                                    UnlockRequestActivity.EXTRA_LAUNCH_ELAPSED_MS,
                                    SystemClock.elapsedRealtime()
                                )
                            }
                            hideOverlayInternal()
                            appContext.startActivity(launchIntent)
                        }
                    }
                    systemBtnContainer.addView(requestUninstallBtn)
                }

                rootLayout.addView(noticeEmoji)
                rootLayout.addView(noticeTitle)
                rootLayout.addView(noticeBanner)
                rootLayout.addView(systemBtnContainer)

                rootLayout.viewTreeObserver.addOnWindowAttachListener(object : ViewTreeObserver.OnWindowAttachListener {
                    override fun onWindowAttached() {
                        isOverlayShowing = true
                    }
                    override fun onWindowDetached() {
                        isOverlayShowing = false
                        overlayView = null
                        countDownTimer?.cancel()
                        countDownTimer = null
                    }
                })

                overlayView = rootLayout
                windowManager.addView(overlayView, windowLayoutParams)
                isOverlayShowing = true
                lastOverlayShownTime = System.currentTimeMillis()
                return
            }

            var appIconView: View? = null
            try {
                val iconDrawable = appContext.packageManager.getApplicationIcon(packageName)
                val iconSize = (72 * appContext.resources.displayMetrics.density).toInt()
                appIconView = ImageView(appContext).apply {
                    setImageDrawable(iconDrawable)
                    layoutParams = LinearLayout.LayoutParams(iconSize, iconSize).apply {
                        gravity = Gravity.CENTER_HORIZONTAL
                        bottomMargin = (8 * appContext.resources.displayMetrics.density).toInt()
                    }
                }
            } catch (e: Exception) {
                appIconView = null
            }

            val emojiText = TextView(appContext).apply {
                text = if (isQuota) "⏳" else "🌿"
                textSize = 64f
                gravity = Gravity.CENTER
            }

            val titleText = TextView(appContext).apply {
                text = if (isQuota) "Jatah Waktu Harian Habis" else "Hei, kamu sedang dalam mode fokus"
                textSize = 20f
                setTextColor(Color.parseColor("#2D2D2D"))
                paint.isFakeBoldText = true
                gravity = Gravity.CENTER
                setPadding(0, 32, 0, 16)
            }

            val groupName = ruleInfo?.optString("groupName", "aplikasi ini") ?: "aplikasi ini"
            val appLabel = resolveAppLabel(packageName, groupName)
            val focusGoal = ruleInfo?.optString("focusGoal", "") ?: ""
            val userDescription = ruleInfo?.optString("description", "") ?: ""

            val subText = TextView(appContext).apply {
                text = if (isQuota)
                    "Kamu telah menggunakan jatah waktu harian untuk $appLabel. Gunakan waktumu dengan bijak hari ini 🌱"
                else
                    "Kamu memilih mengunci $appLabel demi ketenangan dan fokusmu. Tarik napas sejenak sebelum memutuskan."
                textSize = 14f
                setTextColor(Color.parseColor("#2D2D2D"))
                gravity = Gravity.CENTER
                setPadding(36, 0, 36, 12)
                textAlignment = View.TEXT_ALIGNMENT_CENTER
            }

            var psychBox: LinearLayout? = null
            if (focusGoal.isNotEmpty() || userDescription.isNotEmpty()) {
                psychBox = LinearLayout(appContext).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER
                    setBackgroundColor(Color.parseColor("#EAE3D5"))
                    setPadding(36, 24, 36, 24)
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        setMargins(64, 4, 64, 16)
                    }
                    if (focusGoal.isNotEmpty()) {
                        addView(TextView(appContext).apply {
                            text = "🎯 Tujuan Fokusmu: $focusGoal"
                            textSize = 13f
                            setTextColor(Color.parseColor("#2D2D2D"))
                            paint.isFakeBoldText = true
                            gravity = Gravity.CENTER
                            textAlignment = View.TEXT_ALIGNMENT_CENTER
                        })
                    }
                    if (userDescription.isNotEmpty()) {
                        addView(TextView(appContext).apply {
                            text = "“$userDescription”"
                            textSize = 12f
                            setTextColor(Color.parseColor("#5A554C"))
                            gravity = Gravity.CENTER
                            textAlignment = View.TEXT_ALIGNMENT_CENTER
                            setPadding(0, if (focusGoal.isNotEmpty()) 8 else 0, 0, 0)
                        })
                    }
                }
            }

            var expiredIntentBox: TextView? = null
            if (!expiredIntent.isNullOrBlank()) {
                expiredIntentBox = TextView(appContext).apply {
                    text = "Kamu bilang: \"$expiredIntent\". Waktunya selesai."
                    textSize = 13.5f
                    setTextColor(Color.parseColor("#8C4A1F"))
                    setBackgroundColor(Color.parseColor("#FCEAD9"))
                    paint.isFakeBoldText = true
                    gravity = Gravity.CENTER
                    textAlignment = View.TEXT_ALIGNMENT_CENTER
                    setPadding(36, 20, 36, 20)
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        setMargins(64, 4, 64, 16)
                    }
                }
            }

            val passStatusText = TextView(appContext).apply {
                text = "Izin tersisa: $remainingPasses dari ${PolicyConstants.MAX_PASSES_PER_DAY} hari ini • $streakLabel"
                textSize = 12.5f
                setTextColor(
                    if (grantedToday < PolicyConstants.CLEAN_DAY_MAX_PASSES) Color.parseColor("#5C7A50")
                    else if (grantedToday == PolicyConstants.CLEAN_DAY_MAX_PASSES) Color.parseColor("#B86B1A")
                    else Color.parseColor("#C94A4A")
                )
                paint.isFakeBoldText = true
                gravity = Gravity.CENTER
                setPadding(40, 0, 40, 24)
                textAlignment = View.TEXT_ALIGNMENT_CENTER
            }

            val btnContainer = LinearLayout(appContext).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    setMargins(64, 0, 64, 0)
                }
            }

            val backButton = Button(appContext).apply {
                text = "Kembali ke Beranda"
                setBackgroundColor(Color.parseColor("#87A878"))
                setTextColor(Color.WHITE)
                setOnClickListener {
                    notifyHomeClicked()
                    UsageStatsHelper.resetCache()

                    val sentHome = JedaAccessibilityService.sendUserToHome()
                    if (!sentHome) {
                        val homeIntent = Intent(Intent.ACTION_MAIN).apply {
                            addCategory(Intent.CATEGORY_HOME)
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                        }
                        appContext.startActivity(homeIntent)
                    }

                    // Keep overlay view briefly during OS transition to launcher, then cleanly remove
                    pendingHomeHideRunnable?.let { mainHandler.removeCallbacks(it) }
                    val hideRunnable = Runnable {
                        hideOverlayInternal()
                        pendingHomeHideRunnable = null
                    }
                    pendingHomeHideRunnable = hideRunnable
                    mainHandler.postDelayed(hideRunnable, 350)
                }
            }
            btnContainer.addView(backButton)

            // T14b + T15c unified button — enabled for Schedule, Quota, AND Detox Penuh (disabled only for challenge locks)
            if (!isChallenge) {
                val requiresTrustedApproval = isCommitmentMode
                if (requiresTrustedApproval || remainingPasses > 0) {
                    if (requiresTrustedApproval) {
                        val approvalHint = TextView(appContext).apply {
                            text = "Mode Komitmen • Butuh persetujuan orang terpercaya"
                            textSize = 12.5f
                            setTextColor(Color.parseColor("#8C4A1F"))
                            paint.isFakeBoldText = true
                            gravity = Gravity.CENTER
                            setPadding(0, 12, 0, 0)
                        }
                        btnContainer.addView(approvalHint)
                    }
                    val requestPassButton = Button(appContext).apply {
                        text = if (requiresTrustedApproval)
                            "Minta persetujuan orang terpercaya"
                        else
                            "Minta izin buka"
                        setBackgroundColor(Color.parseColor("#EAE3D5"))
                        setTextColor(Color.parseColor("#2D2D2D"))
                        layoutParams = LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT,
                            LinearLayout.LayoutParams.WRAP_CONTENT
                        ).apply {
                            setMargins(0, 12, 0, 0)
                        }
                        setOnClickListener {
                            val launchIntent = Intent(appContext, UnlockRequestActivity::class.java).apply {
                                addFlags(
                                    Intent.FLAG_ACTIVITY_NEW_TASK or
                                        Intent.FLAG_ACTIVITY_CLEAR_TASK or
                                        Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
                                )
                                putExtra(UnlockRequestActivity.EXTRA_PACKAGE_NAME, packageName)
                                putExtra(UnlockRequestActivity.EXTRA_APP_LABEL, appLabel)
                                putExtra(UnlockRequestActivity.EXTRA_LOCK_ID, lockId)
                                putExtra(
                                    UnlockRequestActivity.EXTRA_RESTRICTION_KIND,
                                    if (isQuota) "quota" else if (isDetox) "detox" else "schedule"
                                )
                                putExtra(UnlockRequestActivity.EXTRA_IS_CHALLENGE, isChallenge)
                                putExtra(UnlockRequestActivity.EXTRA_IS_COMMITMENT, isCommitmentMode)
                                putExtra(
                                    UnlockRequestActivity.EXTRA_LAUNCH_ELAPSED_MS,
                                    SystemClock.elapsedRealtime()
                                )
                            }
                            hideOverlayInternal()
                            appContext.startActivity(launchIntent)
                        }
                    }
                    btnContainer.addView(requestPassButton)
                } else {
                    val limitReachedText = TextView(appContext).apply {
                        text = "Batas ${PolicyConstants.MAX_PASSES_PER_DAY} izin hari ini sudah terpakai."
                        textSize = 12f
                        setTextColor(Color.parseColor("#8A4A4A"))
                        gravity = Gravity.CENTER
                        setPadding(0, 16, 0, 0)
                    }
                    btnContainer.addView(limitReachedText)
                }
            }

            if (appIconView != null) {
                rootLayout.addView(appIconView)
            } else {
                rootLayout.addView(emojiText)
            }
            rootLayout.addView(titleText)
            rootLayout.addView(subText)
            expiredIntentBox?.let { rootLayout.addView(it) }
            psychBox?.let { rootLayout.addView(it) }
            rootLayout.addView(passStatusText)
            rootLayout.addView(btnContainer)

            rootLayout.viewTreeObserver.addOnWindowAttachListener(object : ViewTreeObserver.OnWindowAttachListener {
                override fun onWindowAttached() {
                    isOverlayShowing = true
                }
                override fun onWindowDetached() {
                    isOverlayShowing = false
                    overlayView = null
                    countDownTimer?.cancel()
                    countDownTimer = null
                }
            })

            overlayView = rootLayout
            windowManager.addView(overlayView, windowLayoutParams)
            isOverlayShowing = true
            lastOverlayShownTime = System.currentTimeMillis()
            if ((appContext.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
                val renderMs = SystemClock.elapsedRealtime() - overlayStartMs
                Log.d("JedaLatency", "overlayShown pkg=$packageName renderMs=$renderMs ts=$lastOverlayShownTime")
            }

        } catch (e: WindowManager.BadTokenException) {
            isOverlayShowing = false
            overlayView = null
            e.printStackTrace()
        } catch (e: Exception) {
            isOverlayShowing = false
            overlayView = null
            e.printStackTrace()
        }
    }

    private fun resolveAppLabel(packageName: String, fallback: String): String {
        return try {
            val pm = appContext.packageManager
            val appInfo = pm.getApplicationInfo(packageName, 0)
            pm.getApplicationLabel(appInfo).toString()
        } catch (e: Exception) {
            fallback
        }
    }

    fun hideOverlay() {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            hideOverlayInternal()
        } else {
            mainHandler.post {
                hideOverlayInternal()
            }
        }
    }

    /**
     * Shows a calm, non-blocking 20-minute Mindful Session Reminder overlay
     * when the user is using a Jadwal Harian or Kuota Harian app during free time.
     */
    fun showSessionReminderOverlay(
        packageName: String,
        durationLabel: String,
        onCloseApp: () -> Unit
    ) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            showSessionReminderInternal(packageName, durationLabel, onCloseApp)
        } else {
            mainHandler.post {
                showSessionReminderInternal(packageName, durationLabel, onCloseApp)
            }
        }
    }

    private fun showSessionReminderInternal(
        packageName: String,
        durationLabel: String,
        onCloseApp: () -> Unit
    ) {
        if (isOverlayShowing || !isPermissionGranted()) return
        if (isReminderShowing && reminderOverlayView != null) return

        val density = appContext.resources.displayMetrics.density
        val appLabel = resolveAppLabel(packageName, packageName)

        try {
            val params = WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.MATCH_PARENT,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                    WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                else
                    @Suppress("DEPRECATION")
                    WindowManager.LayoutParams.TYPE_PHONE,
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                    WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                PixelFormat.TRANSLUCENT
            )
            params.gravity = Gravity.CENTER

            val backdrop = LinearLayout(appContext).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER
                setBackgroundColor(Color.parseColor("#B81D231F"))
                val pad = (24 * density).toInt()
                setPadding(pad, pad, pad, pad)
            }

            val cardBg = android.graphics.drawable.GradientDrawable().apply {
                setColor(Color.parseColor("#FAF6EE"))
                cornerRadius = 22f * density
            }

            val card = LinearLayout(appContext).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER_HORIZONTAL
                background = cardBg
                val padH = (22 * density).toInt()
                val padV = (24 * density).toInt()
                setPadding(padH, padV, padH, padV)
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                )
            }

            try {
                val iconDrawable = appContext.packageManager.getApplicationIcon(packageName)
                val iconSize = (52 * density).toInt()
                val iconView = ImageView(appContext).apply {
                    setImageDrawable(iconDrawable)
                    layoutParams = LinearLayout.LayoutParams(iconSize, iconSize).apply {
                        bottomMargin = (12 * density).toInt()
                    }
                }
                card.addView(iconView)
            } catch (_: Exception) {}

            val badgeBg = android.graphics.drawable.GradientDrawable().apply {
                setColor(Color.parseColor("#E6EFE4"))
                cornerRadius = 12f * density
            }
            val badge = TextView(appContext).apply {
                text = "Pengingat Jeda"
                setTextColor(Color.parseColor("#2F5A38"))
                textSize = 12f
                background = badgeBg
                setPadding((12 * density).toInt(), (5 * density).toInt(), (12 * density).toInt(), (5 * density).toInt())
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    bottomMargin = (12 * density).toInt()
                }
            }
            card.addView(badge)

            val title = TextView(appContext).apply {
                text = "Sudah $durationLabel di $appLabel"
                setTextColor(Color.parseColor("#1F2922"))
                textSize = 19f
                setTypeface(null, android.graphics.Typeface.BOLD)
                gravity = Gravity.CENTER
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    bottomMargin = (8 * density).toInt()
                }
            }
            card.addView(title)

            val message = TextView(appContext).apply {
                text = "Kamu masih di waktu luang, tapi mengambil jeda sebentar membantumu tetap sadar dan tidak kebablasan."
                setTextColor(Color.parseColor("#546158"))
                textSize = 14f
                gravity = Gravity.CENTER
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    bottomMargin = (20 * density).toInt()
                }
            }
            card.addView(message)

            val primaryBtnBg = android.graphics.drawable.GradientDrawable().apply {
                setColor(Color.parseColor("#3E6B48"))
                cornerRadius = 14f * density
            }
            val closeBtn = Button(appContext).apply {
                text = "Tutup Aplikasi"
                isAllCaps = false
                setTextColor(Color.WHITE)
                textSize = 15f
                background = primaryBtnBg
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    (48 * density).toInt()
                ).apply {
                    bottomMargin = (10 * density).toInt()
                }
                setOnClickListener {
                    hideReminderOverlayInternal()
                    onCloseApp()
                }
            }
            card.addView(closeBtn)

            val secondaryBtnBg = android.graphics.drawable.GradientDrawable().apply {
                setColor(Color.TRANSPARENT)
                setStroke((1.5f * density).toInt(), Color.parseColor("#C7D3C9"))
                cornerRadius = 14f * density
            }
            val continueBtn = Button(appContext).apply {
                text = "Lanjut Pakai"
                isAllCaps = false
                setTextColor(Color.parseColor("#354439"))
                textSize = 14.5f
                background = secondaryBtnBg
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    (46 * density).toInt()
                )
                setOnClickListener {
                    hideReminderOverlayInternal()
                }
            }
            card.addView(continueBtn)

            backdrop.addView(card)
            windowManager.addView(backdrop, params)
            reminderOverlayView = backdrop
            reminderPackageName = packageName
            isReminderShowing = true
        } catch (e: Exception) {
            isReminderShowing = false
            reminderOverlayView = null
            reminderPackageName = ""
            Log.w("JedaOverlay", "Failed showing session reminder: ${e.message}")
        }
    }

    fun hideReminderOverlay() {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            hideReminderOverlayInternal()
        } else {
            mainHandler.post { hideReminderOverlayInternal() }
        }
    }

    private fun hideReminderOverlayInternal() {
        try {
            if (reminderOverlayView != null) {
                try {
                    windowManager.removeView(reminderOverlayView)
                } catch (_: Exception) {}
                reminderOverlayView = null
            }
        } catch (_: Exception) {
        } finally {
            isReminderShowing = false
            reminderPackageName = ""
        }
    }

    fun isReminderShowing(): Boolean {
        if (reminderOverlayView == null) isReminderShowing = false
        return isReminderShowing
    }

    private fun hideOverlayInternal() {
        hideReminderOverlayInternal()
        try {
            pendingHomeHideRunnable?.let {
                mainHandler.removeCallbacks(it)
                pendingHomeHideRunnable = null
            }
            countDownTimer?.cancel()
            countDownTimer = null
            if (overlayView != null) {
                try {
                    windowManager.removeView(overlayView)
                } catch (e: Exception) {
                }
                overlayView = null
                isOverlayShowing = false
            } else {
                isOverlayShowing = false
            }
        } catch (e: Exception) {
            isOverlayShowing = false
            overlayView = null
            e.printStackTrace()
        }
    }

    fun isShowing(): Boolean {
        if (overlayView == null) {
            isOverlayShowing = false
        }
        return isOverlayShowing
    }

    fun isPermissionGranted(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(appContext)
        } else {
            true
        }
    }
}