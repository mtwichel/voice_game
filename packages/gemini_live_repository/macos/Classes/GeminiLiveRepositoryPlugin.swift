import Cocoa
import CoreAudio
import FlutterMacOS

/// Classifies the default macOS output device for Live uplink profiles.
public class GeminiLiveRepositoryPlugin: NSObject, FlutterPlugin {
  private static let channelName = "dev.voice_game/gemini_live_repository/audio_route"

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger
    )
    let instance = GeminiLiveRepositoryPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getDefaultOutputRoute":
      result(Self.classifyDefaultOutputRoute())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Returns `headphones`, `speakers`, or `unknown` for the Dart side.
  private static func classifyDefaultOutputRoute() -> String {
    guard let deviceId = defaultOutputDeviceId() else {
      return "unknown"
    }

    if let transport = transportType(for: deviceId) {
      switch transport {
      case kAudioDeviceTransportTypeBluetooth,
        kAudioDeviceTransportTypeBluetoothLE,
        kAudioDeviceTransportTypeAggregate:
        return deviceName(for: deviceId).lowercased().contains("headphone")
          ? "headphones" : "speakers"
      case kAudioDeviceTransportTypeBuiltIn:
        return "speakers"
      case kAudioDeviceTransportTypeUSB,
        kAudioDeviceTransportTypeHDMI,
        kAudioDeviceTransportTypeDisplayPort,
        kAudioDeviceTransportTypeThunderbolt,
        kAudioDeviceTransportTypePCI,
        kAudioDeviceTransportTypeFireWire:
        let name = deviceName(for: deviceId).lowercased()
        if name.contains("headphone") || name.contains("headset") || name.contains("earphone") {
          return "headphones"
        }
        return "speakers"
      default:
        break
      }
    }

    let name = deviceName(for: deviceId).lowercased()
    if name.contains("headphone") || name.contains("headset") || name.contains("airpods") {
      return "headphones"
    }
    return "speakers"
  }

  private static func defaultOutputDeviceId() -> AudioDeviceID? {
    var deviceId = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    let status = AudioObjectGetPropertyData(
      AudioObjectID(kAudioObjectSystemObject),
      &address,
      0,
      nil,
      &size,
      &deviceId
    )
    guard status == noErr, deviceId != kAudioObjectUnknown else {
      return nil
    }
    return deviceId
  }

  private static func transportType(for deviceId: AudioDeviceID) -> UInt32? {
    var transport = UInt32(0)
    var size = UInt32(MemoryLayout<UInt32>.size)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyTransportType,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    let status = AudioObjectGetPropertyData(deviceId, &address, 0, nil, &size, &transport)
    guard status == noErr else {
      return nil
    }
    return transport
  }

  private static func deviceName(for deviceId: AudioDeviceID) -> String {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyDeviceNameCFString,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var name: CFString = "" as CFString
    var size = UInt32(MemoryLayout<CFString>.size)
    let status = AudioObjectGetPropertyData(deviceId, &address, 0, nil, &size, &name)
    if status == noErr {
      return name as String
    }
    return ""
  }
}
