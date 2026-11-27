package com.lagradost.cloudstream3.utils

import platform.Foundation.NSDate
import platform.Foundation.NSNumber
import platform.Foundation.NSUserDefaults
import platform.Foundation.timeIntervalSince1970

/**
 * iOS implementation of the key-value store, backed by NSUserDefaults
 * (the iOS equivalent of Android SharedPreferences).
 */
@Suppress("UNCHECKED_CAST")
class UserDefaultsStore(
    private val defaults: NSUserDefaults = NSUserDefaults.standardUserDefaults,
) : KeyValueStore {

    private companion object {
        /** Registry of every key DataStore has ever written (JSON list). */
        const val KEY_REGISTRY = "cs_datastore_key_registry"
    }

    private fun readObject(key: String): Any? = defaults.objectForKey(key)

    private fun registry(): MutableSet<String> {
        val raw = defaults.stringForKey(KEY_REGISTRY) ?: "[]"
        return (parseJson<List<String>>(raw) ?: emptyList()).toMutableSet()
    }

    private fun registerKey(key: String) {
        val current = registry()
        if (current.add(key)) {
            defaults.setObject(toJson(current.toList()), KEY_REGISTRY)
        }
    }

    private fun unregisterKey(key: String) {
        val current = registry()
        if (current.remove(key)) {
            defaults.setObject(toJson(current.toList()), KEY_REGISTRY)
        }
    }

    override fun getString(key: String): String? = defaults.stringForKey(key)

    override fun putString(key: String, value: String?) {
        if (value == null) {
            defaults.removeObjectForKey(key)
            unregisterKey(key)
        } else {
            defaults.setObject(value, key)
            registerKey(key)
        }
    }

    override fun getInt(key: String): Int? = (readObject(key) as? NSNumber)?.intValue

    override fun putInt(key: String, value: Int?) {
        if (value == null) {
            defaults.removeObjectForKey(key)
            unregisterKey(key)
        } else {
            defaults.setInteger(value.toLong(), key)
            registerKey(key)
        }
    }

    override fun getLong(key: String): Long? = (readObject(key) as? NSNumber)?.longValue

    override fun putLong(key: String, value: Long?) {
        if (value == null) {
            defaults.removeObjectForKey(key)
            unregisterKey(key)
        } else {
            defaults.setInteger(value, key)
            registerKey(key)
        }
    }

    override fun getBoolean(key: String): Boolean? = (readObject(key) as? NSNumber)?.boolValue

    override fun putBoolean(key: String, value: Boolean?) {
        if (value == null) {
            defaults.removeObjectForKey(key)
            unregisterKey(key)
        } else {
            defaults.setInteger(if (value) 1L else 0L, key)
            registerKey(key)
        }
    }

    override fun getFloat(key: String): Float? = (readObject(key) as? NSNumber)?.floatValue

    override fun putFloat(key: String, value: Float?) {
        if (value == null) {
            defaults.removeObjectForKey(key)
            unregisterKey(key)
        } else {
            defaults.setFloat(value, key)
            registerKey(key)
        }
    }

    override fun allKeys(): List<String> {
        return registry().toList()
    }

    override fun remove(key: String) {
        defaults.removeObjectForKey(key)
        unregisterKey(key)
    }
}

actual fun defaultKeyValueStore(): KeyValueStore = UserDefaultsStore()

actual fun systemTimeMillis(): Long = (NSDate().timeIntervalSince1970 * 1000.0).toLong()
