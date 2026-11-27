package com.lagradost.cloudstream3.settings

import com.lagradost.cloudstream3.utils.DataStore
import com.lagradost.cloudstream3.utils.DataStoreHelper
import com.lagradost.cloudstream3.utils.KeyValueStore

/**
 * App settings — port of the Android app settings system
 * (shared DevicePreferenceStore + settings fragments), using the exact
 * legacy preference key strings where available.
 */
class AppSettings(
    private val store: KeyValueStore = DataStore.store,
) {
    private fun str(key: String, def: String): String = store.getString(key) ?: def
    private fun putStr(key: String, value: String) = store.putString(key, value)
    private fun int(key: String, def: Int): Int = store.getInt(key) ?: def
    private fun putInt(key: String, value: Int) = store.putInt(key, value)
    private fun bool(key: String, def: Boolean): Boolean = store.getBoolean(key) ?: def
    private fun putBool(key: String, value: Boolean) = store.putBoolean(key, value)

    // ---------------- UI / General ----------------

    /** Theme key: Dark, Black, Amoled, AmoledLight, Light, Dracula, Lavender, SilentBlue */
    var appTheme: String
        get() = str("app_theme_key", "Dark")
        set(value) = putStr("app_theme_key", value)

    /** Index into the CloudStream primary color palette (see Theme.kt on iOS). */
    var primaryColorIndex: Int
        get() = int("primary_color_key", 0)
        set(value) = putInt("primary_color_key", value)

    /** DNS provider: 0 = none, 1 = Google, 2 = Cloudflare, 4 = AdGuard, 6 = Quad9, 7 = DNS.sb */
    var dns: Int
        get() = int("dns_key", 0)
        set(value) = putInt("dns_key", value)

    /** Preferred media: 0 = All, 1 = Movies, 2 = TV Series */
    var preferredMedia: Int
        get() = int("preferred_media_key", 0)
        set(value) = putInt("preferred_media_key", value)

    var appLanguage: String
        get() = str("app_language_key", "en")
        set(value) = putStr("app_language_key", value)

    var showFillers: Boolean
        get() = bool("show_fillers_key", false)
        set(value) = putBool("show_fillers_key", value)

    // ---------------- Player ----------------

    var defaultPlaybackSpeed: Float
        get() = store.getFloat("playback_speed_key") ?: 1.0f
        set(value) = store.putFloat("playback_speed_key", value)

    var autoPlayNext: Boolean
        get() = bool("autoplay_next_key", true)
        set(value) = putBool("autoplay_next_key", value)

    /** Double-tap seek duration in seconds. */
    var seekTimeSeconds: Int
        get() = int("seek_time_key", 10)
        set(value) = putInt("seek_time_key", value)

    /** 0 = auto, otherwise maximum quality value (144..2160). */
    var maxVideoQuality: Int
        get() = int("max_quality_key", 0)
        set(value) = putInt("max_quality_key", value)

    var subtitleTextSize: Int
        get() = int("subtitle_text_size_key", 18)
        set(value) = putInt("subtitle_text_size_key", value)

    var subtitleColor: String
        get() = str("subtitle_color_key", "#FFFFFF")
        set(value) = putStr("subtitle_color_key", value)

    var subtitleBackgroundColor: String
        get() = str("subtitle_bg_color_key", "#000000")
        set(value) = putStr("subtitle_bg_color_key", value)

    // ---------------- Providers ----------------

    fun isProviderEnabled(name: String): Boolean =
        bool("provider_enabled_$name", true)

    fun setProviderEnabled(name: String, enabled: Boolean) =
        putBool("provider_enabled_$name", enabled)

    /** Providers sorted/pinned by the user. */
    fun providerOrder(): List<String> =
        DataStore.getKey("provider_order_key", listOf<String>()) ?: emptyList()

    fun setProviderOrder(order: List<String>) {
        DataStore.setKey("provider_order_key", order)
    }

    // ---------------- Updates ----------------

    var lastCheckedForUpdates: Long
        get() = store.getLong("last_checked_for_updates_key") ?: 0L
        set(value) = store.putLong("last_checked_for_updates_key", value)

    var autoUpdateCheck: Boolean
        get() = bool("auto_update_key", true)
        set(value) = putBool("auto_update_key", value)

    /** True on first launch (setup wizard equivalent). */
    var isFirstRun: Boolean
        get() = bool("is_first_run_key", true)
        set(value) = putBool("is_first_run_key", value)

    companion object {
        fun default(): AppSettings = AppSettings()
    }
}
