package com.totalmote.app

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Presents the phone to a TV as a Bluetooth keyboard.
 *
 * Apps like Netflix draw their own on-screen keyboard and ignore text sent
 * over Samsung's remote protocol, but they cannot tell a Bluetooth keyboard
 * from a USB one plugged into the TV, so this is the only way to type into
 * their search boxes.
 *
 * Deliberately thin: it registers the HID profile, connects, and pushes
 * report bytes. Deciding which bytes a string needs happens in Dart
 * (lib/services/hid_keycodes.dart) where it is unit tested — this layer
 * cannot be tested without a phone and a TV.
 */
class HidKeyboard(private val activity: Activity) {

    companion object {
        private const val METHOD_CHANNEL = "com.totalmote.app/hid_keyboard"
        private const val EVENT_CHANNEL = "com.totalmote.app/hid_keyboard_events"

        /** Minimum API for BluetoothHidDevice. */
        private const val MIN_API = Build.VERSION_CODES.P

        private const val PERMISSION_REQUEST = 4711

        /** Report id declared in the descriptor below. */
        private const val REPORT_ID = 1

        /**
         * A standard boot-protocol keyboard: one byte of modifiers, one
         * reserved byte, then six key slots. Every operating system and TV
         * knows this shape, which is the point — nothing here is specific to
         * Samsung.
         */
        private val REPORT_DESCRIPTOR = byteArrayOf(
            0x05.toByte(), 0x01.toByte(), // Usage page (generic desktop)
            0x09.toByte(), 0x06.toByte(), // Usage (keyboard)
            0xA1.toByte(), 0x01.toByte(), // Collection (application)
            0x85.toByte(), REPORT_ID.toByte(), //   Report id
            0x05.toByte(), 0x07.toByte(), //   Usage page (key codes)
            0x19.toByte(), 0xE0.toByte(), //   Usage minimum (left control)
            0x29.toByte(), 0xE7.toByte(), //   Usage maximum (right GUI)
            0x15.toByte(), 0x00.toByte(), //   Logical minimum (0)
            0x25.toByte(), 0x01.toByte(), //   Logical maximum (1)
            0x75.toByte(), 0x01.toByte(), //   Report size (1 bit)
            0x95.toByte(), 0x08.toByte(), //   Report count (8) -> modifier byte
            0x81.toByte(), 0x02.toByte(), //   Input (data, variable, absolute)
            0x95.toByte(), 0x01.toByte(), //   Report count (1)
            0x75.toByte(), 0x08.toByte(), //   Report size (8 bits)
            0x81.toByte(), 0x01.toByte(), //   Input (constant) -> reserved byte
            0x95.toByte(), 0x06.toByte(), //   Report count (6 keys)
            0x75.toByte(), 0x08.toByte(), //   Report size (8 bits)
            0x15.toByte(), 0x00.toByte(), //   Logical minimum (0)
            0x25.toByte(), 0x65.toByte(), //   Logical maximum (101)
            0x05.toByte(), 0x07.toByte(), //   Usage page (key codes)
            0x19.toByte(), 0x00.toByte(), //   Usage minimum (0)
            0x29.toByte(), 0x65.toByte(), //   Usage maximum (101)
            0x81.toByte(), 0x00.toByte(), //   Input (data, array)
            0xC0.toByte()                 // End collection
        )

        /** All keys up. Sent after every press so the key does not repeat. */
        private val RELEASE = ByteArray(8)
    }

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var events: EventChannel.EventSink? = null

    private val main = Handler(Looper.getMainLooper())
    private val sender = Executors.newSingleThreadExecutor()

    private var proxy: BluetoothHidDevice? = null
    private var target: BluetoothDevice? = null
    private var registered = false

    fun attach(messenger: BinaryMessenger) {
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL).apply {
            setMethodCallHandler(::onMethodCall)
        }
        eventChannel = EventChannel(messenger, EVENT_CHANNEL).apply {
            setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
                    events = sink
                }

                override fun onCancel(arguments: Any?) {
                    events = null
                }
            })
        }
    }

    fun detach() {
        unregister()
        methodChannel?.setMethodCallHandler(null)
        eventChannel?.setStreamHandler(null)
        methodChannel = null
        eventChannel = null
        sender.shutdown()
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(isSupported())
            "hasPermission" -> result.success(hasPermission())
            "requestPermission" -> {
                requestPermission()
                result.success(null)
            }
            "pairedDevices" -> pairedDevices(result)
            "register" -> register(result)
            "connect" -> connect(call.argument<String>("address"), result)
            "sendKeys" -> sendKeys(call.argument<List<List<Int>>>("keys"), result)
            "disconnect" -> {
                unregister()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun isSupported(): Boolean {
        if (Build.VERSION.SDK_INT < MIN_API) return false
        val manager = activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return manager?.adapter != null
    }

    /**
     * Android 12 moved Bluetooth off the location permission onto
     * BLUETOOTH_CONNECT, which must be granted at runtime. Older versions
     * grant the old permissions at install time.
     */
    private fun hasPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.BLUETOOTH_CONNECT,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
            PERMISSION_REQUEST,
        )
    }

    private fun adapter(): BluetoothAdapter? =
        (activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    @SuppressLint("MissingPermission")
    private fun pairedDevices(result: MethodChannel.Result) {
        if (!hasPermission()) {
            result.error("no_permission", "Bluetooth permission not granted", null)
            return
        }
        val devices = adapter()?.bondedDevices.orEmpty().map {
            mapOf("name" to (it.name ?: it.address), "address" to it.address)
        }
        result.success(devices)
    }

    @SuppressLint("MissingPermission")
    private fun register(result: MethodChannel.Result) {
        if (!isSupported()) {
            result.error("unsupported", "This device cannot act as a Bluetooth keyboard", null)
            return
        }
        if (!hasPermission()) {
            result.error("no_permission", "Bluetooth permission not granted", null)
            return
        }
        if (registered) {
            result.success(true)
            return
        }

        val adapter = adapter()
        if (adapter == null) {
            result.error("no_adapter", "No Bluetooth adapter", null)
            return
        }

        var answered = false
        val listener = object : BluetoothProfile.ServiceListener {
            override fun onServiceConnected(profile: Int, service: BluetoothProfile) {
                if (profile != BluetoothProfile.HID_DEVICE) return
                val hid = service as BluetoothHidDevice
                proxy = hid

                val sdp = BluetoothHidDeviceAppSdpSettings(
                    "TotalMote",
                    "Phone as TV keyboard",
                    "TotalMote",
                    BluetoothHidDevice.SUBCLASS1_KEYBOARD,
                    REPORT_DESCRIPTOR,
                )

                hid.registerApp(sdp, null, null, sender, callback)
                if (!answered) {
                    answered = true
                    main.post { result.success(true) }
                }
            }

            override fun onServiceDisconnected(profile: Int) {
                if (profile != BluetoothProfile.HID_DEVICE) return
                proxy = null
                registered = false
                emit("unregistered", null)
            }
        }

        if (!adapter.getProfileProxy(activity, listener, BluetoothProfile.HID_DEVICE)) {
            result.error("no_profile", "The HID device profile is unavailable", null)
        }
    }

    private val callback = object : BluetoothHidDevice.Callback() {
        override fun onAppStatusChanged(pluggedDevice: BluetoothDevice?, isRegistered: Boolean) {
            registered = isRegistered
            emit(if (isRegistered) "registered" else "unregistered", null)
        }

        @SuppressLint("MissingPermission")
        override fun onConnectionStateChanged(device: BluetoothDevice?, state: Int) {
            target = if (state == BluetoothProfile.STATE_CONNECTED) device else null
            val name = runCatching { device?.name }.getOrNull() ?: device?.address
            emit(
                when (state) {
                    BluetoothProfile.STATE_CONNECTED -> "connected"
                    BluetoothProfile.STATE_CONNECTING -> "connecting"
                    BluetoothProfile.STATE_DISCONNECTING -> "disconnecting"
                    else -> "disconnected"
                },
                name,
            )
        }
    }

    @SuppressLint("MissingPermission")
    private fun connect(address: String?, result: MethodChannel.Result) {
        val hid = proxy
        if (hid == null || !registered) {
            result.error("not_registered", "Register as a keyboard first", null)
            return
        }
        val device = adapter()?.bondedDevices.orEmpty().firstOrNull { it.address == address }
        if (device == null) {
            result.error("not_paired", "Pair the TV in Android settings first", null)
            return
        }
        result.success(hid.connect(device))
    }

    /**
     * Each entry is [modifiers, usage]. A key is pressed and released before
     * the next one, which is what a real typist's keyboard looks like and
     * avoids the TV treating a held key as a repeat.
     */
    @SuppressLint("MissingPermission")
    private fun sendKeys(keys: List<List<Int>>?, result: MethodChannel.Result) {
        val hid = proxy
        val device = target
        if (hid == null || device == null) {
            result.error("not_connected", "No TV is connected as a keyboard", null)
            return
        }
        if (keys.isNullOrEmpty()) {
            result.success(0)
            return
        }

        sender.execute {
            var sent = 0
            for (key in keys) {
                if (key.size < 2) continue
                val report = ByteArray(8)
                report[0] = key[0].toByte() // modifiers
                report[2] = key[1].toByte() // first key slot
                if (!hid.sendReport(device, REPORT_ID, report)) break
                if (!hid.sendReport(device, REPORT_ID, RELEASE)) break
                sent++
                // TVs drop keys that arrive faster than a human could type.
                Thread.sleep(30)
            }
            main.post { result.success(sent) }
        }
    }

    @SuppressLint("MissingPermission")
    private fun unregister() {
        val hid = proxy ?: return
        runCatching {
            target?.let { hid.disconnect(it) }
            hid.unregisterApp()
            adapter()?.closeProfileProxy(BluetoothProfile.HID_DEVICE, hid)
        }
        proxy = null
        target = null
        registered = false
    }

    private fun emit(state: String, deviceName: String?) {
        main.post {
            events?.success(mapOf("state" to state, "device" to deviceName))
        }
    }
}
