import SwiftUI

struct SidebarView: View {
    @ObservedObject var viewModel: ExpledViewModel

    private var quickRoots: [(title: String, icon: String, url: URL)] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            ("Inicio", "house", home),
            ("Escritorio", "menubar.dock.rectangle", home.appendingPathComponent("Desktop")),
            ("Docs", "folder", home.appendingPathComponent("Documents")),
            ("Descargas", "arrow.down.circle", home.appendingPathComponent("Downloads")),
            ("Apps", "square.grid.2x2", URL(fileURLWithPath: "/Applications")),
            ("HD /", "internaldrive", URL(fileURLWithPath: "/"))
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Subtle matte header
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 28, height: 28)
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(white: 0.82))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Expled")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(white: 0.90))
                    Text("Árbol de ramas · 3D")
                        .font(.system(size: 10))
                        .foregroundStyle(Color(white: 0.55))
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 10)

            // Compact quick-root selector grid (re-roots the vertical tree)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                ForEach(quickRoots, id: \.url) { item in
                    let isRoot = viewModel.treeRoot.url.standardizedFileURL == item.url.standardizedFileURL
                    Button {
                        viewModel.jumpToRoot(url: item.url)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: item.icon)
                                .font(.system(size: 10))
                            Text(item.title)
                                .font(.system(size: 11, weight: isRoot ? .semibold : .regular))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .padding(.horizontal, 4)
                        .background(isRoot ? Color.white.opacity(0.14) : Color.white.opacity(0.04))
                        .foregroundStyle(isRoot ? Color(white: 0.94) : Color(white: 0.68))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)

            // Mounted external volumes (if more than Macintosh HD)
            let externalVolumes = viewModel.volumes.filter { $0.path != "/" }
            if !externalVolumes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(externalVolumes, id: \.self) { vol in
                            let isRoot = viewModel.treeRoot.url.standardizedFileURL == vol.standardizedFileURL
                            Button {
                                viewModel.jumpToRoot(url: vol)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "externaldrive")
                                        .font(.system(size: 10))
                                    Text(vol.lastPathComponent)
                                        .font(.system(size: 11))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(isRoot ? Color.white.opacity(0.14) : Color.white.opacity(0.04))
                                .foregroundStyle(Color(white: 0.78))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                }
                .padding(.bottom, 8)
            }

            Divider().opacity(0.20)

            // Vertical Tree Header
            HStack {
                Text("ÁRBOL DE NAVEGACIÓN")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(white: 0.50))
                Spacer()
                Text("Clic: saltar directo")
                    .font(.system(size: 10))
                    .foregroundStyle(Color(white: 0.42))
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 6)

            // Vertical Expandable Branch Tree
            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 1) {
                    FolderTreeRowView(
                        node: viewModel.treeRoot,
                        depth: 0,
                        viewModel: viewModel
                    )
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 18)
                .frame(minWidth: 230, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(viewModel.theme.panelColor)
    }
}

struct FolderTreeRowView: View {
    @ObservedObject var node: FolderTreeNode
    let depth: Int
    @ObservedObject var viewModel: ExpledViewModel

    private var isCurrentFolder: Bool {
        viewModel.currentURL.standardizedFileURL == node.url.standardizedFileURL
    }

    private var isAncestorOfCurrent: Bool {
        let currentPath = viewModel.currentURL.standardizedFileURL.path
        let nodePath = node.url.standardizedFileURL.path
        if nodePath == "/" { return currentPath != "/" }
        return currentPath.hasPrefix(nodePath + "/")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                // Vertical branch guide indentation
                if depth > 0 {
                    HStack(spacing: 0) {
                        ForEach(0..<depth, id: \.self) { level in
                            Rectangle()
                                .fill(Color.white.opacity(level == depth - 1 ? 0.14 : 0.07))
                                .frame(width: 1, height: 22)
                                .padding(.leading, 11)
                                .padding(.trailing, 5)
                        }
                    }
                }

                // Expand / collapse chevron (independent of current selection so user can peek into any branch)
                Button {
                    viewModel.toggleTreeNode(node)
                } label: {
                    Image(systemName: node.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color(white: 0.52))
                        .frame(width: 16, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // Folder row — clicking jumps directly to this folder on any branch!
                Button {
                    viewModel.jumpDirectlyTo(url: node.url)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isCurrentFolder ? "folder.fill" : (node.isExpanded ? "folder.fill" : "folder"))
                            .font(.system(size: 12))
                            .foregroundStyle(
                                isCurrentFolder
                                    ? viewModel.theme.accentColor
                                    : (isAncestorOfCurrent ? Color(white: 0.72) : Color(white: 0.52))
                            )

                        Text(node.name)
                            .font(.system(size: 12, weight: isCurrentFolder ? .semibold : (isAncestorOfCurrent ? .medium : .regular)))
                            .foregroundStyle(
                                isCurrentFolder
                                    ? Color(white: 0.95)
                                    : (isAncestorOfCurrent ? Color(white: 0.82) : Color(white: 0.68))
                            )
                            .lineLimit(1)

                        Spacer(minLength: 8)

                        if isCurrentFolder {
                            Text("Z\(viewModel.currentLayer?.depthIndex ?? 0)")
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.white.opacity(0.12))
                                .foregroundStyle(Color(white: 0.82))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(.vertical, 3)
                    .padding(.horizontal, 6)
                    .background(isCurrentFolder ? Color.white.opacity(0.11) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if node.isExpanded, let children = node.children, !children.isEmpty {
                ForEach(children) { child in
                    FolderTreeRowView(
                        node: child,
                        depth: depth + 1,
                        viewModel: viewModel
                    )
                }
            }
        }
    }
}
