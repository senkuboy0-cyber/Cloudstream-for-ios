package com.lagradost.cloudstream3.utils

/**
 * Key-value storage abstraction.
 *
 * On iOS this is backed by NSUserDefaults (see iosMain Platform.ios.kt).
 * Values are stored as JSON strings by [com.lagradost.cloudstream3.utils.DataStore],
 * exactly like the SharedPreferences-based DataStore of the Android app.
 */
interface KeyValueStore {
    fun getString(key: String): String?
    fun putString(key: String, value: String?)

    fun getInt(key: String): Int?
    fun putInt(key: String, value: Int?)

    fun getLong(key: String): Long?
    fun putLong(key: String, value: Long?)

    fun getBoolean(key: String): Boolean?
    fun putBoolean(key: String, value: Boolean?)

    fun getFloat(key: String): Float?
    fun putFloat(key: String, value: Float?)

    /** All keys currently stored (top level). */
    fun allKeys(): List<String>

    fun remove(key: String)
}

/** Returns the platform default key-value store (NSUserDefaults on iOS). */
expect fun defaultKeyValueStore(): KeyValueStore
