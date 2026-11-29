package dev.inkbox.inkbox

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.ProfileStore
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import org.json.JSONTokener
import java.io.ByteArrayInputStream

/**
 * Headless background WebView runner referencing refgd/legado's BackstageWebView.
 * Supports real URL loading (`webView: true`), custom headers, inline HTML,
 * delayed JS evaluation (`webJs`, `webViewDelayTime`), resource sniffing
 * (`sourceRegex`), URL override sniffing (`overrideUrlRegex`), and per-source
 * cookie synchronization.
 */
internal class BackstageWebViewRunner(
    private val context: Context,
    private val handler: Handler = Handler(Looper.getMainLooper()),
) {
    data class Request(
        val id: String,
        val sourceKey: String?,
        val url: String?,
        val html: String?,
        val js: String?,
        val delayMs: Long,
        val sourceRegex: String?,
        val overrideUrlRegex: String?,
        val headers: Map<String, String>,
        val userAgent: String?,
        val seedCookies: List<String>,
        val timeoutMs: Long,
    )

    private data class ActiveRun(
        val id: String,
        val poolKey: String,
        val view: WebView,
        val cookies: CookieManager,
        val result: MethodChannel.Result,
        val timeoutRunnable: Runnable,
        var delayRunnable: Runnable? = null,
        var retryRunnable: Runnable? = null,
    )

    private val activeRuns = mutableMapOf<String, ActiveRun>()
    private val accounts by lazy { context.getSharedPreferences("source_web_accounts", 0) }

    fun activeCount(): Int = activeRuns.size

    fun cancel(id: String) {
        complete(activeRuns[id] ?: return, "cancelled", "Headless WebView cancelled", null)
    }

    fun closeAll() {
        activeRuns.keys.toList().forEach { cancel(it) }
    }

    @SuppressLint("SetJavaScriptEnabled")
    fun start(req: Request, result: MethodChannel.Result) {
        val targetUrl = req.url?.trim().orEmpty()
        val rawHtml = req.html
        if (targetUrl.isNotEmpty() && websiteOrigin(targetUrl) == null) {
            result.error("address", "Public HTTPS required", null)
            return
        }
        if (targetUrl.isEmpty() && rawHtml == null) {
            result.error("invalid", "Headless WebView requires url or html", null)
            return
        }
        val key = req.sourceKey.orEmpty()
        val useProfile = key.matches(Regex("[a-f0-9]{64}")) &&
            WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)
        val directory = if (useProfile) (accounts.getString("directory_$key", key) ?: key) else key
        val profileName = if (useProfile) resolveProfileName(directory) else null
        val poolKey = profileName ?: WebViewPool.BLANK_KEY
        val view = try {
            WebViewPool.acquire(context, poolKey = poolKey, profileName = profileName)
        } catch (_: RuntimeException) {
            result.error("unsupported", "Android WebView is unavailable", null)
            return
        }
        val cookies = if (profileName != null &&
            WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            WebViewCompat.getProfile(view).cookieManager
        } else {
            CookieManager.getInstance()
        }
        cookies.setAcceptCookie(true)
        req.userAgent?.takeIf { it.isNotBlank() }?.let { ua ->
            view.settings.userAgentString = ua
        }

        val timeoutRunnable = Runnable {
            val run = activeRuns[req.id] ?: return@Runnable
            complete(run, "timeout", "Headless WebView timed out", null)
        }
        val run = ActiveRun(
            id = req.id,
            poolKey = poolKey,
            view = view,
            cookies = cookies,
            result = result,
            timeoutRunnable = timeoutRunnable,
        )
        activeRuns[req.id] = run
        handler.postDelayed(timeoutRunnable, req.timeoutMs.coerceIn(2_000L, 60_000L))

        val sourceRegex = req.sourceRegex?.takeIf { it.isNotEmpty() }?.let { runCatching { Regex(it) }.getOrNull() }
        val overrideRegex = req.overrideUrlRegex?.takeIf { it.isNotEmpty() }?.let { runCatching { Regex(it) }.getOrNull() }
        var settled = false
        var armed = false
        var retryCount = 0

        fun finishSuccess(body: String, finalUrl: String, matchedUrl: String? = null) {
            if (settled) return
            settled = true
            val cookieUrl = finalUrl.takeIf { websiteOrigin(it) != null }
                ?: targetUrl.takeIf { websiteOrigin(it) != null }
            val capturedCookies = cookieUrl?.let { u ->
                cookies.flush()
                cookies.getCookie(u).orEmpty()
            }.orEmpty()
            val payload = JSONObject().apply {
                put("body", body)
                put("finalUrl", finalUrl)
                if (!matchedUrl.isNullOrEmpty()) put("matchedUrl", matchedUrl)
                if (capturedCookies.isNotEmpty()) put("cookies", capturedCookies)
            }.toString()
            complete(run, null, null, payload)
        }

        fun evaluateJsAndFinish() {
            if (settled || activeRuns[req.id] !== run) return
            val script = req.js?.trim().takeIf { !it.isNullOrEmpty() }
                ?: "document.documentElement.outerHTML"
            view.evaluateJavascript(script) { jsonResult ->
                if (settled || activeRuns[req.id] !== run) return@evaluateJavascript
                val decoded = when {
                    jsonResult == null || jsonResult == "null" -> ""
                    else -> runCatching { JSONTokener(jsonResult).nextValue()?.toString() }.getOrNull() ?: jsonResult
                }
                if (sourceRegex != null && retryCount < 30 && decoded.isEmpty()) {
                    retryCount++
                    val retry = Runnable { evaluateJsAndFinish() }
                    run.retryRunnable = retry
                    handler.postDelayed(retry, 500L)
                    return@evaluateJavascript
                }
                val resolvedUrl = view.url.orEmpty().ifEmpty { targetUrl }
                finishSuccess(decoded, resolvedUrl)
            }
        }

        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView,
                request: WebResourceRequest,
            ): Boolean {
                val nextUrl = request.url.toString()
                if (overrideRegex != null && overrideRegex.containsMatchIn(nextUrl)) {
                    handler.post { finishSuccess(nextUrl, nextUrl, matchedUrl = nextUrl) }
                    return true
                }
                return websiteOrigin(nextUrl) == null
            }

            override fun shouldInterceptRequest(
                view: WebView,
                request: WebResourceRequest,
            ): WebResourceResponse? {
                val resUrl = request.url.toString()
                if (sourceRegex != null && sourceRegex.containsMatchIn(resUrl)) {
                    handler.post { finishSuccess(resUrl, view.url.orEmpty().ifEmpty { targetUrl }, matchedUrl = resUrl) }
                    return WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(byteArrayOf()))
                }
                return super.shouldInterceptRequest(view, request)
            }

            override fun onPageFinished(view: WebView, loadedUrl: String) {
                if (!armed || settled || activeRuns[req.id] !== run) return
                cookies.flush()
                if (req.delayMs > 0L) {
                    run.delayRunnable?.let { handler.removeCallbacks(it) }
                    val delayed = Runnable { evaluateJsAndFinish() }
                    run.delayRunnable = delayed
                    handler.postDelayed(delayed, req.delayMs)
                } else {
                    evaluateJsAndFinish()
                }
            }

            override fun onReceivedError(
                view: WebView,
                request: WebResourceRequest,
                error: WebResourceError,
            ) {
                if (request.isForMainFrame && !settled) {
                    complete(run, "http", "Headless WebView load error: ${error.errorCode}", null)
                }
            }

            override fun onRenderProcessGone(
                view: WebView,
                detail: RenderProcessGoneDetail,
            ): Boolean {
                complete(run, "invalid", "WebView renderer closed", null)
                return true
            }
        }

        fun beginLoad() {
            if (activeRuns[req.id] !== run) return
            armed = true
            if (rawHtml != null && targetUrl.isNotEmpty()) {
                view.loadDataWithBaseURL(targetUrl, rawHtml, "text/html", "UTF-8", null)
            } else if (rawHtml != null) {
                view.loadDataWithBaseURL("about:blank", rawHtml, "text/html", "UTF-8", null)
            } else if (req.headers.isNotEmpty()) {
                view.loadUrl(targetUrl, req.headers)
            } else {
                view.loadUrl(targetUrl)
            }
        }

        val originUrl = targetUrl.takeIf { websiteOrigin(it) != null }
        val seedList = req.seedCookies.filter { it.contains('=') }
        if (originUrl != null && seedList.isNotEmpty()) {
            var pending = seedList.size
            seedList.forEach { cookieLine ->
                cookies.setCookie(originUrl, cookieLine) {
                    if (--pending == 0) {
                        cookies.flush()
                        beginLoad()
                    }
                }
            }
        } else {
            beginLoad()
        }
    }

    private fun resolveProfileName(directory: String): String {
        val names = ProfileStore.getInstance().allProfileNames
        return if ("account_$directory" !in names && "verify_$directory" in names) {
            "verify_$directory"
        } else {
            "account_$directory"
        }
    }

    private fun complete(
        run: ActiveRun,
        errorCode: String?,
        errorMessage: String?,
        payload: String?,
    ) {
        if (activeRuns.remove(run.id) !== run) return
        handler.removeCallbacks(run.timeoutRunnable)
        run.delayRunnable?.let { handler.removeCallbacks(it) }
        run.retryRunnable?.let { handler.removeCallbacks(it) }
        WebViewPool.release(run.poolKey, run.view)
        if (errorCode == null) {
            run.result.success(payload)
        } else {
            run.result.error(errorCode, errorMessage, null)
        }
    }
}
