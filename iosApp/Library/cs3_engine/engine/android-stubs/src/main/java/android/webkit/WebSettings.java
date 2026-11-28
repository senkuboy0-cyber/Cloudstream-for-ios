package android.webkit;

/** A web view's settings, kept for when pages come (part 5). */
public class WebSettings {
    /** Android's mixed-content constants (android.webkit.WebSettings). */
    public static final int MIXED_CONTENT_NEVER_ALLOW = 0;
    public static final int MIXED_CONTENT_ALWAYS_ALLOW = 1;
    public static final int MIXED_CONTENT_COMPATIBILITY_MODE = 2;
    /** Cache mode constants. */
    public static final int LOAD_DEFAULT = -1;
    public static final int LOAD_CACHE_ELSE_NETWORK = 1;
    public static final int LOAD_NO_CACHE = 2;
    public static final int LOAD_CACHE_ONLY = 3;

    private boolean javaScriptEnabled;
    private boolean domStorageEnabled;
    private boolean allowFileAccess;
    private boolean loadsImagesAutomatically = true;
    private boolean blockNetworkImage;
    private boolean blockNetworkLoads;
    private boolean allowContentAccess = true;
    private boolean supportZoom = true;
    private boolean builtInZoomControls;
    private boolean displayZoomControls = true;
    private boolean supportMultipleWindows;
    private boolean javaScriptCanOpenWindowsAutomatically;
    private boolean mediaPlaybackRequiresUserGesture = true;
    private boolean saveFormData = true;
    private boolean loadWithOverviewMode = true;
    private boolean useWideViewPort;
    private int mixedContentMode = MIXED_CONTENT_NEVER_ALLOW;
    private int cacheMode = LOAD_DEFAULT;
    private int textZoom = 100;
    private String userAgent;

    public synchronized void setJavaScriptEnabled(boolean flag) { javaScriptEnabled = flag; }
    public synchronized boolean getJavaScriptEnabled() { return javaScriptEnabled; }
    public synchronized void setDomStorageEnabled(boolean flag) { domStorageEnabled = flag; }
    public synchronized boolean getDomStorageEnabled() { return domStorageEnabled; }
    /** Off by default, as Android's since API 30: a page of the extension's own files is served only with it on (Phase 7c's §6). */
    public synchronized void setAllowFileAccess(boolean allow) { allowFileAccess = allow; }
    public synchronized boolean getAllowFileAccess() { return allowFileAccess; }
    public synchronized void setLoadsImagesAutomatically(boolean flag) { loadsImagesAutomatically = flag; }
    public synchronized boolean getLoadsImagesAutomatically() { return loadsImagesAutomatically; }
    public synchronized void setBlockNetworkImage(boolean flag) { blockNetworkImage = flag; }
    public synchronized boolean getBlockNetworkImage() { return blockNetworkImage; }
    public synchronized void setBlockNetworkLoads(boolean flag) { blockNetworkLoads = flag; }
    public synchronized boolean getBlockNetworkLoads() { return blockNetworkLoads; }
    public synchronized void setAllowContentAccess(boolean allow) { allowContentAccess = allow; }
    public synchronized boolean getAllowContentAccess() { return allowContentAccess; }
    public synchronized void setSupportZoom(boolean support) { supportZoom = support; }
    public synchronized boolean supportZoom() { return supportZoom; }
    public synchronized void setBuiltInZoomControls(boolean support) { builtInZoomControls = support; }
    public synchronized boolean getBuiltInZoomControls() { return builtInZoomControls; }
    public synchronized void setDisplayZoomControls(boolean display) { displayZoomControls = display; }
    public synchronized boolean getDisplayZoomControls() { return displayZoomControls; }
    public synchronized void setSupportMultipleWindows(boolean support) { supportMultipleWindows = support; }
    public synchronized boolean supportMultipleWindows() { return supportMultipleWindows; }
    public synchronized void setJavaScriptCanOpenWindowsAutomatically(boolean flag) { javaScriptCanOpenWindowsAutomatically = flag; }
    public synchronized boolean getJavaScriptCanOpenWindowsAutomatically() { return javaScriptCanOpenWindowsAutomatically; }
    public synchronized void setMediaPlaybackRequiresUserGesture(boolean require) { mediaPlaybackRequiresUserGesture = require; }
    public synchronized boolean getMediaPlaybackRequiresUserGesture() { return mediaPlaybackRequiresUserGesture; }
    public synchronized void setSaveFormData(boolean save) { saveFormData = save; }
    public synchronized boolean getSaveFormData() { return saveFormData; }
    public synchronized void setLoadWithOverviewMode(boolean overview) { loadWithOverviewMode = overview; }
    public synchronized boolean getLoadWithOverviewMode() { return loadWithOverviewMode; }
    public synchronized void setUseWideViewPort(boolean use) { useWideViewPort = use; }
    public synchronized boolean getUseWideViewPort() { return useWideViewPort; }
    public synchronized void setMixedContentMode(int mode) { mixedContentMode = mode; }
    public synchronized int getMixedContentMode() { return mixedContentMode; }
    public synchronized void setCacheMode(int mode) { cacheMode = mode; }
    public synchronized int getCacheMode() { return cacheMode; }
    public synchronized void setTextZoom(int zoom) { textZoom = zoom; }
    public synchronized int getTextZoom() { return textZoom; }
    public synchronized void setUserAgentString(String ua) { userAgent = ua; }

    /**
     * Android never hands a plugin a null user agent; extensions trim it
     * (replace("; wv)", ")")), which throws when it is null. Until one is
     * set, answer the Chrome mobile UA Android WebView ships with.
     */
    public synchronized String getUserAgentString() {
        if (userAgent != null) return userAgent;
        return "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";
    }
}
