package com.lagradost.cloudstream3.utils

/**
 * JSON-based persistent key-value storage.
 *
 * Ported from the Android app utils/DataStore.kt. On Android values are kept
 * as JSON strings in SharedPreferences ("rebuild_preference"); on iOS the
 * same JSON strings live in NSUserDefaults, keeping the on-disk behaviour
 * equivalent.
 */
object DataStore {
    val store: KeyValueStore = defaultKeyValueStore()

    fun <T> setKey(path: String, value: T) {
        try {
            if (value == null) {
                store.remove(path)
                return
            }
            val json = toJson(value)
            if (json != null) {
                store.putString(path, json)
            }
        } catch (t: Throwable) {
            logError(t)
        }
    }

    inline fun <reified T : Any> getKey(path: String, defVal: T?): T? {
        return try {
            val text = store.getString(path) ?: return defVal
            parseJson<T>(text) ?: defVal
        } catch (t: Throwable) {
            logError(t)
            defVal
        }
    }

    fun removeKey(path: String) {
        store.remove(path)
    }

    fun containsKey(path: String): Boolean {
        return store.getString(path) != null
    }

    /** Lists keys under a folder ("folder/key" naming, like the Android app). */
    fun getKeys(folder: String): List<String> {
        return store.allKeys()
            .filter { it.startsWith("$folder/") }
            .map { it.removePrefix("$folder/") }
    }

    fun removeKeys(folder: String): Int {
        val keys = store.allKeys().filter { it.startsWith("$folder/") }
        keys.forEach { store.remove(it) }
        return keys.size
    }

    fun editor(batch: KeyValueStore.() -> Unit) {
        try {
            batch(store)
        } catch (t: Throwable) {
            logError(t)
        }
    }
}
