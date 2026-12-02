import SwiftUI
import SceneKit
import UIKit

/// Native SceneKit companion stage. The procedural figure is a temporary rig
/// placeholder; the final Sadan appearance will be supplied by the production model.
enum SadanMood {
    case neutral, happy, shy, curious, sleepy, sad

    static func infer(from text: String) -> SadanMood {
        if ["哈哈", "开心", "喜欢", "太好了", "嘿嘿"].contains(where: { text.contains($0) }) { return .happy }
        if ["害羞", "脸红", "不好意思"].contains(where: { text.contains($0) }) { return .shy }
        if ["为什么", "真的吗", "怎么回事", "好奇"].contains(where: { text.contains($0) }) { return .curious }
        if ["困了", "睡觉", "晚安", "疲惫"].contains(where: { text.contains($0) }) { return .sleepy }
        if ["难过", "抱歉", "伤心"].contains(where: { text.contains($0) }) { return .sad }
        return .neutral
    }
}

struct SadanStageView: UIViewRepresentable {
    var mood: SadanMood = .neutral
    var isSpeaking: Bool = false

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = SadanStageScene.makeScene()
        view.backgroundColor = UIColor(red: 0.025, green: 0.018, blue: 0.045, alpha: 1)
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false
        view.antialiasingMode = .multisampling4X
        view.isPlaying = true
        view.preferredFramesPerSecond = 60

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.resetView(_:)))
        doubleTap.numberOfTapsRequired = 2
        tap.require(toFail: doubleTap)
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(doubleTap)
        context.coordinator.sceneView = view
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        guard let character = uiView.scene?.rootNode.childNode(withName: "sadan-character", recursively: true),
              let face = character.childNode(withName: "sadan-face", recursively: true),
              let mouth = character.childNode(withName: "sadan-mouth", recursively: true) else { return }
        let tilt: Float
        let mouthScale: SCNVector3
        switch mood {
        case .neutral: tilt = 0; mouthScale = SCNVector3(1.5, 0.55, 0.45)
        case .happy: tilt = -0.055; mouthScale = SCNVector3(1.8, 0.85, 0.5)
        case .shy: tilt = 0.12; mouthScale = SCNVector3(1.1, 0.48, 0.45)
        case .curious: tilt = -0.10; mouthScale = SCNVector3(1.2, 0.75, 0.5)
        case .sleepy: tilt = 0.08; mouthScale = SCNVector3(1.3, 0.35, 0.45)
        case .sad: tilt = 0.10; mouthScale = SCNVector3(1.0, 0.4, 0.45)
        }
        face.runAction(.rotateTo(x: 0, y: 0, z: CGFloat(tilt), duration: 0.24), forKey: "mood")
        mouth.scale = mouthScale
        if isSpeaking {
            if mouth.action(forKey: "speech-motion") == nil {
                let open = SCNAction.scaleY(to: mouthScale.y * 1.28, duration: 0.10)
                let close = SCNAction.scaleY(to: mouthScale.y, duration: 0.13)
                mouth.runAction(.repeatForever(.sequence([open, close])), forKey: "speech-motion")
            }
        } else {
            mouth.removeAction(forKey: "speech-motion")
            mouth.scale = mouthScale
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        weak var sceneView: SCNView?
        private var lastPan = CGPoint.zero
        private var cameraDistance: CGFloat = 6.4
        private var leftEyeBase: SCNVector3?
        private var rightEyeBase: SCNVector3?

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            guard let view = sceneView, let camera = view.scene?.rootNode.childNode(withName: "sadan-camera", recursively: true) else { return }
            let point = gesture.translation(in: view)
            updateGaze(at: gesture.location(in: view), in: view)
            if gesture.state == .began { lastPan = point }
            let dx = point.x - lastPan.x
            let dy = point.y - lastPan.y
            lastPan = point
            camera.eulerAngles.y += Float(dx) * 0.008
            camera.eulerAngles.x = min(max(camera.eulerAngles.x + Float(dy) * 0.005, -0.22), 0.22)
            if gesture.state == .ended || gesture.state == .cancelled {
                lastPan = .zero
                updateGaze(at: CGPoint(x: view.bounds.midX, y: view.bounds.midY), in: view)
            }
        }

        private func updateGaze(at point: CGPoint, in view: SCNView) {
            guard let scene = view.scene,
                  let leftEye = scene.rootNode.childNode(withName: "sadan-eye-left", recursively: true),
                  let rightEye = scene.rootNode.childNode(withName: "sadan-eye-right", recursively: true) else { return }
            if leftEyeBase == nil { leftEyeBase = leftEye.position }
            if rightEyeBase == nil { rightEyeBase = rightEye.position }
            let x = Float((point.x / max(view.bounds.width, 1) - 0.5) * 2)
            let y = Float((point.y / max(view.bounds.height, 1) - 0.5) * 2)
            if let base = leftEyeBase {
                leftEye.runAction(.move(to: SCNVector3(base.x + x * 0.025, base.y - y * 0.018, base.z), duration: 0.09))
            }
            if let base = rightEyeBase {
                rightEye.runAction(.move(to: SCNVector3(base.x + x * 0.025, base.y - y * 0.018, base.z), duration: 0.09))
            }
        }

        @objc func pinch(_ gesture: UIPinchGestureRecognizer) {
            guard let camera = sceneView?.scene?.rootNode.childNode(withName: "sadan-camera", recursively: true) else { return }
            if gesture.state == .changed {
                cameraDistance = min(max(cameraDistance / gesture.scale, 4.8), 8.2)
                camera.position.z = Float(cameraDistance)
                gesture.scale = 1
            }
        }

        @objc func resetView(_ gesture: UITapGestureRecognizer) {
            guard let camera = sceneView?.scene?.rootNode.childNode(withName: "sadan-camera", recursively: true) else { return }
            cameraDistance = 6.4
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.35
            camera.position = SCNVector3(0, 1.45, Float(cameraDistance))
            camera.eulerAngles = SCNVector3Zero
            camera.look(at: SCNVector3(0, 1.15, 0))
            SCNTransaction.commit()
            if let view = sceneView {
                updateGaze(at: CGPoint(x: view.bounds.midX, y: view.bounds.midY), in: view)
            }
        }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard let view = sceneView else { return }
            let point = gesture.location(in: view)
            let hit = view.hitTest(point, options: nil).first
            let root = view.scene?.rootNode.childNode(withName: "sadan-character", recursively: true)
            let face = root?.childNode(withName: "sadan-face", recursively: true)
            guard hit != nil else { return }
            face?.runAction(.sequence([
                .scale(to: 1.045, duration: 0.12),
                .scale(to: 1.0, duration: 0.22)
            ]))
            if let mouth = root?.childNode(withName: "sadan-mouth", recursively: true) {
                mouth.runAction(.sequence([
                    .scale(to: 1.45, duration: 0.12),
                    .wait(duration: 0.55),
                    .scale(to: 1.0, duration: 0.18)
                ]))
            }
        }
    }
}

private enum SadanStageScene {
    static func makeScene() -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = UIColor(red: 0.025, green: 0.018, blue: 0.045, alpha: 1)

        let cameraNode = SCNNode()
        cameraNode.name = "sadan-camera"
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 39
        cameraNode.position = SCNVector3(0, 1.45, 6.4)
        cameraNode.look(at: SCNVector3(0, 1.15, 0))
        scene.rootNode.addChildNode(cameraNode)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.color = UIColor(white: 0.48, alpha: 1)
        scene.rootNode.addChildNode(ambient)

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .omni
        key.light?.color = UIColor(red: 0.72, green: 0.60, blue: 1, alpha: 1)
        key.light?.intensity = 950
        key.position = SCNVector3(-2.2, 3.5, 3)
        scene.rootNode.addChildNode(key)

        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light?.type = .omni
        rim.light?.color = UIColor(red: 0.42, green: 0.18, blue: 0.95, alpha: 1)
        rim.light?.intensity = 1250
        rim.position = SCNVector3(2.1, 2.8, -1.8)
        scene.rootNode.addChildNode(rim)

        let floor = SCNFloor()
        floor.reflectivity = 0.22
        floor.reflectionFalloffEnd = 3
        floor.materials.first?.diffuse.contents = UIColor(red: 0.045, green: 0.025, blue: 0.075, alpha: 1)
        let floorNode = SCNNode(geometry: floor)
        floorNode.position.y = -0.03
        scene.rootNode.addChildNode(floorNode)

        let halo = SCNTorus(ringRadius: 1.25, pipeRadius: 0.012)
        halo.firstMaterial?.diffuse.contents = UIColor(red: 0.45, green: 0.20, blue: 0.85, alpha: 1)
        halo.firstMaterial?.emission.contents = UIColor(red: 0.22, green: 0.06, blue: 0.48, alpha: 1)
        let haloNode = SCNNode(geometry: halo)
        haloNode.position = SCNVector3(0, 1.65, -1.15)
        haloNode.eulerAngles.x = .pi / 2
        scene.rootNode.addChildNode(haloNode)

        // Production asset hook: place Sadan.usdz in the app bundle.
        // The model should expose nodes named sadan-face, sadan-mouth,
        // sadan-eye-left/right and optional sadan-hair-tail-left/right.
        if let importedScene = SCNScene(named: "Sadan.usdz") {
            let importedCharacter = SCNNode()
            importedCharacter.name = "sadan-character"
            importedScene.rootNode.childNodes.forEach {
                importedCharacter.addChildNode($0.clone())
            }
            var boundsMin = SCNVector3Zero
            var boundsMax = SCNVector3Zero
            if importedCharacter.getBoundingBoxMin(&boundsMin, max: &boundsMax) {
                let height = max(0.001, boundsMax.y - boundsMin.y)
                let factor: Float = 2.65 / height
                importedCharacter.scale = SCNVector3(factor, factor, factor)
                importedCharacter.position = SCNVector3(
                    -(boundsMin.x + boundsMax.x) * 0.5 * factor,
                    -boundsMin.y * factor,
                    -(boundsMin.z + boundsMax.z) * 0.5 * factor
                )
            }
            let requiredNodes = ["sadan-face", "sadan-mouth", "sadan-eye-left", "sadan-eye-right"]
            let hasRequiredFaceRig = requiredNodes.allSatisfy {
                importedCharacter.childNode(withName: $0, recursively: true) != nil
            }
            if hasRequiredFaceRig {
                scene.rootNode.addChildNode(importedCharacter)
                importedCharacter.runAction(.repeatForever(.sequence([
                    .moveBy(x: 0, y: 0.018, z: 0, duration: 1.8),
                    .moveBy(x: 0, y: -0.018, z: 0, duration: 1.8)
                ])))
                return scene
            }
            // Reject incomplete exports instead of silently presenting a model
            // that cannot respond to gaze, mood, or speech animation.
        }

        let character = SCNNode()
        character.name = "sadan-character"
        scene.rootNode.addChildNode(character)

        let skin = UIColor(red: 0.91, green: 0.78, blue: 0.75, alpha: 1)
        let hair = UIColor(red: 0.045, green: 0.025, blue: 0.075, alpha: 1)
        let outfit = UIColor(red: 0.075, green: 0.045, blue: 0.12, alpha: 1)
        let purple = UIColor(red: 0.48, green: 0.25, blue: 0.85, alpha: 1)

        let body = capsule(radius: 0.32, height: 0.92, color: outfit)
        body.position = SCNVector3(0, 0.93, 0)
        body.name = "sadan-body"
        character.addChildNode(body)

        let collar = sphere(radius: 0.17, color: skin)
        collar.position = SCNVector3(0, 1.48, 0.015)
        character.addChildNode(collar)

        let dress = SCNCone(topRadius: 0.27, bottomRadius: 0.58, height: 0.88)
        dress.firstMaterial?.diffuse.contents = outfit
        dress.firstMaterial?.roughness.contents = 0.82
        let dressNode = SCNNode(geometry: dress)
        dressNode.position = SCNVector3(0, 0.62, 0)
        character.addChildNode(dressNode)

        for side: Float in [-1, 1] {
            let arm = capsule(radius: 0.105, height: 0.82, color: outfit)
            arm.position = SCNVector3(side * 0.39, 1.12, 0)
            arm.eulerAngles.z = side * -0.22
            character.addChildNode(arm)

            let leg = capsule(radius: 0.13, height: 0.78, color: UIColor(red: 0.12, green: 0.075, blue: 0.17, alpha: 1))
            leg.position = SCNVector3(side * 0.19, 0.02, 0)
            character.addChildNode(leg)

            let hairTail = capsule(radius: 0.13, height: 1.25, color: hair)
            hairTail.position = SCNVector3(side * 0.37, 1.93, -0.02)
            hairTail.eulerAngles.z = side * -0.08
            hairTail.name = "sadan-hair-tail-\(side)"
            character.addChildNode(hairTail)
            hairTail.runAction(.repeatForever(.sequence([
                .rotateBy(x: 0, y: 0, z: CGFloat(side) * 0.045, duration: 1.7),
                .rotateBy(x: 0, y: 0, z: CGFloat(side) * -0.09, duration: 3.4),
                .rotateBy(x: 0, y: 0, z: CGFloat(side) * 0.045, duration: 1.7)
            ])))
        }

        let face = SCNNode()
        face.name = "sadan-face"
        face.position = SCNVector3(0, 2.02, 0.04)
        character.addChildNode(face)

        let head = sphere(radius: 0.43, color: skin)
        head.scale = SCNVector3(0.88, 1.12, 0.82)
        face.addChildNode(head)

        let hairCap = sphere(radius: 0.46, color: hair)
        hairCap.scale = SCNVector3(1.0, 0.72, 0.9)
        hairCap.position = SCNVector3(0, 0.27, -0.035)
        face.addChildNode(hairCap)

        let fringe = SCNSphere(radius: 0.22)
        fringe.firstMaterial?.diffuse.contents = hair
        let fringeNode = SCNNode(geometry: fringe)
        fringeNode.scale = SCNVector3(1.55, 0.48, 0.8)
        fringeNode.position = SCNVector3(0, 0.19, 0.31)
        face.addChildNode(fringeNode)

        for side: Float in [-1, 1] {
            let eye = sphere(radius: 0.035, color: UIColor(red: 0.10, green: 0.055, blue: 0.12, alpha: 1))
            eye.name = side < 0 ? "sadan-eye-left" : "sadan-eye-right"
            eye.scale = SCNVector3(1, 1.45, 0.55)
            eye.position = SCNVector3(side * 0.145, -0.015, 0.354)
            face.addChildNode(eye)
            eye.runAction(.repeatForever(.sequence([
                .wait(duration: 2.8 + Double(side + 1) * 0.35),
                .customAction(duration: 0.09) { node, elapsed in
                    node.scale.y = 1.45 * (1 - Float(elapsed / 0.09) * 0.92)
                },
                .customAction(duration: 0.12) { node, elapsed in
                    node.scale.y = 1.45 * (0.08 + Float(elapsed / 0.12) * 0.92)
                }
            ])), forKey: "idle-blink")
            let highlight = sphere(radius: 0.012, color: .white)
            highlight.position = SCNVector3(side * 0.145 - 0.008, -0.002, 0.373)
            face.addChildNode(highlight)
        }

        let mouth = SCNTorus(ringRadius: 0.025, pipeRadius: 0.008)
        mouth.firstMaterial?.diffuse.contents = UIColor(red: 0.48, green: 0.18, blue: 0.25, alpha: 1)
        let mouthNode = SCNNode(geometry: mouth)
        mouthNode.name = "sadan-mouth"
        mouthNode.position = SCNVector3(0, -0.16, 0.36)
        mouthNode.scale = SCNVector3(1.5, 0.55, 0.45)
        face.addChildNode(mouthNode)

        let bow = SCNSphere(radius: 0.12)
        bow.firstMaterial?.diffuse.contents = purple
        let bowNode = SCNNode(geometry: bow)
        bowNode.scale = SCNVector3(1.6, 0.55, 0.5)
        bowNode.position = SCNVector3(0.29, 0.57, 0.02)
        face.addChildNode(bowNode)

        character.runAction(.repeatForever(.sequence([
            .moveBy(x: 0, y: 0.035, z: 0, duration: 1.8),
            .moveBy(x: 0, y: -0.035, z: 0, duration: 1.8)
        ])))

        return scene
    }

    private static func sphere(radius: CGFloat, color: UIColor) -> SCNNode {
        let geometry = SCNSphere(radius: radius)
        geometry.segmentCount = 24
        geometry.firstMaterial?.diffuse.contents = color
        geometry.firstMaterial?.roughness.contents = 0.72
        return SCNNode(geometry: geometry)
    }

    private static func capsule(radius: CGFloat, height: CGFloat, color: UIColor) -> SCNNode {
        let geometry = SCNCapsule(capRadius: radius, height: height)
        geometry.radialSegmentCount = 16
        geometry.firstMaterial?.diffuse.contents = color
        geometry.firstMaterial?.roughness.contents = 0.78
        return SCNNode(geometry: geometry)
    }
}
