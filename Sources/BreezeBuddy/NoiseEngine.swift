import AVFoundation
import AppKit
import Foundation

final class NoiseEngine {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let varispeed = AVAudioUnitVarispeed()
    private let equalizer = AVAudioUnitEQ(numberOfBands: 2)
    private var recordedFanPlayer: AVAudioPlayer?
    private let gearClickSound: NSSound? = {
        let bundleURL = Bundle.main.url(
            forResource: "gear-click",
            withExtension: "caf",
            subdirectory: "Audio"
        )
        let developmentURL = URL(
            fileURLWithPath: FileManager.default.currentDirectoryPath
        )
        .appendingPathComponent("Resources/Audio/gear-click.caf")
        let url = bundleURL ?? (FileManager.default.fileExists(atPath: developmentURL.path)
            ? developmentURL
            : nil)
        guard let url else { return nil }
        let sound = NSSound(contentsOf: url, byReference: false)
        sound?.volume = 1
        return sound
    }()
    private var currentColor: NoiseColor?
    private var currentSettings = AudioSettings(
        enabled: false,
        speed: 0.5,
        volume: 0.3,
        color: .fan,
        mode: .steady,
        oscillates: true
    )
    private var volumeTimer: Timer?
    private var currentVolume: Float = 0
    private var targetVolume: Float = 0
    private var recordedVolume: Float = 0
    private var recordedTargetVolume: Float = 0
    private var duckedUntil: TimeInterval = 0
    private var oscillationPhase: Double = 0
    private var spatialPan: Float = 0
    private var motorEnergy: Float = 0
    private var lastRampTimestamp = ProcessInfo.processInfo.systemUptime

    init() {
        prepareRecordedFan()
        engine.attach(player)
        engine.attach(varispeed)
        engine.attach(equalizer)

        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            channels: 2,
            interleaved: false
        )!

        engine.connect(player, to: varispeed, format: format)
        engine.connect(varispeed, to: equalizer, format: format)
        engine.connect(equalizer, to: engine.mainMixerNode, format: format)

        let lowPass = equalizer.bands[0]
        lowPass.filterType = .lowPass
        lowPass.frequency = 6_000
        lowPass.bandwidth = 0.7
        lowPass.bypass = false

        let warmth = equalizer.bands[1]
        warmth.filterType = .parametric
        warmth.frequency = 180
        warmth.bandwidth = 1.1
        warmth.gain = 2.5
        warmth.bypass = false

        engine.mainMixerNode.outputVolume = 0
        startVolumeRamp()
    }

    deinit {
        volumeTimer?.invalidate()
        recordedFanPlayer?.stop()
        player.stop()
        engine.stop()
    }

    func update(_ settings: AudioSettings) {
        currentSettings = settings
        let requestedVolume: Float
        if !settings.enabled {
            requestedVolume = 0
        } else if settings.speed < 0.46 {
            requestedVolume = 0.58
        } else if settings.speed < 0.82 {
            requestedVolume = 0.78
        } else {
            requestedVolume = 1.0
        }
        let usesRecording = settings.color == .fan && recordedFanPlayer != nil
        targetVolume = usesRecording ? 0 : requestedVolume
        recordedTargetVolume = usesRecording ? requestedVolume : 0

        varispeed.rate = settings.color == .fan
            ? Float(0.82 + settings.speed * 0.48)
            : 1
        equalizer.bands[0].frequency = Float(2_400 + settings.speed * 5_800)
        equalizer.bands[1].gain = Float(1.5 + (1 - settings.speed) * 3.5)

        if usesRecording {
            if settings.enabled, recordedFanPlayer?.isPlaying == false {
                recordedFanPlayer?.play()
            }
        } else if currentColor != settings.color || !player.isPlaying {
            currentColor = settings.color
            schedule(color: settings.color, speed: settings.speed)
        }

        if settings.enabled, !usesRecording {
            startEngineIfNeeded()
        }
    }

    func stopImmediately() {
        targetVolume = 0
        currentVolume = 0
        recordedTargetVolume = 0
        recordedVolume = 0
        engine.mainMixerNode.outputVolume = 0
        recordedFanPlayer?.volume = 0
        recordedFanPlayer?.stop()
        player.stop()
        engine.stop()
    }

    func playTimerChime() {
        NSSound.beep()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            NSSound.beep()
        }
    }

    func playGearClick() {
        duckedUntil = ProcessInfo.processInfo.systemUptime + 0.20
        recordedVolume = min(recordedVolume, recordedTargetVolume * 0.30)
        recordedFanPlayer?.volume = recordedVolume
        gearClickSound?.stop()
        gearClickSound?.currentTime = 0
        gearClickSound?.play()
    }

    private func startEngineIfNeeded() {
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                return
            }
        }
        if !player.isPlaying {
            player.play()
        }
    }

    private func schedule(color: NoiseColor, speed: Double) {
        let shouldResume = player.isPlaying
        player.stop()

        guard let buffer = makeLoopBuffer(color: color, speed: speed) else { return }
        player.scheduleBuffer(buffer, at: nil, options: [.loops])

        if shouldResume || currentSettings.enabled {
            startEngineIfNeeded()
        }
    }

    private func startVolumeRamp() {
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let deltaTime = min(max(now - self.lastRampTimestamp, 1.0 / 120.0), 0.1)
            self.lastRampTimestamp = now

            // The recording follows the rotor instead of snapping on and off.
            // Starting takes about 1.6 s; the old blades coast audibly for longer.
            let energyTarget: Float = self.currentSettings.enabled ? 1 : 0
            let energyTimeConstant = energyTarget > self.motorEnergy ? 1.6 : 2.8
            let energyResponse = Float(1 - exp(-deltaTime / energyTimeConstant))
            self.motorEnergy += (energyTarget - self.motorEnergy) * energyResponse
            if abs(energyTarget - self.motorEnergy) < 0.0005 {
                self.motorEnergy = energyTarget
            }

            // Match the visual eight-second sweep. Panning supplies position,
            // while a small off-axis attenuation makes each turn feel physical.
            if self.currentSettings.enabled, self.currentSettings.oscillates {
                self.oscillationPhase = (
                    self.oscillationPhase + deltaTime * 2 * .pi / 8.0
                ).truncatingRemainder(dividingBy: 2 * .pi)
            }
            let sweep = self.currentSettings.enabled && self.currentSettings.oscillates
                ? sin(self.oscillationPhase)
                : 0
            let desiredPan = Float(sweep * 0.34)
            let panResponse = Float(1 - exp(-deltaTime / 0.32))
            self.spatialPan += (desiredPan - self.spatialPan) * panResponse
            let offAxisGain = Float(1 - abs(sweep) * 0.10)

            let delta = self.targetVolume - self.currentVolume
            let volumeTimeConstant = self.targetVolume > self.currentVolume ? 1.35 : 2.6
            let volumeResponse = Float(1 - exp(-deltaTime / volumeTimeConstant))
            self.currentVolume += delta * volumeResponse
            if abs(delta) < 0.0005 {
                self.currentVolume = self.targetVolume
            }
            self.engine.mainMixerNode.outputVolume = self.currentVolume * offAxisGain
            self.engine.mainMixerNode.pan = self.spatialPan

            let isDucked = now < self.duckedUntil
            let audibleTarget = isDucked
                ? self.recordedTargetVolume * 0.30
                : self.recordedTargetVolume
            let recordedDelta = audibleTarget - self.recordedVolume
            let recordedTimeConstant: Double
            if isDucked {
                recordedTimeConstant = 0.055
            } else if self.recordedTargetVolume == 0 {
                recordedTimeConstant = 2.8
            } else if now < self.duckedUntil + 0.45 {
                recordedTimeConstant = 0.24
            } else {
                recordedTimeConstant = 1.35
            }
            let recordedResponse = Float(1 - exp(-deltaTime / recordedTimeConstant))
            self.recordedVolume += recordedDelta * recordedResponse
            if abs(recordedDelta) < 0.0005 {
                self.recordedVolume = audibleTarget
            }
            self.recordedFanPlayer?.volume = self.recordedVolume * offAxisGain
            self.recordedFanPlayer?.pan = self.spatialPan
            let motorFlutter = Float(sin(now * 2.15) * 0.0025 * Double(self.motorEnergy))
            self.recordedFanPlayer?.rate = 0.92 + self.motorEnergy * 0.08 + motorFlutter

            if self.currentVolume < 0.0005,
               self.targetVolume == 0,
               self.engine.isRunning {
                self.player.pause()
                self.engine.pause()
            }
            if self.recordedVolume < 0.0005,
               self.recordedTargetVolume == 0,
               self.recordedFanPlayer?.isPlaying == true {
                self.recordedFanPlayer?.pause()
                self.recordedFanPlayer?.pan = 0
            }
        }
        volumeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func prepareRecordedFan() {
        let bundleURL = Bundle.main.url(
            forResource: "old-fan",
            withExtension: "caf",
            subdirectory: "Audio"
        )
        let developmentURL = URL(
            fileURLWithPath: FileManager.default.currentDirectoryPath
        )
        .appendingPathComponent("Resources/Audio/old-fan.caf")
        let url = bundleURL ?? (FileManager.default.fileExists(atPath: developmentURL.path)
            ? developmentURL
            : nil)

        guard let url,
              let audioPlayer = try? AVAudioPlayer(contentsOf: url) else { return }
        audioPlayer.numberOfLoops = -1
        audioPlayer.volume = 0
        audioPlayer.enableRate = true
        audioPlayer.rate = 1
        audioPlayer.prepareToPlay()
        recordedFanPlayer = audioPlayer
    }

    private func makeLoopBuffer(color: NoiseColor, speed: Double) -> AVAudioPCMBuffer? {
        let sampleRate = 44_100.0
        let duration = 8.0
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 2,
            interleaved: false
        ),
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
        let channels = buffer.floatChannelData else { return nil }

        buffer.frameLength = frameCount
        var rng = SystemRandomNumberGenerator()
        var pink0: Float = 0
        var samples = [Float](repeating: 0, count: Int(frameCount))

        for index in samples.indices {
            let white = Float.random(in: -1 ... 1, using: &rng)
            let value: Float

            switch color {
            case .fan:
                pink0 = 0.996 * pink0 + white * 0.08
                let t = Double(index) / sampleRate
                let motorHz = 48.0 + speed * 10.0
                let bladePassHz = 20.0 + speed * 80.0
                let motor = 0.052 * sin(2 * .pi * motorHz * t)
                    + 0.018 * sin(2 * .pi * motorHz * 2 * t)
                let blade = 0.030 * sin(2 * .pi * bladePassHz * t)
                    + 0.012 * sin(2 * .pi * bladePassHz * 2 * t)
                let bearing = 0.006 * sin(2 * .pi * 7.6 * t)
                    * sin(2 * .pi * 0.19 * t)
                value = pink0 * 0.13 + Float(motor + blade + bearing)
            }
            samples[index] = max(-0.88, min(0.88, value))
        }

        // Crossfade the loop seam so the procedural texture never clicks.
        let fadeCount = Int(sampleRate * 0.16)
        if samples.count > fadeCount * 2 {
            for index in 0 ..< fadeCount {
                let mix = Float(index) / Float(fadeCount)
                let tailIndex = samples.count - fadeCount + index
                let blended = samples[tailIndex] * (1 - mix) + samples[index] * mix
                samples[tailIndex] = blended
                samples[index] = blended
            }
        }

        for frame in samples.indices {
            channels[0][frame] = samples[frame]
            channels[1][frame] = samples[frame] * 0.985
        }
        return buffer
    }
}
