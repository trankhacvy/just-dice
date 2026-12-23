package app.diceduel.chain

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.net.Uri
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebView
import androidx.webkit.WebViewAssetLoader
import androidx.webkit.WebViewClientCompat
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.UsedByGodot

private const val NAME = "DiceChain"
private const val HOST = "duelHost"
private const val WALLET_SCHEME = "solana-wallet"
private const val WEB_SHELL = "Solana Mobile Web Shell"
private const val PAGE = "https://${WebViewAssetLoader.DEFAULT_DOMAIN}/assets/chain/index.html"

/** Runs the web chain client (web/src) in a page nobody sees. The game asks it through this class. */
class DiceChain(godot: Godot) : GodotPlugin(godot) {
    private var page: WebView? = null

    @Volatile
    private var state = ""

    override fun getPluginName() = NAME

    @SuppressLint("SetJavaScriptEnabled")
    override fun onMainCreate(activity: Activity?): View? {
        activity ?: return null
        val debuggable = activity.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
        WebView.setWebContentsDebuggingEnabled(debuggable)

        val assets = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(activity))
            .build()

        val view = WebView(activity)
        view.settings.javaScriptEnabled = true
        view.settings.domStorageEnabled = true
        // wallet-standard-mobile offers wallet apps inside a WebView only under this name.
        view.settings.userAgentString += " $WEB_SHELL"
        view.addJavascriptInterface(Host(), HOST)
        view.webViewClient = object : WebViewClientCompat() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest) =
                assets.shouldInterceptRequest(request.url)

            // The page holds the session key, so it never leaves the bundled files.
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                if (request.url.scheme == WALLET_SCHEME) openWallet(activity, request.url)
                return true
            }
        }
        view.loadUrl(PAGE + Invite.take()?.address.orEmpty())
        page = view

        // In the window but one pixel wide: the page then knows when the app is hidden.
        view.layoutParams = ViewGroup.LayoutParams(1, 1)
        return view
    }

    override fun onMainResume() {
        val invite = Invite.take() ?: return
        page?.evaluateJavascript(invite.script, null)
    }

    /** The library takes the lost focus as the sign that a wallet opened. This page never has focus. */
    override fun onMainPause() {
        page?.evaluateJavascript("window.dispatchEvent(new Event('blur'))", null)
    }

    override fun onMainDestroy() {
        page?.destroy()
        page = null
    }

    /** The last state the page published, or "" before the first. */
    @UsedByGodot
    fun snapshot(): String = state

    /** @param call a JSON array: the action, then its arguments. */
    @UsedByGodot
    fun run(call: String) {
        runOnUiThread { page?.evaluateJavascript("duel.run(...$call)", null) }
    }

    private fun openWallet(activity: Activity, link: Uri) {
        try {
            activity.startActivity(Intent(Intent.ACTION_VIEW, link).addCategory(Intent.CATEGORY_BROWSABLE))
        } catch (missing: ActivityNotFoundException) {
            // No blur follows, so the library reports that no wallet was found.
            Log.w(NAME, "No wallet app", missing)
        }
    }

    private inner class Host {
        @JavascriptInterface
        fun publish(next: String) {
            state = next
        }
    }
}
