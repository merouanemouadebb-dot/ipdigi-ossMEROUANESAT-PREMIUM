package com.example.ipdigi

import android.content.Context
import android.net.Uri
import android.view.View
import android.view.ViewGroup
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class TvExoViewFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        TvExoView(context, messenger, viewId)
}

@OptIn(UnstableApi::class)
private class TvExoView(context: Context, messenger: BinaryMessenger, id: Int) : PlatformView {
    private val channel = MethodChannel(messenger, "com.example.ipdigi/tv_exo/$id")
    private val view = PlayerView(context).apply {
        useController = false
        resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
        isFocusable = false
        isFocusableInTouchMode = false
        descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
        isClickable = false
        setKeepContentOnPlayerReset(false)
    }
    private var player: ExoPlayer? = null

    init { channel.setMethodCallHandler(::handle) }

    private fun createPlayer(): ExoPlayer {
        val renderers = DefaultRenderersFactory(view.context).setEnableDecoderFallback(true)
        val data = DefaultHttpDataSource.Factory()
            .setConnectTimeoutMs(15000).setReadTimeoutMs(30000)
        val load = DefaultLoadControl.Builder()
            .setBufferDurationsMs(15000, 30000, 1200, 2500)
            .setTargetBufferBytes(48 * 1024 * 1024)
            .build()
        return ExoPlayer.Builder(view.context, renderers)
            .setMediaSourceFactory(DefaultMediaSourceFactory(data))
            .setLoadControl(load)
            .build().apply {
                setAudioAttributes(AudioAttributes.DEFAULT, true)
                view.player = this
                this@TvExoView.player = this
            }
    }

    private fun ms(v: Long): Long = if (v == C.TIME_UNSET || v < 0) 0L else v

    private fun status(): Map<String, Any?> {
        val p = player
        return mapOf(
            "position" to (p?.let { ms(it.currentPosition) } ?: 0L),
            "duration" to (p?.let { ms(it.duration) } ?: 0L),
            "playing" to (p?.isPlaying ?: false),
            "playWhenReady" to (p?.playWhenReady ?: false),
            "buffering" to (p?.playbackState == Player.STATE_BUFFERING),
            "ended" to (p?.playbackState == Player.STATE_ENDED),
            "ready" to (p?.playbackState == Player.STATE_READY),
            "seekable" to (p?.isCurrentMediaItemSeekable ?: false),
            "width" to (p?.videoSize?.width ?: 0),
            "height" to (p?.videoSize?.height ?: 0),
            "error" to p?.playerError?.errorCodeName
        )
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "open" -> {
                    val url = call.argument<String>("url") ?: throw IllegalArgumentException()
                    val uri = Uri.parse(url)
                    require(uri.scheme == "http" || uri.scheme == "https")
                    val start = call.argument<Number>("start")?.toLong()?.coerceAtLeast(0L) ?: 0L
                    val live = call.argument<Boolean>("live") ?: false
                    val play = call.argument<Boolean>("play") ?: true
                    val item = MediaItem.Builder().setUri(uri).apply {
                        val path = uri.path.orEmpty().lowercase()
                        if (path.endsWith(".m3u8")) setMimeType(MimeTypes.APPLICATION_M3U8)
                        if (path.endsWith(".mpd")) setMimeType(MimeTypes.APPLICATION_MPD)
                    }.build()
                    val p = player ?: createPlayer()
                    if (live) p.setMediaItem(item) else p.setMediaItem(item, start)
                    p.playWhenReady = play
                    p.prepare()
                    view.keepScreenOn = true
                    result.success(null)
                }
                "status" -> result.success(status())
                "toggle" -> {
                    player?.let {
                        if (it.playbackState == Player.STATE_ENDED) {
                            it.seekToDefaultPosition(); it.play()
                        } else if (it.playWhenReady) it.pause() else it.play()
                    }
                    result.success(null)
                }
                "pause" -> { player?.pause(); result.success(null) }
                "seek" -> {
                    val offset = call.argument<Number>("offset")?.toLong() ?: 0L
                    player?.let {
                        if (it.isCurrentMediaItemSeekable) {
                            val end = ms(it.duration)
                            val target = (it.currentPosition + offset).coerceAtLeast(0L)
                            it.seekTo(if (end > 0) target.coerceAtMost(end) else target)
                        }
                    }
                    result.success(null)
                }
                "close" -> { val last = status(); release(); result.success(last) }
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            // Do not return a URL, a server response body, or credentials to logs.
            result.error("TV_EXO_ERROR", "Native playback operation failed", null)
        }
    }

    private fun release() {
        view.keepScreenOn = false
        val p = player
        player = null
        view.player = null
        p?.release()
    }
    override fun getView(): View = view
    override fun dispose() { channel.setMethodCallHandler(null); release() }
}
