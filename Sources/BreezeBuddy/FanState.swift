import AppKit
import Combine
import Foundation
import ServiceManagement

enum WindMode: String, CaseIterable, Identifiable {
    case steady
    case natural
    case sleep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .steady: return "常风"
        case .natural: return "自然"
        case .sleep: return "睡眠"
        }
    }

    var symbol: String {
        switch self {
        case .steady: return "wind"
        case .natural: return "leaf.fill"
        case .sleep: return "moon.stars.fill"
        }
    }
}

enum NoiseColor: String, CaseIterable, Identifiable {
    case fan

    var id: String { rawValue }

    var title: String {
        "风扇实录"
    }
}

struct AudioSettings {
    var enabled: Bool
    var speed: Double
    var volume: Double
    var color: NoiseColor
    var mode: WindMode
    var oscillates: Bool
}

final class FanState: ObservableObject {
    private enum Key {
        static let power = "fan.power"
        static let speed = "fan.speed"
        static let mode = "fan.mode"
        static let oscillates = "fan.oscillates"
        static let oscillationAngle = "fan.oscillationAngle"
        static let tilt = "fan.tilt"
        static let soundEnabled = "fan.soundEnabled"
        static let soundVolume = "fan.soundVolume"
        static let noiseColor = "fan.noiseColor"
        static let showAirflow = "fan.showAirflow"
        static let petScale = "fan.petScale"
        static let originX = "window.originX"
        static let originY = "window.originY"
    }

    private let defaults = UserDefaults.standard
    private var countdownTimer: Timer?
    private(set) var timerEndDate: Date?

    var onAudioChange: ((AudioSettings) -> Void)?
    var onTimerFinished: (() -> Void)?
    var onGearChanged: (() -> Void)?

    @Published var isOn: Bool {
        didSet {
            defaults.set(isOn, forKey: Key.power)
            notifyAudio()
        }
    }

    @Published var speed: Double {
        didSet {
            let clamped = min(max(speed, 0.12), 1.0)
            if speed != clamped {
                speed = clamped
                return
            }
            defaults.set(speed, forKey: Key.speed)
            notifyAudio()
        }
    }

    @Published var mode: WindMode {
        didSet {
            defaults.set(mode.rawValue, forKey: Key.mode)
            notifyAudio()
        }
    }

    @Published var oscillates: Bool {
        didSet {
            defaults.set(oscillates, forKey: Key.oscillates)
            notifyAudio()
        }
    }

    @Published var oscillationAngle: Double {
        didSet {
            let clamped = min(max(oscillationAngle, 30), 120)
            if oscillationAngle != clamped {
                oscillationAngle = clamped
                return
            }
            defaults.set(oscillationAngle, forKey: Key.oscillationAngle)
        }
    }

    @Published var tilt: Double {
        didSet {
            let clamped = min(max(tilt, -12), 18)
            if tilt != clamped {
                tilt = clamped
                return
            }
            defaults.set(tilt, forKey: Key.tilt)
        }
    }

    @Published var soundEnabled: Bool {
        didSet {
            defaults.set(soundEnabled, forKey: Key.soundEnabled)
            notifyAudio()
        }
    }

    @Published var soundVolume: Double {
        didSet {
            let clamped = min(max(soundVolume, 0), 1)
            if soundVolume != clamped {
                soundVolume = clamped
                return
            }
            defaults.set(soundVolume, forKey: Key.soundVolume)
            notifyAudio()
        }
    }

    @Published var noiseColor: NoiseColor {
        didSet {
            defaults.set(noiseColor.rawValue, forKey: Key.noiseColor)
            notifyAudio()
        }
    }

    @Published var showAirflow: Bool {
        didSet { defaults.set(showAirflow, forKey: Key.showAirflow) }
    }

    @Published var petScale: Double {
        didSet {
            let clamped = min(max(petScale, 0.72), 1.50)
            if petScale != clamped {
                petScale = clamped
                return
            }
            defaults.set(petScale, forKey: Key.petScale)
        }
    }

    @Published var remainingSeconds: Int = 0

    init() {
        isOn = defaults.object(forKey: Key.power) as? Bool ?? true
        speed = defaults.object(forKey: Key.speed) as? Double ?? 0.48
        mode = WindMode(rawValue: defaults.string(forKey: Key.mode) ?? "") ?? .steady
        oscillates = defaults.object(forKey: Key.oscillates) as? Bool ?? true
        oscillationAngle = defaults.object(forKey: Key.oscillationAngle) as? Double ?? 70
        tilt = defaults.object(forKey: Key.tilt) as? Double ?? 2
        soundEnabled = defaults.object(forKey: Key.soundEnabled) as? Bool ?? false
        soundVolume = defaults.object(forKey: Key.soundVolume) as? Double ?? 0.34
        noiseColor = NoiseColor(rawValue: defaults.string(forKey: Key.noiseColor) ?? "") ?? .fan
        showAirflow = defaults.object(forKey: Key.showAirflow) as? Bool ?? true
        petScale = defaults.object(forKey: Key.petScale) as? Double ?? 1.0
    }

    deinit {
        countdownTimer?.invalidate()
    }

    var level: Int {
        if speed < 0.42 { return 1 }
        if speed < 0.74 { return 2 }
        return 3
    }

    var levelDescription: String {
        switch level {
        case 1: return "轻柔"
        case 2: return "舒适"
        default: return "强劲"
        }
    }

    func setLevel(_ level: Int) {
        let values = [0.30, 0.62, 1.0]
        guard values.indices.contains(level - 1) else { return }
        let previousLevel = self.level
        speed = values[level - 1]
        if !isOn { isOn = true }
        if previousLevel != self.level {
            onGearChanged?()
        }
    }

    func togglePower() {
        isOn.toggle()
    }

    func scheduleStop(afterMinutes minutes: Int?) {
        countdownTimer?.invalidate()
        countdownTimer = nil
        timerEndDate = nil
        remainingSeconds = 0

        guard let minutes, minutes > 0 else { return }
        timerEndDate = Date().addingTimeInterval(TimeInterval(minutes * 60))
        remainingSeconds = minutes * 60

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, let endDate = self.timerEndDate else { return }
            let seconds = max(0, Int(ceil(endDate.timeIntervalSinceNow)))
            self.remainingSeconds = seconds
            if seconds == 0 {
                self.countdownTimer?.invalidate()
                self.countdownTimer = nil
                self.timerEndDate = nil
                self.onTimerFinished?()
                self.isOn = false
            }
        }
        countdownTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    var timerLabel: String {
        guard remainingSeconds > 0 else { return "未设置" }
        let minutes = remainingSeconds / 60
        let seconds = remainingSeconds % 60
        return String(format: "%02d:%02d 后关闭", minutes, seconds)
    }

    func effectiveSpeed(at time: TimeInterval) -> Double {
        guard isOn else { return 0 }
        switch mode {
        case .steady:
            return speed
        case .natural:
            let wave = 0.79
                + 0.13 * sin(time * 0.72)
                + 0.06 * sin(time * 1.91 + 1.1)
                + 0.025 * sin(time * 4.13)
            return min(max(speed * wave, 0.12), 1)
        case .sleep:
            let settling = 0.62 + 0.05 * sin(time * 0.34)
            return min(max(speed * settling, 0.12), 0.55)
        }
    }

    func notifyAudio() {
        onAudioChange?(
            AudioSettings(
                enabled: isOn && soundEnabled,
                speed: speed,
                volume: soundVolume,
                color: noiseColor,
                mode: mode,
                oscillates: oscillates
            )
        )
    }

    func setPetScale(_ scale: Double) {
        petScale = scale
    }

    var savedWindowOrigin: NSPoint? {
        guard defaults.object(forKey: Key.originX) != nil,
              defaults.object(forKey: Key.originY) != nil else { return nil }
        return NSPoint(
            x: defaults.double(forKey: Key.originX),
            y: defaults.double(forKey: Key.originY)
        )
    }

    func saveWindowOrigin(_ point: NSPoint) {
        defaults.set(point.x, forKey: Key.originX)
        defaults.set(point.y, forKey: Key.originY)
    }

    func clearSavedWindowOrigin() {
        defaults.removeObject(forKey: Key.originX)
        defaults.removeObject(forKey: Key.originY)
    }

    var launchAtLogin: Bool {
        guard #available(macOS 13.0, *) else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    func setLaunchAtLogin(_ enabled: Bool) -> String? {
        guard #available(macOS 13.0, *) else { return "此系统版本暂不支持" }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            objectWillChange.send()
            return nil
        } catch {
            objectWillChange.send()
            return error.localizedDescription
        }
    }
}
