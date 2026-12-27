package com.jumia.jumia

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.TrafficStats
import android.os.Build
import android.os.Process
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val AUDIO_ROUTE_CHANNEL = "live_assistant/audio_route"
        private const val NETWORK_STATS_CHANNEL = "live_assistant/network_stats"
    }

    private var focusRequest: AudioFocusRequest? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            messenger,
            AUDIO_ROUTE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "configureVoiceRoute" -> {
                    val preferSpeaker = call.argument<Boolean>("preferSpeaker") ?: true
                    val preferBluetooth = call.argument<Boolean>("preferBluetooth") ?: true
                    val requestFocus = call.argument<Boolean>("requestFocus") ?: true
                    configureVoiceRoute(preferSpeaker, preferBluetooth, requestFocus)
                    result.success(null)
                }

                "clearVoiceRoute" -> {
                    clearVoiceRoute()
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }

        MethodChannel(
            messenger,
            NETWORK_STATS_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getUidByteCounters" -> {
                    val uid = Process.myUid()
                    val rxBytes = TrafficStats.getUidRxBytes(uid)
                    val txBytes = TrafficStats.getUidTxBytes(uid)
                    val unsupported = TrafficStats.UNSUPPORTED.toLong()
                    val supported = rxBytes != unsupported && txBytes != unsupported &&
                        rxBytes >= 0L && txBytes >= 0L
                    result.success(
                        mapOf(
                            "uid" to uid,
                            "rxBytes" to if (supported) rxBytes else -1L,
                            "txBytes" to if (supported) txBytes else -1L,
                            "supported" to supported,
                            "source" to "TrafficStats.UID",
                        ),
                    )
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun configureVoiceRoute(
        preferSpeaker: Boolean,
        preferBluetooth: Boolean,
        requestFocus: Boolean,
    ) {
        val audioManager =
            applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager

        if (audioManager.mode != AudioManager.MODE_IN_COMMUNICATION) {
            audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
        }
        if (requestFocus) {
            requestVoiceFocus(audioManager)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val devices = audioManager.availableCommunicationDevices
            val externalHeadset = if (preferBluetooth) {
                devices.firstOrNull { isExternalCommunicationDevice(it.type) }
            } else {
                null
            }
            val targetDevice = externalHeadset ?: devices.firstOrNull { device ->
                if (preferSpeaker) {
                    device.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                } else {
                    device.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
                }
            }
            if (targetDevice != null &&
                audioManager.communicationDevice?.id != targetDevice.id
            ) {
                audioManager.setCommunicationDevice(targetDevice)
            }
        } else {
            val hasExternalHeadset = preferBluetooth && hasLegacyExternalHeadset(audioManager)
            val shouldUseSpeaker = preferSpeaker && !hasExternalHeadset
            @Suppress("DEPRECATION")
            if (audioManager.isSpeakerphoneOn != shouldUseSpeaker) {
                audioManager.isSpeakerphoneOn = shouldUseSpeaker
            }
        }
    }

    private fun clearVoiceRoute() {
        val audioManager =
            applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            audioManager.clearCommunicationDevice()
        } else {
            @Suppress("DEPRECATION")
            audioManager.isSpeakerphoneOn = false
        }
        if (audioManager.mode != AudioManager.MODE_NORMAL) {
            audioManager.mode = AudioManager.MODE_NORMAL
        }
        abandonVoiceFocus(audioManager)
    }

    private fun isExternalCommunicationDevice(type: Int): Boolean {
        if (type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
            type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
            type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
            type == AudioDeviceInfo.TYPE_USB_HEADSET ||
            type == AudioDeviceInfo.TYPE_HEARING_AID
        ) {
            return true
        }
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            (type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                type == AudioDeviceInfo.TYPE_BLE_SPEAKER)
    }

    private fun hasLegacyExternalHeadset(audioManager: AudioManager): Boolean {
        val outputs = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        return outputs.any { device ->
            device.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                device.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                device.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                device.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                device.type == AudioDeviceInfo.TYPE_USB_HEADSET
        }
    }

    private fun requestVoiceFocus(audioManager: AudioManager) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (focusRequest == null) {
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(attrs)
                    .setAcceptsDelayedFocusGain(true)
                    .build()
                focusRequest = req
                audioManager.requestAudioFocus(req)
            }
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                null,
                AudioManager.STREAM_VOICE_CALL,
                AudioManager.AUDIOFOCUS_GAIN,
            )
        }
    }

    private fun abandonVoiceFocus(audioManager: AudioManager) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(null)
        }
    }
}
