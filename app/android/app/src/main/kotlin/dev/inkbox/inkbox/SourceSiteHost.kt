package dev.inkbox.inkbox

import android.app.Activity
import android.app.Dialog
import android.content.Intent
import android.os.Bundle
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebStorage
import androidx.webkit.ProfileStore
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.URI
import java.security.MessageDigest
import java.util.UUID

internal fun websiteOrigin(url: String): String? {
    val uri = runCatching { URI(url) }.getOrNull() ?: return null
    val host = uri.host?.lowercase() ?: return null
    if (uri.scheme != "https" || uri.rawUserInfo != null || uri.port !in listOf(-1, 443) ||
        !host.matches(Regex("""(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z][a-z0-9-]*""")) ||
        host.substringAfterLast('.') in setOf("localhost", "local", "internal", "home", "lan", "test", "invalid", "onion", "arpa")) return null
    return "https://$host"
}

private fun accountCookie(value: String): Boolean {
    val name = value.substringBefore('=').trim().lowercase()
    return name.isNotEmpty() && value.contains('=') &&
        !name.startsWith("cf_") && !name.startsWith("__cf") && !name.startsWith("cf-")
}

internal fun cookieOperation(jar: CookieManager, storage: WebStorage, args: Bundle, reply: (Bundle) -> Unit) {
    val url = args.getString("url").orEmpty()
    when (args.getString("method")) {
        "accountCookies" -> {
            val cookies = jar.getCookie(url).orEmpty().split(';').map(String::trim).filter(::accountCookie)
            reply(Bundle().apply { putString("cookies", cookies.joinToString("; ")) })
        }
        "updateAccount" -> {
            val values = args.getStringArrayList("values").orEmpty().filter(::accountCookie)
            var pending = values.size
            if (pending == 0) reply(Bundle())
            else values.forEach { jar.setCookie(url, it) {
                if (--pending == 0) { jar.flush(); reply(Bundle()) }
            } }
        }
        "clear" -> {
            storage.deleteAllData()
            jar.removeAllCookies { jar.flush(); reply(Bundle()) }
        }
        else -> reply(Bundle())
    }
}

internal class SourceSiteHost(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "inkbox/source_site")
    private val accounts = activity.getSharedPreferences("source_web_accounts", 0)
    private val legacy = LegacySiteConnection(activity)
    private var dialog: Dialog? = null
    private var openRequest: MethodChannel.Result? = null
    private var legacyResult: Pair<Int, (Bundle?) -> Unit>? = null
    private var pendingFile: File? = null
    private var visibleCookies: CookieManager? = null

    init {
        activity.cacheDir.listFiles { _, name -> name.matches(Regex("site-result-[a-f0-9-]{36}")) }
            ?.filter { System.currentTimeMillis() - it.lastModified() > 3_600_000 }?.forEach { it.delete() }
        channel.setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val key = call.argument<String>("key").orEmpty()
        if (!key.matches(Regex("[a-f0-9]{64}"))) { result.error("invalid", "Invalid session", null); return }
        val url = call.argument<String>("url").orEmpty()
        val directory = accounts.getString("directory_$key", key) ?: key
        val origins = accounts.getStringSet(key, emptySet()).orEmpty()
        if (call.method in setOf("accountCookies", "updateAccount") && websiteOrigin(url) !in origins) {
            result.success(null)
            return
        }
        try {
            val fallback = accounts.getBoolean("legacy_$key", false) ||
                !WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)
            val args = Bundle().apply {
                putString("method", call.method)
                putString("key", directory)
                putString("url", url)
            }
            when (call.method) {
                "open" -> {
                    val mode = call.argument<String>("mode").orEmpty()
                    val inlineHtml = call.argument<String>("html")
                    val localBrowseOnly = mode == "browse" && url.isEmpty() && !inlineHtml.isNullOrEmpty()
                    if (!localBrowseOnly && websiteOrigin(url) == null) {
                        result.error("address", "Public HTTPS required", null)
                        return
                    }
                    if (openRequest != null) { result.error("busy", "Website already open", null); return }
                    for (name in listOf("site", "name", "close", "back", "forward", "refresh", "done",
                        "notReady", "verificationPageNotReady", "requestUrl",
                        "mode", "html", "preloadJs", "headersJson", "userAgent"))
                        args.putString(name, call.argument<String>(name))
                    for (flag in listOf("login", "readPage", "dark", "refetchAfterSuccess", "autoFinish", "returnHtml"))
                        args.putBoolean(flag, call.argument<Boolean>(flag) == true)
                    val seedCookies = call.argument<List<*>>("seedCookies")?.mapNotNull { it?.toString() }.orEmpty()
                    if (seedCookies.isNotEmpty()) {
                        args.putStringArrayList("seedCookies", ArrayList(seedCookies))
                    }
                    openRequest = result
                    fun finish(answer: Bundle?) {
                        if (openRequest !== result) return
                        openRequest = null
                        dialog = null
                        visibleCookies = null
                        val accepted = answer?.getBoolean("saved") == true
                        val verified = answer != null &&
                            (answer.containsKey("html") || answer.getBoolean("retry"))
                        if (accepted || verified) {
                            if ((accounts.getString("directory_$key", key) ?: key) == directory) {
                                val nextOrigins = origins + setOfNotNull(
                                    websiteOrigin(url),
                                    websiteOrigin(args.getString("site").orEmpty()),
                                    websiteOrigin(answer?.getString("finalUrl").orEmpty()),
                                )
                                accounts.edit().putStringSet(key, nextOrigins).apply()
                            } else if (accepted) {
                                answer.putBoolean("saved", false)
                            }
                        }
                        if (answer?.containsKey("error") == true) result.error("unavailable", "Cannot open WebView", null)
                        else result.success(answer?.keySet()?.associateWith { answer.get(it) })
                    }
                    if (fallback) {
                        accounts.edit().putBoolean("legacy_$key", true).apply()
                        val code = nextRequestCode()
                        legacy.withSession(directory, {
                            val error = Bundle().apply { putBoolean("error", true) }
                            if (legacyResult?.first == code) acceptLegacy(code, error) else finish(error)
                        }) { _, release ->
                            val file = File(activity.cacheDir, "site-result-" + UUID.randomUUID())
                            pendingFile = file
                            legacyResult = code to { answer: Bundle? ->
                                val page = if (file.isFile && file.length() <= 6_000_000) runCatching { file.readText() }.getOrNull() else null
                                if (page != null) answer?.putString("html", page)
                                file.delete()
                                pendingFile = null
                                release()
                                finish(answer)
                            }
                            args.putString("resultFile", file.name)
                            try { activity.startActivityForResult(Intent(activity, LegacySiteActivity::class.java).putExtras(args), code) }
                            catch (_: RuntimeException) { acceptLegacy(code, Bundle().apply { putBoolean("error", true) }) }
                        }
                    } else {
                        val web = WebView(activity)
                        WebViewCompat.setProfile(web, profileName(directory))
                        val cookies = WebViewCompat.getProfile(web).cookieManager
                        visibleCookies = cookies
                        dialog = showSourceWebsite(activity, args, web, cookies, ::finish)
                    }
                }
                "clear", "accountCookies", "updateAccount" -> {
                    if (call.method == "clear") {
                        // Older WebViews cannot enumerate all site data (e.g. Service Workers).
                        // A new browser directory makes an old offline session unreachable.
                        val next = MessageDigest.getInstance("SHA-256").digest(UUID.randomUUID().toString().toByteArray())
                            .joinToString("") { "%02x".format(it) }
                        accounts.edit().remove(key).putString("directory_$key", next).apply()
                    }
                    args.putStringArrayList("values", ArrayList(call.argument<List<String>>("values").orEmpty()))
                    val reply: (Bundle) -> Unit = { result.success(it.getString("cookies")) }
                    if (fallback) legacy.cookieRequest(directory, args, reply) { result.error("unavailable", "WebView unavailable", null) }
                    else {
                        val store = ProfileStore.getInstance()
                        if (call.method == "clear") {
                            WebViewPool.clearProfilePool("account_$directory")
                            WebViewPool.clearProfilePool("verify_$directory")
                            // Old builds used a separate verification profile. Erase both on sign-out.
                            val names = listOf("account_$directory", "verify_$directory").filter { it in store.allProfileNames }
                            fun clearAt(i: Int) {
                                val profile = names.getOrNull(i)?.let { store.getProfile(it) }
                                if (profile == null) reply(Bundle()) else
                                    cookieOperation(profile.cookieManager, profile.webStorage, args) {
                                        runCatching { store.deleteProfile(names[i]) }
                                        clearAt(i + 1)
                                    }
                            }
                            clearAt(0)
                        } else {
                            val profile = store.getProfile(profileName(directory))
                            if (profile == null) reply(Bundle()) else cookieOperation(profile.cookieManager, profile.webStorage, args, reply)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        } catch (_: RuntimeException) {
            if (openRequest === result) openRequest = null
            result.error("unavailable", "WebView unavailable", null)
        }
    }

    private fun profileName(key: String): String {
        val names = ProfileStore.getInstance().allProfileNames
        return if ("account_$key" !in names && "verify_$key" in names) "verify_$key" else "account_$key"
    }

    private fun acceptLegacy(code: Int, answer: Bundle?) {
        val pending = legacyResult?.takeIf { it.first == code } ?: return
        legacyResult = null
        pending.second(answer)
    }

    fun onResult(code: Int, data: Intent?): Boolean {
        if (legacyResult?.first != code) return false
        acceptLegacy(code, data?.extras)
        return true
    }

    fun pause() { visibleCookies?.flush() }
    fun close() {
        dialog?.dismiss()
        legacyResult?.let { acceptLegacy(it.first, null) }
        legacy.close()
        pendingFile?.delete()
        channel.setMethodCallHandler(null)
    }

    companion object {
        private var requestCode = 12000
        private fun nextRequestCode(): Int {
            requestCode = if (requestCode == 63999) 12000 else requestCode + 1
            return requestCode
        }
    }
}
