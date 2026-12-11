package com.example.symphonium_clone

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.SystemClock
import android.provider.MediaStore
import java.nio.ByteBuffer
import kotlin.math.roundToInt

internal class AudioFingerprint(private val context: Context) {
    companion object {
        private const val SAMPLE_SECONDS = 120
        private const val DECODE_TIMEOUT_MS = 15_000L
        private const val CODEC_WAIT_US = 10_000L

        private val nativeLoaded by lazy {
            runCatching { System.loadLibrary("aura_fingerprint") }.isSuccess
        }
    }

    fun identify(uri: Uri): Map<String, Any> {
        require(uri.scheme == "file" ||
            (uri.scheme == "content" && uri.authority == MediaStore.AUTHORITY))
        check(nativeLoaded)
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(context, uri, null)
            val trackIndex = (0 until extractor.trackCount).first { index ->
                extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME)
                    ?.startsWith("audio/") == true
            }
            val format = extractor.getTrackFormat(trackIndex)
            val mime = checkNotNull(format.getString(MediaFormat.KEY_MIME))
            val durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) {
                format.getLong(MediaFormat.KEY_DURATION)
            } else {
                0L
            }
            val durationSeconds = if (durationUs > 0) {
                (durationUs / 1_000_000.0).roundToInt()
            } else {
                readDurationSeconds(uri)
            }
            check(durationSeconds > 0)
            extractor.selectTrack(trackIndex)
            val decoder = MediaCodec.createDecoderByType(mime)
            try {
                decoder.configure(format, null, null, 0)
                decoder.start()
                val fingerprint = fingerprint(extractor, decoder)
                return mapOf("fingerprint" to fingerprint, "duration" to durationSeconds)
            } finally {
                decoder.release()
            }
        } finally {
            extractor.release()
        }
    }

    private fun readDurationSeconds(uri: Uri): Int {
        val metadata = MediaMetadataRetriever()
        try {
            metadata.setDataSource(context, uri)
            val duration = metadata.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: return 0
            return (duration / 1000.0).roundToInt()
        } finally {
            metadata.release()
        }
    }

    private fun submitInput(extractor: MediaExtractor, decoder: MediaCodec): Boolean {
        val index = decoder.dequeueInputBuffer(CODEC_WAIT_US)
        if (index < 0) return false
        val buffer = checkNotNull(decoder.getInputBuffer(index))
        val size = extractor.readSampleData(buffer, 0)
        if (size < 0) {
            decoder.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            return true
        }
        decoder.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
        extractor.advance()
        return false
    }

    private fun fingerprint(extractor: MediaExtractor, decoder: MediaCodec): String {
        val info = MediaCodec.BufferInfo()
        val deadline = SystemClock.elapsedRealtime() + DECODE_TIMEOUT_MS
        var handle = 0L
        var channels = 0
        var remainingSamples = 0
        var inputEnded = false
        try {
            while (SystemClock.elapsedRealtime() < deadline) {
                if (!inputEnded) inputEnded = submitInput(extractor, decoder)
                val index = decoder.dequeueOutputBuffer(info, CODEC_WAIT_US)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED && handle != 0L) {
                    error("Audio format changed during decode")
                }
                if (index < 0) continue
                try {
                    if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                        if (handle == 0L) {
                            val output = decoder.getOutputFormat(index)
                            check(!output.containsKey(MediaFormat.KEY_PCM_ENCODING) ||
                                output.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_16BIT)
                            val rate = output.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                            channels = output.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                            check(rate in 1000..384000 && channels in 1..2)
                            handle = nativeStart(rate, channels)
                            check(handle != 0L)
                            remainingSamples = rate * channels * SAMPLE_SECONDS
                        }
                        val samples = minOf(info.size / 2, remainingSamples)
                        val frameSamples = samples - samples % channels
                        if (frameSamples > 0) {
                            val buffer = checkNotNull(decoder.getOutputBuffer(index))
                            check(nativeFeed(handle, buffer, info.offset, frameSamples))
                            remainingSamples -= frameSamples
                        }
                    }
                    if ((handle != 0L && remainingSamples == 0) ||
                        info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                        return checkNotNull(if (handle != 0L) nativeFinish(handle) else null)
                    }
                } finally {
                    decoder.releaseOutputBuffer(index, false)
                }
            }
            error("Audio decoding took too long")
        } finally {
            if (handle != 0L) nativeFree(handle)
        }
    }

    private external fun nativeStart(sampleRate: Int, channels: Int): Long
    private external fun nativeFeed(handle: Long, buffer: ByteBuffer, offset: Int, samples: Int): Boolean
    private external fun nativeFinish(handle: Long): String?
    private external fun nativeFree(handle: Long)
}
