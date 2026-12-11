package app.voicelab.trainer

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The app runs in MainActivity (default icon) or one of its three subclasses,
 * which exist only to give the launcher a different icon. Switching icons
 * enables the chosen launcher activity and disables the others.
 */
open class MainActivity : FlutterActivity() {
    private val icons = linkedMapOf(
        "default" to "app.voicelab.trainer.MainActivity",
        "flag_light" to "app.voicelab.trainer.FlagLightIconActivity",
        "dark" to "app.voicelab.trainer.DarkIconActivity",
        "light" to "app.voicelab.trainer.LightIconActivity",
    )

    private var incoming: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Files shared from other apps (ShareActivity).
        incoming = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "voice_lab/incoming")
            .also { IncomingFiles.attach(it) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "voice_lab/app_icon")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "current" -> result.success(currentIcon())
                    "set" -> {
                        val name = call.arguments as? String
                        if (name == null || name !in icons) {
                            result.error("unknown_icon", "Unknown icon $name", null)
                        } else {
                            setIcon(name)
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        incoming?.let { IncomingFiles.detach(it) }
        incoming = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** ShareActivity brings the running app forward with a new intent. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        IncomingFiles.nudge()
    }

    private fun enabled(className: String, enabledByDefault: Boolean): Boolean =
        when (packageManager.getComponentEnabledSetting(ComponentName(packageName, className))) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED -> false
            else -> enabledByDefault
        }

    private fun currentIcon(): String =
        icons.entries.firstOrNull { (name, cls) -> name != "default" && enabled(cls, false) }?.key
            ?: "default"

    private fun setIcon(name: String) {
        // Enable the new one first so the app always has a launcher entry.
        val order = icons.entries.sortedBy { if (it.key == name) 0 else 1 }
        for ((key, cls) in order) {
            packageManager.setComponentEnabledSetting(
                ComponentName(packageName, cls),
                if (key == name) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
    }
}

class FlagLightIconActivity : MainActivity()

class DarkIconActivity : MainActivity()

class LightIconActivity : MainActivity()
