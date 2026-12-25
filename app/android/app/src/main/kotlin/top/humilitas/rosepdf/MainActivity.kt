package top.humilitas.rosepdf

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.InputDevice
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val deepLinkChannelName = "rosepdf/deep_link"
    private var deepLinkChannel: MethodChannel? = null
    private var pendingUri: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Extend edge-to-edge cleanly into display cutouts on OPPO Pad 5 / tablets.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val lp = window.attributes
            lp.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            window.attributes = lp
        }

        // Request highest supported display refresh rate (120Hz on OPPO Pad 5).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val currentDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            }
            val bestMode = currentDisplay?.supportedModes
                ?.maxByOrNull { it.refreshRate }
            if (bestMode != null && bestMode.refreshRate > 60f) {
                val lp = window.attributes
                lp.preferredDisplayModeId = bestMode.modeId
                window.attributes = lp
            }
        }

        // Bypass Android VSync input batching for OPPO Pencil (ultra-low latency raw stylus dispatch).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.decorView.requestUnbufferedDispatch(InputDevice.SOURCE_STYLUS)
        }

        pendingUri = extractIncomingUri(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        deepLinkChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            deepLinkChannelName,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialUri" -> {
                        val uri = pendingUri
                        pendingUri = null
                        result.success(uri)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val uri = extractIncomingUri(intent) ?: return
        if (deepLinkChannel != null) {
            deepLinkChannel?.invokeMethod("onUri", uri)
        } else {
            pendingUri = uri
        }
    }

    private fun extractIncomingUri(intent: Intent?): String? {
        if (intent == null) return null
        val data = intent.data ?: return null
        return data.toString()
    }
}
