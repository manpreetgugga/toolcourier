@file:Suppress("FunctionName")

package com.manpreetgugga.tinycourier.games

import android.app.Activity
import android.content.ActivityNotFoundException
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.util.Log
import android.view.View
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.games.PlayGames
import com.google.android.gms.games.PlayGamesSdk
import com.google.android.gms.games.SnapshotsClient
import com.google.android.gms.games.snapshot.Snapshot
import com.google.android.gms.games.snapshot.SnapshotMetadataChange
import com.google.android.gms.tasks.Task
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot

// Google Play Games as the Godot singleton TinyCourierGames: sign-in,
// achievements, and the progress kept as a saved game (a code the game
// writes and reads, core/PlayGames.gd). Method names are snake_case, as the
// game calls them; answers go back as signals on Godot's render thread, and
// every Play Games call runs on the main thread.
//
// The saved game is never written over blindly. The game says which copy it
// last saw (the check after the code's last '.', "" for none); when the
// cloud holds another, written by another phone since, the game gets that
// copy back instead, merges it and writes again. A conflict Play Games
// reports (two phones wrote while one was offline) is settled for the
// server's copy, which then goes through the same test, so this phone's own
// progress is never lost by it: it is still in the game's save.
//
// Ported from No Paddle's GamesBridge.kt (0.45.0).
class TinyCourierGames(godot: Godot) : GodotPlugin(godot) {
    override fun getPluginName() = "TinyCourierGames"

    override fun getPluginSignals(): Set<SignalInfo> = setOf(
        // (ok): signed in or not, after start() or sign_in().
        SignalInfo(SIGNED_IN, BOOL),
        // (ok, code): the saved game's code, "" for none; ok false when it
        // couldn't be read (offline included), which says nothing about it.
        SignalInfo(CLOUD_LOADED, BOOL, STRING),
        // (ok, changed, code): written; or, with changed, not written because
        // the cloud holds another copy, which is code; ok false on failure.
        SignalInfo(CLOUD_SAVED, BOOL, BOOL, STRING),
        // The achievements screen couldn't open.
        SignalInfo(SHOW_FAILED),
    )

    private var initialized = false
    private var signedIn = false
    // One saved-game open at a time: Play Games refuses a second.
    private var busy = false
    // Achievements Google has confirmed, is being sent, or are waiting to go
    // again (offline), this run. Touched on the main thread only.
    private val unlocked = mutableSetOf<String>()
    private val unlocking = mutableSetOf<String>()
    private val waiting = mutableSetOf<String>()
    private var watching = false
    // Sends the waiting unlocks when the phone has a working connection again.
    private val online = object : ConnectivityManager.NetworkCallback() {
        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
            if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) {
                activity?.runOnUiThread { if (waiting.isNotEmpty()) unlockWaiting() }
            }
        }
    }

    override fun onMainCreate(activity: Activity?): View? {
        activity?.let { initialize(it) }
        return null
    }

    override fun onMainDestroy() {
        val host = activity ?: return
        if (watching) {
            runCatching { host.getSystemService(ConnectivityManager::class.java)?.unregisterNetworkCallback(online) }
            watching = false
        }
    }

    private fun initialize(host: Activity) {
        if (initialized) return
        initialized = true
        PlayGamesSdk.initialize(host)
    }

    // Once per launch: Play Games signs the player in by itself if they have
    // signed in before; signed_in says whether it did.
    @UsedByGodot
    fun start() {
        val host = activity ?: return
        host.runOnUiThread {
            initialize(host)
            if (!watching) {
                // Needs ACCESS_NETWORK_STATE, which the ads library brings.
                watching = runCatching {
                    host.getSystemService(ConnectivityManager::class.java)?.registerDefaultNetworkCallback(online)
                }.isSuccess
            }
            PlayGames.getGamesSignInClient(host).isAuthenticated().addOnCompleteListener { task ->
                signedInNow(task.isSuccessful && task.result.isAuthenticated(), "auto")
            }
        }
    }

    // Google's sign-in screen.
    @UsedByGodot
    fun sign_in() {
        val host = activity ?: return emit(SIGNED_IN, false)
        host.runOnUiThread {
            initialize(host)
            PlayGames.getGamesSignInClient(host).signIn().addOnCompleteListener { task ->
                signedInNow(task.isSuccessful && task.result.isAuthenticated(), "button")
            }
        }
    }

    // Google's achievements screen; show_failed if it can't open, so a tap
    // is never answered by nothing.
    @UsedByGodot
    fun show_achievements() {
        val host = activity ?: return emit(SHOW_FAILED)
        host.runOnUiThread {
            if (!signedIn) return@runOnUiThread emit(SHOW_FAILED)
            PlayGames.getAchievementsClient(host).getAchievementsIntent().addOnCompleteListener { task ->
                val opened = try {
                    if (task.isSuccessful && !host.isFinishing) {
                        host.startActivityForResult(task.result, SHOW_ACHIEVEMENTS)
                        true
                    } else {
                        false
                    }
                } catch (e: ActivityNotFoundException) {
                    false
                }
                Log.i(TAG, "show achievements: $opened")
                if (!opened) emit(SHOW_FAILED)
            }
        }
    }

    // Unlocks go straight to Google and wait for its answer. Play Games'
    // queued unlock() was seen (in No Paddle) to keep one earned offline from
    // ever arriving, so an unlock that fails waits here and goes again once
    // the phone is back online (and with the next one); the game also sends
    // every earned achievement again at each sign-in. Sending one Google
    // already has does nothing.
    @UsedByGodot
    fun unlock(ids: Array<String>) {
        val all = valid(ids)
        val host = activity ?: return
        host.runOnUiThread {
            if (!signedIn) return@runOnUiThread
            if (all.isNotEmpty()) Log.i(TAG, "unlock ${all.size}: ${all.joinToString(",")}")
            for (id in all) unlockOne(host, id)
            unlockWaiting()
        }
    }

    // Shows hidden achievements on Google's screen.
    @UsedByGodot
    fun reveal(ids: Array<String>) {
        val all = valid(ids)
        val host = activity ?: return
        host.runOnUiThread {
            if (!signedIn) return@runOnUiThread
            val client = PlayGames.getAchievementsClient(host)
            for (id in all) client.reveal(id)
            if (all.isNotEmpty()) Log.i(TAG, "reveal ${all.size}: ${all.joinToString(",")}")
        }
    }

    // Reads the saved game: cloud_loaded follows.
    @UsedByGodot
    fun cloud_load() {
        val host = activity ?: return emit(CLOUD_LOADED, false, "")
        host.runOnUiThread { loadCode(host) }
    }

    // Writes [code] over the saved game if it still holds the copy whose
    // check is [expect] (or none, or this code): cloud_saved follows. [about]
    // is what Google's list of saved games shows.
    @UsedByGodot
    fun cloud_save(code: String, about: String, expect: String) {
        val host = activity ?: return emit(CLOUD_SAVED, false, false, "")
        if (code.length > MAX_CODE) return emit(CLOUD_SAVED, false, false, "")
        host.runOnUiThread { saveCode(host, code, about, expect) }
    }

    private fun signedInNow(ok: Boolean, how: String) {
        signedIn = ok
        Log.i(TAG, "sign-in ($how): $ok")
        emit(SIGNED_IN, ok)
    }

    private fun unlockOne(host: Activity, id: String) {
        if (!signedIn || id in unlocked || id in unlocking) return
        unlocking += id
        PlayGames.getAchievementsClient(host).unlockImmediate(id).addOnCompleteListener { task ->
            unlocking -= id
            if (task.isSuccessful) {
                unlocked += id
                waiting -= id
                Log.i(TAG, "unlock $id: ok")
            } else {
                waiting += id
                val e = task.exception
                Log.i(TAG, "unlock $id: failed ${(e as? ApiException)?.statusCode ?: e}")
            }
        }
    }

    private fun unlockWaiting() {
        val host = activity ?: return
        for (id in waiting.toList()) unlockOne(host, id)
    }

    // Opens the saved game, settling any conflict for the server's copy. A
    // settled conflict can be followed by another, so a few rounds at most;
    // anything that goes wrong ends in null, and nothing is written.
    private fun openSave(snapshots: SnapshotsClient, create: Boolean, then: (Snapshot?) -> Unit) {
        fun step(task: Task<SnapshotsClient.DataOrConflict<Snapshot>>, round: Int) {
            val result = try {
                if (task.isSuccessful) task.result else null
            } catch (e: Exception) {
                null
            }
            if (result == null) {
                Log.i(TAG, "open failed: ${task.exception?.javaClass?.simpleName}")
                return then(null)
            }
            if (!result.isConflict()) return then(result.getData())
            val conflict = result.getConflict()
            Log.i(TAG, "conflict, round $round")
            if (conflict == null || round >= MAX_ROUNDS) return then(null)
            val settling = try {
                snapshots.resolveConflict(conflict.getConflictId(), conflict.getSnapshot())
            } catch (e: Exception) {
                null
            }
            if (settling == null) return then(null)
            settling.addOnCompleteListener { step(it, round + 1) }
        }
        val opening = try {
            snapshots.open(SAVE_NAME, create, SnapshotsClient.RESOLUTION_POLICY_MANUAL)
        } catch (e: Exception) {
            null
        }
        if (opening == null) return then(null)
        opening.addOnCompleteListener { step(it, 0) }
    }

    private fun readCode(snapshot: Snapshot): String? = try {
        snapshot.getSnapshotContents().readFully().toString(Charsets.UTF_8)
    } catch (e: Exception) {
        null
    }

    private fun saveCode(host: Activity, code: String, about: String, expect: String) {
        if (!signedIn || busy) return emit(CLOUD_SAVED, false, false, "")
        busy = true
        val snapshots = PlayGames.getSnapshotsClient(host)
        openSave(snapshots, true) { snapshot ->
            if (snapshot == null) {
                busy = false
                return@openSave emit(CLOUD_SAVED, false, false, "")
            }
            val current = readCode(snapshot)
            val check = checkOf(current.orEmpty())
            if (current == null || (check.isNotEmpty() && check != expect && check != checkOf(code))) {
                Log.i(TAG, "save held back: ${if (current == null) "unreadable" else "cloud changed"}")
                snapshots.discardAndClose(snapshot)
                busy = false
                return@openSave if (current == null) emit(CLOUD_SAVED, false, false, "")
                else emit(CLOUD_SAVED, true, true, current)
            }
            try {
                snapshot.getSnapshotContents().writeBytes(code.toByteArray(Charsets.UTF_8))
            } catch (e: Exception) {
                snapshots.discardAndClose(snapshot)
                busy = false
                return@openSave emit(CLOUD_SAVED, false, false, "")
            }
            val change = SnapshotMetadataChange.Builder().setDescription(about.take(100)).build()
            snapshots.commitAndClose(snapshot, change).addOnCompleteListener { done ->
                busy = false
                Log.i(TAG, "save: ${done.isSuccessful} (${code.length} characters)")
                emit(CLOUD_SAVED, done.isSuccessful, false, "")
            }
        }
    }

    // The code in the cloud, "" when there is none. A list read from the
    // phone's cache (offline) can't say there's none, so that's a failure:
    // the game then never writes over a save it couldn't see.
    private fun loadCode(host: Activity) {
        if (!signedIn || busy) return emit(CLOUD_LOADED, false, "")
        busy = true
        val snapshots = PlayGames.getSnapshotsClient(host)
        snapshots.load(true).addOnCompleteListener { listed ->
            val data = if (listed.isSuccessful) listed.result else null
            val list = data?.get()
            if (data == null || list == null || data.isStale()) {
                Log.i(TAG, "load: list unavailable (stale ${data?.isStale()})")
                list?.release()
                busy = false
                return@addOnCompleteListener emit(CLOUD_LOADED, false, "")
            }
            val found = list.any { it.getUniqueName() == SAVE_NAME }
            list.release()
            Log.i(TAG, "load: found $found")
            if (!found) {
                busy = false
                return@addOnCompleteListener emit(CLOUD_LOADED, true, "")
            }
            openSave(snapshots, false) { snapshot ->
                val code = snapshot?.let { readCode(it) }
                if (snapshot != null) snapshots.discardAndClose(snapshot)
                busy = false
                Log.i(TAG, "load: read ${code != null}")
                if (code == null) emit(CLOUD_LOADED, false, "") else emit(CLOUD_LOADED, true, code)
            }
        }
    }

    // The check a code ends with, "" for none: what the game's
    // PlayGames.check_of takes too.
    private fun checkOf(code: String): String {
        val text = code.trim()
        return if (text.isEmpty()) "" else text.substringAfterLast('.')
    }

    private fun valid(ids: Array<String>) = ids.map { it.trim() }.filter { ID.matches(it) }.take(100)

    // Signals go out on Godot's render thread.
    private fun emit(name: String, vararg args: Any) {
        runOnRenderThread { emitSignal(name, *args) }
    }

    private companion object {
        const val TAG = "TinyCourierGames"
        const val SAVE_NAME = "tiny-courier-progress"
        const val SIGNED_IN = "signed_in"
        const val CLOUD_LOADED = "cloud_loaded"
        const val CLOUD_SAVED = "cloud_saved"
        const val SHOW_FAILED = "show_failed"
        const val SHOW_ACHIEVEMENTS = 9102
        const val MAX_ROUNDS = 3
        // Play Games keeps up to 3 MB; all of the game's levels make about 26 kB.
        const val MAX_CODE = 1_000_000
        // Play Games ids are letters, digits, '-' and '_'.
        val ID = Regex("""[A-Za-z0-9_-]{4,64}""")
        val BOOL: Class<*> = Boolean::class.javaObjectType
        val STRING: Class<*> = String::class.java
    }
}
