package dev.inkbox.inkbox

import android.annotation.SuppressLint
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.ViewGroup
import android.webkit.ConsoleMessage
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import java.util.IdentityHashMap
import java.util.LinkedHashMap

/**
 * Pooled Android WebView manager referencing refgd/legado's WebViewPool.
 * Keeps pools strictly partitioned by isolation key ("blank" for CSP-locked JS,
 * or "account_<directory>" for per-source WebView profiles) so site storage is
 * never shared across unrelated sources.
 */
internal object WebViewPool {
    private const val MAX_IDLE_VIEWS = 5
    private const val IDLE_EXPIRE_MS = 5 * 60 * 1000L
    const val BLANK_KEY = "__blank__"

    interface HostBridgeDelegate {
        fun call(message: String): String
        fun send(message: String)
    }

    private class PersistentHostBridge {
        @Volatile
        var delegate: HostBridgeDelegate? = null

        @JavascriptInterface
        fun call(message: String): String =
            delegate?.call(message) ?: "{\"error\":\"Source HTTP bridge unavailable\"}"

        @JavascriptInterface
        fun send(message: String) {
            delegate?.send(message)
        }
    }

    data class Entry(
        val key: String,
        val view: WebView,
        var lastUsedMs: Long,
    )

    private val handler = Handler(Looper.getMainLooper())
    private val idle = LinkedHashMap<String, ArrayDeque<Entry>>()
    private val blankProxies = IdentityHashMap<WebView, PersistentHostBridge>()
    private val cleanupRunnable = object : Runnable {
        override fun run() {
            pruneExpired()
            if (totalCount() > 0) {
                handler.postDelayed(this, 60_000L)
            }
        }
    }
    private var cleanupScheduled = false

    @SuppressLint("SetJavaScriptEnabled", "JavascriptInterface")
    fun acquire(context: Context, poolKey: String = BLANK_KEY, profileName: String? = null): WebView {
        val queue = idle[poolKey]
        val reused = if (queue != null && queue.isNotEmpty()) queue.removeFirst().view else null
        val view = reused ?: WebView(context.applicationContext)
        if (reused == null) {
            if (profileName != null &&
                WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
                runCatching { WebViewCompat.setProfile(view, profileName) }
            }
            if (poolKey == BLANK_KEY) {
                // Attach __InkBoxHost once per blank pooled WebView to avoid Chromium IPC
                // remove/addJavascriptInterface races across reused invocations.
                val proxy = PersistentHostBridge()
                blankProxies[view] = proxy
                view.addJavascriptInterface(proxy, "__InkBoxHost")
            }
        }
        configureBaseline(view, allowStorage = poolKey != BLANK_KEY)
        return view
    }

    fun attachBlankDelegate(view: WebView, delegate: HostBridgeDelegate?) {
        blankProxies[view]?.delegate = delegate
    }

    fun release(poolKey: String = BLANK_KEY, view: WebView) {
        blankProxies[view]?.delegate = null
        runCatching {
            view.stopLoading()
            (view.parent as? ViewGroup)?.removeView(view)
            view.removeJavascriptInterface("inkbox")
            view.webViewClient = WebViewClient()
            view.webChromeClient = object : WebChromeClient() {
                override fun onConsoleMessage(message: ConsoleMessage) = true
            }
            view.clearHistory()
            view.clearFormData()
            view.clearMatches()
            view.loadUrl("about:blank")
        }
        if (totalCount() >= MAX_IDLE_VIEWS) {
            evictOldest()
        }
        if (totalCount() < MAX_IDLE_VIEWS) {
            val queue = idle.getOrPut(poolKey) { ArrayDeque() }
            queue.addLast(Entry(poolKey, view, System.currentTimeMillis()))
            ensureCleanupScheduled()
        } else {
            destroyView(view)
        }
    }

    fun clearProfilePool(poolKey: String) {
        val queue = idle.remove(poolKey) ?: return
        while (queue.isNotEmpty()) {
            destroyView(queue.removeFirst().view)
        }
    }

    fun clearAll() {
        handler.removeCallbacks(cleanupRunnable)
        cleanupScheduled = false
        for ((_, queue) in idle) {
            while (queue.isNotEmpty()) {
                destroyView(queue.removeFirst().view)
            }
        }
        idle.clear()
    }

    private fun destroyView(view: WebView) {
        blankProxies.remove(view)?.delegate = null
        runCatching {
            view.removeJavascriptInterface("__InkBoxHost")
            view.removeJavascriptInterface("inkbox")
            view.stopLoading()
            view.destroy()
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun configureBaseline(view: WebView, allowStorage: Boolean) {
        view.settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            domStorageEnabled = allowStorage
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            if (Build.VERSION.SDK_INT >= 26) {
                safeBrowsingEnabled = true
            }
        }
        view.webChromeClient = object : WebChromeClient() {
            override fun onConsoleMessage(message: ConsoleMessage) = true
        }
    }

    private fun totalCount(): Int = idle.values.sumOf { it.size }

    private fun evictOldest() {
        var oldestKey: String? = null
        var oldestTime = Long.MAX_VALUE
        for ((key, queue) in idle) {
            val head = queue.firstOrNull() ?: continue
            if (head.lastUsedMs < oldestTime) {
                oldestTime = head.lastUsedMs
                oldestKey = key
            }
        }
        val queue = oldestKey?.let { idle[it] } ?: return
        val removed = queue.removeFirst()
        if (queue.isEmpty()) idle.remove(oldestKey)
        destroyView(removed.view)
    }

    private fun pruneExpired() {
        val cutoff = System.currentTimeMillis() - IDLE_EXPIRE_MS
        val emptyKeys = mutableListOf<String>()
        for ((key, queue) in idle) {
            while (queue.isNotEmpty() && queue.first().lastUsedMs < cutoff) {
                destroyView(queue.removeFirst().view)
            }
            if (queue.isEmpty()) emptyKeys.add(key)
        }
        emptyKeys.forEach { idle.remove(it) }
        if (totalCount() == 0) cleanupScheduled = false
    }

    private fun ensureCleanupScheduled() {
        if (!cleanupScheduled) {
            cleanupScheduled = true
            handler.postDelayed(cleanupRunnable, 60_000L)
        }
    }
}
