package dev.inkbox.inkbox

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Dialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.InsetDrawable
import android.graphics.drawable.RippleDrawable
import android.content.res.ColorStateList
import android.os.Build
import android.os.Bundle
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.webkit.*
import android.widget.*
import org.json.JSONObject
import org.json.JSONTokener
import kotlin.math.roundToInt

private fun parseHeaderJson(raw: String?): Map<String, String> {
    if (raw.isNullOrBlank()) return emptyMap()
    return runCatching {
        val obj = JSONObject(raw)
        val out = mutableMapOf<String, String>()
        val keys = obj.keys()
        while (keys.hasNext()) {
            val k = keys.next().replace(Regex("[\\r\\n]"), "").trim()
            val v = obj.optString(k, "").replace(Regex("[\\r\\n]"), "")
            if (k.isNotEmpty()) out[k] = v
        }
        out
    }.getOrDefault(emptyMap())
}

private fun goBackSkippingDuplicates(web: WebView): Boolean {
    if (!web.canGoBack()) return false
    val list = web.copyBackForwardList()
    val currentIndex = list.currentIndex
    val currentUrl = list.currentItem?.url.orEmpty()
    var targetIndex = currentIndex - 1
    while (targetIndex > 0 && list.getItemAtIndex(targetIndex)?.url == currentUrl) {
        targetIndex--
    }
    val steps = targetIndex - currentIndex
    return if (steps < 0 && web.canGoBackOrForward(steps)) {
        web.goBackOrForward(steps)
        true
    } else {
        web.goBack()
        true
    }
}

private enum class WebsiteHeaderIcon { CLOSE, BACK, FORWARD, REFRESH, DONE }

private class HeaderIconDrawable(
    private val kind: WebsiteHeaderIcon,
    private val color: Int,
) : Drawable() {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = this@HeaderIconDrawable.color
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }

    override fun draw(canvas: Canvas) {
        val b = bounds
        val size = minOf(b.width(), b.height()).toFloat()
        if (size <= 0f) return
        val scale = size / 24f
        paint.strokeWidth = 2.0f
        canvas.save()
        canvas.translate(b.left + (b.width() - size) / 2f, b.top + (b.height() - size) / 2f)
        canvas.scale(scale, scale)
        when (kind) {
            WebsiteHeaderIcon.CLOSE -> {
                canvas.drawLine(6.5f, 6.5f, 17.5f, 17.5f, paint)
                canvas.drawLine(17.5f, 6.5f, 6.5f, 17.5f, paint)
            }
            WebsiteHeaderIcon.BACK -> {
                val p = Path().apply {
                    moveTo(14.5f, 6.5f)
                    lineTo(9.0f, 12.0f)
                    lineTo(14.5f, 17.5f)
                }
                canvas.drawPath(p, paint)
            }
            WebsiteHeaderIcon.FORWARD -> {
                val p = Path().apply {
                    moveTo(9.5f, 6.5f)
                    lineTo(15.0f, 12.0f)
                    lineTo(9.5f, 17.5f)
                }
                canvas.drawPath(p, paint)
            }
            WebsiteHeaderIcon.REFRESH -> {
                val arc = RectF(5.75f, 5.75f, 18.25f, 18.25f)
                canvas.drawArc(arc, -42f, 294f, false, paint)
                val arrow = Path().apply {
                    moveTo(14.5f, 4.75f)
                    lineTo(17.6f, 7.6f)
                    lineTo(14.1f, 8.7f)
                }
                canvas.drawPath(arrow, paint)
            }
            WebsiteHeaderIcon.DONE -> {
                val p = Path().apply {
                    moveTo(5.5f, 12.5f)
                    lineTo(10.0f, 17.0f)
                    lineTo(18.5f, 7.5f)
                }
                canvas.drawPath(p, paint)
            }
        }
        canvas.restore()
    }

    override fun setAlpha(alpha: Int) {
        paint.alpha = alpha
        invalidateSelf()
    }

    override fun setColorFilter(colorFilter: ColorFilter?) {
        paint.colorFilter = colorFilter
        invalidateSelf()
    }

    @Deprecated("Deprecated in Java")
    override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
}

/** The visible site has normal web storage and navigation, with no app/source-script JS bridge. */
@SuppressLint("SetJavaScriptEnabled")
internal fun showSourceWebsite(
    activity: Activity, args: Bundle, web: WebView, cookies: CookieManager, complete: (Bundle?) -> Unit,
): Dialog {
    val url = args.getString("url").orEmpty()
    val origin = websiteOrigin(url)
    val requestUrl = args.getString("requestUrl")?.takeIf { websiteOrigin(it) == origin } ?: url
    val login = args.getBoolean("login")
    val readPage = args.getBoolean("readPage")
    val mode = args.getString("mode").orEmpty().ifEmpty {
        when {
            login -> "login"
            readPage -> "verification"
            else -> "browse"
        }
    }
    val isBrowseMode = mode == "browse" && !login && !readPage
    val inlineHtml = args.getString("html")?.takeIf { it.isNotEmpty() }
    val preloadJs = args.getString("preloadJs")?.takeIf { it.isNotBlank() }
    val extraHeaders = parseHeaderJson(args.getString("headersJson"))
    val customUserAgent = args.getString("userAgent")?.takeIf { it.isNotBlank() }
        ?: extraHeaders.entries.firstOrNull { it.key.equals("User-Agent", ignoreCase = true) }?.value
    val seedCookies = args.getStringArrayList("seedCookies").orEmpty().filter { it.contains('=') }
    val autoFinish = args.getBoolean("autoFinish", false)
    val returnHtml = args.getBoolean("returnHtml", false)
    var confirmBrowse: (() -> Unit)? = null
    val dark = args.getBoolean("dark")
    val paper = Color.parseColor(if (dark) "#232422" else "#FAF8F2")
    val ink = Color.parseColor(if (dark) "#EEECE4" else "#262722")
    val muted = Color.parseColor(if (dark) "#C0BDB5" else "#63655D")
    val accent = Color.parseColor(if (dark) "#E6B4A3" else "#893D30")
    fun dp(n: Int) = (n * activity.resources.displayMetrics.density).roundToInt()
    val dialog = object : Dialog(activity, if (dark) android.R.style.Theme_Material_NoActionBar else android.R.style.Theme_Material_Light_NoActionBar) {
        @Deprecated("Platform compatibility")
        override fun onBackPressed() { if (!goBackSkippingDuplicates(web)) dismiss() }
        override fun onStop() { cookies.flush(); super.onStop() }
    }
    val context = dialog.context
    val root = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        background = GradientDrawable().apply {
            setColor(paper)
            val radius = dp(24).toFloat()
            cornerRadii = floatArrayOf(radius, radius, radius, radius, 0f, 0f, 0f, 0f)
        }
        clipToOutline = true
    }
    val header = LinearLayout(context).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(dp(8), dp(6), dp(8), dp(6))
    }
    fun textLine(size: Float, shade: Int) = TextView(context).apply {
        textSize = size
        setTextColor(shade)
        isSingleLine = true
        ellipsize = TextUtils.TruncateAt.END
    }
    fun button(
        icon: WebsiteHeaderIcon,
        description: String,
        tint: Int = ink,
        action: () -> Unit,
    ) = ImageView(context).apply {
        setImageDrawable(HeaderIconDrawable(icon, tint))
        scaleType = ImageView.ScaleType.CENTER_INSIDE
        val iconPad = dp(10)
        setPadding(iconPad, iconPad, iconPad, iconPad)
        contentDescription = description
        isFocusable = true
        val surface = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(if (dark) Color.rgb(52, 53, 50) else Color.WHITE)
            setStroke(dp(1), if (dark) Color.rgb(77, 77, 72) else Color.rgb(225, 223, 216))
        }
        background = InsetDrawable(RippleDrawable(ColorStateList.valueOf(0x33000000), surface, null), dp(2))
        setOnClickListener { action() }
        layoutParams = LinearLayout.LayoutParams(dp(42), dp(42)).apply {
            gravity = Gravity.CENTER_VERTICAL
            marginStart = dp(2)
            marginEnd = dp(2)
        }
    }
    val site = args.getString("name").orEmpty().ifBlank { websiteOrigin(url).orEmpty() }
    val title = textLine(16f, ink).apply { text = site; setTypeface(null, Typeface.BOLD) }
    fun siteLabel(current: String): String = listOf(site, websiteOrigin(current)?.removePrefix("https://"))
        .filterNotNull().distinct().joinToString(" · ")
    val address = textLine(12f, muted).apply { text = siteLabel(url) }
    header.addView(button(WebsiteHeaderIcon.CLOSE, args.getString("close").orEmpty()) { dialog.dismiss() })
    header.addView(LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(dp(6), 0, dp(6), 0)
        addView(title); addView(address)
    }, LinearLayout.LayoutParams(0, -2, 1f).apply { gravity = Gravity.CENTER_VERTICAL })
    val done = button(WebsiteHeaderIcon.DONE, args.getString("done").orEmpty(), tint = accent) {}
    fun setDoneEnabled(enabled: Boolean) {
        done.isEnabled = enabled
        done.alpha = if (enabled) 1f else .35f
    }
    setDoneEnabled(false)
    val progress = ProgressBar(context, null, android.R.attr.progressBarStyleHorizontal).apply { max = 100 }
    val back = button(WebsiteHeaderIcon.BACK, args.getString("back").orEmpty()) { goBackSkippingDuplicates(web) }
    val forward = button(WebsiteHeaderIcon.FORWARD, args.getString("forward").orEmpty()) { if (web.canGoForward()) web.goForward() }
    val refresh = button(WebsiteHeaderIcon.REFRESH, args.getString("refresh").orEmpty()) { web.reload() }
    header.addView(back); header.addView(forward); header.addView(refresh); header.addView(done)
    root.addView(header); root.addView(progress, LinearLayout.LayoutParams(-1, dp(2)))
    val tip = TextView(context).apply {
        textSize = 13f
        setTextColor(accent)
        setPadding(dp(14), dp(8), dp(14), dp(8))
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        visibility = View.GONE
    }
    root.addView(tip)
    root.addView(web, LinearLayout.LayoutParams(-1, 0, 1f))

    web.settings.apply {
        javaScriptEnabled = true
        domStorageEnabled = true
        allowFileAccess = false
        allowContentAccess = false
        mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        setSupportMultipleWindows(false)
        javaScriptCanOpenWindowsAutomatically = false
        if (customUserAgent != null) userAgentString = customUserAgent
    }
    val effectiveUserAgent = web.settings.userAgentString.orEmpty()
    cookies.setAcceptCookie(true)
    if (inlineHtml != null && origin == null) {
        // Safe local-only bridge strictly for offline HTML fragments (`showBrowser`).
        web.addJavascriptInterface(object {
            @JavascriptInterface
            fun toast(message: String) {
                web.post { Toast.makeText(activity, message, Toast.LENGTH_SHORT).show() }
            }

            @JavascriptInterface
            fun copyText(text: String) {
                web.post {
                    val clipboard = activity.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                    clipboard?.setPrimaryClip(ClipData.newPlainText("inkbox", text))
                }
            }

            @JavascriptInterface
            fun done() {
                web.post {
                    if (!dialog.isShowing) return@post
                    confirmBrowse?.invoke() ?: dialog.dismiss()
                }
            }
        }, "inkbox")
    }
    fun navigation(view: WebView) {
        listOf(back to view.canGoBack(), forward to view.canGoForward()).forEach { (control, enabled) ->
            control.isEnabled = enabled; control.alpha = if (enabled) 1f else .35f
        }
    }
    var failed = false
    var httpError = false
    var gone = false
    var answer: Bundle? = null
    var returningAfter: Int? = null
    var collecting = false
    var navigationId = 0
    var redirectOrigin: String? = null
    val hideTip = Runnable { tip.visibility = View.GONE }
    fun showTip(key: String) {
        tip.removeCallbacks(hideTip)
        tip.text = args.getString(key)
        tip.visibility = View.VISIBLE
        tip.postDelayed(hideTip, 4500)
    }
    fun captureCookies(target: String?): String {
        val cookieTarget = target?.takeIf { websiteOrigin(it) != null }
            ?: url.takeIf { websiteOrigin(it) != null }
            ?: return ""
        cookies.flush()
        return cookies.getCookie(cookieTarget).orEmpty()
    }
    fun returnToRequest(html: String? = null, responseUrl: String? = null) {
        val resolved = responseUrl ?: web.url ?: url
        val capturedCookies = captureCookies(resolved)
        val initialCookies = if (websiteOrigin(resolved) != origin) captureCookies(url) else ""
        answer = Bundle().apply {
            if (html == null) putBoolean("retry", true) else {
                putString("html", html)
                putString("responseUrl", resolved)
            }
            if (capturedCookies.isNotEmpty()) putString("cookies", capturedCookies)
            if (initialCookies.isNotEmpty()) putString("urlCookies", initialCookies)
            if (effectiveUserAgent.isNotEmpty()) putString("userAgent", effectiveUserAgent)
            if (resolved.isNotEmpty()) putString("finalUrl", resolved)
        }
        dialog.dismiss()
    }
    confirmBrowse = {
        val shouldCaptureHtml = returnHtml || inlineHtml != null
        if (!shouldCaptureHtml) {
            returnToRequest()
        } else {
            setDoneEnabled(false)
            web.evaluateJavascript(
                "(() => document.documentElement ? document.documentElement.outerHTML : '')()",
            ) { json ->
                if (!dialog.isShowing) return@evaluateJavascript
                val pageHtml = runCatching { JSONTokener(json).nextValue() as? String }
                    .getOrNull()
                    .orEmpty()
                returnToRequest(pageHtml.ifEmpty { null }, web.url ?: url)
            }
        }
    }
    fun pageNotReady() {
        returningAfter = null
        collecting = false
        setDoneEnabled(websiteOrigin(web.url.orEmpty()) != null)
        showTip("verificationPageNotReady")
    }
    val returnTimeout = Runnable {
        if (dialog.isShowing && returningAfter != null) pageNotReady()
    }
    fun reopenRequest() {
        returningAfter = navigationId
        web.removeCallbacks(returnTimeout)
        web.postDelayed(returnTimeout, 12000)
        web.loadUrl(requestUrl)
    }
    fun collectRequestPage(reopen: Boolean) {
        setDoneEnabled(false)
        val displayedUrl = web.url
        val currentOrigin = displayedUrl?.let(::websiteOrigin)
        if (displayedUrl == null || currentOrigin == null || failed) {
            if (reopen) reopenRequest() else pageNotReady()
            return
        }
        val matchesRequest = displayedUrl.substringBefore('#') in
            setOf(url.substringBefore('#'), requestUrl.substringBefore('#'))
        collecting = true
        val collect = """
            (() => {
              if (!document.body) return JSON.stringify({ready:false});
              const isChallenge = Boolean(
                typeof window._cf_chl_opt !== 'undefined' ||
                document.querySelector('form#captcha-form,#challenge-running,#challenge-stage,iframe[src*="challenges.cloudflare.com"],input[name="GOEDGE_WAF_CAPTCHA_ID"]')
              );
              if (isChallenge) return JSON.stringify({ready:false, challenge:true});
              const hasPassword = Boolean(document.querySelector('input[type="password"]'));
              const textLen = (document.body.innerText || '').trim().length;
              if (hasPassword && textLen < 400) return JSON.stringify({ready:true, passwordOnly:true});
              const body = document.body.cloneNode(true);
              body.querySelectorAll('script,style,form,input,button,select,textarea,iframe,object,embed,meta,link,template,noscript,svg,[hidden]').forEach(e => e.remove());
              for (const e of [body, ...body.querySelectorAll('*')]) {
                for (const a of [...e.attributes]) if (!['id','class','title','alt','href','src'].includes(a.name)) e.removeAttribute(a.name);
              }
              const html = body.outerHTML;
              return JSON.stringify({
                ready: true,
                html: html.length < 1500000 ? html : ''
              });
            })()
        """.trimIndent()
        val currentNavigation = navigationId
        web.evaluateJavascript(collect) { json ->
            if (!dialog.isShowing) return@evaluateJavascript
            collecting = false
            val raw = runCatching { JSONTokener(json).nextValue() as? String }.getOrNull()
            val probe = raw?.let { runCatching { JSONObject(it) }.getOrNull() }
            if (probe == null || probe.optBoolean("ready", false) == false) {
                if (reopen && currentOrigin == origin) reopenRequest() else pageNotReady()
                return@evaluateJavascript
            }
            if (probe.optBoolean("passwordOnly", false)) {
                if (captureCookies(displayedUrl).isNotEmpty()) {
                    returnToRequest()
                } else {
                    pageNotReady()
                }
                return@evaluateJavascript
            }
            val html = probe.optString("html", "")
            val sameOrMirrorOrigin = currentOrigin == origin || currentOrigin == redirectOrigin
            when {
                reopen && currentOrigin == origin && !matchesRequest -> reopenRequest()
                html.isNotEmpty() && !httpError && sameOrMirrorOrigin &&
                    navigationId == currentNavigation && web.url == displayedUrl ->
                    returnToRequest(html, displayedUrl)
                !reopen || currentOrigin != origin || captureCookies(displayedUrl).isNotEmpty() ->
                    returnToRequest()
                else -> pageNotReady()
            }
        }
    }
    web.webChromeClient = object : WebChromeClient() {
        override fun onReceivedTitle(view: WebView, value: String?) { title.text = value?.takeIf { it.isNotBlank() } ?: site }
        override fun onProgressChanged(view: WebView, value: Int) {
            progress.progress = value
            progress.visibility = if (value < 100) View.VISIBLE else View.INVISIBLE
        }
    }
    var cfCheckRunnable: Runnable? = null
    fun scheduleCfAutoFinish(view: WebView) {
        if (!autoFinish || login || !dialog.isShowing) return
        cfCheckRunnable?.let { view.removeCallbacks(it) }
        val check = object : Runnable {
            override fun run() {
                if (!dialog.isShowing || collecting) return
                val probe = """
                    (() => typeof window._cf_chl_opt === 'undefined' &&
                      !document.querySelector('#challenge-running,#challenge-stage,iframe[src*="challenges.cloudflare.com"]'))()
                """.trimIndent()
                view.evaluateJavascript(probe) { ok ->
                    if (!dialog.isShowing) return@evaluateJavascript
                    if (ok == "true") {
                        if (readPage) collectRequestPage(reopen = true) else returnToRequest()
                    } else {
                        view.postDelayed(this, 800L)
                    }
                }
            }
        }
        cfCheckRunnable = check
        view.postDelayed(check, 800L)
    }
    web.webViewClient = object : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val next = request.url.toString()
            if (websiteOrigin(next) == null) return true
            if (extraHeaders.isNotEmpty() && websiteOrigin(next) == origin) {
                view.loadUrl(next, extraHeaders)
                return true
            }
            return false
        }
        override fun onPageStarted(view: WebView, next: String, favicon: Bitmap?) {
            navigationId++
            failed = false
            httpError = false
            cfCheckRunnable?.let { view.removeCallbacks(it) }
            tip.visibility = View.GONE
            setDoneEnabled(false)
            address.text = siteLabel(next)
            navigation(view)
        }
        override fun onPageFinished(view: WebView, next: String) {
            if (next.substringBefore('#') != view.url?.substringBefore('#')) return
            val nextOrigin = websiteOrigin(next)
            if (redirectOrigin == null && !failed && !httpError && nextOrigin != null && nextOrigin != origin) {
                redirectOrigin = nextOrigin
            }
            address.text = siteLabel(next)
            navigation(view)
            cookies.flush()
            if (preloadJs != null && (next != "about:blank" || inlineHtml != null)) {
                view.evaluateJavascript(preloadJs, null)
            }
            val returnStart = returningAfter
            if (returnStart != null) {
                if (navigationId <= returnStart) return
                returningAfter = null
                web.removeCallbacks(returnTimeout)
                collectRequestPage(reopen = false)
            } else {
                setDoneEnabled(!collecting && !failed && (isBrowseMode || websiteOrigin(next) != null))
                if (!collecting && !failed && websiteOrigin(next) != null) {
                    scheduleCfAutoFinish(view)
                }
            }
        }
        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (request.isForMainFrame) {
                failed = true
                setDoneEnabled(false)
                if (returningAfter != null) pageNotReady()
            }
        }
        override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
            if (request.isForMainFrame) httpError = true
        }
        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            gone = true; answer = Bundle().apply { putBoolean("error", true) }; dialog.dismiss(); return true
        }
    }
    done.setOnClickListener {
        if (login) {
            val allowed = setOfNotNull(
                websiteOrigin(url),
                websiteOrigin(args.getString("site").orEmpty()),
                redirectOrigin,
            )
            if (websiteOrigin(web.url.orEmpty()) !in allowed) {
                showTip("notReady")
                return@setOnClickListener
            }
            val currentUrl = web.url.orEmpty().ifEmpty { url }
            val capturedCookies = captureCookies(currentUrl)
            val initialCookies = if (websiteOrigin(currentUrl) != origin) captureCookies(url) else ""
            answer = Bundle().apply {
                putBoolean("saved", true)
                if (capturedCookies.isNotEmpty()) putString("cookies", capturedCookies)
                if (initialCookies.isNotEmpty()) putString("urlCookies", initialCookies)
                if (effectiveUserAgent.isNotEmpty()) putString("userAgent", effectiveUserAgent)
                if (currentUrl.isNotEmpty()) putString("finalUrl", currentUrl)
            }
            dialog.dismiss()
        } else if (isBrowseMode) {
            confirmBrowse?.invoke() ?: returnToRequest()
        } else if (!readPage) {
            returnToRequest()
        } else {
            collectRequestPage(reopen = true)
        }
    }
    dialog.setContentView(root)
    dialog.window?.apply {
        setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
        setDimAmount(.32f)
        setGravity(Gravity.BOTTOM)
        setWindowAnimations(android.R.style.Animation_InputMethod)
        statusBarColor = paper; navigationBarColor = paper
        if (!dark) decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or
            (if (Build.VERSION.SDK_INT >= 26) View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR else 0)
    }
    root.fitsSystemWindows = true
    dialog.setOnDismissListener {
        tip.removeCallbacks(hideTip)
        web.removeCallbacks(returnTimeout)
        cfCheckRunnable?.let { web.removeCallbacks(it) }
        cookies.flush()
        web.removeJavascriptInterface("inkbox")
        if (!gone) web.stopLoading()
        root.removeView(web); web.destroy()
        complete(answer)
    }
    dialog.show()
    val windowHeight = if (Build.VERSION.SDK_INT >= 30) {
        activity.windowManager.currentWindowMetrics.bounds.height()
    } else {
        activity.window.decorView.height.takeIf { it > 0 } ?: activity.resources.displayMetrics.heightPixels
    }
    dialog.window?.setLayout(
        WindowManager.LayoutParams.MATCH_PARENT,
        (windowHeight * .94).roundToInt(),
    )
    if (Build.VERSION.SDK_INT >= 33) {
        dialog.onBackInvokedDispatcher.registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_OVERLAY) {
            if (!goBackSkippingDuplicates(web)) dialog.dismiss()
        }
    }
    navigation(web)
    fun loadInitial() {
        when {
            inlineHtml != null && origin != null ->
                web.loadDataWithBaseURL(url, inlineHtml, "text/html", "UTF-8", null)
            inlineHtml != null ->
                web.loadDataWithBaseURL("about:blank", inlineHtml, "text/html", "UTF-8", null)
            extraHeaders.isNotEmpty() ->
                web.loadUrl(url, extraHeaders)
            else ->
                web.loadUrl(url)
        }
    }
    if (origin != null && seedCookies.isNotEmpty()) {
        var pending = seedCookies.size
        seedCookies.forEach { cookieLine ->
            cookies.setCookie(url, cookieLine) {
                if (--pending == 0) {
                    cookies.flush()
                    loadInitial()
                }
            }
        }
    } else {
        loadInitial()
    }
    return dialog
}
