package com.lagradost.cloudstream3

/**
 * Home page models ported from the CloudStream Android app MainAPI.kt.
 */
data class MainPageData(
    val name: String,
    val data: String,
    val horizontalImages: Boolean = false,
)

data class MainPageRequest(
    val name: String,
    val data: String,
    val horizontalImages: Boolean,
)

data class HomePageList(
    val name: String,
    var list: List<SearchResponse>,
    val isHorizontalImages: Boolean = false,
    val apiName: String? = null,
)

data class HomePageResponse(
    val items: List<HomePageList>,
    val hasNext: Boolean = false,
)

data class SearchResponseList(
    val items: List<SearchResponse>,
    val hasNext: Boolean = false,
)

/** Provider status constants used by the UI. */
object ProviderStatus {
    const val PROVIDER_STATUS_KEY = "provider_status_key"
    const val DOWN = 0
    const val OK = 1
    const val SLOW = 2
    const val BETA_ONLY = 3
}

@kotlinx.serialization.Serializable
data class ProvidersInfoJson(
    val name: String,
    val url: String,
    val credentials: String? = null,
    val status: Int? = null,
)

@kotlinx.serialization.Serializable
data class SettingsJson(
    val enableAdult: Boolean = false,
)
