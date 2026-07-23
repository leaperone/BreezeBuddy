import AppKit
import SceneKit
import SwiftUI

final class FanSceneController: NSObject {
    let view: SCNView

    private weak var state: FanState?
    private let scene = SCNScene()
    private let fanRoot = SCNNode()
    private let yawPivot = SCNNode()
    private let tiltPivot = SCNNode()
    private let rotorNode = SCNNode()
    private let blurDiscNode = SCNNode()
    private let powerLEDNode = SCNNode()
    private var airflowNodes: [SCNNode] = []

    private var timer: Timer?
    private var lastTimestamp = ProcessInfo.processInfo.systemUptime
    private var simulationTime: TimeInterval = 0
    private var rotorPhase: Double = 0
    private var angularVelocity: Double = 0
    private var yawPhase: Double = 0
    private var displayedYaw: Double = 0
    private var yawVelocity: Double = 0
    private var displayedTilt: Double = 0

    init(state: FanState) {
        self.state = state
        view = SCNView(
            frame: .zero,
            options: [
                SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue,
                SCNView.Option.preferLowPowerDevice.rawValue: true
            ]
        )
        super.init()
        configureView()
        buildScene()
        startSimulation()
    }

    deinit {
        timer?.invalidate()
    }

    private func configureView() {
        view.scene = scene
        view.backgroundColor = .clear
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.layer?.isOpaque = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = true
        view.isPlaying = true
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.technique = nil

        scene.background.contents = NSColor.clear
        scene.rootNode.addChildNode(fanRoot)
    }

    private func buildScene() {
        buildCamera()
        buildLighting()
        buildContactShadow()
        buildBase()
        buildStand()
        buildHead()
        buildAirflow()
    }

    private func buildCamera() {
        let cameraNode = SCNNode()
        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = 4.55
        camera.zNear = 0.1
        camera.zFar = 100
        camera.wantsHDR = true
        camera.bloomIntensity = 0.15
        camera.bloomThreshold = 0.88
        camera.bloomBlurRadius = 4
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0.35, 9.4)
        cameraNode.look(at: SCNVector3(0, -0.05, 0))
        scene.rootNode.addChildNode(cameraNode)
        view.pointOfView = cameraNode
    }

    private func buildLighting() {
        let key = SCNNode()
        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.intensity = 980
        keyLight.temperature = 5_200
        keyLight.castsShadow = true
        keyLight.shadowMode = .deferred
        keyLight.shadowRadius = 7
        keyLight.shadowSampleCount = 16
        keyLight.shadowColor = NSColor.black.withAlphaComponent(0.20)
        key.light = keyLight
        key.eulerAngles = SCNVector3(-0.75, -0.65, -0.18)
        scene.rootNode.addChildNode(key)

        let fill = SCNNode()
        let fillLight = SCNLight()
        fillLight.type = .omni
        fillLight.intensity = 420
        fillLight.temperature = 6_800
        fillLight.attenuationStartDistance = 3
        fillLight.attenuationEndDistance = 12
        fill.light = fillLight
        fill.position = SCNVector3(3.2, 2.8, 5.0)
        scene.rootNode.addChildNode(fill)

        let rim = SCNNode()
        let rimLight = SCNLight()
        rimLight.type = .omni
        rimLight.intensity = 560
        rimLight.color = NSColor(calibratedWhite: 0.96, alpha: 1)
        rimLight.attenuationEndDistance = 10
        rim.light = rimLight
        rim.position = SCNVector3(-3.5, 3.2, -2.5)
        scene.rootNode.addChildNode(rim)

        let ambient = SCNNode()
        let ambientLight = SCNLight()
        ambientLight.type = .ambient
        ambientLight.intensity = 260
        ambientLight.color = NSColor(calibratedWhite: 0.72, alpha: 1)
        ambient.light = ambientLight
        scene.rootNode.addChildNode(ambient)
    }

    private func buildContactShadow() {
        let shadow = SCNCylinder(radius: 1.15, height: 0.012)
        let material = SCNMaterial()
        material.diffuse.contents = NSColor.black.withAlphaComponent(0.16)
        material.lightingModel = .constant
        material.transparency = 0.38
        material.writesToDepthBuffer = false
        shadow.materials = [material]

        let node = SCNNode(geometry: shadow)
        node.position = SCNVector3(0, -1.94, -0.18)
        node.scale = SCNVector3(1, 1, 0.25)
        fanRoot.addChildNode(node)
    }

    private func buildBase() {
        let base = SCNBox(
            width: 1.55,
            height: 0.38,
            length: 0.78,
            chamferRadius: 0.19
        )
        base.chamferSegmentCount = 10
        base.materials = [bodyMaterial()]

        let baseNode = SCNNode(geometry: base)
        baseNode.position = SCNVector3(0, -1.78, 0)
        fanRoot.addChildNode(baseNode)

        let inset = SCNBox(
            width: 1.22,
            height: 0.05,
            length: 0.50,
            chamferRadius: 0.10
        )
        inset.materials = [darkInsetMaterial()]
        let insetNode = SCNNode(geometry: inset)
        insetNode.position = SCNVector3(0, -1.56, 0.03)
        fanRoot.addChildNode(insetNode)

        let buttonColors: [NSColor] = [
            NSColor(calibratedWhite: 0.93, alpha: 1),
            NSColor(calibratedWhite: 0.84, alpha: 1),
            NSColor(calibratedWhite: 0.74, alpha: 1),
            NSColor(calibratedWhite: 0.63, alpha: 1)
        ]
        for index in 0 ..< 4 {
            let button = SCNBox(
                width: 0.19,
                height: 0.10,
                length: 0.25,
                chamferRadius: 0.045
            )
            button.chamferSegmentCount = 6
            button.materials = [
                configuredMaterial(
                    color: buttonColors[index],
                    roughness: 0.52,
                    metalness: 0.02
                )
            ]
            let buttonNode = SCNNode(geometry: button)
            buttonNode.position = SCNVector3(
                -0.34 + CGFloat(index) * 0.23,
                -1.50,
                0.11
            )
            fanRoot.addChildNode(buttonNode)
        }

        let badge = SCNBox(
            width: 0.38,
            height: 0.06,
            length: 0.18,
            chamferRadius: 0.04
        )
        badge.materials = [amberMaterial()]
        let badgeNode = SCNNode(geometry: badge)
        badgeNode.position = SCNVector3(0.48, -1.50, 0.12)
        fanRoot.addChildNode(badgeNode)

        let led = SCNSphere(radius: 0.032)
        led.segmentCount = 24
        led.materials = [ledMaterial(isOn: true)]
        powerLEDNode.geometry = led
        powerLEDNode.position = SCNVector3(0.48, -1.45, 0.24)
        fanRoot.addChildNode(powerLEDNode)
    }

    private func buildStand() {
        let stem = SCNCapsule(capRadius: 0.12, height: 1.62)
        stem.radialSegmentCount = 48
        stem.capSegmentCount = 12
        stem.materials = [bodyMaterial()]
        let stemNode = SCNNode(geometry: stem)
        stemNode.position = SCNVector3(0, -0.96, -0.06)
        fanRoot.addChildNode(stemNode)

        let collar = SCNTorus(ringRadius: 0.16, pipeRadius: 0.055)
        collar.ringSegmentCount = 48
        collar.pipeSegmentCount = 16
        collar.materials = [darkInsetMaterial()]
        let collarNode = SCNNode(geometry: collar)
        collarNode.position = SCNVector3(0, -0.32, -0.04)
        fanRoot.addChildNode(collarNode)

        yawPivot.position = SCNVector3(0, 0.82, 0)
        fanRoot.addChildNode(yawPivot)
        yawPivot.addChildNode(tiltPivot)
    }

    private func buildHead() {
        let motor = SCNCylinder(radius: 0.43, height: 0.84)
        motor.radialSegmentCount = 64
        motor.materials = [mintMaterial()]
        let motorNode = SCNNode(geometry: motor)
        motorNode.eulerAngles.x = .pi / 2
        motorNode.position = SCNVector3(0, 0, -0.46)
        tiltPivot.addChildNode(motorNode)

        let motorBand = SCNTorus(ringRadius: 0.37, pipeRadius: 0.045)
        motorBand.ringSegmentCount = 64
        motorBand.pipeSegmentCount = 12
        motorBand.materials = [darkInsetMaterial()]
        let motorBandNode = SCNNode(geometry: motorBand)
        motorBandNode.eulerAngles.x = .pi / 2
        motorBandNode.position.z = -0.75
        tiltPivot.addChildNode(motorBandNode)

        let oscillationKnob = SCNCylinder(radius: 0.095, height: 0.22)
        oscillationKnob.radialSegmentCount = 32
        oscillationKnob.materials = [amberMaterial()]
        let knobNode = SCNNode(geometry: oscillationKnob)
        knobNode.position = SCNVector3(0, 0.47, -0.47)
        tiltPivot.addChildNode(knobNode)

        buildGrille(parent: tiltPivot, z: -0.18, isFront: false)
        buildRotor(parent: tiltPivot)
        buildGrille(parent: tiltPivot, z: 0.36, isFront: true)

        let frontCap = SCNSphere(radius: 0.29)
        frontCap.segmentCount = 48
        frontCap.materials = [amberMaterial()]
        let frontCapNode = SCNNode(geometry: frontCap)
        frontCapNode.scale = SCNVector3(1, 1, 0.44)
        frontCapNode.position = SCNVector3(0, 0, 0.47)
        tiltPivot.addChildNode(frontCapNode)

        let badge = SCNCylinder(radius: 0.10, height: 0.018)
        badge.radialSegmentCount = 48
        badge.materials = [accentRedMaterial()]
        let badgeNode = SCNNode(geometry: badge)
        badgeNode.eulerAngles.x = .pi / 2
        badgeNode.position = SCNVector3(0, 0, 0.605)
        tiltPivot.addChildNode(badgeNode)
    }

    private func buildGrille(parent: SCNNode, z: CGFloat, isFront: Bool) {
        let group = SCNNode()
        group.position.z = z
        parent.addChildNode(group)

        let outer = SCNTorus(ringRadius: 1.34, pipeRadius: isFront ? 0.065 : 0.055)
        outer.ringSegmentCount = 96
        outer.pipeSegmentCount = 16
        outer.materials = [darkInsetMaterial()]
        let outerNode = SCNNode(geometry: outer)
        outerNode.eulerAngles.x = .pi / 2
        group.addChildNode(outerNode)

        let ringRadii: [CGFloat] = isFront
            ? [0.38, 0.64, 0.90, 1.14]
            : [0.47, 0.78, 1.08]
        for radius in ringRadii {
            let ring = SCNTorus(ringRadius: radius, pipeRadius: 0.018)
            ring.ringSegmentCount = 72
            ring.pipeSegmentCount = 10
            ring.materials = [grilleMaterial(front: isFront)]
            let node = SCNNode(geometry: ring)
            node.eulerAngles.x = .pi / 2
            group.addChildNode(node)
        }

        // Keep the classic safety grille, but leave enough open area for the
        // translucent blades to stay readable while they are moving.
        let spokeCount = isFront ? 16 : 14
        let startRadius: Float = isFront ? 0.25 : 0.34
        let endRadius: Float = 1.28
        let length = CGFloat(endRadius - startRadius)
        for index in 0 ..< spokeCount {
            let angle = Float(index) / Float(spokeCount) * 2 * .pi
            let spoke = SCNCylinder(radius: isFront ? 0.015 : 0.013, height: length)
            spoke.radialSegmentCount = 8
            spoke.materials = [grilleMaterial(front: isFront)]
            let node = SCNNode(geometry: spoke)
            let midpoint = (startRadius + endRadius) / 2
            node.position = SCNVector3(cos(angle) * midpoint, sin(angle) * midpoint, 0)
            node.eulerAngles.z = CGFloat(angle) - .pi / 2
            group.addChildNode(node)
        }
    }

    private func buildRotor(parent: SCNNode) {
        rotorNode.position = SCNVector3(0, 0, 0.10)
        parent.addChildNode(rotorNode)

        for index in 0 ..< 4 {
            let bladeNode = SCNNode(geometry: makeBladeGeometry())
            bladeNode.eulerAngles.z = CGFloat(index) / 4 * 2 * .pi
            bladeNode.geometry?.materials = [bladeMaterial()]
            rotorNode.addChildNode(bladeNode)
        }

        let hub = SCNCylinder(radius: 0.28, height: 0.17)
        hub.radialSegmentCount = 48
        hub.materials = [bladeMaterial()]
        let hubNode = SCNNode(geometry: hub)
        hubNode.eulerAngles.x = .pi / 2
        hubNode.position.z = 0.08
        rotorNode.addChildNode(hubNode)

        let blurDisc = SCNCylinder(radius: 1.18, height: 0.028)
        blurDisc.radialSegmentCount = 96
        let blurMaterial = SCNMaterial()
        blurMaterial.diffuse.contents = NSColor(
            calibratedRed: 0.86,
            green: 0.89,
            blue: 0.91,
            alpha: 0.13
        )
        blurMaterial.lightingModel = .constant
        blurMaterial.isDoubleSided = true
        blurMaterial.writesToDepthBuffer = false
        blurMaterial.transparency = 0
        blurDisc.materials = [blurMaterial]
        blurDiscNode.geometry = blurDisc
        blurDiscNode.eulerAngles.x = .pi / 2
        blurDiscNode.position.z = 0.14
        parent.addChildNode(blurDiscNode)
    }

    private func makeBladeGeometry() -> SCNShape {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 0.18, y: -0.03))
        path.curve(
            to: NSPoint(x: 1.15, y: 0.18),
            controlPoint1: NSPoint(x: 0.48, y: -0.14),
            controlPoint2: NSPoint(x: 0.93, y: -0.09)
        )
        path.curve(
            to: NSPoint(x: 0.74, y: 0.88),
            controlPoint1: NSPoint(x: 1.24, y: 0.43),
            controlPoint2: NSPoint(x: 1.01, y: 0.80)
        )
        path.curve(
            to: NSPoint(x: 0.22, y: 0.24),
            controlPoint1: NSPoint(x: 0.51, y: 0.79),
            controlPoint2: NSPoint(x: 0.27, y: 0.50)
        )
        path.curve(
            to: NSPoint(x: 0.18, y: -0.03),
            controlPoint1: NSPoint(x: 0.17, y: 0.14),
            controlPoint2: NSPoint(x: 0.15, y: 0.04)
        )
        path.close()

        let shape = SCNShape(path: path, extrusionDepth: 0.055)
        shape.chamferRadius = 0.022
        shape.chamferMode = .both
        return shape
    }

    private func buildAirflow() {
        for index in 0 ..< 16 {
            let geometry = SCNCapsule(
                capRadius: 0.018,
                height: 0.46 + CGFloat(index % 4) * 0.10
            )
            geometry.radialSegmentCount = 8
            let material = SCNMaterial()
            material.diffuse.contents = NSColor(
                calibratedRed: 0.83,
                green: 0.88,
                blue: 0.91,
                alpha: 0.38
            )
            material.emission.contents = NSColor(
                calibratedRed: 0.70,
                green: 0.77,
                blue: 0.81,
                alpha: 0.17
            )
            material.lightingModel = .constant
            material.writesToDepthBuffer = false
            geometry.materials = [material]

            let node = SCNNode(geometry: geometry)
            node.eulerAngles.z = CGFloat.pi / 2
            node.opacity = 0
            node.renderingOrder = 4
            airflowNodes.append(node)
            tiltPivot.addChildNode(node)
        }
    }

    private func startSimulation() {
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.step()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func step() {
        guard let state else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let delta = min(max(now - lastTimestamp, 0), 1.0 / 30.0)
        lastTimestamp = now
        guard delta > 0 else { return }
        simulationTime += delta

        let effectiveSpeed = state.effectiveSpeed(at: simulationTime)
        let targetRPM = effectiveSpeed > 0 ? 300 + effectiveSpeed * 1_200 : 0
        let targetOmega = targetRPM * 2 * .pi / 60

        if targetOmega > angularVelocity {
            angularVelocity += (targetOmega - angularVelocity) * (1 - exp(-delta / 0.95))
        } else if targetOmega > 0 {
            angularVelocity += (targetOmega - angularVelocity) * (1 - exp(-delta / 1.10))
        } else {
            angularVelocity += (
                -0.42 * angularVelocity
                    - 0.0014 * angularVelocity * abs(angularVelocity)
            ) * delta
            if abs(angularVelocity) < 0.35 { angularVelocity = 0 }
        }

        rotorPhase = (rotorPhase + angularVelocity * delta).truncatingRemainder(dividingBy: 2 * .pi)
        rotorNode.eulerAngles.z = -CGFloat(rotorPhase)

        let rpm = angularVelocity * 60 / (2 * .pi)
        let blurAmount = smoothstep(edge0: 650, edge1: 980, value: rpm)
        blurDiscNode.geometry?.firstMaterial?.transparency = CGFloat(blurAmount * 0.17)
        rotorNode.opacity = CGFloat(1 - blurAmount * 0.20)

        let visualRotorSpeed = min(max(rpm / 1_500, 0), 1)
        updateOscillation(state: state, delta: delta)
        updateTilt(state: state, delta: delta)
        updateAirflow(state: state, speed: visualRotorSpeed)
        updateLED(isOn: state.isOn)
        updateBodyVibration(speed: visualRotorSpeed)

        let shouldRender = angularVelocity > 0 || state.oscillates || state.showAirflow
        if view.rendersContinuously != shouldRender {
            view.rendersContinuously = shouldRender
            if !shouldRender { view.setNeedsDisplay(view.bounds) }
        }
    }

    private func updateOscillation(state: FanState, delta: TimeInterval) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if state.oscillates && state.isOn {
            let period = reduceMotion ? 12.0 : 8.0
            yawPhase = (yawPhase + delta * 2 * .pi / period)
                .truncatingRemainder(dividingBy: 2 * .pi)
            let amplitude = state.oscillationAngle * .pi / 360
            let target = sin(yawPhase) * amplitude
            displayedYaw += (target - displayedYaw) * (1 - exp(-delta / 0.30))
            yawVelocity = 0
        } else {
            // A damped physical return leaves the head neatly facing forward.
            let stiffness = 10.0
            let damping = reduceMotion ? 9.0 : 5.8
            yawVelocity += (-stiffness * displayedYaw - damping * yawVelocity) * delta
            displayedYaw += yawVelocity * delta
            if abs(displayedYaw) < 0.0005, abs(yawVelocity) < 0.001 {
                displayedYaw = 0
                yawVelocity = 0
            }
        }
        yawPivot.eulerAngles.y = CGFloat(displayedYaw)
    }

    private func updateTilt(state: FanState, delta: TimeInterval) {
        let target = state.tilt * .pi / 180
        displayedTilt += (target - displayedTilt) * (1 - exp(-delta / 0.22))
        tiltPivot.eulerAngles.x = CGFloat(displayedTilt)
    }

    private func updateAirflow(state: FanState, speed: Double) {
        let visible = state.showAirflow && speed > 0.05
        let airflowOpacity = visible ? min(0.62, 0.18 + speed * 0.44) : 0

        for (index, node) in airflowNodes.enumerated() {
            let seed = Double(index) * 0.618
            let travel = (simulationTime * (0.30 + speed * 0.62) + seed)
                .truncatingRemainder(dividingBy: 1)
            let theta = Double(index) * 2.399
            let radius = 0.18 + Double(index % 6) * 0.18
            let spread = 1 + travel * 0.42
            node.position = SCNVector3(
                cos(theta) * radius * spread,
                sin(theta) * radius * spread,
                0.50 + travel * 4.4
            )
            node.scale = SCNVector3(1 + travel * 1.25, 1, 1)
            let envelope = pow(sin(travel * .pi), 0.55)
            node.opacity = CGFloat(airflowOpacity * envelope)
        }
    }

    private func updateBodyVibration(speed: Double) {
        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard !reducedMotion, speed > 0.72 else {
            tiltPivot.position.x = 0
            return
        }
        let strength = (speed - 0.72) / 0.28
        tiltPivot.position.x = CGFloat(sin(simulationTime * 31) * 0.005 * strength)
    }

    private func updateLED(isOn: Bool) {
        guard let material = powerLEDNode.geometry?.firstMaterial else { return }
        let color = isOn
            ? NSColor(calibratedRed: 0.24, green: 0.93, blue: 0.70, alpha: 1)
            : NSColor(calibratedWhite: 0.32, alpha: 1)
        material.diffuse.contents = color
        material.emission.contents = isOn ? color : NSColor.black
        material.emission.intensity = isOn ? 0.85 : 0
    }

    private func smoothstep(edge0: Double, edge1: Double, value: Double) -> Double {
        let x = min(max((value - edge0) / (edge1 - edge0), 0), 1)
        return x * x * (3 - 2 * x)
    }

    private func configuredMaterial(
        color: NSColor,
        roughness: CGFloat,
        metalness: CGFloat,
        opacity: CGFloat = 1
    ) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .blinn
        material.diffuse.contents = color
        material.ambient.contents = color.blended(
            withFraction: 0.18,
            of: NSColor.black
        )
        material.specular.contents = NSColor.white.withAlphaComponent(
            metalness > 0.2 ? 0.55 : 0.22
        )
        material.shininess = max(0.08, 1 - roughness)
        material.emission.contents = color.withAlphaComponent(0.035)
        material.transparency = opacity
        material.isDoubleSided = true
        return material
    }

    private func bodyMaterial() -> SCNMaterial {
        configuredMaterial(
            color: NSColor(calibratedWhite: 0.95, alpha: 1),
            roughness: 0.58,
            metalness: 0.02
        )
    }

    private func darkInsetMaterial() -> SCNMaterial {
        configuredMaterial(
            color: NSColor(calibratedWhite: 0.69, alpha: 1),
            roughness: 0.54,
            metalness: 0.16
        )
    }

    private func mintMaterial() -> SCNMaterial {
        configuredMaterial(
            color: NSColor(calibratedWhite: 0.90, alpha: 1),
            roughness: 0.46,
            metalness: 0.06
        )
    }

    private func metalMaterial() -> SCNMaterial {
        configuredMaterial(
            color: NSColor(calibratedWhite: 0.66, alpha: 1),
            roughness: 0.38,
            metalness: 0.34
        )
    }

    private func grilleMaterial(front: Bool) -> SCNMaterial {
        configuredMaterial(
            color: front
                ? NSColor(calibratedWhite: 0.72, alpha: 1)
                : NSColor(calibratedWhite: 0.80, alpha: 1),
            roughness: 0.42,
            metalness: front ? 0.30 : 0.20,
            opacity: front ? 0.80 : 0.68
        )
    }

    private func bladeMaterial() -> SCNMaterial {
        let material = configuredMaterial(
            color: NSColor(calibratedWhite: 0.91, alpha: 1),
            roughness: 0.44,
            metalness: 0.02,
            opacity: 0.92
        )
        material.emission.contents = NSColor(
            calibratedRed: 0.20,
            green: 0.22,
            blue: 0.23,
            alpha: 1
        )
        material.emission.intensity = 0.08
        return material
    }

    private func amberMaterial() -> SCNMaterial {
        configuredMaterial(
            color: NSColor(calibratedWhite: 0.82, alpha: 1),
            roughness: 0.48,
            metalness: 0.02
        )
    }

    private func accentRedMaterial() -> SCNMaterial {
        configuredMaterial(
            color: NSColor(calibratedWhite: 0.61, alpha: 1),
            roughness: 0.52,
            metalness: 0.02
        )
    }

    private func ledMaterial(isOn: Bool) -> SCNMaterial {
        let material = configuredMaterial(
            color: isOn ? .systemMint : NSColor(calibratedWhite: 0.3, alpha: 1),
            roughness: 0.30,
            metalness: 0
        )
        material.emission.contents = isOn ? NSColor.systemMint : NSColor.black
        material.emission.intensity = isOn ? 0.8 : 0
        return material
    }
}

struct FanSceneView: NSViewRepresentable {
    @ObservedObject var state: FanState

    func makeCoordinator() -> FanSceneController {
        FanSceneController(state: state)
    }

    func makeNSView(context: Context) -> SCNView {
        context.coordinator.view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        nsView.isPlaying = true
    }
}
