// CI copies this over the generated MainActivity.kt and adds the right "package" line on top.
// It does two jobs: asks for the screen's fastest mode, and tells the app what phone it runs on.
import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.ConnectivityManager
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var thermal: Any? = null
    private val changes = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) = tell()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        fastestScreen()
        registerReceiver(changes, IntentFilter().apply {
            addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
            addAction(ConnectivityManager.ACTION_RESTRICT_BACKGROUND_CHANGED)
        })
        if (Build.VERSION.SDK_INT >= 29) {
            val listener = PowerManager.OnThermalStatusChangedListener { tell() }
            thermal = listener
            power().addThermalStatusListener(mainExecutor, listener)
        }
    }

    override fun onDestroy() {
        unregisterReceiver(changes)
        if (Build.VERSION.SDK_INT >= 29) {
            (thermal as? PowerManager.OnThermalStatusChangedListener)?.let { power().removeThermalStatusListener(it) }
        }
        channel?.setMethodCallHandler(null)
        channel = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "linkup/device").apply {
            setMethodCallHandler { call, result -> if (call.method == "info") result.success(info()) else result.notImplemented() }
        }
    }

    private fun power() = getSystemService(Context.POWER_SERVICE) as PowerManager

    private fun tell() {
        channel?.invokeMethod("changed", info())
    }

    // Only what's needed to pick a level. Nothing here identifies the phone, and none of it is sent anywhere.
    private fun info(): Map<String, Any> {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mem = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
        val net = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val dataSaver = try {
            net.restrictBackgroundStatus == ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
        } catch (e: Exception) {
            false
        }
        return mapOf(
            "ramMb" to (mem.totalMem / 1048576L).toInt(),
            "lowRam" to am.isLowRamDevice,
            "cores" to Runtime.getRuntime().availableProcessors(),
            "saver" to power().isPowerSaveMode,
            "hot" to (Build.VERSION.SDK_INT >= 29 && power().currentThermalStatus >= PowerManager.THERMAL_STATUS_SEVERE),
            "dataSaver" to dataSaver,
        )
    }

    // Many phones run apps at 60 Hz unless they ask for 90/120/144 Hz (same resolution).
    private fun fastestScreen() {
        @Suppress("DEPRECATION")
        val screen = (if (Build.VERSION.SDK_INT >= 30) display else windowManager.defaultDisplay) ?: return
        val now = screen.mode
        val best = screen.supportedModes
            .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
            .maxByOrNull { it.refreshRate } ?: return
        window.attributes = window.attributes.apply { preferredDisplayModeId = best.modeId }
    }
}
