package dev.inkbox.inkbox

import android.app.Activity
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.*
import android.webkit.CookieManager
import android.webkit.WebStorage
import android.webkit.WebView
import androidx.webkit.ProcessGlobalConfig
import androidx.webkit.WebViewFeature
import java.io.File
import java.util.ArrayDeque

// Runs only in :source_website. A suffix must be chosen before even CookieManager
// initializes WebView. A fresh process is needed when changing the suffix.
class LegacySiteService : Service() {
    companion object {
        var activeKey: String? = null
            private set

        fun prepare(context: Context, key: String): Boolean {
            if (activeKey != null) return activeKey == key
            if (!key.matches(Regex("[a-f0-9]{64}"))) return false
            val suffix = "site_$key"
            if (Build.VERSION.SDK_INT >= 28) WebView.setDataDirectorySuffix(suffix)
            else if (WebViewFeature.isStartupFeatureSupported(
                    context, WebViewFeature.STARTUP_FEATURE_SET_DATA_DIRECTORY_SUFFIX)) {
                ProcessGlobalConfig.apply(ProcessGlobalConfig().setDataDirectorySuffix(context, suffix))
            } else return false
            activeKey = key
            return true
        }
    }

    private val endpoint = Messenger(Handler(Looper.getMainLooper()) { message ->
        if (message.what == 2) {
            Process.killProcess(Process.myPid())
            return@Handler true
        }
        val args = message.data
        val callback = message.replyTo ?: return@Handler true
        fun reply(code: Int, result: Bundle = Bundle()) {
            try { callback.send(Message.obtain(null, code).apply { data = result }) }
            catch (_: RemoteException) { /* The requesting Activity was closed. */ }
        }
        val key = args.getString("key").orEmpty()
        try {
            if (activeKey != null && activeKey != key) reply(2)
            else if (!prepare(this, key)) reply(1)
            else if (args.getString("method") == "prepare") reply(0)
            else {
                if (args.getString("method") == "clear") WebView(this).apply { clearCache(true); destroy() }
                cookieOperation(CookieManager.getInstance(), WebStorage.getInstance(), args) { reply(0, it) }
            }
        } catch (_: RuntimeException) { reply(1) }
        true
    })
    override fun onBind(intent: Intent): IBinder = endpoint.binder
}

class LegacySiteActivity : Activity() {
    private var windowDialog: android.app.Dialog? = null
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val args = intent.extras ?: return finish()
        try {
            if (!LegacySiteService.prepare(this, args.getString("key").orEmpty())) {
                setResult(RESULT_CANCELED, Intent().putExtra("error", true))
                return finish()
            }
            windowDialog = showSourceWebsite(this, args, WebView(this), CookieManager.getInstance()) { answer ->
                if (answer != null) {
                    val html = answer.getString("html")
                    if (html != null) {
                        // Large DOMs exceed the Activity-result Binder transaction size.
                        val name = args.getString("resultFile").orEmpty()
                        val written = name.matches(Regex("site-result-[a-f0-9-]{36}")) &&
                            runCatching { File(cacheDir, name).writeText(html) }.isSuccess
                        if (!written) answer.putBoolean("error", true)
                        answer.remove("html")
                    }
                    setResult(RESULT_OK, Intent().putExtras(answer))
                }
                finish()
            }
        } catch (_: RuntimeException) {
            setResult(RESULT_CANCELED, Intent().putExtra("error", true))
            finish()
        }
    }

    override fun onPause() {
        if (LegacySiteService.activeKey != null) CookieManager.getInstance().flush()
        super.onPause()
    }
    override fun onDestroy() {
        windowDialog?.dismiss()
        super.onDestroy()
    }
}

private fun sendSiteMessage(target: Messenger, args: Bundle, callback: (Int, Bundle) -> Unit) {
    val replies = Messenger(Handler(Looper.getMainLooper()) { response ->
        callback(response.what, response.data)
        true
    })
    target.send(Message.obtain(null, 1).apply { data = args; replyTo = replies })
}

/** Serializes use of the legacy engine, including the full lifetime of a visible website. */
internal class LegacySiteConnection(private val context: Context) {
    private data class Task(val key: String, val failed: () -> Unit, val run: (Messenger, () -> Unit) -> Unit)
    private val queue = ArrayDeque<Task>()
    private var active: Task? = null
    private var remote: Messenger? = null
    private var key: String? = null
    private var bound = false
    private var rotating = false
    private var closed = false
    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, binder: IBinder) {
            remote = Messenger(binder)
            drain()
        }
        override fun onServiceDisconnected(name: ComponentName) = disconnected()
        override fun onBindingDied(name: ComponentName) = disconnected()
        override fun onNullBinding(name: ComponentName) = disconnected()
    }

    private fun disconnected() {
        val wasRotating = rotating
        unbind()
        if (!wasRotating) {
            val task = active ?: queue.poll()
            active = null
            task?.failed?.invoke()
        }
        drain()
    }

    fun withSession(key: String, failed: () -> Unit, run: (Messenger, () -> Unit) -> Unit) {
        if (closed) { failed(); return }
        queue.add(Task(key, failed, run))
        drain()
    }

    fun cookieRequest(key: String, args: Bundle, reply: (Bundle) -> Unit, failed: () -> Unit) {
        withSession(key, failed) { target, release ->
            sendSiteMessage(target, args) { code, response ->
                if (closed) return@sendSiteMessage
                if (code == 0) reply(response) else failed()
                release()
            }
        }
    }

    private fun drain() {
        val next = queue.peek() ?: return
        if (closed || active != null || rotating) return
        val endpoint = remote
        if (endpoint == null) {
            if (!bound) {
                bound = context.bindService(Intent(context, LegacySiteService::class.java), connection, Context.BIND_AUTO_CREATE)
                if (!bound) { queue.remove().failed(); drain() }
            }
            return
        }
        if (key != null && key != next.key) { rotate(endpoint); return }
        active = queue.remove()
        fun release() {
            if (active !== next) return
            active = null
            drain()
        }
        try {
            val prepare = Bundle().apply { putString("key", next.key); putString("method", "prepare") }
            sendSiteMessage(endpoint, prepare) { code, _ ->
                if (active !== next) return@sendSiteMessage
                when (code) {
                    0 -> {
                        key = next.key
                        try { next.run(endpoint, ::release) }
                        catch (_: Exception) { next.failed(); release() }
                    }
                    2 -> { active = null; queue.addFirst(next); rotate(endpoint) }
                    else -> { next.failed(); release() }
                }
            }
        } catch (_: RemoteException) { next.failed(); release() }
    }

    private fun rotate(endpoint: Messenger) {
        rotating = true
        try { endpoint.send(Message.obtain(null, 2)) } catch (_: RemoteException) { disconnected() }
    }
    private fun unbind() {
        if (bound) context.unbindService(connection)
        bound = false
        remote = null
        rotating = false
        key = null
    }
    fun close() {
        closed = true
        active?.failed?.invoke()
        active = null
        while (queue.isNotEmpty()) queue.remove().failed()
        unbind()
    }
}
