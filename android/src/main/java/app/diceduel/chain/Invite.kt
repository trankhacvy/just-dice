package app.diceduel.chain

import android.net.Uri

private const val MATCH = "match"
private const val KEY_TAG = "k="
private val ADDRESS = Regex("[1-9A-HJ-NP-Za-km-z]{32,44}")
private val KEY = Regex("[0-9a-f]{64}")

/** An invite link, as web/src/main.js writes it: ?match=<address>#k=<key>. Any app can send one, so only these two parts go on. */
class Invite private constructor(private val match: String, private val key: String) {
    /** For the address of a page that loads. */
    val address get() = "?$MATCH=$match" + if (key.isEmpty()) "" else "#$KEY_TAG$key"

    /** For a page that runs. It waits while the client is busy, as run() drops a call then. */
    val script get() = "duel.visit('$match', '$key')"

    companion object {
        private var waiting: Invite? = null

        fun keep(link: Uri) {
            val match = link.getQueryParameter(MATCH) ?: return
            if (!ADDRESS.matches(match)) return

            val key = link.fragment.orEmpty().removePrefix(KEY_TAG)
            waiting = Invite(match, if (KEY.matches(key)) key else "")
        }

        /** The link that waits, once. */
        fun take(): Invite? = waiting.also { waiting = null }
    }
}
