package app.diceduel.chain

import android.app.Activity
import android.os.Bundle

/** Takes an invite link and brings the game to the front. It shows nothing itself. */
class InviteActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        intent.data?.takeIf { it.isHierarchical }?.let(Invite::keep)

        packageManager.getLaunchIntentForPackage(packageName)?.let(::startActivity)
        finish()
    }
}
