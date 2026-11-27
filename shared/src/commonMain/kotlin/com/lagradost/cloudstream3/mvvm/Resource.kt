package com.lagradost.cloudstream3.mvvm

import com.lagradost.cloudstream3.utils.logError

/**
 * Result wrapper ported from the Android app mvvm/ArchComponentExt.kt.
 */
sealed class Resource<out T> {
    data class Success<T>(val value: T) : Resource<T>()
    data class Failure(val isNetworkError: Boolean, val errorString: String) : Resource<Nothing>()
    data class Loading(val url: String? = null) : Resource<Nothing>()

    companion object {
        fun <T> success(value: T): Resource<T> = Success(value)
        fun <T> failure(isNetworkError: Boolean = false, errorString: String): Resource<T> =
            Failure(isNetworkError, errorString)
    }
}

inline fun <T> Resource<T>.ifSuccess(block: (T) -> Unit, noinline errorBlock: ((String) -> Unit)? = null): Resource<T> {
    when (this) {
        is Resource.Success -> block(value)
        is Resource.Failure -> errorBlock?.invoke(errorString)
        else -> {}
    }
    return this
}

fun <T> Resource<T>.isSuccess(): Boolean = this is Resource.Success

/**
 * Wraps a suspend call into a Resource, catching network and parsing errors.
 */
suspend fun <T> safeApiCall(call: suspend () -> T): Resource<T> {
    return try {
        Resource.Success(call())
    } catch (t: Throwable) {
        logError(t)
        Resource.Failure(
            isNetworkError = isNetworkException(t),
            errorString = t.message ?: t::class.simpleName ?: "Unknown error",
        )
    }
}

fun isNetworkException(t: Throwable): Boolean {
    return t is io.ktor.client.plugins.HttpRequestTimeoutException ||
        t is io.ktor.client.network.sockets.ConnectTimeoutException ||
        t is io.ktor.client.network.sockets.SocketTimeoutException ||
        t is io.ktor.utils.io.errors.IOException ||
        t::class.simpleName?.contains("Timeout", ignoreCase = true) == true
}
