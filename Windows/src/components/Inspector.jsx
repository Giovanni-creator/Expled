import React from 'react';
import {
  ArrowRightCircle,
  Box,
  Copy,
  CornerDownRight,
  ExternalLink,
  Eye,
  FileText,
  Folder,
  FolderOpen,
  Inbox,
  MapPin,
  Pencil,
  Save,
  Scissors,
  Trash2,
  Undo2
} from 'lucide-react';
import { CATEGORY_LABELS, formatBytes } from '../utils/cardTextures.js';

function dirnameOf(p) {
  const cleaned = (p || '').replace(/[\\/]+$/, '');
  const idx = Math.max(cleaned.lastIndexOf('\\'), cleaned.lastIndexOf('/'));
  return idx > 0 ? cleaned.slice(0, idx) : cleaned;
}

function basenameOf(p) {
  const cleaned = (p || '').replace(/[\\/]+$/, '');
  const idx = Math.max(cleaned.lastIndexOf('\\'), cleaned.lastIndexOf('/'));
  return idx >= 0 ? cleaned.slice(idx + 1) : cleaned;
}

export default function Inspector({
  width,
  item,
  previewDataUrl,
  editorText,
  isEditorDirty,
  editorError,
  folderPreviewItems,
  otherDuplicateCopies,
  folderDuplicateEntries,
  onChangeEditorText,
  onSaveEditor,
  onRevertEditor,
  onDiveOrOpen,
  onToggleXRay,
  onAddToPocket,
  onReveal,
  onRevealPath,
  onJumpToPath,
  onTrashPath,
  onRename,
  onCopy,
  onCut,
  onTrash
}) {
  if (!item) {
    return (
      <aside className="inspector" style={{ width }}>
        <div style={{ flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: 10, padding: 24, textAlign: 'center', color: 'var(--text-secondary)' }}>
          <Box size={34} opacity={0.45} />
          <div style={{ color: 'var(--text-primary)', fontWeight: 600 }}>Inspector y Vista Previa</div>
          <div style={{ fontSize: 12 }}>
            Haz clic en cualquier tarjeta 3D para previsualizar imágenes, PDFs, detectar copias idénticas o editar texto y código directamente.
          </div>
        </div>
      </aside>
    );
  }

  const isEditable = item.category === 'text' || item.category === 'code';
  const lines = editorText ? editorText.split(/\r?\n/).length : 0;

  return (
    <aside className="inspector" style={{ width }}>
      <div className="inspector-header">
        <div style={{ width: 34, height: 34, borderRadius: 8, background: 'rgba(255,255,255,0.06)', display: 'flex', alignItems: 'center', justifyContent: 'center', color: 'var(--accent-slate)' }}>
          {item.isDirectory ? <Folder size={18} /> : <FileText size={18} />}
        </div>
        <div style={{ minWidth: 0, flex: 1 }}>
          <div style={{ fontWeight: 600, fontSize: 13, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }} title={item.name}>
            {item.name}
          </div>
          <div style={{ fontSize: 11, color: 'var(--text-secondary)', marginTop: 2 }}>
            {CATEGORY_LABELS[item.category] || 'Archivo'} · {formatBytes(item.size, item.isDirectory)}
          </div>
        </div>
      </div>

      <div className="inspector-actions">
        <button className="icon-btn primary" onClick={() => onDiveOrOpen(item)}>
          <ExternalLink size={12} />
          <span>{item.isDirectory ? 'Entrar' : 'Abrir'}</span>
        </button>
        {item.isDirectory && (
          <button className="icon-btn" onClick={() => onToggleXRay(item)} title="Rayos X: ver interior en Z (Espacio)">
            <Eye size={12} />
            <span>Rayos X</span>
          </button>
        )}
        <button className="icon-btn" onClick={() => onAddToPocket(item)} title="Agregar al Bolsillo Espacial (B)">
          <Inbox size={12} />
          <span>Bolsillo</span>
        </button>
        <button className="icon-btn" onClick={() => onReveal(item)} title="Mostrar en el Explorador de Windows">
          <FolderOpen size={12} />
        </button>
        <button className="icon-btn" onClick={() => onRename(item)} title="Renombrar">
          <Pencil size={12} />
        </button>
        <button className="icon-btn" onClick={() => onCopy(item)} title="Copiar">
          <Copy size={12} />
        </button>
        <button className="icon-btn" onClick={() => onCut(item)} title="Cortar (Mover)">
          <Scissors size={12} />
        </button>
        <button className="icon-btn danger" onClick={() => onTrash(item)} title="Enviar a la Papelera">
          <Trash2 size={12} />
        </button>
      </div>

      {/* Identical copies panel for a duplicated FILE */}
      {otherDuplicateCopies && otherDuplicateCopies.length > 0 && (
        <div className="dup-section">
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', fontSize: 11 }}>
            <span style={{ color: 'var(--warn)', fontWeight: 600 }}>
              Copias idénticas (+{otherDuplicateCopies.length})
            </span>
            <span style={{ fontFamily: 'ui-monospace, Consolas, monospace', fontSize: 10, color: 'var(--text-secondary)' }}>
              +{formatBytes(item.size * otherDuplicateCopies.length, false)} extra
            </span>
          </div>
          <div className="dup-scroll">
            {otherDuplicateCopies.map((copyPath) => (
              <div key={copyPath} className="dup-card">
                <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <div style={{ flex: 1, minWidth: 0 }}>
                    <div style={{ fontSize: 11, fontWeight: 500, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                      {basenameOf(copyPath)}
                    </div>
                    <div style={{ fontSize: 9.5, fontFamily: 'ui-monospace, Consolas, monospace', color: 'var(--text-secondary)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }} title={copyPath}>
                      {dirnameOf(copyPath)}
                    </div>
                  </div>
                  <button className="icon-btn" style={{ height: 22, padding: '0 5px' }} onClick={() => onJumpToPath(copyPath)} title="Ir a esta copia">
                    <ArrowRightCircle size={12} />
                  </button>
                  <button className="icon-btn" style={{ height: 22, padding: '0 5px' }} onClick={() => onRevealPath(copyPath)} title="Mostrar en Explorador">
                    <FolderOpen size={11} />
                  </button>
                  <button className="icon-btn danger" style={{ height: 22, padding: '0 5px' }} onClick={() => onTrashPath(copyPath)} title="Enviar copia a Papelera">
                    <Trash2 size={11} />
                  </button>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* Identical copies inside a selected FOLDER */}
      {item.isDirectory && folderDuplicateEntries && folderDuplicateEntries.length > 0 && (
        <div className="dup-section">
          <div style={{ fontSize: 11, color: 'var(--warn)', fontWeight: 600 }}>
            Archivos con copias dentro ({folderDuplicateEntries.length})
          </div>
          <div className="dup-scroll">
            {folderDuplicateEntries.slice(0, 25).map((entry) => (
              <div key={entry.localFile} className="dup-card">
                <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <span style={{ flex: 1, fontSize: 11, fontWeight: 600, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                    {basenameOf(entry.localFile)}
                  </span>
                  <span style={{ fontSize: 10, fontFamily: 'ui-monospace, Consolas, monospace', color: 'var(--text-muted)' }}>
                    {formatBytes(entry.size, false)}
                  </span>
                  <button className="icon-btn" style={{ height: 20, padding: '0 5px' }} onClick={() => onJumpToPath(entry.localFile)} title="Ir a este archivo">
                    <ArrowRightCircle size={11} />
                  </button>
                </div>
                {entry.otherCopies.slice(0, 3).map((copyPath) => (
                  <div key={copyPath} style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                    <CornerDownRight size={10} color="#e0ad76" />
                    <span style={{ flex: 1, fontSize: 9.5, fontFamily: 'ui-monospace, Consolas, monospace', color: 'var(--text-secondary)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }} title={copyPath}>
                      Copia en: {dirnameOf(copyPath)}
                    </span>
                    <button className="icon-btn" style={{ height: 20, padding: '0 4px' }} onClick={() => onJumpToPath(copyPath)} title={`Ir a la copia: ${copyPath}`}>
                      <MapPin size={10} />
                    </button>
                    <button className="icon-btn danger" style={{ height: 20, padding: '0 4px' }} onClick={() => onTrashPath(copyPath)} title="Enviar copia externa a Papelera">
                      <Trash2 size={10} />
                    </button>
                  </div>
                ))}
              </div>
            ))}
          </div>
        </div>
      )}

      <div className="inspector-body">
        {item.category === 'image' && (
          <div className="preview-image-wrap">
            {previewDataUrl ? (
              <img src={previewDataUrl} alt={item.name} />
            ) : (
              <div style={{ color: 'var(--text-secondary)', fontSize: 12 }}>Cargando vista previa...</div>
            )}
          </div>
        )}

        {item.category === 'pdf' && (
          previewDataUrl ? (
            <iframe className="preview-pdf" src={previewDataUrl} title={item.name} />
          ) : (
            <div style={{ padding: 20, color: 'var(--text-secondary)', fontSize: 12 }}>Cargando PDF...</div>
          )
        )}

        {isEditable && (
          <>
            <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: '6px 12px', background: 'rgba(255,255,255,0.03)', borderBottom: '1px solid var(--border-subtle)' }}>
              <span style={{ fontSize: 11, color: 'var(--text-secondary)' }}>
                Editor integrado {isEditorDirty ? '· Sin guardar' : ''}
              </span>
              {isEditorDirty && (
                <div style={{ display: 'flex', gap: 5 }}>
                  <button className="icon-btn" style={{ height: 22, padding: '0 7px', fontSize: 11 }} onClick={onRevertEditor}>
                    <Undo2 size={11} />
                    <span>Deshacer</span>
                  </button>
                  <button className="icon-btn primary" style={{ height: 22, padding: '0 7px', fontSize: 11 }} onClick={onSaveEditor}>
                    <Save size={11} />
                    <span>Guardar</span>
                  </button>
                </div>
              )}
            </div>
            {editorError ? (
              <div style={{ padding: 18, color: 'var(--danger)', fontSize: 12 }}>{editorError}</div>
            ) : (
              <>
                <textarea
                  className="code-editor"
                  value={editorText}
                  onChange={(e) => onChangeEditorText(e.target.value)}
                  spellCheck={false}
                />
                <div style={{ display: 'flex', justifyContent: 'space-between', padding: '5px 12px', fontSize: 10, color: 'var(--text-muted)', background: 'rgba(255,255,255,0.02)' }}>
                  <span>{lines} líneas · {editorText.length} caracteres</span>
                  <span>Ctrl+S para guardar</span>
                </div>
              </>
            )}
          </>
        )}

        {item.isDirectory && (
          <div style={{ flex: 1, display: 'flex', flexDirection: 'column', overflow: 'hidden' }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '7px 12px', background: 'rgba(255,255,255,0.03)', borderBottom: '1px solid var(--border-subtle)', fontSize: 11 }}>
              <span style={{ color: 'var(--text-secondary)' }}>Contenido de la carpeta</span>
              <button
                style={{ border: 'none', background: 'transparent', color: 'var(--accent-slate)', cursor: 'pointer', fontWeight: 600, fontSize: 11 }}
                onClick={() => onDiveOrOpen(item)}
              >
                Entrar en 3D ▸
              </button>
            </div>
            <div style={{ flex: 1, overflowY: 'auto', padding: 6 }}>
              {folderPreviewItems.length === 0 ? (
                <div style={{ padding: 20, textAlign: 'center', color: 'var(--text-muted)', fontSize: 12 }}>Carpeta vacía</div>
              ) : (
                folderPreviewItems.map((child) => (
                  <div
                    key={child.path}
                    className="list-row"
                    style={{ padding: '5px 8px' }}
                    onDoubleClick={() => onDiveOrOpen(child)}
                  >
                    {child.isDirectory ? <Folder size={13} color="var(--accent-slate)" /> : <FileText size={13} color="#858a94" />}
                    <span style={{ flex: 1, fontSize: 12, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                      {child.name}
                    </span>
                    <span style={{ fontSize: 10, color: 'var(--text-muted)' }}>
                      {formatBytes(child.size, child.isDirectory)}
                    </span>
                  </div>
                ))
              )}
            </div>
          </div>
        )}

        {!item.isDirectory && !isEditable && item.category !== 'image' && item.category !== 'pdf' && (
          <div style={{ flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: 10, padding: 22, textAlign: 'center', color: 'var(--text-secondary)', fontSize: 12 }}>
            <FileText size={40} opacity={0.4} />
            <div>Usa «Abrir» para ver este archivo con su aplicación predeterminada de Windows.</div>
          </div>
        )}
      </div>

      <div className="inspector-footer">
        <div style={{ display: 'flex', justifyContent: 'space-between', marginBottom: 4 }}>
          <span>Modificado:</span>
          <span>{item.modifiedAt ? new Date(item.modifiedAt).toLocaleString('es-ES') : '—'}</span>
        </div>
        <div style={{ fontFamily: 'ui-monospace, Consolas, monospace', fontSize: 10, color: 'var(--text-muted)', wordBreak: 'break-all', userSelect: 'text' }}>
          {item.path}
        </div>
      </div>
    </aside>
  );
}
