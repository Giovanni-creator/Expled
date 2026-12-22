import AppKit
import PDFKit
import SwiftUI

struct InspectorView: View {
    @ObservedObject var viewModel: ExpledViewModel

    var body: some View {
        VStack(spacing: 0) {
            if let item = viewModel.selectedItem {
                selectedItemHeader(item)
                Divider().opacity(0.25)
                quickActionBar(item)
                let otherCopies = viewModel.otherDuplicateCopies(for: item)
                if !otherCopies.isEmpty {
                    Divider().opacity(0.25)
                    duplicateCopiesSection(item: item, otherCopies: otherCopies)
                } else if item.isNavigableFolder {
                    let folderDups = viewModel.duplicateEntriesInside(folder: item)
                    if !folderDups.isEmpty {
                        Divider().opacity(0.25)
                        folderDuplicatesSection(entries: folderDups)
                    }
                }
                Divider().opacity(0.25)
                previewContent(for: item)
                Divider().opacity(0.25)
                metadataFooter(item)
            } else {
                emptyInspector
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(viewModel.theme.panelColor)
    }

    private func selectedItemHeader(_ item: FileItem) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: ThumbnailCache.shared.cachedOrSystemIcon(for: item.url))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(2)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(item.category.displayName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(item.category.accentColor)
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(item.formattedSize)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(12)
    }

    private func quickActionBar(_ item: FileItem) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button {
                    viewModel.diveInto(item)
                } label: {
                    Label(item.isNavigableFolder ? "Entrar" : "Abrir", systemImage: item.isNavigableFolder ? "arrow.down.forward.square" : "arrow.up.forward.app")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                if item.isNavigableFolder {
                    Button {
                        viewModel.toggleXRay(for: item)
                    } label: {
                        Label("Rayos X", systemImage: "viewfinder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Ver interior en profundidad sin entrar (Espacio)")
                }

                Button {
                    viewModel.addToPocket(item)
                } label: {
                    Label("Bolsillo", systemImage: "tray.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Guardar en Bolsillo Espacial (B)")

                Button {
                    viewModel.revealInFinder(item)
                } label: {
                    Label("Finder", systemImage: "magnifyingglass.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    viewModel.activeModal = .rename(item)
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Renombrar")

                Button {
                    viewModel.copyItem(item)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Copiar (⌘C)")

                Button {
                    viewModel.cutItem(item)
                } label: {
                    Image(systemName: "scissors")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Cortar / Mover (⌘X)")

                Button(role: .destructive) {
                    viewModel.moveToTrash(item)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Enviar a la Papelera (⌘⌫)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func duplicateCopiesSection(item: FileItem, otherCopies: [URL]) -> some View {
        let extraBytes = item.size * Int64(otherCopies.count)
        let extraFormatted = ByteCountFormatter.string(fromByteCount: extraBytes, countStyle: .file)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "doc.on.doc.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(red: 0.88, green: 0.68, blue: 0.46))
                Text("Copias idénticas (+\(otherCopies.count))")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(red: 0.90, green: 0.72, blue: 0.50))
                Spacer()
                Text("+\(extraFormatted) extra")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(otherCopies, id: \.self) { copyURL in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(copyURL.lastPathComponent)
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                                Text(copyURL.deletingLastPathComponent().path)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()

                            Button {
                                viewModel.jumpToDuplicateCopy(at: copyURL)
                            } label: {
                                Image(systemName: "arrow.right.circle")
                                    .font(.system(size: 12))
                            }
                            .buttonStyle(.borderless)
                            .help("Ir a esta copia en Expled")

                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([copyURL])
                            } label: {
                                Image(systemName: "magnifyingglass.circle")
                                    .font(.system(size: 12))
                            }
                            .buttonStyle(.borderless)
                            .help("Revelar esta copia en Finder")

                            Button {
                                viewModel.trashDuplicateCopy(at: copyURL)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(red: 0.85, green: 0.46, blue: 0.44))
                            }
                            .buttonStyle(.borderless)
                            .help("Enviar esta copia a la Papelera")
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                }
            }
            .frame(maxHeight: 135)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(red: 0.78, green: 0.56, blue: 0.36).opacity(0.10))
    }

    private func folderDuplicatesSection(entries: [FolderDuplicateEntry]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "doc.on.doc.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(red: 0.88, green: 0.68, blue: 0.46))
                Text("Archivos con copias dentro (\(entries.count))")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(red: 0.90, green: 0.72, blue: 0.50))
                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(entries.prefix(25)) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(entry.localFile.lastPathComponent)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                Spacer()
                                Text(entry.formattedSize)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Button {
                                    viewModel.jumpToDuplicateCopy(at: entry.localFile)
                                } label: {
                                    Image(systemName: "arrow.right.circle")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(.borderless)
                                .help("Ir a este archivo")
                            }

                            ForEach(entry.otherCopies.prefix(3), id: \.self) { copyURL in
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.turn.down.right")
                                        .font(.system(size: 9))
                                        .foregroundStyle(Color(red: 0.88, green: 0.68, blue: 0.46))
                                    Text("Copia en: \(copyURL.deletingLastPathComponent().path)")
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Button {
                                        viewModel.jumpToDuplicateCopy(at: copyURL)
                                    } label: {
                                        Image(systemName: "location.circle")
                                            .font(.system(size: 11))
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Ir a la otra copia: \(copyURL.path)")

                                    Button {
                                        viewModel.trashDuplicateCopy(at: copyURL)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 10))
                                            .foregroundStyle(Color(red: 0.85, green: 0.46, blue: 0.44))
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Enviar copia externa a la Papelera")
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                }
            }
            .frame(maxHeight: 175)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(red: 0.78, green: 0.56, blue: 0.36).opacity(0.10))
    }

    @ViewBuilder
    private func previewContent(for item: FileItem) -> some View {
        switch item.category {
        case .image:
            if let img = viewModel.previewImage {
                ScrollView([.horizontal, .vertical]) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 380)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .padding(12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                fallbackPreview(item, message: "No se pudo cargar la imagen")
            }

        case .pdf:
            PDFPreviewRepresentable(url: item.url)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .text, .code:
            integratedTextEditor(for: item)

        case .folder:
            folderContentsPreview(for: item)

        default:
            fallbackPreview(item, message: "Usa «Abrir» para ver este archivo con su app predeterminada de macOS.")
        }
    }

    private func integratedTextEditor(for item: FileItem) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label("Editor integrado", systemImage: "square.and.pencil")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                if viewModel.isEditorDirty {
                    Text("Sin guardar")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.25))
                        .foregroundStyle(.orange)
                        .clipShape(Capsule())
                }

                Spacer()

                if viewModel.isEditorDirty {
                    Button("Deshacer") {
                        viewModel.revertEditorChanges()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))

                    Button("Guardar") {
                        viewModel.saveEditorChanges()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                    .keyboardShortcut("s", modifiers: .command)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.04))

            if let err = viewModel.editorError {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TextEditor(text: $viewModel.editorText)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .background(viewModel.theme.canvasColor)
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack {
                    let lines = viewModel.editorText.isEmpty ? 0 : viewModel.editorText.components(separatedBy: .newlines).count
                    Text("\(lines) líneas · \(viewModel.editorText.count) caracteres")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("⌘S para guardar")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.03))
            }
        }
    }

    private func folderContentsPreview(for item: FileItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Contenido de la carpeta")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Entrar en 3D ▸") {
                    viewModel.diveInto(item)
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(viewModel.theme.accentColor)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.04))

            if viewModel.folderPreviewItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "folder")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("Carpeta vacía o sin permisos de lectura")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.folderPreviewItems) { child in
                    HStack(spacing: 8) {
                        Image(systemName: child.category.symbolName)
                            .foregroundStyle(child.category.accentColor)
                            .frame(width: 16)
                        Text(child.name)
                            .font(.system(size: 12))
                            .lineLimit(1)
                        Spacer()
                        Text(child.formattedSize)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        viewModel.diveInto(child)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func fallbackPreview(_ item: FileItem, message: String) -> some View {
        VStack(spacing: 14) {
            Image(nsImage: ThumbnailCache.shared.cachedOrSystemIcon(for: item.url))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 84, height: 84)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func metadataFooter(_ item: FileItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Modificado:")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(item.formattedDate)
                    .font(.system(size: 11))
            }
            Text(item.url.path)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .padding(12)
        .background(Color.white.opacity(0.02))
    }

    private var emptyInspector: some View {
        VStack(spacing: 12) {
            Image(systemName: "cube.transparent")
                .font(.system(size: 34))
                .foregroundStyle(Color(white: 0.48))
            Text("Inspector y Vista Previa")
                .font(.system(size: 14, weight: .semibold))
            Text("Haz clic en cualquier tarjeta 3D para previsualizar imágenes, PDFs o editar archivos de texto y código directamente.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PDFPreviewRepresentable: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.backgroundColor = NSColor(calibratedRed: 0.04, green: 0.05, blue: 0.09, alpha: 1.0)
        pdfView.document = PDFDocument(url: url)
        return pdfView
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        if nsView.document?.documentURL != url {
            nsView.document = PDFDocument(url: url)
        }
    }
}
