package dev.inkbox.inkbox

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.ByteArrayInputStream

/** An ephemeral source document. All actual network requests go through the Dart host. */
internal class SourceScriptHost(private val context: Context, messenger: BinaryMessenger) {
    private val handler = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "inkbox/source_script")
    private val runs = mutableMapOf<String, Run>()
    private data class Run(val view: WebView, val result: MethodChannel.Result, val timer: Runnable)
    private val emptyDocument = """
        <!doctype html><html><head><meta charset="UTF-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'; style-src 'unsafe-inline'; form-action 'none'; base-uri 'none'">
        </head><body data-inkbox-source></body></html>
    """.trimIndent()

    init {
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<String>("id")
            when {
                call.method == "browse" -> {
                    val uri = Uri.parse(call.argument<String>("url").orEmpty())
                    if (uri.scheme !in listOf("https", "http") || uri.host.isNullOrEmpty()) {
                        result.error("invalid", "A public HTTP(S) URL is required", null)
                    } else {
                        try {
                            context.startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
                            result.success(null)
                        } catch (_: android.content.ActivityNotFoundException) {
                            result.error("unsupported", "No separate browser is installed", null)
                        }
                    }
                }
                id == null -> result.error("invalid", "Missing run ID", null)
                call.method == "run" -> start(id, call.argument<String>("script").orEmpty(), result)
                call.method == "cancel" -> {
                    finish(id, "cancelled", "Script cancelled")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        runs.keys.toList().forEach { finish(it, "cancelled", "Activity closed") }
    }

    @Suppress("SetJavaScriptEnabled")
    private fun start(id: String, script: String, result: MethodChannel.Result) {
        if (script.length > 6 * 1024 * 1024 || runs.size >= 5 || id in runs) {
            result.error("unsupported", "Script runtime capacity exceeded", null)
            return
        }
        val view = try { WebView(context) } catch (error: RuntimeException) {
            result.error("unsupported", "Android WebView is unavailable", null)
            return
        }
        view.settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            domStorageEnabled = false
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
        }
        val timer = Runnable { finish(id, "timeout", "Source script timed out") }
        runs[id] = Run(view, result, timer)
        val origin = "https://$id.inkbox-source.invalid/"
        view.addJavascriptInterface(object {
            @JavascriptInterface
            fun send(message: String) {
                if (message.length > 8 * 1024 * 1024) {
                    handler.post { finish(id, "unsupported", "Source script output is too large") }
                    return
                }
                handler.post { receive(id, message) }
            }
        }, "__InkBoxHost")
        view.webViewClient = object : WebViewClient() {
            private var started = false
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse {
                if (request.isForMainFrame && request.url.toString() == origin) {
                    return WebResourceResponse("text/html", "UTF-8", ByteArrayInputStream(emptyDocument.toByteArray()))
                }
                return WebResourceResponse("text/plain", "utf-8", 403, "Blocked", emptyMap(), ByteArrayInputStream(byteArrayOf()))
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (started || id !in runs || url != origin) return
                started = true
                view.evaluateJavascript(script, null)
            }

            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                finish(id, "invalid", "WebView renderer closed")
                return true
            }
        }
        handler.postDelayed(timer, 18000)
        view.loadUrl(origin)
    }

    private fun receive(id: String, message: String) {
        val run = runs[id] ?: return
        val payload = try { JSONObject(message) } catch (_: Exception) { return }
        when (payload.optString("type")) {
            "done" -> finish(id, null, message)
            "bridge" -> channel.invokeMethod("dispatch", mapOf("id" to id, "payload" to message),
                object : MethodChannel.Result {
                    override fun success(result: Any?) = reply(id, run, payload.optInt("seq"), result as? String)
                    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) =
                        reply(id, run, payload.optInt("seq"), null)
                    override fun notImplemented() = reply(id, run, payload.optInt("seq"), null)
                })
        }
    }

    private fun reply(id: String, run: Run, seq: Int, value: String?) {
        if (runs[id] !== run) return
        run.view.evaluateJavascript("window.__inkReply($seq, ${JSONObject.quote(value ?: "{\"error\":\"Bridge unavailable\"}")});", null)
    }

    private fun finish(id: String, code: String?, message: String) {
        val run = runs.remove(id) ?: return
        handler.removeCallbacks(run.timer)
        if (code == "timeout" && Build.VERSION.SDK_INT >= 29 && runs.isEmpty()) {
            run.view.webViewRenderProcess?.terminate()
        }
        run.view.removeJavascriptInterface("__InkBoxHost")
        run.view.stopLoading()
        run.view.destroy()
        if (code == null) run.result.success(message) else run.result.error(code, message, null)
    }
}
