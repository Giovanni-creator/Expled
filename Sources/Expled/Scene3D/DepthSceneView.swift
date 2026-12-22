import AppKit
import SceneKit
import SwiftUI

struct DepthSceneView: NSViewRepresentable {
    @ObservedObject var viewModel: ExpledViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel)
    }

    func makeNSView(context: Context) -> InteractiveSCNView {
        let scnView = InteractiveSCNView()
        scnView.scene = context.coordinator.scene
        scnView.pointOfView = context.coordinator.cameraNode
        scnView.backgroundColor = viewModel.theme.sceneBackgroundNSColor
        scnView.antialiasingMode = .multisampling4X
        scnView.autoenablesDefaultLighting = false
        scnView.allowsCameraControl = false
        scnView.delegate = context.coordinator
        scnView.interactionDelegate = context.coordinator

        context.coordinator.scnView = scnView
        context.coordinator.updateViewportSize(scnView.bounds.size)
        context.coordinator.applyThemeAtmosphere()
        context.coordinator.syncScene(animated: false)
        return scnView
    }

    func updateNSView(_ nsView: InteractiveSCNView, context: Context) {
        context.coordinator.viewModel = viewModel
        context.coordinator.updateViewportSize(nsView.bounds.size)
        context.coordinator.handleUpdates()
    }

    @MainActor
    final class Coordinator: NSObject, SCNSceneRendererDelegate, InteractiveSCNViewDelegate {
        var viewModel: ExpledViewModel
        weak var scnView: InteractiveSCNView?

        let scene = SCNScene()
        let cameraRig = SCNNode()
        let cameraNode = SCNNode()

        // Dedicated environment roots so Frontal 3D has a real depth tunnel and Map has a grounded 2D/topographic floor
        private let frontalTunnelRoot = SCNNode()
        private let mapEnvironmentRoot = SCNNode()
        private let layersRoot = SCNNode()
        private let xRayRoot = SCNNode()
        private let mapRoot = SCNNode()

        // Frontal Z-depth layout constants (slightly larger, airy minimalist cards for razor-sharp readability)
        private let layerSpacing: CGFloat = 38.0
        private let cardWidth: CGFloat = 2.65
        private let cardHeight: CGFloat = 1.92
        private let cardDepth: CGFloat = 0.08
        private let spacingX: CGFloat = 3.02
        private let spacingY: CGFloat = 2.28
        private let columns: Int = 4

        // Top-down 3D topographic branch map layout constants
        private let mapNodeWidth: CGFloat = 2.55
        private let mapNodeDepth: CGFloat = 1.02
        private let mapSpacingX: CGFloat = 2.95
        private let mapSpacingZ: CGFloat = 3.25

        // Viewport-aware auto-fit distance
        private var viewportSize: CGSize = CGSize(width: 800, height: 650)

        // Frontal camera state
        private var panX: CGFloat = 0
        private var panY: CGFloat = 0
        private var zoomOffset: CGFloat = 0
        private var orbitYaw: CGFloat = 0
        private var orbitPitch: CGFloat = -0.04

        // Top-down topographic map camera state
        private var mapPanX: CGFloat = 0
        private var mapPanZ: CGFloat = -3.0
        private var mapHeight: CGFloat = 18.5
        private var mapTilt: CGFloat = 0.34
        private var mapYaw: CGFloat = 0.0

        // Tracking state for diffing
        private var lastRenderedStackSignature: String = ""
        private var lastXRaySignature: String = ""
        private var lastActiveDepth: Int = -1
        private var lastCameraMode: CameraMode = .frontalDepth
        private var lastTheme: VisualTheme = .matteDark
        private var lastSelectedURL: URL?
        private var lastResetToken: UUID = UUID()
        private var lastZoomActionID: UUID?
        private var hoveredURL: URL?
        private var hoveredXRayURL: URL?
        private var hoveredMapURL: URL?

        // Frontal node lookup tables
        private var cardNodesByURL: [URL: SCNNode] = [:]
        private var cardBaseZByURL: [URL: CGFloat] = [:]
        private var cardLensMetaByURL: [URL: (badge: String?, sub: String?, heat: Double)] = [:]
        private var itemsByNodeName: [String: FileItem] = [:]
        private var layerIndexByNodeName: [String: Int] = [:]

        // X-Ray node lookup tables
        private var xRayNodesByURL: [URL: SCNNode] = [:]
        private var xRayItemsByNodeName: [String: FileItem] = [:]

        // Top-down map node lookup tables
        private var mapNodesByURL: [URL: SCNNode] = [:]
        private var mapMetaByURL: [URL: (name: String, depth: Int, childCount: Int, metricLabel: String?, elevation: Double, height: CGFloat)] = [:]
        private var mapURLByNodeName: [String: URL] = [:]
        private var mapCenterForCurrentURL: SCNVector3 = SCNVector3(0, 0, -2)

        private let smoothCurve = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)

        init(viewModel: ExpledViewModel) {
            self.viewModel = viewModel
            self.lastTheme = viewModel.theme
            super.init()
            setupScene()
        }

        /// Disables mipmap blurring on UI text textures while keeping 16x anisotropic linear filtering for razor-sharp Retina text!
        private func configureCrispMaterial(_ mat: SCNMaterial) {
            mat.diffuse.mipFilter = .none
            mat.diffuse.minificationFilter = .linear
            mat.diffuse.magnificationFilter = .linear
            mat.diffuse.maxAnisotropy = 16
        }

        private func configureFloorGridMaterial(_ mat: SCNMaterial) {
            mat.diffuse.mipFilter = .linear
            mat.diffuse.minificationFilter = .linear
            mat.diffuse.magnificationFilter = .linear
            mat.diffuse.maxAnisotropy = 8
        }

        private func setupScene() {
            let camera = SCNCamera()
            camera.fieldOfView = 48
            camera.zNear = 0.2
            camera.zFar = 360
            cameraNode.camera = camera
            cameraNode.position = SCNVector3(0, 0.2, 14.0)
            cameraRig.addChildNode(cameraNode)
            scene.rootNode.addChildNode(cameraRig)

            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 720
            ambient.light?.color = NSColor(calibratedWhite: 0.88, alpha: 1.0)
            scene.rootNode.addChildNode(ambient)

            let keyLight = SCNNode()
            keyLight.light = SCNLight()
            keyLight.light?.type = .directional
            keyLight.light?.intensity = 650
            keyLight.light?.color = NSColor(calibratedWhite: 0.96, alpha: 1.0)
            keyLight.eulerAngles = SCNVector3(-0.62, 0.35, 0)
            scene.rootNode.addChildNode(keyLight)

            scene.rootNode.addChildNode(frontalTunnelRoot)
            scene.rootNode.addChildNode(mapEnvironmentRoot)
            scene.rootNode.addChildNode(layersRoot)
            scene.rootNode.addChildNode(xRayRoot)
            scene.rootNode.addChildNode(mapRoot)

            mapEnvironmentRoot.isHidden = true
            mapRoot.isHidden = true

            applyThemeAtmosphere()
        }

        func applyThemeAtmosphere() {
            let theme = viewModel.theme
            let bg = theme.sceneBackgroundNSColor
            scene.background.contents = bg
            scene.fogColor = bg
            scene.fogStartDistance = 36.0
            scene.fogEndDistance = 135.0
            scene.fogDensityExponent = 1.15
            scnView?.backgroundColor = bg

            cameraNode.camera?.wantsHDR = theme.wantsBloom
            cameraNode.camera?.bloomIntensity = theme.bloomIntensity
            cameraNode.camera?.bloomThreshold = 0.72

            rebuildFrontalTunnel(theme: theme)
            rebuildMapGroundEnvironment(theme: theme)
        }

        /// Ultra-minimalist 3D Depth Atmosphere: quiet horizon grid + 2 clean floor guide rails + subtle layer depth ticks (zero wireframe clutter!)
        private func rebuildFrontalTunnel(theme: VisualTheme) {
            frontalTunnelRoot.childNodes.forEach { $0.removeFromParentNode() }

            // Whisper-subtle perspective floor plane running deep along -Z
            let floorPlane = SCNPlane(width: 96, height: 480)
            let floorMat = SCNMaterial()
            floorMat.diffuse.contents = CardTextureRenderer.renderGridTexture(theme: theme)
            floorMat.diffuse.wrapS = .repeat
            floorMat.diffuse.wrapT = .repeat
            floorMat.diffuse.contentsTransform = SCNMatrix4MakeScale(16, 80, 1)
            configureFloorGridMaterial(floorMat)
            floorMat.isDoubleSided = true
            floorMat.lightingModel = .constant
            floorMat.transparency = theme == .neon ? 0.18 : 0.10
            floorPlane.materials = [floorMat]
            let floorNode = SCNNode(geometry: floorPlane)
            floorNode.eulerAngles = SCNVector3(-CGFloat.pi / 2, 0, 0)
            floorNode.position = SCNVector3(0, -6.2, -200)
            frontalTunnelRoot.addChildNode(floorNode)

            // Two minimalist hairline floor rails running into -Z for clean depth parallax
            let railMat = SCNMaterial()
            railMat.diffuse.contents = theme.tunnelRibNSColor.withAlphaComponent(theme == .neon ? 0.34 : 0.16)
            if theme == .neon || theme == .retro {
                railMat.emission.contents = theme.primaryAccentNSColor.withAlphaComponent(0.20)
            }
            railMat.lightingModel = .constant

            for rx: CGFloat in [-6.8, 6.8] {
                let rail = SCNNode(geometry: SCNBox(width: 0.022, height: 0.022, length: 440, chamferRadius: 0))
                rail.geometry?.materials = [railMat]
                rail.position = SCNVector3(rx, -5.8, -190)
                frontalTunnelRoot.addChildNode(rail)
            }

            // Quiet depth ticks along the floor rails every 19 units (subtle motion cue when diving in Z)
            let tickMat = SCNMaterial()
            tickMat.diffuse.contents = theme.primaryAccentNSColor.withAlphaComponent(theme == .neon ? 0.35 : 0.16)
            tickMat.lightingModel = .constant
            var z: CGFloat = 0.0
            while z >= -360.0 {
                let tick = SCNNode(geometry: SCNBox(width: 13.6, height: 0.016, length: 0.016, chamferRadius: 0))
                tick.geometry?.materials = [tickMat]
                tick.position = SCNVector3(0, -5.8, z)
                frontalTunnelRoot.addChildNode(tick)
                z -= 19.0
            }
        }

        /// Dedicated 2D/Topographic ground plane resting flush at y = 0 directly beneath all topographic towers
        private func rebuildMapGroundEnvironment(theme: VisualTheme) {
            mapEnvironmentRoot.childNodes.forEach { $0.removeFromParentNode() }

            let ground = SCNPlane(width: 440, height: 440)
            let groundMat = SCNMaterial()
            groundMat.diffuse.contents = CardTextureRenderer.renderTopographicGroundTexture(theme: theme)
            groundMat.diffuse.wrapS = .repeat
            groundMat.diffuse.wrapT = .repeat
            groundMat.diffuse.contentsTransform = SCNMatrix4MakeScale(88, 88, 1)
            configureFloorGridMaterial(groundMat)
            groundMat.isDoubleSided = true
            groundMat.lightingModel = .constant
            groundMat.transparency = theme == .neon ? 0.52 : 0.42
            ground.materials = [groundMat]

            let groundNode = SCNNode(geometry: ground)
            groundNode.eulerAngles = SCNVector3(-CGFloat.pi / 2, 0, 0)
            groundNode.position = SCNVector3(0, -0.02, -45)
            mapEnvironmentRoot.addChildNode(groundNode)

            // Crisp architectural origin axes (X and Z lines crossing at the tree root)
            let axisMat = SCNMaterial()
            axisMat.diffuse.contents = theme.primaryAccentNSColor.withAlphaComponent(0.32)
            if theme == .neon || theme == .retro {
                axisMat.emission.contents = theme.primaryAccentNSColor.withAlphaComponent(0.25)
            }
            axisMat.lightingModel = .constant

            let xAxis = SCNNode(geometry: SCNBox(width: 340, height: 0.015, length: 0.035, chamferRadius: 0))
            xAxis.geometry?.materials = [axisMat]
            xAxis.position = SCNVector3(0, -0.005, 0)

            let zAxis = SCNNode(geometry: SCNBox(width: 0.035, height: 0.015, length: 340, chamferRadius: 0))
            zAxis.geometry?.materials = [axisMat]
            zAxis.position = SCNVector3(0, -0.005, -60)

            mapEnvironmentRoot.addChildNode(xAxis)
            mapEnvironmentRoot.addChildNode(zAxis)
        }

        func updateViewportSize(_ size: CGSize) {
            guard size.width > 50, size.height > 50 else { return }
            let changed = abs(size.width - viewportSize.width) > 4 || abs(size.height - viewportSize.height) > 4
            viewportSize = size
            if changed && viewModel.cameraMode == .frontalDepth {
                moveCameraToCurrentMode(animated: true, duration: 0.22)
            }
        }

        private func autoFitFrontalDistance() -> CGFloat {
            let aspect = max(0.65, viewportSize.width / max(1.0, viewportSize.height))
            let fovRad = 48.0 * CGFloat.pi / 180.0
            let tanHalfV = tan(fovRad / 2.0)
            let tanHalfH = tanHalfV * aspect

            let effectiveColumns: CGFloat = viewModel.spatialLens == .clusters ? 5.2 : CGFloat(columns)
            let contentHalfWidth = ((effectiveColumns - 1) * spacingX + cardWidth) / 2.0 + 0.65
            let neededForWidth = contentHalfWidth / max(0.25, tanHalfH)
            let neededForHeight: CGFloat = 5.1 / tanHalfV
            return max(11.4, min(24.5, max(neededForWidth, neededForHeight)))
        }

        func handleUpdates() {
            let signature = computeSignature()
            let xRaySig = computeXRaySignature()
            let depthChanged = lastActiveDepth != viewModel.activeDepthIndex
            let modeChanged = lastCameraMode != viewModel.cameraMode
            let themeChanged = lastTheme != viewModel.theme
            let resetTriggered = lastResetToken != viewModel.cameraResetToken

            if themeChanged {
                lastTheme = viewModel.theme
                applyThemeAtmosphere()
            }

            if resetTriggered {
                lastResetToken = viewModel.cameraResetToken
                if viewModel.cameraMode == .frontalDepth {
                    panX = 0
                    panY = 0
                    zoomOffset = 0
                    orbitYaw = 0
                    orbitPitch = -0.04
                } else {
                    mapPanX = mapCenterForCurrentURL.x
                    mapPanZ = mapCenterForCurrentURL.z
                    mapHeight = 18.5
                    mapTilt = 0.34
                    mapYaw = 0.0
                }
                moveCameraToCurrentMode(animated: true, duration: 0.42)
            }

            if let zoom = viewModel.zoomAction, zoom.id != lastZoomActionID {
                lastZoomActionID = zoom.id
                if viewModel.cameraMode == .topDownMap {
                    mapHeight = max(7.5, min(135.0, mapHeight + zoom.delta * 5.8))
                } else {
                    zoomOffset = max(-7.5, min(14.0, zoomOffset + zoom.delta * 2.2))
                }
                moveCameraToCurrentMode(animated: true, duration: 0.22)
            }

            if modeChanged {
                lastCameraMode = viewModel.cameraMode
                hoveredURL = nil
                hoveredXRayURL = nil
                hoveredMapURL = nil

                if viewModel.cameraMode == .topDownMap {
                    rebuildTopDownBranchMap()
                    frontalTunnelRoot.isHidden = true
                    layersRoot.isHidden = true
                    xRayRoot.isHidden = true
                    mapEnvironmentRoot.isHidden = false
                    mapRoot.isHidden = false
                    mapPanX = mapCenterForCurrentURL.x
                    mapPanZ = mapCenterForCurrentURL.z
                    mapHeight = 18.5
                    mapTilt = 0.34
                    mapYaw = 0.0
                    moveCameraToCurrentMode(animated: true, duration: 0.58)
                } else {
                    mapEnvironmentRoot.isHidden = true
                    mapRoot.isHidden = true
                    frontalTunnelRoot.isHidden = false
                    layersRoot.isHidden = false
                    xRayRoot.isHidden = false
                    panX = 0
                    panY = 0
                    zoomOffset = 0
                    orbitYaw = 0
                    orbitPitch = -0.04
                    lastRenderedStackSignature = signature
                    lastActiveDepth = viewModel.activeDepthIndex
                    syncScene(animated: false)
                    rebuildXRayOverlay()
                    moveCameraToCurrentMode(animated: true, duration: 0.58)
                }
                return
            }

            if viewModel.cameraMode == .topDownMap {
                if signature != lastRenderedStackSignature || themeChanged {
                    lastRenderedStackSignature = signature
                    rebuildTopDownBranchMap()
                }
                return
            }

            if signature != lastRenderedStackSignature || themeChanged {
                lastRenderedStackSignature = signature
                if depthChanged {
                    panX = 0
                    panY = 0
                    zoomOffset = 0
                    hoveredURL = nil
                }
                lastActiveDepth = viewModel.activeDepthIndex
                syncScene(animated: depthChanged)
                lastXRaySignature = xRaySig
                rebuildXRayOverlay()
            } else if depthChanged {
                lastActiveDepth = viewModel.activeDepthIndex
                panX = 0
                panY = 0
                zoomOffset = 0
                hoveredURL = nil
                moveCameraToCurrentMode(animated: true, duration: 0.48)
            } else if xRaySig != lastXRaySignature {
                lastXRaySignature = xRaySig
                rebuildXRayOverlay()
            }

            if lastSelectedURL != viewModel.selectedItem?.url {
                let previous = lastSelectedURL
                lastSelectedURL = viewModel.selectedItem?.url
                refreshCardHighlight(for: previous)
                refreshCardHighlight(for: lastSelectedURL)
            }
        }

        private func computeSignature() -> String {
            let stackPart = viewModel.depthStack.map { layer in
                "\(layer.id.uuidString):\(layer.depthIndex):\(layer.items.count):\(layer.items.prefix(5).map(\.name).joined(separator: ","))"
            }.joined(separator: "|")
            let displayedPart = viewModel.displayedItems.map(\.url.path).joined(separator: ";")
            return "\(stackPart)#\(viewModel.activeDepthIndex)#\(viewModel.searchQuery)#\(viewModel.isRecursiveSearch)#\(displayedPart)#\(viewModel.treeRoot.url.path)#\(viewModel.spatialLens.rawValue)#\(viewModel.topographyMetric.rawValue)#\(viewModel.metricsRevision)#\(viewModel.theme.rawValue)#\(viewModel.mapStructureRevision)#\(viewModel.mapMaxDepth)#\(viewModel.duplicateRevision)"
        }

        private func computeXRaySignature() -> String {
            let folder = viewModel.xRayFolderURL?.path ?? ""
            let items = viewModel.xRayItems.map(\.url.path).joined(separator: ";")
            return "\(folder)#\(items)#\(viewModel.theme.rawValue)"
        }

        // MARK: - Frontal Z-Depth Scene + Spatial Lenses

        func syncScene(animated: Bool) {
            layersRoot.childNodes.forEach { $0.removeFromParentNode() }
            cardNodesByURL.removeAll()
            cardBaseZByURL.removeAll()
            cardLensMetaByURL.removeAll()
            itemsByNodeName.removeAll()
            layerIndexByNodeName.removeAll()

            let activeIdx = viewModel.activeDepthIndex
            for (idx, layer) in viewModel.depthStack.enumerated() {
                if idx < activeIdx || idx - activeIdx > 3 { continue }
                let isActive = (idx == activeIdx)
                let items = isActive ? viewModel.displayedItems : Array(layer.items.prefix(16))
                let layerNode = buildLayerNode(
                    layer: layer,
                    items: items,
                    stackIndex: idx,
                    isActive: isActive
                )
                layersRoot.addChildNode(layerNode)
            }

            moveCameraToCurrentMode(animated: animated, duration: 0.48)
        }

        private func buildLayerNode(
            layer: DepthLayer,
            items: [FileItem],
            stackIndex: Int,
            isActive: Bool
        ) -> SCNNode {
            let theme = viewModel.theme
            let container = SCNNode()
            let zPos = -CGFloat(layer.depthIndex) * layerSpacing
            container.position = SCNVector3(0, 0, zPos)

            let lensTag: String? = isActive && viewModel.spatialLens != .normal
                ? "Lente: \(viewModel.spatialLens.rawValue) · \(items.count)"
                : nil

            let headerPlane = SCNPlane(width: 9.6, height: 0.94)
            let headerMat = SCNMaterial()
            headerMat.diffuse.contents = CardTextureRenderer.renderLayerHeader(
                title: layer.title,
                depthIndex: layer.depthIndex,
                itemCount: items.count,
                isActive: isActive,
                theme: theme,
                subtitleTag: lensTag
            )
            configureCrispMaterial(headerMat)
            headerMat.lightingModel = .constant
            headerMat.isDoubleSided = true
            headerPlane.materials = [headerMat]

            let headerNode = SCNNode(geometry: headerPlane)
            headerNode.position = SCNVector3(0, 4.10, 0)
            headerNode.name = "layer-header-\(stackIndex)"
            layerIndexByNodeName[headerNode.name!] = stackIndex
            container.addChildNode(headerNode)

            if items.isEmpty && isActive {
                let emptyPlane = SCNPlane(width: 6.0, height: 1.25)
                let emptyMat = SCNMaterial()
                emptyMat.diffuse.contents = CardTextureRenderer.renderEmptyMessage(
                    viewModel.searchQuery.isEmpty ? "Carpeta vacía" : "Sin resultados para «\(viewModel.searchQuery)»",
                    theme: theme
                )
                configureCrispMaterial(emptyMat)
                emptyMat.lightingModel = .constant
                emptyPlane.materials = [emptyMat]
                let emptyNode = SCNNode(geometry: emptyPlane)
                emptyNode.position = SCNVector3(0, 0.5, 0)
                container.addChildNode(emptyNode)
                return container
            }

            if isActive && viewModel.spatialLens == .clusters {
                populateClusterIslands(in: container, items: items)
                return container
            }

            let maxLogSize: Double = {
                guard isActive && viewModel.spatialLens == .size else { return 1.0 }
                let maxBytes = items.map { viewModel.effectiveSize(for: $0) }.max() ?? 1
                return max(1.0, log10(Double(max(1024, maxBytes))))
            }()

            let cols = min(columns, max(1, items.count))
            let totalWidth = CGFloat(cols - 1) * spacingX

            for (index, item) in items.enumerated() {
                let col = index % columns
                let row = index / columns
                let x = CGFloat(col) * spacingX - totalWidth / 2.0
                let y = 2.10 - CGFloat(row) * spacingY

                var baseZ: CGFloat = 0
                var extrusion: CGFloat = item.isNavigableFolder ? cardDepth * 1.45 : cardDepth
                var lensBadge: String? = nil
                var overrideSub: String? = nil
                var heat: Double = 0
                var cardOpacity: CGFloat = isActive ? theme.cardOpacity : 0.32

                if isActive {
                    let dupCount = viewModel.duplicateCount(for: item)

                    switch viewModel.spatialLens {
                    case .normal, .clusters:
                        if dupCount > 0 {
                            lensBadge = item.isNavigableFolder ? "\(dupCount) DUP" : "×\(dupCount) COPIAS"
                            heat = 0.62
                        }
                    case .recency:
                        lensBadge = dupCount > 0 && !item.isNavigableFolder ? "×\(dupCount) · \(item.recencyLabel)" : item.recencyLabel
                        switch item.recencyBucket {
                        case 0: baseZ = 2.15
                        case 1: baseZ = 0.55
                        case 2: baseZ = -1.35
                        default:
                            baseZ = -3.40
                            cardOpacity = theme.cardOpacity * 0.68
                        }
                    case .size:
                        let bytes = viewModel.effectiveSize(for: item)
                        let logVal = log10(Double(max(1024, bytes)))
                        let ratio = max(0.0, min(1.0, (logVal - 3.0) / max(1.0, maxLogSize - 3.0)))
                        extrusion = 0.16 + CGFloat(ratio) * 2.55
                        baseZ = extrusion / 2.0
                        heat = ratio
                        if item.isNavigableFolder {
                            if let metric = viewModel.folderMetricsCache[item.url.standardizedFileURL] {
                                overrideSub = metric.formattedSize
                                lensBadge = dupCount > 0 ? "\(dupCount) DUP" : (ratio > 0.65 ? "PESADO" : nil)
                            } else {
                                overrideSub = "Calculando..."
                            }
                        } else if dupCount > 0 {
                            lensBadge = "×\(dupCount) COPIAS"
                        } else if ratio > 0.65 {
                            lensBadge = "PESADO"
                        }
                    case .duplicates:
                        if dupCount > 0 {
                            baseZ = 2.25
                            heat = 0.85
                            if item.isNavigableFolder {
                                lensBadge = "\(dupCount) DUP"
                                overrideSub = dupCount == 1 ? "1 archivo repetido dentro" : "\(dupCount) archivos repetidos dentro"
                            } else {
                                lensBadge = "×\(dupCount) COPIAS"
                                let extraBytes = item.size * Int64(max(0, dupCount - 1))
                                let extraStr = ByteCountFormatter.string(fromByteCount: extraBytes, countStyle: .file)
                                overrideSub = "\(item.formattedSize) · +\(extraStr) extra"
                            }
                        } else {
                            baseZ = -3.40
                            cardOpacity = theme.cardOpacity * 0.28
                        }
                    }
                }

                let cardNode = makeCardNode(
                    item: item,
                    isActive: isActive,
                    depthLength: extrusion,
                    lensBadge: lensBadge,
                    overrideSubtitle: overrideSub,
                    heatIntensity: heat
                )
                cardNode.position = SCNVector3(x, y, baseZ)
                cardNode.opacity = cardOpacity
                container.addChildNode(cardNode)

                if isActive {
                    registerActiveCard(cardNode, item: item, baseZ: baseZ, badge: lensBadge, sub: overrideSub, heat: heat)
                } else if let name = cardNode.name {
                    layerIndexByNodeName[name] = stackIndex
                }
            }

            return container
        }

        private func populateClusterIslands(in container: SCNNode, items: [FileItem]) {
            let theme = viewModel.theme
            let groupOrder = ["Carpetas", "Imágenes", "Documentos", "Código", "Multimedia", "Otros"]
            var grouped: [String: [FileItem]] = [:]
            for item in items {
                grouped[item.clusterGroupTitle, default: []].append(item)
            }
            let activeGroups = groupOrder.compactMap { key -> (String, [FileItem])? in
                guard let list = grouped[key], !list.isEmpty else { return nil }
                return (key, list)
            }
            guard !activeGroups.isEmpty else { return }

            let islandSpacing: CGFloat = 3.15
            let totalWidth = CGFloat(activeGroups.count - 1) * islandSpacing

            for (gIdx, group) in activeGroups.enumerated() {
                let x = CGFloat(gIdx) * islandSpacing - totalWidth / 2.0

                let plaque = SCNPlane(width: 2.55, height: 0.44)
                let mat = SCNMaterial()
                mat.diffuse.contents = CardTextureRenderer.renderClusterHeader(title: group.0, count: group.1.count, theme: theme)
                configureCrispMaterial(mat)
                mat.lightingModel = .constant
                plaque.materials = [mat]
                let plaqueNode = SCNNode(geometry: plaque)
                plaqueNode.position = SCNVector3(x, 3.18, 0.25)
                container.addChildNode(plaqueNode)

                for (rowIdx, item) in group.1.enumerated() {
                    let y = 1.85 - CGFloat(rowIdx) * spacingY
                    let cardNode = makeCardNode(
                        item: item,
                        isActive: true,
                        depthLength: item.isNavigableFolder ? cardDepth * 1.45 : cardDepth,
                        lensBadge: nil,
                        overrideSubtitle: nil,
                        heatIntensity: 0
                    )
                    cardNode.position = SCNVector3(x, y, 0)
                    cardNode.opacity = theme.cardOpacity
                    container.addChildNode(cardNode)
                    registerActiveCard(cardNode, item: item, baseZ: 0, badge: nil, sub: nil, heat: 0)
                }
            }
        }

        private func registerActiveCard(
            _ cardNode: SCNNode,
            item: FileItem,
            baseZ: CGFloat,
            badge: String?,
            sub: String?,
            heat: Double
        ) {
            cardNodesByURL[item.url] = cardNode
            cardBaseZByURL[item.url] = baseZ
            cardLensMetaByURL[item.url] = (badge: badge, sub: sub, heat: heat)
            if let name = cardNode.name {
                itemsByNodeName[name] = item
            }
            if viewModel.selectedItem?.url == item.url {
                cardNode.position.z = baseZ + 0.45
            }

            let theme = viewModel.theme
            ThumbnailCache.shared.loadThumbnail(for: item.url) { [weak self, weak cardNode] thumb in
                guard let self, let cardNode, self.viewModel.theme == theme else { return }
                let selected = self.viewModel.selectedItem?.url == item.url
                let hovered = self.hoveredURL == item.url
                self.applyCardTexture(
                    to: cardNode,
                    item: item,
                    icon: thumb,
                    isSelected: selected,
                    isHovered: hovered,
                    isDimmed: false,
                    isXRay: false,
                    lensBadge: badge,
                    overrideSubtitle: sub,
                    heatIntensity: heat
                )
            }
        }

        // MARK: - Rayos X en Profundidad

        private func rebuildXRayOverlay() {
            xRayRoot.childNodes.forEach { $0.removeFromParentNode() }
            xRayNodesByURL.removeAll()
            xRayItemsByNodeName.removeAll()

            let theme = viewModel.theme

            guard viewModel.cameraMode == .frontalDepth,
                  let xRayFolder = viewModel.xRayFolderURL,
                  let sourceNode = cardNodesByURL[xRayFolder] else {
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.22
                for (url, node) in cardNodesByURL {
                    if viewModel.spatialLens == .recency,
                       let item = viewModel.displayedItems.first(where: { $0.url == url }),
                       item.recencyBucket == 3 {
                        node.opacity = theme.cardOpacity * 0.68
                    } else {
                        node.opacity = theme.cardOpacity
                    }
                }
                SCNTransaction.commit()
                return
            }

            let activeLayerZ = -CGFloat(viewModel.currentLayer?.depthIndex ?? 0) * layerSpacing
            let xRayZ = activeLayerZ - 5.4

            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.25
            for (url, node) in cardNodesByURL {
                node.opacity = (url == xRayFolder) ? theme.cardOpacity : 0.22
            }
            SCNTransaction.commit()

            let items = viewModel.xRayItems
            let container = SCNNode()
            container.position = SCNVector3(0, 0, xRayZ)

            let header = SCNPlane(width: 7.4, height: 0.80)
            let hMat = SCNMaterial()
            hMat.diffuse.contents = CardTextureRenderer.renderLayerHeader(
                title: "Rayos X · \(xRayFolder.lastPathComponent)",
                depthIndex: (viewModel.currentLayer?.depthIndex ?? 0) + 1,
                itemCount: items.count,
                isActive: true,
                theme: theme,
                subtitleTag: "Clic directo para saltar · Espacio: cerrar"
            )
            configureCrispMaterial(hMat)
            hMat.lightingModel = .constant
            header.materials = [hMat]
            let hNode = SCNNode(geometry: header)
            hNode.position = SCNVector3(0, 3.25, 0)
            container.addChildNode(hNode)

            let srcWorld = SCNVector3(sourceNode.position.x, sourceNode.position.y, activeLayerZ)
            let rayMat = SCNMaterial()
            rayMat.diffuse.contents = theme.primaryAccentNSColor.withAlphaComponent(0.32)
            if theme == .neon || theme == .retro {
                rayMat.emission.contents = theme.primaryAccentNSColor.withAlphaComponent(0.28)
            }
            rayMat.lightingModel = .constant

            let targets: [SCNVector3] = [
                SCNVector3(-4.6, 2.7, xRayZ),
                SCNVector3(4.6, 2.7, xRayZ),
                SCNVector3(-4.6, -2.5, xRayZ),
                SCNVector3(4.6, -2.5, xRayZ)
            ]
            for endPt in targets {
                xRayRoot.addChildNode(make3DLineBeam(from: srcWorld, to: endPt, thickness: 0.022, material: rayMat))
            }

            if items.isEmpty {
                let emptyPlane = SCNPlane(width: 5.2, height: 1.1)
                let eMat = SCNMaterial()
                eMat.diffuse.contents = CardTextureRenderer.renderEmptyMessage("Carpeta interior vacía", theme: theme)
                configureCrispMaterial(eMat)
                eMat.lightingModel = .constant
                emptyPlane.materials = [eMat]
                let eNode = SCNNode(geometry: emptyPlane)
                eNode.position = SCNVector3(0, 0.5, 0)
                container.addChildNode(eNode)
            } else {
                let xCols = min(4, max(1, items.count))
                let xSpaceX: CGFloat = 2.38
                let xSpaceY: CGFloat = 1.78
                let totalW = CGFloat(xCols - 1) * xSpaceX

                for (idx, item) in items.enumerated() {
                    let col = idx % 4
                    let row = idx / 4
                    let x = CGFloat(col) * xSpaceX - totalW / 2.0
                    let y = 1.65 - CGFloat(row) * xSpaceY

                    let card = makeCardNode(
                        item: item,
                        isActive: true,
                        depthLength: 0.10,
                        lensBadge: "RAYOS X",
                        overrideSubtitle: nil,
                        heatIntensity: 0,
                        isXRay: true
                    )
                    card.scale = SCNVector3(0.86, 0.86, 0.86)
                    card.position = SCNVector3(x, y, 0)
                    card.name = "xray-\(UUID().uuidString)"
                    container.addChildNode(card)

                    xRayNodesByURL[item.url] = card
                    xRayItemsByNodeName[card.name!] = item

                    ThumbnailCache.shared.loadThumbnail(for: item.url) { [weak self, weak card] thumb in
                        guard let self, let card, self.viewModel.theme == theme else { return }
                        let hovered = self.hoveredXRayURL == item.url
                        self.applyCardTexture(
                            to: card,
                            item: item,
                            icon: thumb,
                            isSelected: false,
                            isHovered: hovered,
                            isDimmed: false,
                            isXRay: true,
                            lensBadge: "RAYOS X",
                            overrideSubtitle: nil,
                            heatIntensity: 0
                        )
                    }
                }
            }

            container.opacity = 0.0
            xRayRoot.addChildNode(container)

            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.30
            SCNTransaction.animationTimingFunction = smoothCurve
            container.opacity = 1.0
            SCNTransaction.commit()
        }

        private func make3DLineBeam(from a: SCNVector3, to b: SCNVector3, thickness: CGFloat, material: SCNMaterial) -> SCNNode {
            let dx = b.x - a.x
            let dy = b.y - a.y
            let dz = b.z - a.z
            let dist = sqrt(dx * dx + dy * dy + dz * dz)
            let cyl = SCNCylinder(radius: thickness, height: max(0.01, dist))
            cyl.materials = [material]
            let node = SCNNode(geometry: cyl)
            node.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
            node.look(at: b, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 1, 0))
            return node
        }

        private func makePortalFrame(isActive: Bool, theme: VisualTheme) -> SCNNode {
            let group = SCNNode()
            let width: CGFloat = 12.6
            let height: CGFloat = 9.4
            let thickness: CGFloat = isActive ? 0.042 : 0.025

            let mat = SCNMaterial()
            mat.diffuse.contents = theme.primaryAccentNSColor.withAlphaComponent(isActive ? (theme == .neon ? 0.52 : 0.25) : 0.10)
            if isActive && (theme == .neon || theme == .retro) {
                mat.emission.contents = theme.primaryAccentNSColor.withAlphaComponent(0.32)
            }
            mat.lightingModel = .constant

            let top = SCNNode(geometry: SCNBox(width: width, height: thickness, length: thickness, chamferRadius: 0))
            top.geometry?.materials = [mat]
            top.position = SCNVector3(0, 4.75, -0.3)

            let bottom = SCNNode(geometry: SCNBox(width: width, height: thickness, length: thickness, chamferRadius: 0))
            bottom.geometry?.materials = [mat]
            bottom.position = SCNVector3(0, -4.65, -0.3)

            let left = SCNNode(geometry: SCNBox(width: thickness, height: height, length: thickness, chamferRadius: 0))
            left.geometry?.materials = [mat]
            left.position = SCNVector3(-width / 2, 0.05, -0.3)

            let right = SCNNode(geometry: SCNBox(width: thickness, height: height, length: thickness, chamferRadius: 0))
            right.geometry?.materials = [mat]
            right.position = SCNVector3(width / 2, 0.05, -0.3)

            group.addChildNode(top)
            group.addChildNode(bottom)
            group.addChildNode(left)
            group.addChildNode(right)
            return group
        }

        private func makeCardNode(
            item: FileItem,
            isActive: Bool,
            depthLength: CGFloat,
            lensBadge: String?,
            overrideSubtitle: String?,
            heatIntensity: Double,
            isXRay: Bool = false
        ) -> SCNNode {
            let theme = viewModel.theme
            let box = SCNBox(
                width: cardWidth,
                height: cardHeight,
                length: depthLength,
                chamferRadius: theme == .retro ? 0.015 : 0.045
            )

            let sideMat = SCNMaterial()
            switch theme {
            case .matteDark:
                if heatIntensity > 0.45 {
                    let h = CGFloat(min(1.0, heatIntensity))
                    sideMat.diffuse.contents = NSColor(calibratedRed: 0.24 + 0.14 * h, green: 0.20 + 0.06 * h, blue: 0.18, alpha: 1.0)
                } else if isXRay {
                    sideMat.diffuse.contents = NSColor(calibratedRed: 0.16, green: 0.21, blue: 0.28, alpha: 1.0)
                } else {
                    sideMat.diffuse.contents = NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.18, alpha: 1.0)
                }
                sideMat.roughness.contents = 0.72
            case .neon:
                let accent = theme.categoryAccent(for: item.category)
                sideMat.diffuse.contents = accent.withAlphaComponent(0.32)
                sideMat.emission.contents = accent.withAlphaComponent(0.16)
                sideMat.roughness.contents = 0.35
            case .glass:
                sideMat.diffuse.contents = NSColor(calibratedRed: 0.62, green: 0.76, blue: 0.90, alpha: 0.35)
                sideMat.specular.contents = NSColor.white
                sideMat.shininess = 0.9
                sideMat.transparency = 0.55
            case .retro:
                sideMat.diffuse.contents = NSColor(calibratedRed: 0.08, green: 0.28, blue: 0.14, alpha: 1.0)
                sideMat.emission.contents = NSColor(calibratedRed: 0.05, green: 0.18, blue: 0.09, alpha: 1.0)
            }

            let frontMat = SCNMaterial()
            frontMat.lightingModel = .constant
            let initialIcon = ThumbnailCache.shared.cachedOrSystemIcon(for: item.url)
            let isSelected = isActive && !isXRay && viewModel.selectedItem?.url == item.url
            frontMat.diffuse.contents = CardTextureRenderer.renderCard(
                item: item,
                icon: initialIcon,
                isSelected: isSelected,
                isHovered: false,
                theme: theme,
                isDimmed: !isActive,
                isXRay: isXRay,
                lensBadge: lensBadge,
                overrideSubtitle: overrideSubtitle,
                heatIntensity: heatIntensity
            )
            configureCrispMaterial(frontMat)

            box.materials = [frontMat, sideMat, sideMat, sideMat, sideMat, sideMat]

            let node = SCNNode(geometry: box)
            node.name = "card-\(UUID().uuidString)"
            return node
        }

        private func applyCardTexture(
            to node: SCNNode,
            item: FileItem,
            icon: NSImage,
            isSelected: Bool,
            isHovered: Bool,
            isDimmed: Bool,
            isXRay: Bool,
            lensBadge: String?,
            overrideSubtitle: String?,
            heatIntensity: Double
        ) {
            guard let box = node.geometry as? SCNBox, let frontMat = box.materials.first else { return }
            frontMat.diffuse.contents = CardTextureRenderer.renderCard(
                item: item,
                icon: icon,
                isSelected: isSelected,
                isHovered: isHovered,
                theme: viewModel.theme,
                isDimmed: isDimmed,
                isXRay: isXRay,
                lensBadge: lensBadge,
                overrideSubtitle: overrideSubtitle,
                heatIntensity: heatIntensity
            )
            configureCrispMaterial(frontMat)
        }

        private func refreshCardHighlight(for url: URL?) {
            guard let url, let node = cardNodesByURL[url],
                  let item = viewModel.displayedItems.first(where: { $0.url == url }) else {
                return
            }
            let isSelected = viewModel.selectedItem?.url == url
            let isHovered = hoveredURL == url
            let baseZ = cardBaseZByURL[url] ?? 0
            let meta = cardLensMetaByURL[url]
            let icon = ThumbnailCache.shared.cachedOrSystemIcon(for: url)
            applyCardTexture(
                to: node,
                item: item,
                icon: icon,
                isSelected: isSelected,
                isHovered: isHovered,
                isDimmed: false,
                isXRay: false,
                lensBadge: meta?.badge,
                overrideSubtitle: meta?.sub,
                heatIntensity: meta?.heat ?? 0
            )

            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.16
            SCNTransaction.animationTimingFunction = smoothCurve
            node.position.z = baseZ + (isSelected ? 0.50 : (isHovered ? 0.30 : 0.0))
            node.scale = isSelected
                ? SCNVector3(1.035, 1.035, 1.035)
                : (isHovered ? SCNVector3(1.018, 1.018, 1.018) : SCNVector3(1, 1, 1))
            SCNTransaction.commit()
        }

        private func refreshXRayHighlight(for url: URL?) {
            guard let url, let node = xRayNodesByURL[url],
                  let item = viewModel.xRayItems.first(where: { $0.url == url }) else {
                return
            }
            let isHovered = hoveredXRayURL == url
            let icon = ThumbnailCache.shared.cachedOrSystemIcon(for: url)
            applyCardTexture(
                to: node,
                item: item,
                icon: icon,
                isSelected: false,
                isHovered: isHovered,
                isDimmed: false,
                isXRay: true,
                lensBadge: "RAYOS X",
                overrideSubtitle: nil,
                heatIntensity: 0
            )
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.14
            SCNTransaction.animationTimingFunction = smoothCurve
            node.position.z = isHovered ? 0.45 : 0.0
            node.scale = isHovered ? SCNVector3(0.92, 0.92, 0.92) : SCNVector3(0.86, 0.86, 0.86)
            SCNTransaction.commit()
        }

        // MARK: - Stylized Topographic 3D Branch Map (Resting Flush on 2D Ground Plane y = 0)

        private final class MapLayoutNode {
            let treeNode: FolderTreeNode
            let depth: Int
            var children: [MapLayoutNode] = []
            var leafWeight: CGFloat = 1
            var x: CGFloat = 0
            var z: CGFloat = 0

            init(treeNode: FolderTreeNode, depth: Int) {
                self.treeNode = treeNode
                self.depth = depth
            }
        }

        private func rebuildTopDownBranchMap() {
            mapRoot.childNodes.forEach { $0.removeFromParentNode() }
            mapNodesByURL.removeAll()
            mapMetaByURL.removeAll()
            mapURLByNodeName.removeAll()

            let theme = viewModel.theme
            var nodeBudget = 500
            var collectedURLs: [URL] = []

            // True Breadth-First (BFS) layout build so ALL sibling branches expand evenly level-by-level
            // instead of 1-2 big branches consuming the entire node budget first.
            let rootLayout = MapLayoutNode(treeNode: viewModel.treeRoot, depth: 0)
            collectedURLs.append(viewModel.treeRoot.url.standardizedFileURL)
            let maxDepthLimit = max(12, viewModel.mapMaxDepth + 2)

            var bfsQueue: [MapLayoutNode] = [rootLayout]
            var queueIdx = 0
            while queueIdx < bfsQueue.count && nodeBudget > 0 {
                let current = bfsQueue[queueIdx]
                queueIdx += 1
                guard current.depth < maxDepthLimit else { continue }

                let shouldShowChildren = current.depth == 0 || current.treeNode.isExpanded
                if shouldShowChildren, let subNodes = current.treeNode.children {
                    for sub in subNodes.prefix(24) {
                        if nodeBudget <= 0 { break }
                        nodeBudget -= 1
                        let childLayout = MapLayoutNode(treeNode: sub, depth: current.depth + 1)
                        current.children.append(childLayout)
                        collectedURLs.append(sub.url.standardizedFileURL)
                        bfsQueue.append(childLayout)
                    }
                }
            }

            let maxMapDupCount: Int = {
                guard viewModel.topographyMetric == .duplicates else { return 1 }
                return max(1, collectedURLs.map { viewModel.duplicateCountInSubtree(of: $0) }.max() ?? 1)
            }()

            let maxMapLogBytes: Double = {
                let maxB = collectedURLs.compactMap { viewModel.folderMetricsCache[$0]?.totalSize }.max() ?? 1024
                return max(4.0, log10(Double(max(1024, maxB))))
            }()

            func computeWeights(_ node: MapLayoutNode) -> CGFloat {
                if node.children.isEmpty {
                    node.leafWeight = 1.0
                    return 1.0
                }
                let total = node.children.reduce(CGFloat(0)) { $0 + computeWeights($1) }
                node.leafWeight = max(1.0, total)
                return node.leafWeight
            }
            _ = computeWeights(rootLayout)

            func assignPositions(_ node: MapLayoutNode, minX: CGFloat) {
                let span = node.leafWeight * mapSpacingX
                node.x = minX + span / 2.0
                node.z = -CGFloat(node.depth) * mapSpacingZ

                var cursorX = minX
                for child in node.children {
                    assignPositions(child, minX: cursorX)
                    cursorX += child.leafWeight * mapSpacingX
                }
            }
            let totalSpan = rootLayout.leafWeight * mapSpacingX
            assignPositions(rootLayout, minX: -totalSpan / 2.0)

            let currentPath = viewModel.currentURL.standardizedFileURL.path
            mapCenterForCurrentURL = SCNVector3(rootLayout.x, 0, rootLayout.z - 2.5)

            func isOnActivePath(_ url: URL) -> Bool {
                let path = url.standardizedFileURL.path
                if path == currentPath { return true }
                if path == "/" { return true }
                return currentPath.hasPrefix(path + "/")
            }

            func renderNodes(_ layout: MapLayoutNode) {
                let url = layout.treeNode.url.standardizedFileURL
                let isCurrent = (url.path == currentPath)
                let onPath = isOnActivePath(url)
                let childCount = layout.treeNode.children?.count ?? 0
                let metric = viewModel.folderMetricsCache[url]

                let elevationRatio: Double
                let metricLabel: String?
                switch viewModel.topographyMetric {
                case .activity:
                    elevationRatio = metric?.recencyScore ?? (onPath ? 0.45 : 0.16)
                    metricLabel = metric?.recencyTag ?? (childCount > 0 ? "\(childCount) ramas" : nil)
                case .size:
                    if let m = metric {
                        let logVal = log10(Double(max(1024, m.totalSize)))
                        elevationRatio = max(0.08, min(1.0, (logVal - 3.0) / max(1.0, maxMapLogBytes - 3.0)))
                        metricLabel = m.formattedSize
                    } else {
                        elevationRatio = 0.14
                        metricLabel = "…"
                    }
                case .duplicates:
                    let dups = viewModel.duplicateCountInSubtree(of: url)
                    if dups > 0 {
                        let ratio = log10(Double(dups) + 1.0) / max(0.301, log10(Double(maxMapDupCount) + 1.0))
                        elevationRatio = max(0.32, min(1.0, ratio))
                        metricLabel = dups == 1 ? "1 dup" : "\(dups) dup"
                    } else {
                        elevationRatio = 0.04
                        metricLabel = viewModel.isScanningDuplicates ? "…" : nil
                    }
                }

                let towerHeight: CGFloat = 0.28 + CGFloat(elevationRatio) * 3.25

                if isCurrent {
                    mapCenterForCurrentURL = SCNVector3(layout.x, 0, layout.z)
                }

                // 1) Architectural Base Pedestal sitting flush on y = 0 ground plane
                let basePad = SCNBox(width: mapNodeWidth + 0.24, height: 0.06, length: mapNodeDepth + 0.24, chamferRadius: 0.02)
                let padMat = SCNMaterial()
                padMat.diffuse.contents = isCurrent
                    ? theme.primaryAccentNSColor.withAlphaComponent(0.55)
                    : theme.primaryAccentNSColor.withAlphaComponent(0.18 + 0.16 * CGFloat(elevationRatio))
                if theme == .neon || theme == .retro {
                    padMat.emission.contents = theme.primaryAccentNSColor.withAlphaComponent(isCurrent ? 0.45 : 0.15)
                }
                padMat.lightingModel = .constant
                basePad.materials = [padMat]
                let padNode = SCNNode(geometry: basePad)
                padNode.position = SCNVector3(layout.x, 0.03, layout.z)
                mapRoot.addChildNode(padNode)

                // 2) Extruded 3D Architectural Tower rising from base pedestal
                let tower = SCNBox(width: mapNodeWidth, height: towerHeight, length: mapNodeDepth, chamferRadius: theme == .retro ? 0.015 : 0.04)

                let sideMat = SCNMaterial()
                let e = CGFloat(elevationRatio)
                switch theme {
                case .matteDark:
                    if (viewModel.topographyMetric == .size && e > 0.55) || (viewModel.topographyMetric == .duplicates && e > 0.25) {
                        sideMat.diffuse.contents = NSColor(calibratedRed: 0.26 + 0.18 * e, green: 0.19 + 0.06 * e, blue: 0.15, alpha: 0.97)
                    } else {
                        sideMat.diffuse.contents = NSColor(calibratedRed: 0.13 + 0.08 * e, green: 0.15 + 0.10 * e, blue: 0.19 + 0.13 * e, alpha: 0.97)
                    }
                    sideMat.roughness.contents = 0.65
                case .neon:
                    let glowColor = ((viewModel.topographyMetric == .size && e > 0.55) || (viewModel.topographyMetric == .duplicates && e > 0.25)) ? theme.secondaryAccentNSColor : theme.primaryAccentNSColor
                    sideMat.diffuse.contents = NSColor(calibratedRed: 0.06, green: 0.09, blue: 0.18, alpha: 0.95)
                    sideMat.emission.contents = glowColor.withAlphaComponent(0.16 + 0.22 * e)
                    sideMat.roughness.contents = 0.30
                case .glass:
                    sideMat.diffuse.contents = NSColor(calibratedRed: 0.52, green: 0.68, blue: 0.86, alpha: 0.48)
                    sideMat.specular.contents = NSColor.white
                    sideMat.shininess = 0.85
                    sideMat.transparency = 0.62
                case .retro:
                    sideMat.diffuse.contents = NSColor(calibratedRed: 0.05, green: 0.18 + 0.14 * e, blue: 0.09, alpha: 0.96)
                    sideMat.emission.contents = theme.primaryAccentNSColor.withAlphaComponent(0.14 + 0.16 * e)
                }

                let topMat = SCNMaterial()
                topMat.lightingModel = .constant
                topMat.diffuse.contents = CardTextureRenderer.renderMapNode(
                    name: layout.treeNode.name,
                    depth: layout.depth,
                    isCurrent: isCurrent,
                    isOnActivePath: onPath,
                    isHovered: false,
                    childCount: childCount,
                    theme: theme,
                    metricLabel: metricLabel,
                    elevationRatio: elevationRatio
                )
                configureCrispMaterial(topMat)
                tower.materials = [sideMat, sideMat, sideMat, sideMat, topMat, sideMat]

                let node = SCNNode(geometry: tower)
                node.position = SCNVector3(layout.x, 0.06 + towerHeight / 2.0, layout.z)
                node.name = "map-\(UUID().uuidString)"

                // 3) Subtle glowing top-rim collar right under the cap face for crisp 3D architectural definition
                let rim = SCNBox(width: mapNodeWidth + 0.06, height: 0.045, length: mapNodeDepth + 0.06, chamferRadius: 0.01)
                let rimMat = SCNMaterial()
                let rimAccent = (viewModel.topographyMetric == .size && e > 0.6) ? theme.secondaryAccentNSColor : theme.primaryAccentNSColor
                rimMat.diffuse.contents = rimAccent.withAlphaComponent(isCurrent ? 0.95 : 0.42 + 0.30 * e)
                if theme == .neon || theme == .retro || isCurrent {
                    rimMat.emission.contents = rimAccent.withAlphaComponent(isCurrent ? 0.55 : 0.25)
                }
                rimMat.lightingModel = .constant
                rim.materials = [rimMat]
                let rimNode = SCNNode(geometry: rim)
                rimNode.position = SCNVector3(0, towerHeight / 2.0 - 0.03, 0)
                node.addChildNode(rimNode)

                mapRoot.addChildNode(node)

                mapNodesByURL[url] = node
                mapMetaByURL[url] = (
                    name: layout.treeNode.name,
                    depth: layout.depth,
                    childCount: childCount,
                    metricLabel: metricLabel,
                    elevation: elevationRatio,
                    height: towerHeight
                )
                mapURLByNodeName[node.name!] = url

                for child in layout.children {
                    let childOnPath = isOnActivePath(child.treeNode.url)
                    addBranchConnector(
                        from: SCNVector3(layout.x, 0.04, layout.z - mapNodeDepth * 0.5),
                        to: SCNVector3(child.x, 0.04, child.z + mapNodeDepth * 0.5),
                        highlighted: onPath && childOnPath,
                        theme: theme
                    )
                    renderNodes(child)
                }
            }
            renderNodes(rootLayout)

            // When in Topografía: Duplicados, draw glowing 3D parabolic arc bridges connecting towers that share identical files!
            if viewModel.topographyMetric == .duplicates && !viewModel.duplicateIndex.copiesByURL.isEmpty {
                addDuplicateBridges(theme: theme)
            }
        }

        private func addDuplicateBridges(theme: VisualTheme) {
            // Sort visible map node URLs deepest-first so each file maps to its closest visible branch tower
            let sortedTowerURLs = mapNodesByURL.keys.sorted { $0.path.count > $1.path.count }

            func towerForFile(_ fileURL: URL) -> URL? {
                let path = fileURL.standardizedFileURL.path
                for towerURL in sortedTowerURLs {
                    let tPath = towerURL.path
                    let prefix = tPath == "/" ? "/" : tPath + "/"
                    if path.hasPrefix(prefix) {
                        return towerURL
                    }
                }
                return nil
            }

            var seenGroups = Set<[URL]>()
            var bridgePairs = Set<String>()
            var drawn = 0
            let maxBridges = 42

            let bridgeMat = SCNMaterial()
            let arcColor = theme == .neon
                ? theme.secondaryAccentNSColor
                : NSColor(calibratedRed: 0.90, green: 0.66, blue: 0.42, alpha: 0.85)
            bridgeMat.diffuse.contents = arcColor
            bridgeMat.emission.contents = arcColor.withAlphaComponent(theme == .neon ? 0.55 : 0.28)
            bridgeMat.lightingModel = .constant

            for group in viewModel.duplicateIndex.copiesByURL.values {
                guard group.count >= 2, seenGroups.insert(group).inserted else { continue }
                let towers = Array(Set(group.compactMap { towerForFile($0) })).sorted { $0.path < $1.path }
                guard towers.count >= 2 else { continue }

                for i in 0..<(towers.count - 1) {
                    if drawn >= maxBridges { return }
                    let aURL = towers[i]
                    let bURL = towers[i + 1]
                    let key = "\(aURL.path)|\(bURL.path)"
                    guard bridgePairs.insert(key).inserted else { continue }
                    guard let nodeA = mapNodesByURL[aURL], let nodeB = mapNodesByURL[bURL],
                          let metaA = mapMetaByURL[aURL], let metaB = mapMetaByURL[bURL] else { continue }

                    let start = SCNVector3(nodeA.position.x, 0.06 + metaA.height, nodeA.position.z)
                    let end = SCNVector3(nodeB.position.x, 0.06 + metaB.height, nodeB.position.z)
                    drawParabolicArc(from: start, to: end, material: bridgeMat)
                    drawn += 1
                }
            }
        }

        private func drawParabolicArc(from a: SCNVector3, to b: SCNVector3, material: SCNMaterial) {
            let horizDist = hypot(b.x - a.x, b.z - a.z)
            let peakLift = max(2.2, min(11.0, horizDist * 0.24))
            let peakY = max(a.y, b.y) + peakLift
            let segments = 14

            var prev = a
            for step in 1...segments {
                let t = CGFloat(step) / CGFloat(segments)
                let x = a.x + (b.x - a.x) * t
                let z = a.z + (b.z - a.z) * t
                let linearY = a.y + (b.y - a.y) * t
                let parabola = 4.0 * t * (1.0 - t)
                let y = linearY + (peakY - linearY) * parabola
                let curr = SCNVector3(x, y, z)
                mapRoot.addChildNode(make3DLineBeam(from: prev, to: curr, thickness: 0.036, material: material))
                prev = curr
            }
        }

        private func addBranchConnector(from start: SCNVector3, to end: SCNVector3, highlighted: Bool, theme: VisualTheme) {
            let midZ = (start.z + end.z) / 2.0
            let thickness: CGFloat = highlighted ? 0.07 : 0.04
            let mat = SCNMaterial()
            mat.diffuse.contents = highlighted
                ? theme.primaryAccentNSColor.withAlphaComponent(0.92)
                : theme.gridLineNSColor.withAlphaComponent(0.55)
            if highlighted && (theme == .neon || theme == .retro) {
                mat.emission.contents = theme.primaryAccentNSColor.withAlphaComponent(0.45)
            }
            mat.lightingModel = .constant

            addBeam(from: start, to: SCNVector3(start.x, start.y, midZ), thickness: thickness, material: mat)
            addBeam(from: SCNVector3(start.x, start.y, midZ), to: SCNVector3(end.x, end.y, midZ), thickness: thickness, material: mat)
            addBeam(from: SCNVector3(end.x, end.y, midZ), to: end, thickness: thickness, material: mat)
        }

        private func addBeam(from a: SCNVector3, to b: SCNVector3, thickness: CGFloat, material: SCNMaterial) {
            let dx = b.x - a.x
            let dz = b.z - a.z
            let length = hypot(dx, dz)
            guard length > 0.01 else { return }

            let box: SCNBox
            if abs(dx) >= abs(dz) {
                box = SCNBox(width: length + thickness, height: thickness, length: thickness, chamferRadius: 0)
            } else {
                box = SCNBox(width: thickness, height: thickness, length: length + thickness, chamferRadius: 0)
            }
            box.materials = [material]
            let beam = SCNNode(geometry: box)
            beam.position = SCNVector3((a.x + b.x) / 2.0, (a.y + b.y) / 2.0, (a.z + b.z) / 2.0)
            mapRoot.addChildNode(beam)
        }

        private func refreshMapNodeHighlight(for url: URL?) {
            guard let url, let node = mapNodesByURL[url], let meta = mapMetaByURL[url],
                  let box = node.geometry as? SCNBox, box.materials.count > 4 else {
                return
            }
            let currentPath = viewModel.currentURL.standardizedFileURL.path
            let isCurrent = url.path == currentPath
            let onPath = isCurrent || url.path == "/" || currentPath.hasPrefix(url.path + "/")
            let isHovered = hoveredMapURL == url

            box.materials[4].diffuse.contents = CardTextureRenderer.renderMapNode(
                name: meta.name,
                depth: meta.depth,
                isCurrent: isCurrent,
                isOnActivePath: onPath,
                isHovered: isHovered,
                childCount: meta.childCount,
                theme: viewModel.theme,
                metricLabel: meta.metricLabel,
                elevationRatio: meta.elevation
            )
            configureCrispMaterial(box.materials[4])

            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.14
            SCNTransaction.animationTimingFunction = smoothCurve
            node.position.y = 0.06 + (meta.height / 2.0) + (isHovered ? 0.22 : 0.0)
            node.scale = isHovered ? SCNVector3(1.04, 1.02, 1.04) : SCNVector3(1, 1, 1)
            SCNTransaction.commit()
        }

        // MARK: - Unified Camera Motion

        private func moveCameraToCurrentMode(animated: Bool, duration: CFTimeInterval = 0.45) {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated ? duration : 0.0
            SCNTransaction.animationTimingFunction = smoothCurve

            if viewModel.cameraMode == .topDownMap {
                cameraRig.position = SCNVector3(mapPanX, 0.5, mapPanZ)
                cameraRig.eulerAngles = SCNVector3(-CGFloat.pi / 2.0 + mapTilt, mapYaw, 0)
                cameraNode.position = SCNVector3(0, 0, max(7.5, min(135.0, mapHeight)))
            } else {
                let depthIndex = viewModel.currentLayer?.depthIndex ?? 0
                let targetZ = -CGFloat(depthIndex) * layerSpacing
                let fitDist = autoFitFrontalDistance()

                cameraRig.position = SCNVector3(panX, panY, targetZ)
                cameraRig.eulerAngles = SCNVector3(orbitPitch, orbitYaw, 0)
                cameraNode.position = SCNVector3(0, 0.2, max(6.0, min(30.0, fitDist + zoomOffset)))
            }

            SCNTransaction.commit()
        }

        // MARK: - InteractiveSCNViewDelegate

        var isTopDownMapMode: Bool {
            viewModel.cameraMode == .topDownMap
        }

        func handleViewportResize(size: CGSize) {
            updateViewportSize(size)
        }

        func handleMapPanDrag(deltaX: CGFloat, deltaY: CGFloat) {
            guard viewModel.cameraMode == .topDownMap else { return }
            let scale = max(0.015, mapHeight / 540.0)
            mapPanX = max(-280.0, min(280.0, mapPanX - deltaX * scale))
            mapPanZ = max(-190.0, min(35.0, mapPanZ + deltaY * scale))
            moveCameraToCurrentMode(animated: false, duration: 0.0)
        }

        func handleClick(at point: CGPoint, clickCount: Int, optionPressed: Bool) {
            guard let scnView else { return }
            let hits = scnView.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])

            if viewModel.cameraMode == .topDownMap {
                if let hit = hits.first(where: { $0.node.name.flatMap({ mapURLByNodeName[$0] }) != nil }),
                   let name = hit.node.name,
                   let targetURL = mapURLByNodeName[name] {
                    if optionPressed {
                        viewModel.toggleBranchExpansionInMap(url: targetURL)
                    } else {
                        viewModel.selectFromTopDownMap(url: targetURL)
                    }
                }
                return
            }

            if let xHit = hits.first(where: { $0.node.name.flatMap({ xRayItemsByNodeName[$0] }) != nil }),
               let name = xHit.node.name,
               let xItem = xRayItemsByNodeName[name] {
                viewModel.activateXRayItem(xItem)
                return
            }

            if let cHit = hits.first(where: { $0.node.name.flatMap({ itemsByNodeName[$0] }) != nil }),
               let name = cHit.node.name,
               let item = itemsByNodeName[name] {
                if viewModel.xRayFolderURL != nil && viewModel.xRayFolderURL != item.url.standardizedFileURL {
                    viewModel.closeXRay()
                }
                viewModel.selectItem(item)
                if clickCount >= 2 {
                    viewModel.diveInto(item)
                }
                return
            }

            if let lHit = hits.first(where: { $0.node.name.flatMap({ layerIndexByNodeName[$0] }) != nil }),
               let name = lHit.node.name,
               let layerIndex = layerIndexByNodeName[name] {
                viewModel.jumpToDepthLayer(index: layerIndex)
                return
            }

            viewModel.closeXRay()
            viewModel.selectItem(nil)
        }

        func handleHover(at point: CGPoint) {
            guard let scnView else { return }
            let hits = scnView.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])

            if viewModel.cameraMode == .topDownMap {
                let newHover = hits.first(where: { $0.node.name.flatMap({ mapURLByNodeName[$0] }) != nil })?.node.name.flatMap { mapURLByNodeName[$0] }
                if newHover != hoveredMapURL {
                    let old = hoveredMapURL
                    hoveredMapURL = newHover
                    refreshMapNodeHighlight(for: old)
                    refreshMapNodeHighlight(for: newHover)
                }
                return
            }

            let newXHover = hits.first(where: { $0.node.name.flatMap({ xRayItemsByNodeName[$0] }) != nil })?.node.name.flatMap { xRayItemsByNodeName[$0]?.url }
            if newXHover != hoveredXRayURL {
                let old = hoveredXRayURL
                hoveredXRayURL = newXHover
                refreshXRayHighlight(for: old)
                refreshXRayHighlight(for: newXHover)
            }
            if newXHover != nil { return }

            let newHoverURL: URL?
            if let cHit = hits.first(where: { $0.node.name.flatMap({ itemsByNodeName[$0] }) != nil }),
               let name = cHit.node.name,
               let item = itemsByNodeName[name] {
                newHoverURL = item.url
                viewModel.hoveredItem = item
            } else {
                newHoverURL = nil
                viewModel.hoveredItem = nil
            }

            if newHoverURL != hoveredURL {
                let old = hoveredURL
                hoveredURL = newHoverURL
                refreshCardHighlight(for: old)
                refreshCardHighlight(for: newHoverURL)
            }
        }

        func handleScroll(deltaX: CGFloat, deltaY: CGFloat, optionPressed: Bool) {
            if viewModel.cameraMode == .topDownMap {
                if optionPressed {
                    mapHeight = max(7.5, min(135.0, mapHeight + deltaY * 0.34))
                } else {
                    let panScale = max(0.09, mapHeight / 195.0)
                    mapPanX = max(-280.0, min(280.0, mapPanX - deltaX * panScale))
                    mapPanZ = max(-190.0, min(35.0, mapPanZ - deltaY * panScale))
                }
                moveCameraToCurrentMode(animated: true, duration: 0.09)
                return
            }

            if optionPressed {
                zoomOffset = max(-7.5, min(14.0, zoomOffset + deltaY * 0.14))
            } else {
                panX = max(-14.0, min(14.0, panX - deltaX * 0.05))
                let rows = max(1, (viewModel.displayedItems.count + columns - 1) / columns)
                let minPanY = -CGFloat(max(0, rows - 3)) * spacingY - 2.0
                panY = max(minPanY, min(2.6, panY - deltaY * 0.07))
            }
            moveCameraToCurrentMode(animated: true, duration: 0.09)
        }

        func handleOrbitDrag(deltaX: CGFloat, deltaY: CGFloat) {
            if viewModel.cameraMode == .topDownMap {
                mapYaw = max(-0.85, min(0.85, mapYaw - deltaX * 0.005))
                mapTilt = max(0.05, min(0.95, mapTilt + deltaY * 0.005))
                moveCameraToCurrentMode(animated: true, duration: 0.08)
                return
            }
            orbitYaw = max(-0.55, min(0.55, orbitYaw - deltaX * 0.004))
            orbitPitch = max(-0.40, min(0.28, orbitPitch - deltaY * 0.004))
            moveCameraToCurrentMode(animated: true, duration: 0.08)
        }

        func handleKeyDown(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
            if keyCode == 48 {
                viewModel.toggleCameraMode()
                return true
            }

            if viewModel.cameraMode == .topDownMap {
                if keyCode == 53 {
                    viewModel.cameraMode = .frontalDepth
                    return true
                }
                return false
            }

            if keyCode == 49 {
                viewModel.toggleXRay()
                return true
            }

            if keyCode == 11, !modifiers.contains(.command), let sel = viewModel.selectedItem {
                viewModel.addToPocket(sel)
                return true
            }

            let items = viewModel.displayedItems

            if keyCode == 36 || keyCode == 76 {
                if let sel = viewModel.selectedItem {
                    viewModel.diveInto(sel)
                    return true
                }
            }

            if keyCode == 51 || keyCode == 53 {
                if viewModel.xRayFolderURL != nil && keyCode == 53 {
                    viewModel.closeXRay()
                    return true
                }
                if modifiers.contains(.command), let sel = viewModel.selectedItem {
                    viewModel.moveToTrash(sel)
                    return true
                }
                viewModel.stepBackInDepth()
                return true
            }

            guard !items.isEmpty else { return false }
            let currentIdx = items.firstIndex(where: { $0.url == viewModel.selectedItem?.url }) ?? -1
            var nextIdx = currentIdx

            switch keyCode {
            case 124: nextIdx = min(items.count - 1, currentIdx + 1)
            case 123: nextIdx = currentIdx <= 0 ? 0 : currentIdx - 1
            case 125: nextIdx = currentIdx < 0 ? 0 : min(items.count - 1, currentIdx + columns)
            case 126: nextIdx = currentIdx < 0 ? 0 : max(0, currentIdx - columns)
            default: return false
            }

            let target = items[nextIdx]
            viewModel.selectItem(target)
            let row = nextIdx / columns
            let desiredY = 2.10 - CGFloat(row) * spacingY
            if abs(desiredY - panY) > 3.0 {
                panY = desiredY
                moveCameraToCurrentMode(animated: true, duration: 0.25)
            }
            return true
        }

        func contextMenu(at point: CGPoint) -> NSMenu? {
            guard let scnView else { return nil }
            let hits = scnView.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
            let menu = NSMenu()

            // Context menu inside the 2D/3D Topographic Branch Map
            if viewModel.cameraMode == .topDownMap {
                if let hit = hits.first(where: { $0.node.name.flatMap({ mapURLByNodeName[$0] }) != nil }),
                   let name = hit.node.name,
                   let targetURL = mapURLByNodeName[name] {
                    let enter = NSMenuItem(title: "Entrar aquí en vista frontal 3D", action: #selector(ctxMapEnter), keyEquivalent: "")
                    enter.target = self
                    enter.representedObject = targetURL
                    menu.addItem(enter)

                    let expand = NSMenuItem(title: "Expandir / Contraer subramas (⌥+Clic)", action: #selector(ctxMapToggleBranch), keyEquivalent: "")
                    expand.target = self
                    expand.representedObject = targetURL
                    menu.addItem(expand)

                    let focusRoot = NSMenuItem(title: "Enfocar como raíz del Mapa", action: #selector(ctxMapFocusRoot), keyEquivalent: "")
                    focusRoot.target = self
                    focusRoot.representedObject = targetURL
                    menu.addItem(focusRoot)

                    menu.addItem(.separator())

                    let addPocket = NSMenuItem(title: "Agregar esta carpeta al Bolsillo Espacial", action: #selector(ctxMapAddFolderPocket), keyEquivalent: "")
                    addPocket.target = self
                    addPocket.representedObject = targetURL
                    menu.addItem(addPocket)

                    if !viewModel.pocketItems.isEmpty {
                        let count = viewModel.pocketItems.count
                        let moveHere = NSMenuItem(title: "Mover Bolsillo (\(count)) a esta carpeta", action: #selector(ctxMapMovePocketHere), keyEquivalent: "")
                        moveHere.target = self
                        moveHere.representedObject = targetURL
                        menu.addItem(moveHere)

                        let copyHere = NSMenuItem(title: "Copiar Bolsillo (\(count)) a esta carpeta", action: #selector(ctxMapCopyPocketHere), keyEquivalent: "")
                        copyHere.target = self
                        copyHere.representedObject = targetURL
                        menu.addItem(copyHere)

                        let groupHere = NSMenuItem(title: "Agrupar Bolsillo en nueva subcarpeta aquí...", action: #selector(ctxMapGroupPocketHere), keyEquivalent: "")
                        groupHere.target = self
                        groupHere.representedObject = targetURL
                        menu.addItem(groupHere)
                    }

                    menu.addItem(.separator())

                    let reveal = NSMenuItem(title: "Revelar en Finder", action: #selector(ctxMapReveal), keyEquivalent: "")
                    reveal.target = self
                    reveal.representedObject = targetURL
                    menu.addItem(reveal)
                } else {
                    let reset = NSMenuItem(title: "Centrar Mapa Topográfico", action: #selector(ctxResetCamera), keyEquivalent: "")
                    reset.target = self
                    menu.addItem(reset)

                    let fullHD = NSMenuItem(title: "Ver Mapa desde Macintosh HD /", action: #selector(ctxMapRootHD), keyEquivalent: "")
                    fullHD.target = self
                    menu.addItem(fullHD)

                    let back3D = NSMenuItem(title: "Volver a vista frontal 3D (Tab)", action: #selector(ctxToggleMap), keyEquivalent: "")
                    back3D.target = self
                    menu.addItem(back3D)
                }
                return menu
            }

            if let xHit = hits.first(where: { $0.node.name.flatMap({ xRayItemsByNodeName[$0] }) != nil }),
               let name = xHit.node.name,
               let xItem = xRayItemsByNodeName[name] {
                let jump = NSMenuItem(title: "Saltar directo aquí", action: #selector(ctxActivateXRay), keyEquivalent: "")
                jump.target = self
                jump.representedObject = xItem
                menu.addItem(jump)

                let pocket = NSMenuItem(title: "Agregar al Bolsillo Espacial", action: #selector(ctxAddPocket), keyEquivalent: "")
                pocket.target = self
                pocket.representedObject = xItem
                menu.addItem(pocket)
                return menu
            }

            if let cHit = hits.first(where: { $0.node.name.flatMap({ itemsByNodeName[$0] }) != nil }),
               let name = cHit.node.name,
               let item = itemsByNodeName[name] {
                viewModel.selectItem(item)

                let openTitle = item.isNavigableFolder ? "Entrar en profundidad" : "Abrir"
                let openItem = NSMenuItem(title: openTitle, action: #selector(ctxOpen), keyEquivalent: "")
                openItem.target = self
                openItem.representedObject = item
                menu.addItem(openItem)

                if item.isNavigableFolder {
                    let xRayItem = NSMenuItem(title: "Rayos X: ver interior en Z (Espacio)", action: #selector(ctxXRay), keyEquivalent: "")
                    xRayItem.target = self
                    xRayItem.representedObject = item
                    menu.addItem(xRayItem)
                }

                let pocketItem = NSMenuItem(title: "Agregar al Bolsillo Espacial (B)", action: #selector(ctxAddPocket), keyEquivalent: "")
                pocketItem.target = self
                pocketItem.representedObject = item
                menu.addItem(pocketItem)

                let finderItem = NSMenuItem(title: "Revelar en Finder", action: #selector(ctxReveal), keyEquivalent: "")
                finderItem.target = self
                finderItem.representedObject = item
                menu.addItem(finderItem)

                menu.addItem(.separator())

                let renameItem = NSMenuItem(title: "Renombrar...", action: #selector(ctxRename), keyEquivalent: "")
                renameItem.target = self
                renameItem.representedObject = item
                menu.addItem(renameItem)

                let copyItem = NSMenuItem(title: "Copiar", action: #selector(ctxCopy), keyEquivalent: "")
                copyItem.target = self
                copyItem.representedObject = item
                menu.addItem(copyItem)

                let cutItem = NSMenuItem(title: "Cortar (Mover)", action: #selector(ctxCut), keyEquivalent: "")
                cutItem.target = self
                cutItem.representedObject = item
                menu.addItem(cutItem)

                menu.addItem(.separator())

                let trashItem = NSMenuItem(title: "Enviar a la Papelera", action: #selector(ctxTrash), keyEquivalent: "")
                trashItem.target = self
                trashItem.representedObject = item
                menu.addItem(trashItem)
            } else {
                let mapToggle = NSMenuItem(title: "Ver Mapa 3D Topográfico (Tab)", action: #selector(ctxToggleMap), keyEquivalent: "")
                mapToggle.target = self
                menu.addItem(mapToggle)

                menu.addItem(.separator())

                let newFolder = NSMenuItem(title: "Nueva carpeta...", action: #selector(ctxNewFolder), keyEquivalent: "")
                newFolder.target = self
                menu.addItem(newFolder)

                let newFile = NSMenuItem(title: "Nuevo archivo...", action: #selector(ctxNewFile), keyEquivalent: "")
                newFile.target = self
                menu.addItem(newFile)

                if viewModel.clipboard != nil {
                    let paste = NSMenuItem(title: "Pegar aquí", action: #selector(ctxPaste), keyEquivalent: "")
                    paste.target = self
                    menu.addItem(paste)
                }

                menu.addItem(.separator())

                let back = NSMenuItem(title: "Subir un nivel (atrás)", action: #selector(ctxBack), keyEquivalent: "")
                back.target = self
                menu.addItem(back)

                let reset = NSMenuItem(title: "Centrar cámara 3D", action: #selector(ctxResetCamera), keyEquivalent: "")
                reset.target = self
                menu.addItem(reset)
            }

            return menu
        }

        @objc private func ctxOpen(_ sender: NSMenuItem) {
            if let item = sender.representedObject as? FileItem { viewModel.diveInto(item) }
        }
        @objc private func ctxXRay(_ sender: NSMenuItem) {
            if let item = sender.representedObject as? FileItem { viewModel.toggleXRay(for: item) }
        }
        @objc private func ctxActivateXRay(_ sender: NSMenuItem) {
            if let item = sender.representedObject as? FileItem { viewModel.activateXRayItem(item) }
        }
        @objc private func ctxAddPocket(_ sender: NSMenuItem) {
            if let item = sender.representedObject as? FileItem { viewModel.addToPocket(item) }
        }
        @objc private func ctxReveal(_ sender: NSMenuItem) {
            if let item = sender.representedObject as? FileItem { viewModel.revealInFinder(item) }
        }
        @objc private func ctxRename(_ sender: NSMenuItem) {
            if let item = sender.representedObject as? FileItem { viewModel.activeModal = .rename(item) }
        }
        @objc private func ctxCopy(_ sender: NSMenuItem) {
            if let item = sender.representedObject as? FileItem { viewModel.copyItem(item) }
        }
        @objc private func ctxCut(_ sender: NSMenuItem) {
            if let item = sender.representedObject as? FileItem { viewModel.cutItem(item) }
        }
        @objc private func ctxTrash(_ sender: NSMenuItem) {
            if let item = sender.representedObject as? FileItem { viewModel.moveToTrash(item) }
        }
        @objc private func ctxToggleMap() { viewModel.toggleCameraMode() }
        @objc private func ctxNewFolder() { viewModel.activeModal = .newFolder }
        @objc private func ctxNewFile() { viewModel.activeModal = .newFile }
        @objc private func ctxPaste() { viewModel.pasteClipboard() }
        @objc private func ctxBack() { viewModel.stepBackInDepth() }
        @objc private func ctxResetCamera() { viewModel.resetCamera() }

        @objc private func ctxMapEnter(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL {
                viewModel.pocketMapDropMode = .none
                viewModel.selectFromTopDownMap(url: url)
            }
        }
        @objc private func ctxMapToggleBranch(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL { viewModel.toggleBranchExpansionInMap(url: url) }
        }
        @objc private func ctxMapFocusRoot(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL { viewModel.focusBranchAsMapRoot(url: url) }
        }
        @objc private func ctxMapAddFolderPocket(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL { viewModel.addFolderURLToPocket(url) }
        }
        @objc private func ctxMapMovePocketHere(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL { viewModel.movePocketItems(to: url) }
        }
        @objc private func ctxMapCopyPocketHere(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL { viewModel.copyPocketItems(to: url) }
        }
        @objc private func ctxMapGroupPocketHere(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL { viewModel.activeModal = .groupPocket(url) }
        }
        @objc private func ctxMapReveal(_ sender: NSMenuItem) {
            if let url = sender.representedObject as? URL {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
        @objc private func ctxMapRootHD() {
            viewModel.focusBranchAsMapRoot(url: URL(fileURLWithPath: "/"))
        }
    }
}

@MainActor
protocol InteractiveSCNViewDelegate: AnyObject {
    var isTopDownMapMode: Bool { get }
    func handleViewportResize(size: CGSize)
    func handleClick(at point: CGPoint, clickCount: Int, optionPressed: Bool)
    func handleHover(at point: CGPoint)
    func handleScroll(deltaX: CGFloat, deltaY: CGFloat, optionPressed: Bool)
    func handleMapPanDrag(deltaX: CGFloat, deltaY: CGFloat)
    func handleOrbitDrag(deltaX: CGFloat, deltaY: CGFloat)
    func handleKeyDown(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool
    func contextMenu(at point: CGPoint) -> NSMenu?
}

final class InteractiveSCNView: SCNView {
    weak var interactionDelegate: InteractiveSCNViewDelegate?
    private var trackingAreaRef: NSTrackingArea?
    private var mouseDownLocation: CGPoint?
    private var lastDragLocation: CGPoint?
    private var didDrag: Bool = false
    private var isShiftOrbiting: Bool = false

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncRetinaScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncRetinaScale()
    }

    private func syncRetinaScale() {
        if let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor {
            wantsLayer = true
            layer?.contentsScale = scale
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        interactionDelegate?.handleViewportResize(size: newSize)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let loc = convert(event.locationInWindow, from: nil)
        mouseDownLocation = loc
        lastDragLocation = loc
        didDrag = false
        isShiftOrbiting = event.modifierFlags.contains(.shift)

        if interactionDelegate?.isTopDownMapMode == true && !isShiftOrbiting {
            NSCursor.closedHand.set()
            return
        }
        if !isShiftOrbiting {
            interactionDelegate?.handleClick(at: loc, clickCount: event.clickCount, optionPressed: event.modifierFlags.contains(.option))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        guard let last = lastDragLocation else { return }

        if isShiftOrbiting {
            interactionDelegate?.handleOrbitDrag(deltaX: loc.x - last.x, deltaY: loc.y - last.y)
            lastDragLocation = loc
            return
        }

        if interactionDelegate?.isTopDownMapMode == true {
            if let start = mouseDownLocation, hypot(loc.x - start.x, loc.y - start.y) > 4.0 {
                didDrag = true
            }
            NSCursor.closedHand.set()
            interactionDelegate?.handleMapPanDrag(deltaX: loc.x - last.x, deltaY: loc.y - last.y)
            lastDragLocation = loc
        }
    }

    override func mouseUp(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if interactionDelegate?.isTopDownMapMode == true && !isShiftOrbiting {
            if !didDrag {
                interactionDelegate?.handleClick(at: loc, clickCount: event.clickCount, optionPressed: event.modifierFlags.contains(.option))
            }
            if interactionDelegate?.isTopDownMapMode == true {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
        mouseDownLocation = nil
        lastDragLocation = nil
        didDrag = false
        isShiftOrbiting = false
    }

    override func mouseMoved(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if interactionDelegate?.isTopDownMapMode == true {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
        interactionDelegate?.handleHover(at: loc)
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    override func scrollWheel(with event: NSEvent) {
        let optionPressed = event.modifierFlags.contains(.option)
        interactionDelegate?.handleScroll(
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY,
            optionPressed: optionPressed
        )
    }

    override func keyDown(with event: NSEvent) {
        if interactionDelegate?.handleKeyDown(keyCode: event.keyCode, modifiers: event.modifierFlags) == true {
            return
        }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let loc = convert(event.locationInWindow, from: nil)
        return interactionDelegate?.contextMenu(at: loc)
    }
}
