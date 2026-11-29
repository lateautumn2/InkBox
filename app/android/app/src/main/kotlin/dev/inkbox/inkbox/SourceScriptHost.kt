package dev.inkbox.inkbox

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.webkit.ConsoleMessage
import android.webkit.WebChromeClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/**
 * Pooled ephemeral source document host + background WebView runner.
 * Script evaluations stay CSP-locked inside WebViewPool; real-page Legado
 * WebView requests delegate to BackstageWebViewRunner with per-source isolation.
 */
internal class SourceScriptHost(private val context: Context, messenger: BinaryMessenger) {
    private val handler = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "inkbox/source_script")
    private val backstage = BackstageWebViewRunner(context, handler)
    private val runs = mutableMapOf<String, Run>()
    private data class Run(
        val view: WebView,
        val result: MethodChannel.Result,
        val timer: Runnable,
        var waitingForGet: CountDownLatch? = null
    )
    private val emptyDocument = """
        <!doctype html><html><head><meta charset="UTF-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'; style-src 'unsafe-inline'; form-action 'none'; base-uri 'none'">
        </head><body data-inkbox-source></body></html>
    """.trimIndent()

    init {
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<String>("id")
            when {
                id == null -> result.error("invalid", "Missing run ID", null)
                call.method == "run" -> start(id, call.argument<String>("script").orEmpty(),
                    call.argument<Boolean>("hasBridge") == true, result)
                call.method == "headlessWebView" -> startHeadless(id, call, result)
                call.method == "cancel" -> {
                    finish(id, "cancelled", "Script cancelled")
                    backstage.cancel(id)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        runs.keys.toList().forEach { finish(it, "cancelled", "Activity closed") }
        backstage.closeAll()
        WebViewPool.clearAll()
    }

    private fun startHeadless(id: String, call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        if (runs.size + backstage.activeCount() >= 5) {
            result.error("unsupported", "Script runtime capacity exceeded", null)
            return
        }
        val headersMap = mutableMapOf<String, String>()
        val rawHeaders = call.argument<Map<*, *>>("headers")
        rawHeaders?.forEach { (k, v) ->
            val key = k?.toString()?.replace(Regex("[\\r\\n]"), "")?.trim().orEmpty()
            val value = v?.toString()?.replace(Regex("[\\r\\n]"), "") ?: ""
            if (key.isNotEmpty()) headersMap[key] = value
        }
        val seedCookies = call.argument<List<*>>("seedCookies")?.mapNotNull { it?.toString() }.orEmpty()
        val req = BackstageWebViewRunner.Request(
            id = id,
            sourceKey = call.argument<String>("sourceKey"),
            url = call.argument<String>("url"),
            html = call.argument<String>("html"),
            js = call.argument<String>("js"),
            delayMs = (call.argument<Number>("delayMs")?.toLong() ?: 0L).coerceIn(0L, 30_000L),
            sourceRegex = call.argument<String>("sourceRegex"),
            overrideUrlRegex = call.argument<String>("overrideUrlRegex"),
            headers = headersMap,
            userAgent = call.argument<String>("userAgent"),
            seedCookies = seedCookies,
            timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 25_000L),
        )
        backstage.start(req, result)
    }

    @Suppress("SetJavaScriptEnabled")
    private fun start(id: String, script: String, hasBridge: Boolean, result: MethodChannel.Result) {
        if (script.length > 6 * 1024 * 1024 || runs.size + backstage.activeCount() >= 5 || id in runs) {
            result.error("unsupported", "Script runtime capacity exceeded", null)
            return
        }
        val view = try { WebViewPool.acquire(context, WebViewPool.BLANK_KEY) } catch (_: RuntimeException) {
            result.error("unsupported", "Android WebView is unavailable", null)
            return
        }
        val timer = Runnable { finish(id, "timeout", "Source script timed out") }
        view.webChromeClient = object : WebChromeClient() {
            override fun onConsoleMessage(message: ConsoleMessage) = true
        }
        runs[id] = Run(view, result, timer)
        val origin = "https://$id.inkbox-source.invalid/"
        var armed = false
        WebViewPool.attachBlankDelegate(view, object : WebViewPool.HostBridgeDelegate {
            override fun call(message: String): String = if (hasBridge) syncGet(id, message)
                else "{\"error\":\"No handler registered for this source script\"}"

            override fun send(message: String) {
                if (message.length > 8 * 1024 * 1024) {
                    handler.post { finish(id, "unsupported", "Source script output is too large") }
                    return
                }
                handler.post { receive(id, message) }
            }
        })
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
                if (!armed || started || id !in runs || url != origin) return
                started = true
                view.evaluateJavascript(script, null)
            }

            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                finish(id, "invalid", "WebView renderer closed")
                return true
            }
        }
        handler.postDelayed(timer, 60000)
        armed = true
        view.loadUrl(origin)
    }

    private fun syncGet(id: String, message: String): String {
        val unavailable = "{\"error\":\"Source HTTP bridge unavailable\"}"
        if (message.length > 65536 || Looper.myLooper() == Looper.getMainLooper()) return unavailable
        val data = try { JSONObject(message) } catch (_: Exception) { return unavailable }
        val opName = data.optString("name")
        if (!opName.startsWith("legado.")) return unavailable
        val output = AtomicReference(unavailable)
        val ready = CountDownLatch(1)
        handler.post {
            val run = runs[id]
            if (run == null || run.waitingForGet != null) {
                ready.countDown()
                return@post
            }
            run.waitingForGet = ready
            fun complete(value: String?) {
                if (run.waitingForGet !== ready) return
                run.waitingForGet = null
                if (value != null) output.set(value)
                ready.countDown()
            }
            channel.invokeMethod("dispatch", mapOf("id" to id, "payload" to message),
                object : MethodChannel.Result {
                    override fun success(result: Any?) = complete(result as? String)
                    override fun error(code: String, message: String?, details: Any?) = complete(null)
                    override fun notImplemented() = complete(null)
                })
        }
        try {
            val waitSeconds = if (opName == "legado.get") 25L else 35L
            ready.await(waitSeconds, TimeUnit.SECONDS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        return output.get()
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
        run.waitingForGet?.countDown()
        run.waitingForGet = null
        if (code == "timeout" && Build.VERSION.SDK_INT >= 29 && runs.isEmpty()) {
            run.view.webViewRenderProcess?.terminate()
        }
        if (code == "timeout" || code == "invalid") {
            WebViewPool.attachBlankDelegate(run.view, null)
            run.view.removeJavascriptInterface("__InkBoxHost")
            run.view.stopLoading()
            run.view.destroy()
        } else {
            WebViewPool.release(WebViewPool.BLANK_KEY, run.view)
        }
        if (code == null) run.result.success(message) else run.result.error(code, message, null)
    }
}
