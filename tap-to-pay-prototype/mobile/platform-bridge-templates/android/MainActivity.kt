package ng.tapdesk.merchant

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Fail-closed starter. Replace the unavailable responses only when the
 * financial institution supplies its approved SDK and integration guide. */
class MainActivity : FlutterActivity() {
    private val channelName = "ng.tapdesk/payment_acceptance"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAvailable" -> result.success(false)
                    "startPayment" -> result.error(
                        "SDK_NOT_CONFIGURED",
                        "No financial institution payment SDK is configured.",
                        null,
                    )
                    else -> result.notImplemented()
                }
            }
    }
}
