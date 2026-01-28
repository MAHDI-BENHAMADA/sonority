package com.mahdify.sonority

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.util.Log
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example/audio_service"
    private val TAG = "AudioExtraction"

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { 
            call, result ->
            when (call.method) {
                "extractAudio" -> {
                    try {
                        val videoPath = call.argument<String>("videoPath")
                        Log.d(TAG, "Received extraction request for: $videoPath")
                        
                        if (videoPath.isNullOrEmpty()) {
                            throw IllegalArgumentException("Video path cannot be null or empty")
                        }
                        
                        val audioPath = extractAudio(videoPath)
                        Log.d(TAG, "Successfully extracted audio to: $audioPath")
                        result.success(audioPath)
                    } catch (e: Exception) {
                        Log.e(TAG, "Audio extraction failed", e)
                        result.error(
                            "AUDIO_EXTRACTION_FAILED", 
                            e.message ?: "Unknown error during audio extraction", 
                            null
                        )
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Throws(IOException::class)
    private fun extractAudio(videoPath: String): String {
        Log.d(TAG, "Starting audio extraction from: $videoPath")
        
        // Use external cache directory for better compatibility
        val outputDir = getExternalCacheDir() ?: filesDir
        val outputFile = File(outputDir, "audio_${System.currentTimeMillis()}.wav")
        val outputPath = outputFile.absolutePath

        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var outputStream: FileOutputStream? = null

        try {
            // Verify input file exists and is readable
            val inputFile = File(videoPath)
            if (!inputFile.exists()) {
                throw IOException("Input file does not exist: $videoPath")
            }
            if (!inputFile.canRead()) {
                throw IOException("Input file is not readable: $videoPath")
            }

            // Log file details
            Log.d(TAG, "Input file size: ${inputFile.length()} bytes")
            Log.d(TAG, "Output will be saved to: $outputPath")

            extractor.setDataSource(videoPath)

            // Find the audio track
            val trackCount = extractor.trackCount
            var audioTrackIndex = -1
            var audioFormat: MediaFormat? = null

            for (i in 0 until trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME)
                if (mime?.startsWith("audio/") == true) {
                    audioTrackIndex = i
                    audioFormat = format
                    break
                }
            }

            if (audioTrackIndex == -1) {
                throw IllegalStateException("No audio track found in video file")
            }

            extractor.selectTrack(audioTrackIndex)

            // Set up decoder
            val mimeType = audioFormat!!.getString(MediaFormat.KEY_MIME)!!
            decoder = MediaCodec.createDecoderByType(mimeType)
            decoder.configure(audioFormat, null, null, 0)
            decoder.start()

            // Prepare WAV file output
            outputStream = FileOutputStream(outputFile)
            val sampleRate = audioFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            val channelCount = audioFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            val byteRate = sampleRate * channelCount * 2  // 16-bit PCM
            val wavHeader = createWavHeader(sampleRate, channelCount, byteRate)
            outputStream.write(wavHeader)

            // Decode and write audio data
            val bufferInfo = MediaCodec.BufferInfo()
            var totalSize = 0L
            var inputDone = false
            var outputDone = false

            while (!outputDone) {
                if (!inputDone) {
                    val inputBufferIndex = decoder.dequeueInputBuffer(10000)
                    if (inputBufferIndex >= 0) {
                        val inputBuffer = decoder.getInputBuffer(inputBufferIndex)!!
                        val sampleSize = extractor.readSampleData(inputBuffer, 0)
                        if (sampleSize < 0) {
                            decoder.queueInputBuffer(
                                inputBufferIndex, 
                                0, 
                                0, 
                                0, 
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputDone = true
                        } else {
                            val presentationTimeUs = extractor.sampleTime
                            decoder.queueInputBuffer(
                                inputBufferIndex, 
                                0, 
                                sampleSize, 
                                presentationTimeUs, 
                                0
                            )
                            extractor.advance()
                        }
                    }
                }

                if (!outputDone) {
                    val outputBufferIndex = decoder.dequeueOutputBuffer(bufferInfo, 10000)
                    when {
                        outputBufferIndex >= 0 -> {
                            val outputBuffer = decoder.getOutputBuffer(outputBufferIndex)!!
                            try {
                                // Create a byte array to hold the data
                                val data = ByteArray(bufferInfo.size)
                                
                                // Copy the data from the buffer
                                outputBuffer.position(bufferInfo.offset)
                                outputBuffer.get(data, 0, bufferInfo.size)
                                outputBuffer.position(bufferInfo.offset) // Reset position
                                
                                // Write the data to the output file
                                outputStream.write(data)
                                totalSize += bufferInfo.size.toLong()
                            } catch (e: Exception) {
                                Log.e(TAG, "Error writing audio data", e)
                                throw IOException("Failed to write audio data", e)
                            } finally {
                                decoder.releaseOutputBuffer(outputBufferIndex, false)
                            }

                            if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                                outputDone = true
                            }
                        }
                        outputBufferIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            // Handle format change if needed
                        }
                    }
                }
            }

            // Update WAV header with actual data size
            updateWavHeader(outputFile, totalSize)
            Log.d(TAG, "Audio extraction completed successfully. File size: $totalSize bytes")

            return outputPath

        } catch (e: Exception) {
            // Delete the output file if extraction failed
            try {
                outputFile.delete()
            } catch (e: SecurityException) {
                Log.w(TAG, "Could not delete failed output file", e)
            }
            
            Log.e(TAG, "Audio extraction failed with detailed error", e)
            throw IOException("Audio extraction failed: ${e.message}", e)
        } finally {
            extractor.release()
            decoder?.stop()
            decoder?.release()
            outputStream?.close()
        }
    }

    private fun createWavHeader(sampleRate: Int, channelCount: Int, byteRate: Int): ByteArray {
        val header = ByteArray(44)
        header.apply {
            // RIFF header
            System.arraycopy("RIFF".toByteArray(), 0, this, 0, 4)
            // File size (placeholder)
            System.arraycopy("WAVE".toByteArray(), 0, this, 8, 4)
            // Format chunk
            System.arraycopy("fmt ".toByteArray(), 0, this, 12, 4)
            // Chunk size (16 for PCM)
            ByteBuffer.wrap(this, 16, 4).order(ByteOrder.LITTLE_ENDIAN).putInt(16)
            // Audio format (1 = PCM)
            ByteBuffer.wrap(this, 20, 2).order(ByteOrder.LITTLE_ENDIAN).putShort(1)
            // Channels
            ByteBuffer.wrap(this, 22, 2).order(ByteOrder.LITTLE_ENDIAN).putShort(channelCount.toShort())
            // Sample rate
            ByteBuffer.wrap(this, 24, 4).order(ByteOrder.LITTLE_ENDIAN).putInt(sampleRate)
            // Byte rate
            ByteBuffer.wrap(this, 28, 4).order(ByteOrder.LITTLE_ENDIAN).putInt(byteRate)
            // Block align
            ByteBuffer.wrap(this, 32, 2).order(ByteOrder.LITTLE_ENDIAN).putShort((2 * channelCount).toShort())
            // Bits per sample (16-bit)
            ByteBuffer.wrap(this, 34, 2).order(ByteOrder.LITTLE_ENDIAN).putShort(16)
            // Data chunk header
            System.arraycopy("data".toByteArray(), 0, this, 36, 4)
            // Data size (placeholder)
        }
        return header
    }

    @Throws(IOException::class)
    private fun updateWavHeader(file: File, dataSize: Long) {
        val sizes = ByteArray(8)
        val totalSize = dataSize + 36  // RIFF size = data + header - 8
        
        ByteBuffer.wrap(sizes, 0, 4).order(ByteOrder.LITTLE_ENDIAN).putInt(totalSize.toInt())
        ByteBuffer.wrap(sizes, 4, 4).order(ByteOrder.LITTLE_ENDIAN).putInt(dataSize.toInt())

        java.io.RandomAccessFile(file, "rw").use { raf ->
            raf.seek(4)  // Update RIFF size
            raf.write(sizes, 0, 4)
            raf.seek(40) // Update data size
            raf.write(sizes, 4, 4)
        }
    }
}