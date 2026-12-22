import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: ExpledViewModel

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(viewModel: viewModel)
                .frame(width: viewModel.sidebarWidth)

            PanelResizeDivider(
                onDragDelta: { delta in
                    viewModel.sidebarWidth = min(480, max(190, viewModel.sidebarWidth + delta))
                },
                onDoubleClick: {
                    viewModel.sidebarWidth = 265
                }
            )
            .frame(width: 6)
            .frame(maxHeight: .infinity)

            VStack(spacing: 0) {
                topToolbar
                Divider().opacity(0.25)

                if viewModel.needsFullDiskAccessHint {
                    permissionBanner
                }

                ZStack {
                    if viewModel.viewMode == .depth3D {
                        DepthSceneView(viewModel: viewModel)
                    } else {
                        listFallbackView
                    }

                    // Top floating 3D Lens / Topography Pill
                    if viewModel.viewMode == .depth3D {
                        VStack {
                            top3DLensBar
                                .padding(.top, 12)
                            Spacer()
                        }
                    }

                    // Live Search Results overlay (works seamlessly in 3D, Topographic Map 2D, and List 2D!)
                    if !viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack {
                            HStack {
                                Spacer()
                                searchResultsOverlay
                                    .padding(.top, 10)
                                    .padding(.trailing, 14)
                            }
                            Spacer()
                        }
                    }

                    // Bottom floating Spatial Pocket + Toasts + 3D HUD overlay
                    VStack(spacing: 8) {
                        Spacer()

                        if let err = viewModel.errorToast {
                            toastPill(text: err, isError: true)
                        } else if let ok = viewModel.statusToast {
                            toastPill(text: ok, isError: false)
                        }

                        if !viewModel.pocketItems.isEmpty {
                            spatialPocketTray
                        }

                        if viewModel.viewMode == .depth3D {
                            bottom3DHUD
                        }
                    }
                    .padding(.bottom, 14)
                    .padding(.horizontal, 16)
                }

                Divider().opacity(0.25)
                pathFooterBar
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)

            if viewModel.showInspector {
                PanelResizeDivider(
                    onDragDelta: { delta in
                        viewModel.inspectorWidth = min(640, max(260, viewModel.inspectorWidth - delta))
                    },
                    onDoubleClick: {
                        viewModel.inspectorWidth = 350
                    }
                )
                .frame(width: 6)
                .frame(maxHeight: .infinity)
                InspectorView(viewModel: viewModel)
                    .frame(width: viewModel.inspectorWidth)
            }
        }
        .background(viewModel.theme.canvasColor)
        .sheet(item: $viewModel.activeModal) { modal in
            NamePromptSheet(modal: modal, text: $viewModel.modalInputText) { inputName in
                switch modal {
                case .newFolder:
                    viewModel.createFolder(named: inputName)
                case .newFile:
                    viewModel.createFile(named: inputName)
                case .rename(let item):
                    viewModel.renameItem(item, to: inputName)
                case .groupPocket(let destURL):
                    viewModel.groupPocketItemsIntoNewFolder(named: inputName, in: destURL)
                }
            }
        }
    }

    private var topToolbar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                // Navigation buttons
                HStack(spacing: 4) {
                    Button {
                        viewModel.stepBackInDepth()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Retroceder en profundidad (⌫)")

                    Button {
                        viewModel.stepForwardInDepth()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.activeDepthIndex >= viewModel.depthStack.count - 1)
                    .help("Avanzar en profundidad")
                }

                // Active folder title (clean, never collides with search — full path lives in footer)
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(viewModel.theme.accentColor)
                    Text(viewModel.currentLayer?.title ?? "Inicio")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Search bar + recursive toggle
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField(viewModel.isRecursiveSearch ? "Buscar archivos o carpetas..." : "Filtrar esta carpeta...", text: $viewModel.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .frame(width: 175)
                        .onSubmit {
                            if let first = viewModel.displayedItems.first {
                                viewModel.jumpToSearchResult(first)
                            }
                        }
                    if viewModel.isSearching {
                        ProgressView()
                            .scaleEffect(0.55)
                            .frame(width: 14, height: 14)
                    } else if !viewModel.searchQuery.isEmpty {
                        Button {
                            viewModel.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Toggle("Subcarpetas", isOn: $viewModel.isRecursiveSearch)
                        .toggleStyle(.button)
                        .controlSize(.mini)
                        .help("Activar búsqueda recursiva en subcarpetas")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                // File creation & clipboard
                Button {
                    viewModel.activeModal = .newFolder
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Nueva carpeta (⇧⌘N)")

                Button {
                    viewModel.activeModal = .newFile
                } label: {
                    Image(systemName: "doc.badge.plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Nuevo archivo (⌘N)")

                if let clip = viewModel.clipboard {
                    Button {
                        viewModel.pasteClipboard()
                    } label: {
                        Label(clip.isCut ? "Mover aquí" : "Pegar", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .help("Pegar «\(clip.item.name)» (⌘V)")
                }

                // Sort menu
                Menu {
                    ForEach(SortOption.allCases) { opt in
                        Button {
                            if viewModel.sortOption == opt {
                                viewModel.sortAscending.toggle()
                            } else {
                                viewModel.sortOption = opt
                                viewModel.sortAscending = true
                            }
                        } label: {
                            HStack {
                                Text(opt.rawValue)
                                if viewModel.sortOption == opt {
                                    Image(systemName: viewModel.sortAscending ? "arrow.up" : "arrow.down")
                                }
                            }
                        }
                    }
                    Divider()
                    Toggle("Mostrar archivos ocultos", isOn: $viewModel.showHiddenFiles)
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton)
                .frame(width: 26)
                .help("Ordenar y opciones")

                // 3D Top-Down Branch Map toggle
                if viewModel.viewMode == .depth3D {
                    Button {
                        viewModel.toggleCameraMode()
                    } label: {
                        Label(
                            viewModel.cameraMode == .topDownMap ? "Vista frontal" : "Mapa 3D",
                            systemImage: viewModel.cameraMode == .topDownMap ? "view.3d" : "point.3.connected.trianglepath.dotted"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Alternar vista cenital del árbol 3D (Tab)")
                }

                // Visual Theme Picker (Oscuro Mate / Neón / Cristal / Retro)
                Menu {
                    ForEach(VisualTheme.allCases) { option in
                        Button {
                            viewModel.theme = option
                        } label: {
                            HStack {
                                Image(systemName: option.symbolName)
                                Text(option.rawValue)
                                if viewModel.theme == option {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "paintpalette")
                }
                .menuStyle(.borderlessButton)
                .frame(width: 26)
                .help("Estilo visual: \(viewModel.theme.rawValue)")

                Picker("", selection: $viewModel.viewMode) {
                    ForEach(ViewMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 96)

                Button {
                    viewModel.showInspector.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Mostrar/ocultar inspector")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(viewModel.theme.toolbarColor)
    }

    private var permissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(.orange)
            Text("macOS restringió el acceso a esta carpeta. Otorga «Acceso total al disco» a Expled para navegar libremente por todo tu Mac.")
                .font(.system(size: 12))
            Spacer()
            Button("Abrir Ajustes de Privacidad") {
                viewModel.openFullDiskAccessSettings()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.18))
    }

    private var top3DLensBar: some View {
        HStack(spacing: 8) {
            if viewModel.cameraMode == .topDownMap {
                HStack(spacing: 6) {
                    Image(systemName: "mountain.2")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(white: 0.62))
                    Text("Topografía:")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(white: 0.62))

                    ForEach(TopographyMetric.allCases) { metric in
                        let isActive = viewModel.topographyMetric == metric
                        Button(metric.rawValue) {
                            viewModel.topographyMetric = metric
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(isActive ? Color.white.opacity(0.15) : Color.clear)
                        .foregroundStyle(isActive ? Color(white: 0.95) : Color(white: 0.66))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }

                    Divider().frame(height: 14)

                    HStack(spacing: 6) {
                        Text("Niveles:")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(white: 0.62))

                        Slider(
                            value: Binding(
                                get: { Double(viewModel.mapMaxDepth) },
                                set: { viewModel.mapMaxDepth = Int($0.rounded()) }
                            ),
                            in: 1...12,
                            step: 1
                        )
                        .frame(width: 112)
                        .controlSize(.mini)

                        Text("\(viewModel.mapMaxDepth)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(viewModel.theme.accentColor)
                            .frame(width: 20, alignment: .trailing)

                        if viewModel.mapDiscoveredCount > 0 {
                            Text("(\(viewModel.mapDiscoveredCount))")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Color(white: 0.56))
                        }
                    }

                    if viewModel.isLoadingMapBranches || viewModel.isScanningDuplicates {
                        ProgressView()
                            .scaleEffect(0.55)
                            .frame(width: 14, height: 14)
                    } else if viewModel.topographyMetric == .duplicates && viewModel.duplicateIndex.groupCount > 0 {
                        Text("\(viewModel.duplicateIndex.groupCount) grupos · \(viewModel.duplicateIndex.formattedWastedSpace)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(red: 0.88, green: 0.68, blue: 0.46))
                    }

                    Divider().frame(height: 14)

                    Button {
                        viewModel.focusBranchAsMapRoot(url: URL(fileURLWithPath: "/"))
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "internaldrive")
                                .font(.system(size: 10))
                            Text("Todo el Mac")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.08))
                        .foregroundStyle(Color(white: 0.88))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .help("Ver el mapa completo desde la raíz / del Mac")
                }
            } else {
                HStack(spacing: 3) {
                    ForEach(SpatialLens.allCases) { lens in
                        let isActive = viewModel.spatialLens == lens
                        Button {
                            viewModel.spatialLens = lens
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: lens.symbolName)
                                    .font(.system(size: 10))
                                Text(lens.rawValue)
                                    .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(isActive ? Color.white.opacity(0.15) : Color.clear)
                            .foregroundStyle(isActive ? Color(white: 0.95) : Color(white: 0.66))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if viewModel.isScanningDuplicates {
                    Divider().frame(height: 14)
                    HStack(spacing: 5) {
                        ProgressView()
                            .scaleEffect(0.55)
                            .frame(width: 14, height: 14)
                        Text("Buscando copias...")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                } else if viewModel.spatialLens == .duplicates || viewModel.duplicateIndex.groupCount > 0 {
                    Divider().frame(height: 14)
                    HStack(spacing: 6) {
                        if viewModel.duplicateIndex.groupCount > 0 {
                            Text("\(viewModel.duplicateIndex.groupCount) grupos · \(viewModel.duplicateIndex.formattedWastedSpace) extra")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(red: 0.88, green: 0.68, blue: 0.46))
                        } else {
                            Text("0 duplicados")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            viewModel.scanDuplicatesNow()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color(white: 0.78))
                        .help("Volver a escanear copias en «\(viewModel.treeRoot.name)»")
                    }
                }

                if let sel = viewModel.selectedItem, sel.isNavigableFolder {
                    Divider().frame(height: 14)
                    let isXRayOn = viewModel.xRayFolderURL == sel.url.standardizedFileURL
                    Button {
                        viewModel.toggleXRay(for: sel)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isXRayOn ? "eye.fill" : "viewfinder")
                                .font(.system(size: 11))
                            Text(isXRayOn ? "Cerrar Rayos X" : "Rayos X (Espacio)")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(isXRayOn ? Color(red: 0.45, green: 0.57, blue: 0.70).opacity(0.35) : Color.white.opacity(0.08))
                        .foregroundStyle(Color(white: 0.92))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .stroke(Color.white.opacity(0.11), lineWidth: 1)
        )
    }

    private var spatialPocketTray: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "tray.full.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(red: 0.62, green: 0.72, blue: 0.84))
                    Text("Bolsillo Espacial (\(viewModel.pocketItems.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(white: 0.90))
                }

                Spacer()

                if viewModel.viewMode == .depth3D && viewModel.cameraMode == .topDownMap {
                    Button {
                        viewModel.pocketMapDropMode = (viewModel.pocketMapDropMode == .move) ? .none : .move
                    } label: {
                        Label(
                            viewModel.pocketMapDropMode == .move ? "Haz clic en una torre para Mover..." : "Mover a torre del mapa",
                            systemImage: "arrow.down.to.line"
                        )
                        .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(viewModel.pocketMapDropMode == .move ? .green : nil)
                    .controlSize(.mini)

                    Button {
                        viewModel.pocketMapDropMode = (viewModel.pocketMapDropMode == .copy) ? .none : .copy
                    } label: {
                        Label(
                            viewModel.pocketMapDropMode == .copy ? "Haz clic en una torre para Copiar..." : "Copiar a torre del mapa",
                            systemImage: "doc.on.doc"
                        )
                        .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                } else {
                    Button {
                        viewModel.movePocketItemsHere()
                    } label: {
                        Label("Mover aquí", systemImage: "arrow.down.to.line")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)

                    Button {
                        viewModel.copyPocketItemsHere()
                    } label: {
                        Label("Copiar aquí", systemImage: "doc.on.doc")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button {
                        viewModel.activeModal = .groupPocket(viewModel.currentURL)
                    } label: {
                        Label("Agrupar...", systemImage: "folder.badge.plus")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                Button {
                    viewModel.clearPocket()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Vaciar Bolsillo Espacial")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(viewModel.pocketItems) { item in
                        HStack(spacing: 5) {
                            Image(systemName: item.category.symbolName)
                                .font(.system(size: 10))
                                .foregroundStyle(item.category.accentColor)
                            Text(item.name)
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .frame(maxWidth: 150)
                            Button {
                                viewModel.removeFromPocket(item)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.07))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(red: 0.095, green: 0.105, blue: 0.13).opacity(0.95))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(red: 0.56, green: 0.66, blue: 0.78).opacity(0.32), lineWidth: 1)
        )
    }

    private var bottom3DHUD: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(viewModel.theme.accentColor)
                    .frame(width: 6, height: 6)
                Text(viewModel.cameraMode == .topDownMap ? "Mapa Topográfico" : "Z-\(viewModel.currentLayer?.depthIndex ?? 0) · \(viewModel.spatialLens.rawValue)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(white: 0.84))
            }

            Divider().frame(height: 12)

            Text(
                viewModel.cameraMode == .topDownMap
                    ? "Arrastrar: mover · ⌥+Clic: expandir/contraer rama · Clic derecho: mover Bolsillo / enfocar · ⇧+Arrastrar: inclinar"
                    : "Doble clic: entrar · Espacio: Rayos X · B: Bolsillo · +/−: zoom · Tab: Mapa Topográfico"
            )
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)

            Spacer()

            HStack(spacing: 4) {
                Button {
                    viewModel.zoomOut()
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Reducir / alejar")

                Button {
                    viewModel.zoomIn()
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Aumentar / acercar")
            }

            Button {
                viewModel.toggleCameraMode()
            } label: {
                Label(
                    viewModel.cameraMode == .topDownMap ? "Frontal" : "Mapa 3D",
                    systemImage: viewModel.cameraMode == .topDownMap ? "arrow.down.to.line" : "map"
                )
                .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button {
                viewModel.resetCamera()
            } label: {
                Label("Centrar", systemImage: "scope")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    private func toastPill(text: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .orange : .green)
            Text(text)
                .font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(red: 0.09, green: 0.12, blue: 0.19).opacity(0.95))
        .clipShape(Capsule())
        .overlay(
            Capsule().stroke((isError ? Color.orange : Color.green).opacity(0.5), lineWidth: 1)
        )
    }

    private var searchResultsOverlay: some View {
        let matches = viewModel.displayedItems
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(viewModel.theme.accentColor)
                Text(viewModel.isSearching ? "Buscando..." : "\(matches.count) resultados")
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text("Clic para saltar directo")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Button {
                    viewModel.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.05))

            Divider().opacity(0.25)

            if matches.isEmpty {
                VStack(spacing: 6) {
                    Text(viewModel.isSearching ? "Explorando subcarpetas..." : "Sin coincidencias para «\(viewModel.searchQuery)»")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(matches.prefix(80)) { item in
                            Button {
                                viewModel.jumpToSearchResult(item)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: item.category.symbolName)
                                        .font(.system(size: 12))
                                        .foregroundStyle(item.category.accentColor)
                                        .frame(width: 16)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.name)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(Color(white: 0.94))
                                            .lineLimit(1)
                                        Text(item.url.deletingLastPathComponent().path)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Text(item.formattedSize)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 320)
            }
        }
        .frame(width: 390)
        .background(viewModel.theme.panelColor.opacity(0.97))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
    }

    private var pathFooterBar: some View {
        let activePath = viewModel.selectedItem?.url.path ?? viewModel.currentURL.path
        return HStack(spacing: 8) {
            Image(systemName: "link")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(viewModel.breadcrumbs.enumerated()), id: \.element) { idx, crumb in
                        if idx > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        let label = crumb.path == "/" ? "Macintosh HD" : crumb.lastPathComponent
                        let isLast = idx == viewModel.breadcrumbs.count - 1
                        Button(label) {
                            viewModel.navigateToBreadcrumb(crumb)
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11, weight: isLast ? .semibold : .regular, design: .monospaced))
                        .foregroundStyle(isLast ? Color(white: 0.94) : Color(white: 0.65))
                        .help("Clic: ir aquí · Clic derecho: copiar ruta parcial hasta «\(label)»")
                        .contextMenu {
                            Button("Copiar ruta hasta aquí (\(crumb.path))") {
                                viewModel.copyPathToClipboard(crumb.path, label: crumb.path)
                            }
                            Button("Copiar solo nombre (\(label))") {
                                viewModel.copyPathToClipboard(label, label: label)
                            }
                            Divider()
                            Button("Revelar en Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([crumb])
                            }
                        }
                    }

                    if let sel = viewModel.selectedItem {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(sel.name)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(viewModel.theme.accentColor)
                            .contextMenu {
                                Button("Copiar ruta completa") {
                                    viewModel.copyPathToClipboard(sel.url.path, label: sel.name)
                                }
                                Button("Copiar solo nombre") {
                                    viewModel.copyPathToClipboard(sel.name, label: sel.name)
                                }
                            }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Copy partial path menu (pick any ancestor prefix in 1 click)
            Menu {
                ForEach(Array(viewModel.breadcrumbs.enumerated()), id: \.element) { _, crumb in
                    Button(crumb.path) {
                        viewModel.copyPathToClipboard(crumb.path, label: crumb.path)
                    }
                }
                if let sel = viewModel.selectedItem {
                    Divider()
                    Button("Archivo: \(sel.url.path)") {
                        viewModel.copyPathToClipboard(sel.url.path, label: sel.name)
                    }
                    Button("Solo nombre: \(sel.name)") {
                        viewModel.copyPathToClipboard(sel.name, label: sel.name)
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "scissors")
                        .font(.system(size: 10))
                    Text("Parcial")
                        .font(.system(size: 11))
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Copiar cualquier tramo parcial de la ruta")

            Button {
                viewModel.copyPathToClipboard(activePath, label: activePath)
            } label: {
                Label("Copiar ruta", systemImage: "doc.on.doc")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Copiar ruta completa: \(activePath)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(viewModel.theme.toolbarColor)
    }

    private var listFallbackView: some View {
        List(viewModel.displayedItems, selection: Binding(
            get: { viewModel.selectedItem },
            set: { viewModel.selectItem($0) }
        )) { item in
            HStack(spacing: 10) {
                Image(nsImage: ThumbnailCache.shared.cachedOrSystemIcon(for: item.url))
                    .resizable()
                    .frame(width: 22, height: 22)
                Text(item.name)
                    .font(.system(size: 13))

                let dupCount = viewModel.duplicateCount(for: item)
                if dupCount > 0 {
                    Text(item.isNavigableFolder ? "\(dupCount) dup" : "×\(dupCount)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(red: 0.78, green: 0.56, blue: 0.36).opacity(0.24))
                        .foregroundStyle(Color(red: 0.90, green: 0.70, blue: 0.48))
                        .clipShape(Capsule())
                }

                Spacer()
                Text(item.formattedDate)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 140, alignment: .trailing)
                Text(item.formattedSize)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 90, alignment: .trailing)

                Button {
                    viewModel.addToPocket(item)
                } label: {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Agregar al Bolsillo Espacial")
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                viewModel.diveInto(item)
            }
            .onTapGesture {
                viewModel.selectItem(item)
            }
            .contextMenu {
                Button(item.isNavigableFolder ? "Entrar" : "Abrir") {
                    viewModel.diveInto(item)
                }
                Button("Agregar al Bolsillo Espacial") {
                    viewModel.addToPocket(item)
                }
                if !viewModel.pocketItems.isEmpty && item.isNavigableFolder {
                    Button("Mover Bolsillo (\(viewModel.pocketItems.count)) a esta carpeta") {
                        viewModel.movePocketItems(to: item.url)
                    }
                    Button("Copiar Bolsillo (\(viewModel.pocketItems.count)) a esta carpeta") {
                        viewModel.copyPocketItems(to: item.url)
                    }
                }
                Divider()
                Button("Revelar en Finder") {
                    viewModel.revealInFinder(item)
                }
                Button("Renombrar...") {
                    viewModel.activeModal = .rename(item)
                }
                Button("Copiar") {
                    viewModel.copyItem(item)
                }
                Button("Cortar (Mover)") {
                    viewModel.cutItem(item)
                }
                Divider()
                Button("Enviar a la Papelera", role: .destructive) {
                    viewModel.moveToTrash(item)
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
    }
}

struct NamePromptSheet: View {
    let modal: ActiveModal
    @Binding var text: String
    let onConfirm: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    private var title: String {
        switch modal {
        case .newFolder: return "Nueva carpeta"
        case .newFile: return "Nuevo archivo"
        case .rename: return "Renombrar elemento"
        case .groupPocket: return "Agrupar Bolsillo en nueva carpeta"
        }
    }

    private var placeholder: String {
        switch modal {
        case .newFolder: return "Nombre de la carpeta"
        case .newFile: return "ejemplo.txt"
        case .rename: return "Nuevo nombre"
        case .groupPocket: return "Nombre de la nueva carpeta"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.headline)

            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit { submit() }

            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Aceptar") { submit() }
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 340)
        .onAppear {
            if case .rename(let item) = modal {
                text = item.name
            } else {
                text = ""
            }
        }
    }

    private func submit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onConfirm(trimmed)
        dismiss()
    }
}

struct PanelResizeDivider: NSViewRepresentable {
    let onDragDelta: (CGFloat) -> Void
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> ResizeDividerNSView {
        let view = ResizeDividerNSView()
        view.onDragDelta = onDragDelta
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: ResizeDividerNSView, context: Context) {
        nsView.onDragDelta = onDragDelta
        nsView.onDoubleClick = onDoubleClick
    }
}

final class ResizeDividerNSView: NSView {
    var onDragDelta: ((CGFloat) -> Void)?
    var onDoubleClick: (() -> Void)?

    private var lastScreenX: CGFloat?
    private var isHovered: Bool = false
    private var trackingAreaRef: NSTrackingArea?

    override var intrinsicContentSize: NSSize {
        NSSize(width: 6, height: NSView.noIntrinsicMetric)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill()

        let lineRect = NSRect(x: floor(bounds.midX), y: 0, width: isHovered ? 2 : 1, height: bounds.height)
        NSColor.white.withAlphaComponent(isHovered ? 0.34 : 0.12).setFill()
        lineRect.fill()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        NSCursor.resizeLeftRight.set()
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        if lastScreenX == nil {
            isHovered = false
            NSCursor.arrow.set()
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        lastScreenX = NSEvent.mouseLocation.x
        NSCursor.resizeLeftRight.set()
    }

    override func mouseDragged(with event: NSEvent) {
        let currentX = NSEvent.mouseLocation.x
        if let prev = lastScreenX {
            let delta = currentX - prev
            if abs(delta) >= 0.5 {
                onDragDelta?(delta)
                lastScreenX = currentX
            }
        }
        NSCursor.resizeLeftRight.set()
    }

    override func mouseUp(with event: NSEvent) {
        lastScreenX = nil
        isHovered = false
        NSCursor.arrow.set()
        needsDisplay = true
    }
}
