import React from 'react';
import {
  Box,
  ChevronDown,
  ChevronRight,
  Cloud,
  Download,
  Folder,
  FolderOpen,
  HardDrive,
  Home,
  Image,
  Layers,
  Monitor,
  Music
} from 'lucide-react';

function rootIcon(kind) {
  switch (kind) {
    case 'home': return <Home size={11} />;
    case 'desktop': return <Monitor size={11} />;
    case 'downloads': return <Download size={11} />;
    case 'pictures': return <Image size={11} />;
    case 'music': return <Music size={11} />;
    case 'cloud': return <Cloud size={11} />;
    default: return <Folder size={11} />;
  }
}

function TreeRow({ node, depth, currentPath, activeDepthIndex, onToggle, onJump }) {
  const isCurrent = node.path === currentPath;
  const norm = node.path.endsWith('\\') || node.path.endsWith('/') ? node.path : `${node.path}\\`;
  const isAncestor = !isCurrent && (currentPath.startsWith(norm) || currentPath.startsWith(`${node.path}/`));

  return (
    <div>
      <div className="tree-row">
        {depth > 0 && (
          <div className="tree-guides">
            {Array.from({ length: depth }).map((_, i) => (
              <div key={i} className={`tree-guide-line ${i === depth - 1 ? 'near' : ''}`} />
            ))}
          </div>
        )}

        <button className="tree-chevron" onClick={() => onToggle(node.path)} title="Expandir/contraer rama">
          {node.isExpanded ? <ChevronDown size={11} /> : <ChevronRight size={11} />}
        </button>

        <button
          className={`tree-label-btn ${isCurrent ? 'current' : isAncestor ? 'ancestor' : ''}`}
          onClick={() => onJump(node.path)}
          title={node.path}
        >
          {isCurrent || node.isExpanded ? <FolderOpen size={13} /> : <Folder size={13} />}
          <span className="tree-label-text">{node.name}</span>
          {isCurrent && <span className="depth-pill">Z{activeDepthIndex}</span>}
        </button>
      </div>

      {node.isExpanded && node.children && node.children.length > 0 && (
        <div>
          {node.children.map((child) => (
            <TreeRow
              key={child.path}
              node={child}
              depth={depth + 1}
              currentPath={currentPath}
              activeDepthIndex={activeDepthIndex}
              onToggle={onToggle}
              onJump={onJump}
            />
          ))}
        </div>
      )}
    </div>
  );
}

export default function Sidebar({
  width,
  favorites,
  drives,
  treeRoot,
  currentPath,
  activeDepthIndex,
  onShowUnifiedAll,
  onJumpRoot,
  onToggleNode,
  onJumpDirect
}) {
  return (
    <aside className="sidebar" style={{ width }}>
      <div className="sidebar-brand">
        <div className="brand-icon">
          <Box size={15} />
        </div>
        <div>
          <div className="brand-title">Expled</div>
          <div className="brand-sub">Árbol de ramas · 3D</div>
        </div>
      </div>

      <div className="quick-roots-grid">
        <button
          className={`quick-root-btn ${treeRoot?.path === 'virtual://all-roots' ? 'active' : ''}`}
          onClick={onShowUnifiedAll}
          title="Ver Escritorio, Docs, Descargas, OneDrive y Box juntos en el mismo árbol y Mapa"
        >
          <Layers size={11} />
          <span>Todas</span>
        </button>
        {favorites.map((fav) => {
          const active = treeRoot?.path === fav.path;
          return (
            <button
              key={fav.path}
              className={`quick-root-btn ${active ? 'active' : ''}`}
              onClick={() => onJumpRoot(fav.path)}
              title={fav.path}
            >
              {rootIcon(fav.icon)}
              <span>{fav.title}</span>
            </button>
          );
        })}
      </div>

      {drives.length > 0 && (
        <div className="drives-strip">
          {drives.map((drv) => {
            const active = treeRoot?.path === drv;
            return (
              <button
                key={drv}
                className={`quick-root-btn ${active ? 'active' : ''}`}
                style={{ padding: '4px 8px', flex: '0 0 auto' }}
                onClick={() => onJumpRoot(drv)}
                title={`Unidad ${drv}`}
              >
                <HardDrive size={11} />
                <span>{drv.replace(/\\$/, '')}</span>
              </button>
            );
          })}
        </div>
      )}

      <div className="section-header">
        <span>ÁRBOL DE NAVEGACIÓN</span>
        <span style={{ fontWeight: 400, opacity: 0.75 }}>Clic: saltar</span>
      </div>

      <div className="tree-scroll">
        {treeRoot && (
          <TreeRow
            node={treeRoot}
            depth={0}
            currentPath={currentPath}
            activeDepthIndex={activeDepthIndex}
            onToggle={onToggleNode}
            onJump={onJumpDirect}
          />
        )}
      </div>
    </aside>
  );
}
