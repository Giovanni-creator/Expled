import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  ArrowDownToLine,
  ArrowDownUp,
  ChevronLeft,
  ChevronRight,
  ClipboardPaste,
  Clock,
  Copy,
  Crosshair,
  Eye,
  EyeOff,
  FilePlus2,
  Files,
  FileText,
  Folder,
  FolderPlus,
  HardDrive,
  Inbox,
  LayoutGrid,
  Link2,
  List,
  Map as MapIcon,
  Mountain,
  PanelRight,
  RefreshCw,
  Scissors,
  Search,
  View,
  X,
  ZoomIn,
  ZoomOut
} from 'lucide-react';
import Sidebar from './components/Sidebar.jsx';
import DepthScene3D from './components/DepthScene3D.jsx';
import Inspector from './components/Inspector.jsx';
import { formatBytes } from './utils/cardTextures.js';
import { applyThemeCssVars, getTheme, THEME_LIST } from './utils/themes.js';

const api = window.expledAPI;

function folderTitle(p) {
  if (!p) return '';
  if (/^[A-Za-z]:\\?$/.test(p)) return p.replace(/\\$/, '') + '\\';
  if (p === '/') return '/';
  const cleaned = p.replace(/[\\/]+$/, '');
  const parts = cleaned.split(/[\\/]/);
  return parts[parts.length - 1] || cleaned;
}

function dirnameOf(p) {
  const cleaned = (p || '').replace(/[\\/]+$/, '');
  const idx = Math.max(cleaned.lastIndexOf('\\'), cleaned.lastIndexOf('/'));
  return idx > 0 ? cleaned.slice(0, idx) : cleaned;
}

function pathHasPrefix(fullPath, folderPath) {
  const a = (fullPath || '').toLowerCase();
  const b = (folderPath || '').toLowerCase();
  if (!a || !b) return false;
  if (b === '/' || /^[a-z]:\\$/.test(b)) return a.startsWith(b);
  return a.startsWith(`${b}\\`) || a.startsWith(`${b}/`);
}

function splitBreadcrumbs(fullPath) {
  if (!fullPath) return [];
  if (fullPath === '/') return [{ label: '/', path: '/' }];
  const driveMatch = fullPath.match(/^([A-Za-z]:)[\\/]?/);
  if (driveMatch) {
    const root = `${driveMatch[1]}\\`;
    const rest = fullPath.slice(driveMatch[0].length).split(/[\\/]/).filter(Boolean);
    const crumbs = [{ label: root, path: root }];
    let acc = root;
    for (const part of rest) {
      acc = acc.endsWith('\\') ? `${acc}${part}` : `${acc}\\${part}`;
      crumbs.push({ label: part, path: acc });
    }
    return crumbs;
  }
  const parts = fullPath.split('/').filter(Boolean);
  const crumbs = [{ label: '/', path: '/' }];
  let acc = '';
  for (const part of parts) {
    acc += `/${part}`;
    crumbs.push({ label: part, path: acc });
  }
  return crumbs;
}

function updateTreeImmutably(root, targetPath, updater) {
  if (!root) return root;
  if (root.path.toLowerCase() === targetPath.toLowerCase()) return updater(root);
  if (!root.children) return root;
  let changed = false;
  const nextChildren = root.children.map((c) => {
    const updated = updateTreeImmutably(c, targetPath, updater);
    if (updated !== c) changed = true;
    return updated;
  });
  return changed ? { ...root, children: nextChildren } : root;
}

function findNode(root, targetPath) {
  if (!root) return null;
  if (root.path.toLowerCase() === targetPath.toLowerCase()) return root;
  if (!root.children) return null;
  for (const c of root.children) {
    const found = findNode(c, targetPath);
    if (found) return found;
  }
  return null;
}

function applyDiscoveredToNode(node, treeMap, curDepth, maxExpandDepth) {
  const subs = treeMap[node.path.toLowerCase()] || treeMap[node.path];
  if (subs) {
    const existingByPath = new Map((node.children || []).map((c) => [c.path.toLowerCase(), c]));
    const merged = subs.map((s) => {
      const prev = existingByPath.get(s.path.toLowerCase()) || {
        path: s.path,
        name: s.name,
        isExpanded: false,
        children: null
      };
      return applyDiscoveredToNode(prev, treeMap, curDepth + 1, maxExpandDepth);
    });
    return {
      ...node,
      children: merged,
      isExpanded: curDepth < maxExpandDepth
    };
  }
  return {
    ...node,
    isExpanded: curDepth < maxExpandDepth ? node.isExpanded : false
  };
}

const SPATIAL_LENSES = [
  { id: 'normal', label: 'Normal', icon: LayoutGrid },
  { id: 'recency', label: 'Tiempo', icon: Clock },
  { id: 'size', label: 'Peso', icon: HardDrive },
  { id: 'clusters', label: 'Islas', icon: LayoutGrid },
  { id: 'duplicates', label: 'Duplicados', icon: Files }
];

const TOPO_METRICS = [
  { id: 'activity', label: 'Actividad' },
  { id: 'size', label: 'Peso' },
  { id: 'duplicates', label: 'Duplicados' }
];

export default function App() {
  const [sysInfo, setSysInfo] = useState({ home: '', sep: '\\', favorites: [], drives: [] });
  const [treeRoot, setTreeRoot] = useState(null);
  const [depthStack, setDepthStack] = useState([]);
  const [activeDepthIndex, setActiveDepthIndex] = useState(0);

  const [selectedItem, setSelectedItem] = useState(null);
  const [viewMode, setViewMode] = useState('3d');
  const [cameraMode, setCameraMode] = useState('frontalDepth');
  const [spatialLens, setSpatialLens] = useState('normal');
  const [topographyMetric, setTopographyMetric] = useState('activity');
  const [themeId, setThemeId] = useState(() => localStorage.getItem('expled.theme') || 'matteDark');

  // Resizable panels (exact 6px dividers, persisted in localStorage)
  const [sidebarWidth, setSidebarWidth] = useState(() => {
    const v = Number(localStorage.getItem('expled.sidebarWidth'));
    return v >= 190 && v <= 480 ? v : 265;
  });
  const [inspectorWidth, setInspectorWidth] = useState(() => {
    const v = Number(localStorage.getItem('expled.inspectorWidth'));
    return v >= 260 && v <= 640 ? v : 350;
  });
  const [showInspector, setShowInspector] = useState(true);
  const [showHidden, setShowHidden] = useState(false);
  const [sortBy, setSortBy] = useState('name');
  const [ascending, setAscending] = useState(true);

  // Hybrid Search (defaults to recursive + instant current folder matches)
  const [searchQuery, setSearchQuery] = useState('');
  const [isRecursiveSearch, setIsRecursiveSearch] = useState(true);
  const [recursiveResults, setRecursiveResults] = useState([]);
  const [isSearching, setIsSearching] = useState(false);

  // X-Ray Peek-Through
  const [xRayFolderPath, setXRayFolderPath] = useState(null);
  const [xRayItems, setXRayItems] = useState([]);

  // Spatial Pocket (works in 3D, Map 2D/3D, and List 2D)
  const [pocketItems, setPocketItems] = useState([]);
  const [pocketMapDropMode, setPocketMapDropMode] = useState('none'); // 'none' | 'move' | 'copy'

  // Full Map Depth Slider (1..12)
  const [mapMaxDepth, setMapMaxDepth] = useState(3);
  const [mapDiscoveredCount, setMapDiscoveredCount] = useState(0);
  const [isLoadingMapBranches, setIsLoadingMapBranches] = useState(false);

  // Folder metrics cache (Size Lens & Topographic Map)
  const [folderMetricsCache, setFolderMetricsCache] = useState({});

  // Duplicate File Detector (3-stage SHA-256)
  const [duplicateIndex, setDuplicateIndex] = useState({ copiesByPath: {}, sizeByPath: {}, wastedBytes: 0, groupCount: 0, scannedFiles: 0 });
  const [isScanningDuplicates, setIsScanningDuplicates] = useState(false);
  const [duplicateScanRoot, setDuplicateScanRoot] = useState(null);

  // Clipboard & Inspector
  const [clipboard, setClipboard] = useState(null);
  const [previewDataUrl, setPreviewDataUrl] = useState(null);
  const [editorText, setEditorText] = useState('');
  const [originalEditorText, setOriginalEditorText] = useState('');
  const [editorError, setEditorError] = useState(null);
  const [folderPreviewItems, setFolderPreviewItems] = useState([]);

  const [cameraResetToken, setCameraResetToken] = useState(0);
  const [zoomAction, setZoomAction] = useState(null);
  const [toast, setToast] = useState(null);
  const [contextMenu, setContextMenu] = useState(null);
  const [showPartialMenu, setShowPartialMenu] = useState(false);
  const [modal, setModal] = useState(null);
  const [modalInput, setModalInput] = useState('');

  const toastTimer = useRef(null);
  const treeRootRef = useRef(null);
  treeRootRef.current = treeRoot;
  const metricsCacheRef = useRef({});
  metricsCacheRef.current = folderMetricsCache;
  const metricsRunningRef = useRef(false);

  const currentLayer = depthStack[activeDepthIndex] || depthStack[depthStack.length - 1] || null;
  const currentPath = currentLayer?.path || sysInfo.home || '';

  // Apply theme CSS vars & persist
  useEffect(() => {
    const theme = getTheme(themeId);
    applyThemeCssVars(theme);
    localStorage.setItem('expled.theme', themeId);
  }, [themeId]);

  useEffect(() => {
    localStorage.setItem('expled.sidebarWidth', String(Math.round(sidebarWidth)));
  }, [sidebarWidth]);

  useEffect(() => {
    localStorage.setItem('expled.inspectorWidth', String(Math.round(inspectorWidth)));
  }, [inspectorWidth]);

  const startResize = (which) => (e) => {
    e.preventDefault();
    let lastX = e.clientX;
    const onMove = (ev) => {
      const dx = ev.clientX - lastX;
      lastX = ev.clientX;
      if (which === 'sidebar') {
        setSidebarWidth((w) => Math.max(190, Math.min(480, w + dx)));
      } else {
        setInspectorWidth((w) => Math.max(260, Math.min(640, w - dx)));
      }
    };
    const onUp = () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
  };

  const showToast = useCallback((text, isError = false) => {
    setToast({ text, isError });
    if (toastTimer.current) clearTimeout(toastTimer.current);
    toastTimer.current = setTimeout(() => setToast(null), 3800);
  }, []);

  const copyPath = useCallback(async (text, label) => {
    try {
      await api.copyText({ text });
      showToast(`Ruta copiada: ${label || text}`);
    } catch {
      navigator.clipboard?.writeText(text);
      showToast(`Ruta copiada: ${label || text}`);
    }
  }, [showToast]);

  const loadDirectory = useCallback(async (dirPath) => {
    return await api.listDirectory({ dirPath, showHidden, sortBy, ascending });
  }, [showHidden, sortBy, ascending]);

  const rebuildTreeAt = useCallback(async (rootPath) => {
    const subs = await api.listSubdirectories({ dirPath: rootPath, showHidden });
    const nextRoot = {
      path: rootPath,
      name: folderTitle(rootPath),
      isExpanded: true,
      children: subs.map((s) => ({ path: s.path, name: s.name, isExpanded: false, children: null }))
    };
    setTreeRoot(nextRoot);
    return nextRoot;
  }, [showHidden]);

  const computeMetricsForPaths = useCallback(async (paths) => {
    if (metricsRunningRef.current) return;
    const cache = metricsCacheRef.current;
    const missing = paths.filter((p) => !cache[p] && !cache[p.toLowerCase()]).slice(0, 40);
    if (missing.length === 0) return;

    metricsRunningRef.current = true;
    try {
      const batch = await api.computeFolderMetricsBatch({ paths: missing });
      if (batch && Object.keys(batch).length > 0) {
        setFolderMetricsCache((prev) => {
          const next = { ...prev };
          for (const [k, v] of Object.entries(batch)) {
            next[k] = v;
            next[k.toLowerCase()] = v;
          }
          return next;
        });
      }
    } catch {
      // ignore transient metric failure
    } finally {
      metricsRunningRef.current = false;
    }
  }, []);

  const buildAllUserScanRoots = useCallback((extraRoot) => {
    const roots = [];
    if (extraRoot && extraRoot !== 'virtual://all-roots') roots.push(extraRoot);
    // Include ALL detected user folders (Desktop, Documents, Downloads, OneDrive, Box, Pictures, Music)
    // so duplicates spread across Desktop / OneDrive / Box / Downloads are ALWAYS caught!
    for (const fav of sysInfo.favorites) {
      if (fav.path && fav.icon !== 'home') roots.push(fav.path);
    }
    if (roots.length === 0 && sysInfo.home) roots.push(sysInfo.home);
    return roots;
  }, [sysInfo]);

  const scanDuplicatesNow = useCallback(async (scopeRoot) => {
    const rootPaths = buildAllUserScanRoots(scopeRoot || (treeRoot?.path !== 'virtual://all-roots' ? treeRoot?.path : currentPath));
    if (!rootPaths.length) return;
    setIsScanningDuplicates(true);
    setDuplicateScanRoot(rootPaths.join('|'));
    try {
      const idx = await api.scanDuplicates({ rootPaths, showHidden, maxFiles: 22000 });
      setDuplicateIndex(idx);
      const scannedTxt = idx.scannedFiles ? `${idx.scannedFiles.toLocaleString('es-ES')} archivos` : '';
      if (idx.groupCount > 0) {
        showToast(`${scannedTxt} · ${idx.groupCount} grupos con copias · ${formatBytes(idx.wastedBytes, false)} recuperables`);
      } else {
        showToast(`Escaneados ${scannedTxt}: no se encontraron archivos idénticos repetidos`);
      }
    } catch (err) {
      showToast(err.message || 'Error escaneando duplicados', true);
    } finally {
      setIsScanningDuplicates(false);
    }
  }, [buildAllUserScanRoots, treeRoot, currentPath, showHidden, showToast]);

  const discoverMapBranches = useCallback(async (rootNode, depth) => {
    if (!rootNode) return;
    setIsLoadingMapBranches(true);
    try {
      const dynamicMaxNodes = Math.min(750, 150 + depth * 55);
      const isVirtual = rootNode.path === 'virtual://all-roots';
      const rootPaths = isVirtual
        ? (rootNode.children || []).map((c) => c.path)
        : [rootNode.path];
      if (rootPaths.length === 0) return;

      const { treeMap, totalNodes } = await api.discoverDirectoryTree({
        rootPaths,
        maxDepth: isVirtual ? Math.max(1, depth - 1) : depth,
        showHidden,
        maxNodes: dynamicMaxNodes,
        activePath: currentPath
      });
      setMapDiscoveredCount(isVirtual ? totalNodes + 1 : totalNodes);
      setTreeRoot((prev) => {
        if (!prev || prev.path.toLowerCase() !== rootNode.path.toLowerCase()) return prev;
        if (isVirtual) {
          return {
            ...prev,
            isExpanded: true,
            children: (prev.children || []).map((child) => applyDiscoveredToNode(child, treeMap, 1, depth))
          };
        }
        return applyDiscoveredToNode(prev, treeMap, 0, depth);
      });
      const metricPaths = [...rootPaths, ...Object.values(treeMap).flat().map((c) => c.path)].slice(0, 42);
      computeMetricsForPaths(metricPaths);
    } catch (err) {
      showToast(err.message || 'No se pudo expandir el mapa', true);
    } finally {
      setIsLoadingMapBranches(false);
    }
  }, [showHidden, currentPath, computeMetricsForPaths, showToast]);

  const showUnifiedAllRoots = useCallback(async () => {
    const childNodes = [];
    const seen = new Set();
    for (const fav of sysInfo.favorites) {
      if (!fav.path || fav.icon === 'home') continue;
      const k = fav.path.toLowerCase();
      if (seen.has(k)) continue;
      seen.add(k);
      childNodes.push({ path: fav.path, name: fav.title, isExpanded: false, children: null });
    }
    const virtualRoot = {
      path: 'virtual://all-roots',
      name: 'Todas mis carpetas',
      isExpanded: true,
      children: childNodes
    };
    setTreeRoot(virtualRoot);
    if (cameraMode === 'topDownMap') {
      await discoverMapBranches(virtualRoot, mapMaxDepth);
    } else {
      // Pre-load immediate children of each top folder for quick sidebar expansion
      await discoverMapBranches(virtualRoot, 2);
    }
  }, [sysInfo.favorites, cameraMode, discoverMapBranches, mapMaxDepth]);

  const jumpToRoot = useCallback(async (rootPath) => {
    try {
      const items = await loadDirectory(rootPath);
      setDepthStack([{ path: rootPath, title: folderTitle(rootPath), items, depthIndex: 0 }]);
      setActiveDepthIndex(0);
      setSelectedItem(null);
      setXRayFolderPath(null);
      setXRayItems([]);
      setSearchQuery('');
      setRecursiveResults([]);
      const nextRoot = await rebuildTreeAt(rootPath);
      if (cameraMode === 'topDownMap') {
        discoverMapBranches(nextRoot, mapMaxDepth);
      }
    } catch (err) {
      showToast(err.message || 'No se pudo abrir la carpeta', true);
    }
  }, [loadDirectory, rebuildTreeAt, cameraMode, discoverMapBranches, mapMaxDepth, showToast]);

  // Initial load
  useEffect(() => {
    if (!api) return;
    api.getSystemRoots().then((info) => {
      setSysInfo(info);
      jumpToRoot(info.home);
    });
  }, []);

  // Reload current layer when sort/hidden changes
  useEffect(() => {
    if (!currentPath) return;
    loadDirectory(currentPath).then((items) => {
      setDepthStack((prev) => prev.map((l, idx) => (idx === activeDepthIndex ? { ...l, items } : l)));
    }).catch(() => {});
  }, [showHidden, sortBy, ascending]);

  // Debounced Map depth slider refresh (1..12 levels)
  useEffect(() => {
    if (cameraMode !== 'topDownMap' || !treeRootRef.current) return;
    const t = setTimeout(() => {
      if (treeRootRef.current) {
        discoverMapBranches(treeRootRef.current, mapMaxDepth);
      }
    }, 150);
    return () => clearTimeout(t);
  }, [mapMaxDepth, cameraMode, discoverMapBranches]);

  // Trigger size metrics or duplicate scan when lens/topography changes
  useEffect(() => {
    if (spatialLens === 'size' && currentLayer?.items) {
      const folderPaths = currentLayer.items.filter((i) => i.isDirectory).map((i) => i.path);
      computeMetricsForPaths(folderPaths);
    } else if (spatialLens === 'duplicates') {
      if (!duplicateScanRoot && !isScanningDuplicates) {
        scanDuplicatesNow();
      }
    }
  }, [spatialLens, currentLayer]);

  useEffect(() => {
    if (cameraMode === 'topDownMap' && topographyMetric === 'duplicates') {
      if (!duplicateScanRoot && !isScanningDuplicates) {
        scanDuplicatesNow();
      }
    }
  }, [cameraMode, topographyMetric]);

  // Hybrid search debounce
  useEffect(() => {
    const q = searchQuery.trim();
    if (!q || !isRecursiveSearch || !currentPath) {
      setRecursiveResults([]);
      setIsSearching(false);
      return;
    }
    setIsSearching(true);
    let cancelled = false;
    const searchRoot = cameraMode === 'topDownMap' && treeRoot ? treeRoot.path : currentPath;
    const t = setTimeout(async () => {
      try {
        const res = await api.searchRecursively({ rootPath: searchRoot, query: q, showHidden });
        if (!cancelled) setRecursiveResults(res);
      } finally {
        if (!cancelled) setIsSearching(false);
      }
    }, 180);
    return () => {
      cancelled = true;
      clearTimeout(t);
    };
  }, [searchQuery, isRecursiveSearch, currentPath, cameraMode, treeRoot, showHidden]);

  const displayedItems = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    const base = currentLayer?.items || [];
    if (!q) return base;
    const localMatches = base.filter((i) => i.name.toLowerCase().includes(q));
    if (!isRecursiveSearch) return localMatches;
    const seen = new Set(localMatches.map((i) => i.path.toLowerCase()));
    const combined = [...localMatches];
    for (const hit of recursiveResults) {
      const k = hit.path.toLowerCase();
      if (!seen.has(k)) {
        seen.add(k);
        combined.push(hit);
      }
    }
    return combined;
  }, [currentLayer, searchQuery, isRecursiveSearch, recursiveResults]);

  // Preview & integrated editor loader
  useEffect(() => {
    setPreviewDataUrl(null);
    setEditorText('');
    setOriginalEditorText('');
    setEditorError(null);
    setFolderPreviewItems([]);
    if (!selectedItem) return;

    let cancelled = false;
    (async () => {
      try {
        if (selectedItem.category === 'image') {
          const ext = (selectedItem.extension || 'png').toLowerCase();
          const mime = ext === 'svg' ? 'image/svg+xml' : ext === 'jpg' ? 'image/jpeg' : `image/${ext}`;
          const url = await api.readFileDataUrl({ itemPath: selectedItem.path, mime });
          if (!cancelled) setPreviewDataUrl(url);
        } else if (selectedItem.category === 'pdf') {
          const url = await api.readFileDataUrl({ itemPath: selectedItem.path, mime: 'application/pdf' });
          if (!cancelled) setPreviewDataUrl(url);
        } else if (selectedItem.category === 'text' || selectedItem.category === 'code') {
          const txt = await api.readText({ itemPath: selectedItem.path });
          if (!cancelled) {
            setEditorText(txt);
            setOriginalEditorText(txt);
          }
        } else if (selectedItem.isDirectory) {
          const children = await api.listDirectory({ dirPath: selectedItem.path, showHidden, sortBy: 'name', ascending: true });
          if (!cancelled) setFolderPreviewItems(children.slice(0, 40));
        }
      } catch (err) {
        if (!cancelled) setEditorError(err.message || 'No se pudo cargar vista previa');
      }
    })();
    return () => { cancelled = true; };
  }, [selectedItem, showHidden]);

  const toggleTreeNode = useCallback(async (nodePath) => {
    const target = findNode(treeRoot, nodePath);
    if (!target) return;
    if (target.isExpanded) {
      setTreeRoot((prev) => updateTreeImmutably(prev, nodePath, (n) => ({ ...n, isExpanded: false })));
      return;
    }
    if (target.children === null) {
      const subs = await api.listSubdirectories({ dirPath: nodePath, showHidden });
      setTreeRoot((prev) =>
        updateTreeImmutably(prev, nodePath, (n) => ({
          ...n,
          isExpanded: true,
          children: subs.map((s) => ({ path: s.path, name: s.name, isExpanded: false, children: null }))
        }))
      );
    } else {
      setTreeRoot((prev) => updateTreeImmutably(prev, nodePath, (n) => ({ ...n, isExpanded: true })));
    }
  }, [treeRoot, showHidden]);

  const toggleBranchInMap = useCallback(async (nodePath) => {
    const target = findNode(treeRoot, nodePath);
    if (!target) return;
    if (target.isExpanded && target.children && target.children.length > 0) {
      setTreeRoot((prev) => updateTreeImmutably(prev, nodePath, (n) => ({ ...n, isExpanded: false })));
      return;
    }
    const { treeMap } = await api.discoverDirectoryTree({ rootPath: nodePath, maxDepth: 2, showHidden, maxNodes: 80 });
    setTreeRoot((prev) =>
      updateTreeImmutably(prev, nodePath, (n) => applyDiscoveredToNode(n, treeMap, 0, 2))
    );
    showToast(`Rama «${target.name}» expandida en el mapa`);
  }, [treeRoot, showHidden, showToast]);

  const toggleCameraMode = useCallback(async () => {
    if (cameraMode === 'frontalDepth') {
      setXRayFolderPath(null);
      setXRayItems([]);
      setPocketMapDropMode('none');
      setCameraMode('topDownMap');
      if (treeRoot) discoverMapBranches(treeRoot, mapMaxDepth);
    } else {
      setPocketMapDropMode('none');
      setCameraMode('frontalDepth');
    }
  }, [cameraMode, treeRoot, discoverMapBranches, mapMaxDepth]);

  const jumpDirectlyTo = useCallback(async (targetPath, switchToFrontal = false) => {
    if (!targetPath || targetPath === 'virtual://all-roots') return;
    if (switchToFrontal && cameraMode === 'topDownMap') {
      setPocketMapDropMode('none');
      setCameraMode('frontalDepth');
    }
    const activeRoot = treeRootRef.current;
    if (!activeRoot || activeRoot.path === 'virtual://all-roots') {
      // Keep unified tree intact when jumping to any folder inside it!
      try {
        const items = await loadDirectory(targetPath);
        setDepthStack([{ path: targetPath, title: folderTitle(targetPath), items, depthIndex: 0 }]);
        setActiveDepthIndex(0);
        setSelectedItem(null);
        setXRayFolderPath(null);
        setXRayItems([]);
        setSearchQuery('');
      } catch (err) {
        showToast(err.message || 'No se pudo abrir la carpeta', true);
      }
      return;
    }
    const rootP = activeRoot.path;
    if (targetPath.toLowerCase() === rootP.toLowerCase()) return jumpToRoot(rootP);

    const sep = sysInfo.sep || '\\';
    const rootPrefix = rootP.endsWith(sep) ? rootP : `${rootP}${sep}`;

    if (targetPath.toLowerCase().startsWith(rootPrefix.toLowerCase())) {
      const rel = targetPath.slice(rootPrefix.length).split(/[\\/]/).filter(Boolean);
      try {
        // Load the final target folder first so navigation feels instantaneous
        const targetItems = await loadDirectory(targetPath);
        const newStack = [];
        let cursor = rootP;
        newStack.push({ path: cursor, title: folderTitle(cursor), items: [], depthIndex: 0 });
        for (let i = 0; i < rel.length; i++) {
          cursor = cursor.endsWith(sep) ? `${cursor}${rel[i]}` : `${cursor}${sep}${rel[i]}`;
          const isFinal = i === rel.length - 1;
          newStack.push({
            path: cursor,
            title: folderTitle(cursor),
            items: isFinal ? targetItems : [],
            depthIndex: newStack.length
          });
        }
        setDepthStack(newStack);
        setActiveDepthIndex(newStack.length - 1);
        setSelectedItem(null);
        setXRayFolderPath(null);
        setXRayItems([]);
        setSearchQuery('');
      } catch (err) {
        showToast(err.message || 'No se pudo acceder a esa carpeta', true);
      }
      return;
    }

    await jumpToRoot(targetPath);
  }, [cameraMode, sysInfo.sep, loadDirectory, jumpToRoot, showToast]);

  const jumpToPathAndSelect = useCallback(async (targetFilePath) => {
    const parent = dirnameOf(targetFilePath);
    setCameraMode('frontalDepth');
    setSearchQuery('');
    setRecursiveResults([]);
    await jumpDirectlyTo(parent);
    try {
      const items = await loadDirectory(parent);
      const match = items.find((i) => i.path.toLowerCase() === targetFilePath.toLowerCase());
      if (match) setSelectedItem(match);
    } catch {}
  }, [jumpDirectlyTo, loadDirectory]);

  const diveInto = useCallback(async (item) => {
    if (!item.isDirectory) {
      await api.openDefault({ itemPath: item.path });
      return;
    }
    try {
      const existingIdx = depthStack.findIndex((l) => l.path.toLowerCase() === item.path.toLowerCase());
      const items = await loadDirectory(item.path);
      if (existingIdx >= 0) {
        setDepthStack((prev) => prev.map((l, i) => (i === existingIdx ? { ...l, items } : l)));
        setActiveDepthIndex(existingIdx);
      } else {
        const trimmed = depthStack.slice(0, activeDepthIndex + 1);
        const nextDepth = trimmed.length > 0 ? trimmed[trimmed.length - 1].depthIndex + 1 : 0;
        setDepthStack([...trimmed, { path: item.path, title: folderTitle(item.path), items, depthIndex: nextDepth }]);
        setActiveDepthIndex(trimmed.length);
      }
      setSelectedItem(null);
      setXRayFolderPath(null);
      setXRayItems([]);
      setSearchQuery('');
    } catch (err) {
      showToast(err.message || 'No se pudo abrir la carpeta', true);
    }
  }, [depthStack, activeDepthIndex, loadDirectory, showToast]);

  const toggleXRay = useCallback(async (item) => {
    const target = item || selectedItem;
    if (!target || !target.isDirectory) {
      setXRayFolderPath(null);
      setXRayItems([]);
      return;
    }
    if (xRayFolderPath === target.path) {
      setXRayFolderPath(null);
      setXRayItems([]);
      return;
    }
    try {
      const children = await loadDirectory(target.path);
      setSelectedItem(target);
      setXRayFolderPath(target.path);
      setXRayItems(children.slice(0, 12));
    } catch (err) {
      showToast(err.message || 'No se pudo abrir Rayos X', true);
    }
  }, [selectedItem, xRayFolderPath, loadDirectory, showToast]);

  const activateXRayItem = useCallback(async (item) => {
    setXRayFolderPath(null);
    setXRayItems([]);
    if (item.isDirectory) {
      await jumpDirectlyTo(item.path);
    } else {
      await jumpToPathAndSelect(item.path);
    }
  }, [jumpDirectlyTo, jumpToPathAndSelect]);

  // Spatial Pocket operations
  const addToPocket = useCallback((item) => {
    if (!item) return;
    setPocketItems((prev) => {
      if (prev.some((p) => p.path.toLowerCase() === item.path.toLowerCase())) {
        showToast(`«${item.name}» ya está en el Bolsillo Espacial`);
        return prev;
      }
      showToast(`Añadido al Bolsillo Espacial: «${item.name}»`);
      return [...prev, item];
    });
  }, [showToast]);

  const addFolderPathToPocket = useCallback((folderPath) => {
    addToPocket({
      path: folderPath,
      name: folderTitle(folderPath),
      isDirectory: true,
      category: 'folder',
      size: 0
    });
  }, [addToPocket]);

  const reloadCurrent = useCallback(async () => {
    if (!currentPath) return;
    try {
      const items = await loadDirectory(currentPath);
      setDepthStack((prev) => prev.map((l, i) => (i === activeDepthIndex ? { ...l, items } : l)));
    } catch {}
  }, [currentPath, activeDepthIndex, loadDirectory]);

  const movePocketTo = useCallback(async (destPath) => {
    if (!pocketItems.length) return;
    let moved = 0;
    const remaining = [];
    for (const it of pocketItems) {
      if (it.path.toLowerCase() === destPath.toLowerCase() || pathHasPrefix(destPath, it.path)) {
        remaining.push(it);
        continue;
      }
      try {
        await api.move({ itemPath: it.path, targetDir: destPath });
        moved++;
      } catch (err) {
        remaining.push(it);
        showToast(err.message || 'Error al mover', true);
      }
    }
    setPocketItems(remaining);
    if (!remaining.length) setPocketMapDropMode('none');
    await reloadCurrent();
    if (cameraMode === 'topDownMap' && treeRoot) discoverMapBranches(treeRoot, mapMaxDepth);
    if (moved > 0) {
      showToast(moved === 1 ? `1 elemento movido a «${folderTitle(destPath)}»` : `${moved} elementos movidos a «${folderTitle(destPath)}»`);
    }
  }, [pocketItems, reloadCurrent, cameraMode, treeRoot, discoverMapBranches, mapMaxDepth, showToast]);

  const copyPocketTo = useCallback(async (destPath) => {
    if (!pocketItems.length) return;
    let copied = 0;
    for (const it of pocketItems) {
      try {
        await api.copy({ itemPath: it.path, targetDir: destPath });
        copied++;
      } catch (err) {
        showToast(err.message || 'Error al copiar', true);
      }
    }
    await reloadCurrent();
    if (cameraMode === 'topDownMap' && treeRoot) discoverMapBranches(treeRoot, mapMaxDepth);
    if (copied > 0) {
      showToast(copied === 1 ? `1 elemento copiado a «${folderTitle(destPath)}»` : `${copied} elementos copiados a «${folderTitle(destPath)}»`);
    }
  }, [pocketItems, reloadCurrent, cameraMode, treeRoot, discoverMapBranches, mapMaxDepth, showToast]);

  const handleSelectFromMap = useCallback(async (targetPath) => {
    if (!targetPath || targetPath === 'virtual://all-roots') return;
    if (pocketMapDropMode === 'move') {
      await movePocketTo(targetPath);
      setPocketMapDropMode('none');
      return;
    }
    if (pocketMapDropMode === 'copy') {
      await copyPocketTo(targetPath);
      setPocketMapDropMode('none');
      return;
    }
    await jumpDirectlyTo(targetPath);
    setCameraMode('frontalDepth');
  }, [pocketMapDropMode, movePocketTo, copyPocketTo, jumpDirectlyTo]);

  const removePathFromDupIndex = useCallback((removedPath) => {
    setDuplicateIndex((prev) => {
      const nextMap = { ...prev.copiesByPath };
      const group = nextMap[removedPath];
      delete nextMap[removedPath];
      if (group) {
        const rem = group.filter((p) => p !== removedPath);
        if (rem.length >= 2) {
          rem.forEach((p) => { nextMap[p] = rem; });
        } else {
          rem.forEach((p) => { delete nextMap[p]; });
        }
      }
      const seen = new Set();
      let wasted = 0;
      let count = 0;
      for (const g of Object.values(nextMap)) {
        const k = g.join('|');
        if (g.length >= 2 && !seen.has(k)) {
          seen.add(k);
          count++;
          wasted += (prev.sizeByPath[g[0]] || 0) * (g.length - 1);
        }
      }
      return { ...prev, copiesByPath: nextMap, wastedBytes: wasted, groupCount: count };
    });
  }, []);

  const handleTrashPath = useCallback(async (targetPath) => {
    try {
      await api.trash({ itemPath: targetPath });
      removePathFromDupIndex(targetPath);
      if (selectedItem?.path === targetPath) setSelectedItem(null);
      await reloadCurrent();
      showToast(`Enviado a la Papelera: «${folderTitle(targetPath)}»`);
    } catch (err) {
      showToast(err.message || 'Error al enviar a la Papelera', true);
    }
  }, [removePathFromDupIndex, selectedItem, reloadCurrent, showToast]);

  const stepBack = useCallback(async () => {
    if (activeDepthIndex > 0) {
      const prevIndex = activeDepthIndex - 1;
      const prevLayer = depthStack[prevIndex];
      setActiveDepthIndex(prevIndex);
      setSelectedItem(null);
      setXRayFolderPath(null);
      setXRayItems([]);
      if (prevLayer && prevLayer.items.length === 0) {
        loadDirectory(prevLayer.path).then((items) => {
          setDepthStack((prev) => prev.map((l, idx) => (idx === prevIndex ? { ...l, items } : l)));
        }).catch(() => {});
      }
      return;
    }
    const crumbs = splitBreadcrumbs(currentPath);
    if (crumbs.length > 1) {
      await jumpToRoot(crumbs[crumbs.length - 2].path);
    }
  }, [activeDepthIndex, depthStack, currentPath, loadDirectory, jumpToRoot]);

  const stepForward = useCallback(() => {
    if (activeDepthIndex < depthStack.length - 1) {
      setActiveDepthIndex((i) => i + 1);
      setSelectedItem(null);
    }
  }, [activeDepthIndex, depthStack.length]);

  const handleSaveEditor = useCallback(async () => {
    if (!selectedItem) return;
    try {
      await api.writeText({ itemPath: selectedItem.path, content: editorText });
      setOriginalEditorText(editorText);
      await reloadCurrent();
      showToast(`Guardado «${selectedItem.name}»`);
    } catch (err) {
      showToast(err.message || 'Error al guardar', true);
    }
  }, [selectedItem, editorText, reloadCurrent, showToast]);

  const handlePaste = useCallback(async () => {
    if (!clipboard || !currentPath) return;
    try {
      if (clipboard.op === 'copy') {
        await api.copy({ itemPath: clipboard.item.path, targetDir: currentPath });
        showToast(`Pegado «${clipboard.item.name}»`);
      } else {
        await api.move({ itemPath: clipboard.item.path, targetDir: currentPath });
        setClipboard(null);
        showToast(`Movido «${clipboard.item.name}»`);
      }
      await reloadCurrent();
    } catch (err) {
      showToast(err.message || 'Error al pegar', true);
    }
  }, [clipboard, currentPath, reloadCurrent, showToast]);

  const handleModalSubmit = async (e) => {
    e.preventDefault();
    const val = modalInput.trim();
    if (!val || !modal) return;
    try {
      if (modal.type === 'newFolder') {
        await api.createFolder({ dirPath: currentPath, name: val });
        showToast(`Carpeta «${val}» creada`);
      } else if (modal.type === 'newFile') {
        await api.createFile({ dirPath: currentPath, name: val });
        showToast(`Archivo «${val}» creado`);
      } else if (modal.type === 'rename' && modal.item) {
        await api.rename({ itemPath: modal.item.path, newName: val });
        showToast(`Renombrado a «${val}»`);
      } else if (modal.type === 'groupPocket') {
        const destParent = modal.destPath || currentPath;
        const created = await api.createFolder({ dirPath: destParent, name: val });
        await movePocketTo(created);
      }
      setModal(null);
      setModalInput('');
      await reloadCurrent();
    } catch (err) {
      showToast(err.message || 'No se pudo completar la acción', true);
    }
  };

  // Global keyboard shortcuts
  useEffect(() => {
    const onKeyDown = (e) => {
      const tag = document.activeElement?.tagName;
      const inInput = tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT';

      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 's') {
        e.preventDefault();
        handleSaveEditor();
        return;
      }
      if (inInput) return;

      if (e.key === 'Tab') {
        e.preventDefault();
        toggleCameraMode();
      } else if (e.key === ' ' && cameraMode === 'frontalDepth' && selectedItem?.isDirectory) {
        e.preventDefault();
        toggleXRay(selectedItem);
      } else if (e.key.toLowerCase() === 'b' && !e.ctrlKey && !e.metaKey && selectedItem) {
        e.preventDefault();
        addToPocket(selectedItem);
      } else if (e.key === 'Escape') {
        if (contextMenu) setContextMenu(null);
        else if (showPartialMenu) setShowPartialMenu(false);
        else if (xRayFolderPath) { setXRayFolderPath(null); setXRayItems([]); }
        else if (pocketMapDropMode !== 'none') setPocketMapDropMode('none');
        else if (cameraMode === 'topDownMap') setCameraMode('frontalDepth');
        else stepBack();
      } else if (e.key === 'Backspace') {
        e.preventDefault();
        stepBack();
      } else if (e.key === 'Enter' && selectedItem && cameraMode === 'frontalDepth') {
        diveInto(selectedItem);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [handleSaveEditor, toggleCameraMode, toggleXRay, addToPocket, contextMenu, showPartialMenu, xRayFolderPath, pocketMapDropMode, cameraMode, stepBack, selectedItem, diveInto]);

  const breadcrumbs = useMemo(() => splitBreadcrumbs(currentPath), [currentPath]);
  const isEditorDirty = (selectedItem?.category === 'text' || selectedItem?.category === 'code') && editorText !== originalEditorText;

  // Compute duplicate copies for selected file OR folder
  const otherDuplicateCopies = useMemo(() => {
    if (!selectedItem || selectedItem.isDirectory) return [];
    const group = duplicateIndex.copiesByPath[selectedItem.path] || [];
    return group.filter((p) => p !== selectedItem.path);
  }, [selectedItem, duplicateIndex]);

  const folderDuplicateEntries = useMemo(() => {
    if (!selectedItem || !selectedItem.isDirectory) return [];
    const entries = [];
    for (const [filePath, group] of Object.entries(duplicateIndex.copiesByPath)) {
      if (!pathHasPrefix(filePath, selectedItem.path)) continue;
      const others = group.filter((p) => p !== filePath);
      if (!others.length) continue;
      entries.push({
        localFile: filePath,
        otherCopies: others,
        size: duplicateIndex.sizeByPath[filePath] || 0
      });
    }
    return entries.sort((a, b) => b.size - a.size);
  }, [selectedItem, duplicateIndex]);

  const activeFullPath = selectedItem?.path || currentPath;

  return (
    <div
      className="app-shell"
      onClick={() => {
        if (contextMenu) setContextMenu(null);
        if (showPartialMenu) setShowPartialMenu(false);
      }}
    >
      <Sidebar
        width={sidebarWidth}
        favorites={sysInfo.favorites}
        drives={sysInfo.drives}
        treeRoot={treeRoot}
        currentPath={currentPath}
        activeDepthIndex={currentLayer?.depthIndex ?? 0}
        onShowUnifiedAll={showUnifiedAllRoots}
        onJumpRoot={jumpToRoot}
        onToggleNode={toggleTreeNode}
        onJumpDirect={(p) => jumpDirectlyTo(p, true)}
      />

      <div
        className="resize-handle"
        onPointerDown={startResize('sidebar')}
        onDoubleClick={() => setSidebarWidth(265)}
        title="Arrastrar para redimensionar · Doble clic: restaurar"
      />

      <main className="main-area">
        <header className="toolbar">
          <button className="icon-btn" onClick={stepBack} title="Atrás (Backspace)">
            <ChevronLeft size={14} />
          </button>
          <button className="icon-btn" onClick={stepForward} disabled={activeDepthIndex >= depthStack.length - 1} title="Adelante">
            <ChevronRight size={14} />
          </button>

          <div className="active-folder-title">
            <Folder size={13} color="var(--accent-slate)" />
            <span>{currentLayer?.title || 'Inicio'}</span>
          </div>

          <div className="search-box">
            <Search size={12} color="#858d9c" />
            <input
              placeholder={isRecursiveSearch ? 'Buscar archivos o carpetas...' : 'Filtrar esta carpeta...'}
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter' && displayedItems.length > 0) {
                  const first = displayedItems[0];
                  if (first.isDirectory) jumpDirectlyTo(first.path);
                  else jumpToPathAndSelect(first.path);
                }
              }}
            />
            {searchQuery && (
              <button style={{ border: 'none', background: 'transparent', color: 'var(--text-muted)', cursor: 'pointer', display: 'flex' }} onClick={() => setSearchQuery('')}>
                <X size={12} />
              </button>
            )}
            <button
              className={`search-toggle ${isRecursiveSearch ? 'active' : ''}`}
              onClick={() => setIsRecursiveSearch((v) => !v)}
              title="Incluir subcarpetas en la búsqueda"
            >
              {isSearching ? '...' : 'Subcarpetas'}
            </button>
          </div>

          <button className="icon-btn" onClick={() => { setModal({ type: 'newFolder' }); setModalInput(''); }} title="Nueva carpeta">
            <FolderPlus size={14} />
          </button>
          <button className="icon-btn" onClick={() => { setModal({ type: 'newFile' }); setModalInput(''); }} title="Nuevo archivo">
            <FilePlus2 size={14} />
          </button>

          {clipboard && (
            <button className="icon-btn primary" onClick={handlePaste} title={`Pegar ${clipboard.item.name}`}>
              <ClipboardPaste size={13} />
              <span>{clipboard.op === 'cut' ? 'Mover aquí' : 'Pegar'}</span>
            </button>
          )}

          <button
            className="icon-btn"
            onClick={() => {
              const order = ['name', 'date', 'size', 'kind'];
              setSortBy(order[(order.indexOf(sortBy) + 1) % order.length]);
            }}
            title={`Ordenar por: ${sortBy}`}
          >
            <ArrowDownUp size={13} />
          </button>

          <button className="icon-btn" onClick={() => setShowHidden((v) => !v)} title="Mostrar/ocultar archivos ocultos">
            {showHidden ? <Eye size={13} /> : <EyeOff size={13} />}
          </button>

          <select
            className="theme-select"
            value={themeId}
            onChange={(e) => setThemeId(e.target.value)}
            title="Estilo visual"
          >
            {THEME_LIST.map((t) => (
              <option key={t.id} value={t.id}>{t.label}</option>
            ))}
          </select>

          {viewMode === '3d' && (
            <button className="icon-btn" onClick={toggleCameraMode} title="Alternar Mapa 3D Topográfico (Tab)">
              {cameraMode === 'topDownMap' ? <View size={13} /> : <MapIcon size={13} />}
              <span>{cameraMode === 'topDownMap' ? 'Frontal' : 'Mapa 3D'}</span>
            </button>
          )}

          <button className="icon-btn" onClick={() => setViewMode((v) => (v === '3d' ? 'list' : '3d'))} title="Cambiar entre 3D y Lista 2D">
            {viewMode === '3d' ? <List size={13} /> : <View size={13} />}
          </button>

          <button className="icon-btn" onClick={() => setShowInspector((v) => !v)} title="Mostrar/ocultar inspector">
            <PanelRight size={13} />
          </button>
        </header>

        <div className="viewport-container">
          {viewMode === '3d' ? (
            <DepthScene3D
              depthStack={depthStack}
              activeDepthIndex={activeDepthIndex}
              displayedItems={displayedItems}
              selectedItem={selectedItem}
              cameraMode={cameraMode}
              spatialLens={spatialLens}
              topographyMetric={topographyMetric}
              themeId={themeId}
              treeRoot={treeRoot}
              currentPath={currentPath}
              mapMaxDepth={mapMaxDepth}
              xRayFolderPath={xRayFolderPath}
              xRayItems={xRayItems}
              folderMetricsCache={folderMetricsCache}
              duplicateIndex={duplicateIndex}
              isScanningDuplicates={isScanningDuplicates}
              cameraResetToken={cameraResetToken}
              zoomAction={zoomAction}
              onSelectItem={setSelectedItem}
              onDiveItem={diveInto}
              onJumpLayer={(idx) => { setActiveDepthIndex(idx); setSelectedItem(null); }}
              onSelectFromMap={handleSelectFromMap}
              onToggleBranchInMap={toggleBranchInMap}
              onActivateXRayItem={activateXRayItem}
              onCloseXRay={() => { setXRayFolderPath(null); setXRayItems([]); }}
              onOpenContextMenu={(menu) => setContextMenu(menu)}
            />
          ) : (
            <div className="list-view">
              {displayedItems.map((item) => {
                const dupCount = item.isDirectory
                  ? Object.keys(duplicateIndex.copiesByPath).filter((p) => pathHasPrefix(p, item.path)).length
                  : (duplicateIndex.copiesByPath[item.path] || []).length;
                return (
                  <div
                    key={item.path}
                    className={`list-row ${selectedItem?.path === item.path ? 'selected' : ''}`}
                    onClick={() => setSelectedItem(item)}
                    onDoubleClick={() => diveInto(item)}
                    onContextMenu={(e) => {
                      e.preventDefault();
                      setSelectedItem(item);
                      setContextMenu({ x: e.clientX, y: e.clientY, mode: 'frontal', item });
                    }}
                  >
                    {item.isDirectory ? <Folder size={14} color="var(--accent-slate)" /> : <FileText size={14} color="#858a94" />}
                    <span style={{ flex: 1, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{item.name}</span>
                    {dupCount > 0 && (
                      <span className="dup-badge">{item.isDirectory ? `${dupCount} dup` : `×${dupCount}`}</span>
                    )}
                    <span style={{ color: 'var(--text-muted)', fontSize: 11 }}>{formatBytes(item.size, item.isDirectory)}</span>
                    <button
                      className="icon-btn"
                      style={{ height: 22, padding: '0 6px' }}
                      onClick={(e) => { e.stopPropagation(); addToPocket(item); }}
                      title="Agregar al Bolsillo Espacial"
                    >
                      <Inbox size={11} />
                    </button>
                  </div>
                );
              })}
            </div>
          )}

          {/* Top Floating 3D Lens / Topographic Controls */}
          {viewMode === '3d' && (
            <div className="top-lens-wrap">
              <div className="top-lens-pill">
                {cameraMode === 'topDownMap' ? (
                  <>
                    <Mountain size={12} color="var(--text-secondary)" />
                    <span style={{ fontSize: 11, color: 'var(--text-secondary)' }}>Topografía:</span>
                    {TOPO_METRICS.map((m) => (
                      <button
                        key={m.id}
                        className={`lens-btn ${topographyMetric === m.id ? 'active' : ''}`}
                        onClick={() => setTopographyMetric(m.id)}
                      >
                        {m.label}
                      </button>
                    ))}

                    <div className="pill-sep" />
                    <span style={{ fontSize: 11, color: 'var(--text-secondary)' }}>Niveles:</span>
                    <input
                      className="depth-slider"
                      type="range"
                      min={1}
                      max={12}
                      step={1}
                      value={mapMaxDepth}
                      onChange={(e) => setMapMaxDepth(Number(e.target.value))}
                    />
                    <span style={{ fontFamily: 'ui-monospace, Consolas, monospace', fontSize: 11, fontWeight: 700, color: 'var(--accent-slate)' }}>
                      {mapMaxDepth}
                    </span>
                    {mapDiscoveredCount > 0 && (
                      <span style={{ fontFamily: 'ui-monospace, Consolas, monospace', fontSize: 10, color: 'var(--text-muted)' }}>
                        ({mapDiscoveredCount})
                      </span>
                    )}
                    {(isLoadingMapBranches || isScanningDuplicates) && (
                      <span style={{ fontSize: 10, color: 'var(--text-secondary)' }}>…</span>
                    )}
                    {topographyMetric === 'duplicates' && !isScanningDuplicates && duplicateIndex.groupCount > 0 && (
                      <span style={{ fontSize: 10, fontFamily: 'ui-monospace, Consolas, monospace', color: 'var(--warn)', fontWeight: 600 }}>
                        {duplicateIndex.groupCount} grupos · {formatBytes(duplicateIndex.wastedBytes, false)}
                      </span>
                    )}

                    <div className="pill-sep" />
                    <button
                      className="lens-btn"
                      onClick={() => jumpToRoot(sysInfo.drives[0] || 'C:\\')}
                      title="Ver el mapa desde la unidad raíz"
                    >
                      <HardDrive size={11} />
                      <span>{(sysInfo.drives[0] || 'C:\\').replace(/\\$/, '')} raíz</span>
                    </button>
                  </>
                ) : (
                  <>
                    {SPATIAL_LENSES.map((l) => {
                      const Icon = l.icon;
                      return (
                        <button
                          key={l.id}
                          className={`lens-btn ${spatialLens === l.id ? 'active' : ''}`}
                          onClick={() => setSpatialLens(l.id)}
                        >
                          <Icon size={11} />
                          <span>{l.label}</span>
                        </button>
                      );
                    })}

                    {isScanningDuplicates ? (
                      <>
                        <div className="pill-sep" />
                        <span style={{ fontSize: 11, color: 'var(--text-secondary)' }}>Buscando copias...</span>
                      </>
                    ) : (spatialLens === 'duplicates' || duplicateIndex.groupCount > 0) && (
                      <>
                        <div className="pill-sep" />
                        <span style={{ fontSize: 11, fontFamily: 'ui-monospace, Consolas, monospace', color: duplicateIndex.groupCount > 0 ? 'var(--warn)' : 'var(--text-secondary)', fontWeight: 600 }}>
                          {duplicateIndex.groupCount > 0
                            ? `${duplicateIndex.groupCount} grupos · ${formatBytes(duplicateIndex.wastedBytes, false)} extra`
                            : '0 duplicados'}
                        </span>
                        <button className="lens-btn" style={{ padding: '3px 5px' }} onClick={() => scanDuplicatesNow()} title="Volver a escanear copias">
                          <RefreshCw size={11} />
                        </button>
                      </>
                    )}

                    {selectedItem?.isDirectory && (
                      <>
                        <div className="pill-sep" />
                        <button
                          className={`lens-btn ${xRayFolderPath === selectedItem.path ? 'active' : ''}`}
                          onClick={() => toggleXRay(selectedItem)}
                        >
                          <Eye size={11} />
                          <span>{xRayFolderPath === selectedItem.path ? 'Cerrar Rayos X' : 'Rayos X (Espacio)'}</span>
                        </button>
                      </>
                    )}
                  </>
                )}
              </div>
            </div>
          )}

          {/* Live Search Results Overlay (works in 3D, Map 2D, and List 2D) */}
          {searchQuery.trim().length > 0 && (
            <div className="search-results-overlay">
              <div className="search-results-header">
                <Search size={12} color="var(--accent-slate)" />
                <span style={{ fontWeight: 600 }}>{isSearching ? 'Buscando...' : `${displayedItems.length} resultados`}</span>
                <span style={{ flex: 1, textAlign: 'right', color: 'var(--text-muted)', fontSize: 10 }}>Clic para saltar</span>
                <button style={{ border: 'none', background: 'transparent', color: 'var(--text-secondary)', cursor: 'pointer', display: 'flex' }} onClick={() => setSearchQuery('')}>
                  <X size={13} />
                </button>
              </div>
              <div className="search-results-list">
                {displayedItems.length === 0 ? (
                  <div style={{ padding: 18, textAlign: 'center', color: 'var(--text-secondary)', fontSize: 12 }}>
                    {isSearching ? 'Explorando subcarpetas...' : `Sin coincidencias para «${searchQuery}»`}
                  </div>
                ) : (
                  displayedItems.slice(0, 80).map((it) => (
                    <button
                      key={it.path}
                      className="search-result-row"
                      onClick={() => {
                        if (it.isDirectory) { setSearchQuery(''); setCameraMode('frontalDepth'); jumpDirectlyTo(it.path); }
                        else jumpToPathAndSelect(it.path);
                      }}
                    >
                      {it.isDirectory ? <Folder size={13} color="var(--accent-slate)" /> : <FileText size={13} color="#858a94" />}
                      <div style={{ flex: 1, minWidth: 0 }}>
                        <div style={{ fontSize: 12, fontWeight: 500, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{it.name}</div>
                        <div style={{ fontSize: 9.5, fontFamily: 'ui-monospace, Consolas, monospace', color: 'var(--text-muted)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                          {dirnameOf(it.path)}
                        </div>
                      </div>
                      <span style={{ fontSize: 10, fontFamily: 'ui-monospace, Consolas, monospace', color: 'var(--text-secondary)' }}>
                        {formatBytes(it.size, it.isDirectory)}
                      </span>
                    </button>
                  ))
                )}
              </div>
            </div>
          )}

          {/* Bottom Floating Spatial Pocket + Toasts + 3D HUD */}
          <div className="hud-stack">
            {toast && (
              <div className={`toast-pill ${toast.isError ? 'error' : ''}`}>
                <span>{toast.text}</span>
              </div>
            )}

            {pocketItems.length > 0 && (
              <div className="pocket-tray">
                <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
                  <Inbox size={13} color="var(--accent-slate)" />
                  <span style={{ fontSize: 11, fontWeight: 600 }}>Bolsillo Espacial ({pocketItems.length})</span>
                  <div style={{ flex: 1 }} />
                  {viewMode === '3d' && cameraMode === 'topDownMap' ? (
                    <>
                      <button
                        className={`icon-btn ${pocketMapDropMode === 'move' ? 'drop-active' : 'primary'}`}
                        style={{ height: 24, fontSize: 11 }}
                        onClick={() => setPocketMapDropMode((m) => (m === 'move' ? 'none' : 'move'))}
                      >
                        <ArrowDownToLine size={11} />
                        <span>{pocketMapDropMode === 'move' ? 'Clic en una torre para Mover...' : 'Mover a torre del mapa'}</span>
                      </button>
                      <button
                        className={`icon-btn ${pocketMapDropMode === 'copy' ? 'drop-active' : ''}`}
                        style={{ height: 24, fontSize: 11 }}
                        onClick={() => setPocketMapDropMode((m) => (m === 'copy' ? 'none' : 'copy'))}
                      >
                        <Copy size={11} />
                        <span>{pocketMapDropMode === 'copy' ? 'Clic en una torre para Copiar...' : 'Copiar a torre del mapa'}</span>
                      </button>
                    </>
                  ) : (
                    <>
                      <button className="icon-btn primary" style={{ height: 24, fontSize: 11 }} onClick={() => movePocketTo(currentPath)}>
                        <ArrowDownToLine size={11} />
                        <span>Mover aquí</span>
                      </button>
                      <button className="icon-btn" style={{ height: 24, fontSize: 11 }} onClick={() => copyPocketTo(currentPath)}>
                        <Copy size={11} />
                        <span>Copiar aquí</span>
                      </button>
                      <button className="icon-btn" style={{ height: 24, fontSize: 11 }} onClick={() => { setModal({ type: 'groupPocket', destPath: currentPath }); setModalInput(''); }}>
                        <FolderPlus size={11} />
                        <span>Agrupar...</span>
                      </button>
                    </>
                  )}
                  <button
                    style={{ border: 'none', background: 'transparent', color: 'var(--text-secondary)', cursor: 'pointer', display: 'flex' }}
                    onClick={() => { setPocketItems([]); setPocketMapDropMode('none'); }}
                    title="Vaciar Bolsillo Espacial"
                  >
                    <X size={13} />
                  </button>
                </div>

                <div className="pocket-chips">
                  {pocketItems.map((it) => (
                    <span key={it.path} className="pocket-chip">
                      {it.isDirectory ? <Folder size={10} color="var(--accent-slate)" /> : <FileText size={10} />}
                      <span style={{ maxWidth: 150, overflow: 'hidden', textOverflow: 'ellipsis' }}>{it.name}</span>
                      <button
                        style={{ border: 'none', background: 'transparent', color: 'var(--text-muted)', cursor: 'pointer', display: 'flex' }}
                        onClick={() => setPocketItems((prev) => prev.filter((p) => p.path !== it.path))}
                      >
                        <X size={10} />
                      </button>
                    </span>
                  ))}
                </div>
              </div>
            )}

            {viewMode === '3d' && (
              <div className="hud-bar">
                <div className="hud-status-dot" />
                <span className="hud-mode-label">
                  {cameraMode === 'topDownMap' ? 'Mapa Topográfico' : `Z-${currentLayer?.depthIndex ?? 0} · ${spatialLens}`}
                </span>
                <span className="hud-hint">
                  {cameraMode === 'topDownMap'
                    ? 'Arrastrar: mover · Alt+Clic: expandir/contraer rama · Clic derecho: Bolsillo/enfocar · Shift+Arrastrar: inclinar'
                    : 'Doble clic: entrar · Espacio: Rayos X · B: Bolsillo · +/−: zoom · Tab: Mapa Topográfico'}
                </span>

                <button className="icon-btn" style={{ height: 24, padding: '0 7px' }} onClick={() => setZoomAction({ id: Date.now() + Math.random(), delta: 1 })} title="Reducir / alejar">
                  <ZoomOut size={12} />
                </button>
                <button className="icon-btn" style={{ height: 24, padding: '0 7px' }} onClick={() => setZoomAction({ id: Date.now() + Math.random(), delta: -1 })} title="Aumentar / acercar">
                  <ZoomIn size={12} />
                </button>
                <button className="icon-btn" style={{ height: 24, padding: '0 8px' }} onClick={toggleCameraMode}>
                  <MapIcon size={12} />
                  <span>{cameraMode === 'topDownMap' ? 'Frontal' : 'Mapa 3D'}</span>
                </button>
                <button className="icon-btn" style={{ height: 24, padding: '0 8px' }} onClick={() => setCameraResetToken((n) => n + 1)}>
                  <Crosshair size={12} />
                  <span>Centrar</span>
                </button>
              </div>
            )}
          </div>
        </div>

        {/* Dedicated Path / Breadcrumb Footer Bar (never hidden behind search!) */}
        <footer className="path-footer-bar">
          <Link2 size={11} color="var(--text-muted)" />
          <div className="breadcrumbs">
            {breadcrumbs.map((c, idx) => (
              <React.Fragment key={c.path}>
                {idx > 0 && <ChevronRight size={10} color="#6c7482" />}
                <button
                  className={`crumb-btn ${idx === breadcrumbs.length - 1 ? 'active' : ''}`}
                  onClick={() => jumpDirectlyTo(c.path)}
                  onContextMenu={(e) => {
                    e.preventDefault();
                    copyPath(c.path, c.path);
                  }}
                  title={`Clic: ir aquí · Clic derecho: copiar ruta parcial (${c.path})`}
                >
                  {c.label}
                </button>
              </React.Fragment>
            ))}
            {selectedItem && (
              <>
                <ChevronRight size={10} color="#6c7482" />
                <button
                  className="crumb-btn active"
                  style={{ color: 'var(--accent-slate)' }}
                  onClick={() => copyPath(selectedItem.path, selectedItem.name)}
                  title="Clic: copiar ruta completa del archivo"
                >
                  {selectedItem.name}
                </button>
              </>
            )}
          </div>

          <button
            className="icon-btn"
            style={{ height: 24, fontSize: 11 }}
            onClick={(e) => { e.stopPropagation(); setShowPartialMenu((v) => !v); }}
            title="Copiar cualquier tramo parcial de la ruta"
          >
            <Scissors size={11} />
            <span>Parcial</span>
          </button>

          <button
            className="icon-btn primary"
            style={{ height: 24, fontSize: 11 }}
            onClick={() => copyPath(activeFullPath, activeFullPath)}
            title={`Copiar ruta completa: ${activeFullPath}`}
          >
            <Copy size={11} />
            <span>Copiar ruta</span>
          </button>

          {showPartialMenu && (
            <div className="partial-menu" onClick={(e) => e.stopPropagation()}>
              {breadcrumbs.map((c) => (
                <button key={c.path} className="context-menu-item" onClick={() => { copyPath(c.path, c.path); setShowPartialMenu(false); }}>
                  <span style={{ fontFamily: 'ui-monospace, Consolas, monospace', fontSize: 11, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                    {c.path}
                  </span>
                </button>
              ))}
              {selectedItem && (
                <>
                  <div className="context-divider" />
                  <button className="context-menu-item" onClick={() => { copyPath(selectedItem.path, selectedItem.name); setShowPartialMenu(false); }}>
                    <span>Archivo: {selectedItem.name}</span>
                  </button>
                  <button className="context-menu-item" onClick={() => { copyPath(selectedItem.name, selectedItem.name); setShowPartialMenu(false); }}>
                    <span>Solo nombre: {selectedItem.name}</span>
                  </button>
                </>
              )}
            </div>
          )}
        </footer>
      </main>

      {showInspector && (
        <>
          <div
            className="resize-handle"
            onPointerDown={startResize('inspector')}
            onDoubleClick={() => setInspectorWidth(350)}
            title="Arrastrar para redimensionar · Doble clic: restaurar"
          />
          <Inspector
            width={inspectorWidth}
            item={selectedItem}
            previewDataUrl={previewDataUrl}
            editorText={editorText}
            isEditorDirty={isEditorDirty}
            editorError={editorError}
            folderPreviewItems={folderPreviewItems}
            otherDuplicateCopies={otherDuplicateCopies}
            folderDuplicateEntries={folderDuplicateEntries}
            onChangeEditorText={setEditorText}
            onSaveEditor={handleSaveEditor}
            onRevertEditor={() => setEditorText(originalEditorText)}
            onDiveOrOpen={diveInto}
            onToggleXRay={toggleXRay}
            onAddToPocket={addToPocket}
            onReveal={(it) => api.revealInExplorer({ itemPath: it.path })}
            onRevealPath={(p) => api.revealInExplorer({ itemPath: p })}
            onJumpToPath={jumpToPathAndSelect}
            onTrashPath={handleTrashPath}
            onRename={(it) => { setModal({ type: 'rename', item: it }); setModalInput(it.name); }}
            onCopy={(it) => { setClipboard({ op: 'copy', item: it }); showToast(`Copiado «${it.name}»`); }}
            onCut={(it) => { setClipboard({ op: 'cut', item: it }); showToast(`Cortado «${it.name}» para mover`); }}
            onTrash={(it) => handleTrashPath(it.path)}
          />
        </>
      )}

      {/* Context Menu for Frontal 3D, X-Ray, List 2D, and Topographic Map Towers */}
      {contextMenu && (
        <div className="context-menu" style={{ left: contextMenu.x, top: contextMenu.y }} onClick={(e) => e.stopPropagation()}>
          {contextMenu.mode === 'map' ? (
            contextMenu.mapPath ? (
              <>
                <button className="context-menu-item" onClick={() => { setPocketMapDropMode('none'); jumpDirectlyTo(contextMenu.mapPath); setCameraMode('frontalDepth'); setContextMenu(null); }}>
                  Entrar aquí en vista frontal 3D
                </button>
                <button className="context-menu-item" onClick={() => { toggleBranchInMap(contextMenu.mapPath); setContextMenu(null); }}>
                  Expandir / Contraer subramas (Alt+Clic)
                </button>
                <button className="context-menu-item" onClick={() => { jumpToRoot(contextMenu.mapPath); setContextMenu(null); }}>
                  Enfocar como raíz del Mapa
                </button>
                <div className="context-divider" />
                <button className="context-menu-item" onClick={() => { addFolderPathToPocket(contextMenu.mapPath); setContextMenu(null); }}>
                  Agregar esta carpeta al Bolsillo Espacial
                </button>
                {pocketItems.length > 0 && (
                  <>
                    <button className="context-menu-item" onClick={() => { movePocketTo(contextMenu.mapPath); setContextMenu(null); }}>
                      Mover Bolsillo ({pocketItems.length}) a esta carpeta
                    </button>
                    <button className="context-menu-item" onClick={() => { copyPocketTo(contextMenu.mapPath); setContextMenu(null); }}>
                      Copiar Bolsillo ({pocketItems.length}) a esta carpeta
                    </button>
                    <button className="context-menu-item" onClick={() => { setModal({ type: 'groupPocket', destPath: contextMenu.mapPath }); setModalInput(''); setContextMenu(null); }}>
                      Agrupar Bolsillo en nueva subcarpeta aquí...
                    </button>
                  </>
                )}
                <div className="context-divider" />
                <button className="context-menu-item" onClick={() => { api.revealInExplorer({ itemPath: contextMenu.mapPath }); setContextMenu(null); }}>
                  Mostrar en el Explorador
                </button>
              </>
            ) : (
              <>
                <button className="context-menu-item" onClick={() => { setCameraResetToken((n) => n + 1); setContextMenu(null); }}>
                  Centrar Mapa Topográfico
                </button>
                <button className="context-menu-item" onClick={() => { toggleCameraMode(); setContextMenu(null); }}>
                  Volver a vista frontal 3D (Tab)
                </button>
              </>
            )
          ) : contextMenu.mode === 'xray' && contextMenu.item ? (
            <>
              <button className="context-menu-item" onClick={() => { activateXRayItem(contextMenu.item); setContextMenu(null); }}>
                Saltar directo aquí
              </button>
              <button className="context-menu-item" onClick={() => { addToPocket(contextMenu.item); setContextMenu(null); }}>
                Agregar al Bolsillo Espacial
              </button>
            </>
          ) : contextMenu.item ? (
            <>
              <button className="context-menu-item" onClick={() => { diveInto(contextMenu.item); setContextMenu(null); }}>
                {contextMenu.item.isDirectory ? 'Entrar en profundidad' : 'Abrir'}
              </button>
              {contextMenu.item.isDirectory && (
                <button className="context-menu-item" onClick={() => { toggleXRay(contextMenu.item); setContextMenu(null); }}>
                  Rayos X: ver interior en Z (Espacio)
                </button>
              )}
              <button className="context-menu-item" onClick={() => { addToPocket(contextMenu.item); setContextMenu(null); }}>
                Agregar al Bolsillo Espacial (B)
              </button>
              {pocketItems.length > 0 && contextMenu.item.isDirectory && (
                <>
                  <button className="context-menu-item" onClick={() => { movePocketTo(contextMenu.item.path); setContextMenu(null); }}>
                    Mover Bolsillo ({pocketItems.length}) a esta carpeta
                  </button>
                  <button className="context-menu-item" onClick={() => { copyPocketTo(contextMenu.item.path); setContextMenu(null); }}>
                    Copiar Bolsillo ({pocketItems.length}) a esta carpeta
                  </button>
                </>
              )}
              <button className="context-menu-item" onClick={() => { api.revealInExplorer({ itemPath: contextMenu.item.path }); setContextMenu(null); }}>
                Mostrar en el Explorador
              </button>
              <div className="context-divider" />
              <button className="context-menu-item" onClick={() => { setModal({ type: 'rename', item: contextMenu.item }); setModalInput(contextMenu.item.name); setContextMenu(null); }}>
                Renombrar...
              </button>
              <button className="context-menu-item" onClick={() => { setClipboard({ op: 'copy', item: contextMenu.item }); showToast(`Copiado «${contextMenu.item.name}»`); setContextMenu(null); }}>
                Copiar
              </button>
              <button className="context-menu-item" onClick={() => { setClipboard({ op: 'cut', item: contextMenu.item }); showToast(`Cortado «${contextMenu.item.name}» para mover`); setContextMenu(null); }}>
                Cortar (Mover)
              </button>
              <div className="context-divider" />
              <button className="context-menu-item danger" onClick={() => { handleTrashPath(contextMenu.item.path); setContextMenu(null); }}>
                Enviar a la Papelera
              </button>
            </>
          ) : (
            <>
              <button className="context-menu-item" onClick={() => { toggleCameraMode(); setContextMenu(null); }}>
                Ver Mapa 3D Topográfico (Tab)
              </button>
              <div className="context-divider" />
              <button className="context-menu-item" onClick={() => { setModal({ type: 'newFolder' }); setModalInput(''); setContextMenu(null); }}>
                Nueva carpeta...
              </button>
              <button className="context-menu-item" onClick={() => { setModal({ type: 'newFile' }); setModalInput(''); setContextMenu(null); }}>
                Nuevo archivo...
              </button>
              {clipboard && (
                <button className="context-menu-item" onClick={() => { handlePaste(); setContextMenu(null); }}>
                  Pegar aquí
                </button>
              )}
              <div className="context-divider" />
              <button className="context-menu-item" onClick={() => { stepBack(); setContextMenu(null); }}>
                Subir un nivel (atrás)
              </button>
              <button className="context-menu-item" onClick={() => { setCameraResetToken((n) => n + 1); setContextMenu(null); }}>
                Centrar cámara 3D
              </button>
            </>
          )}
        </div>
      )}

      {modal && (
        <div className="modal-backdrop" onClick={() => setModal(null)}>
          <form className="modal-card" onClick={(e) => e.stopPropagation()} onSubmit={handleModalSubmit}>
            <div style={{ fontWeight: 600, fontSize: 14 }}>
              {modal.type === 'newFolder'
                ? 'Nueva carpeta'
                : modal.type === 'newFile'
                  ? 'Nuevo archivo'
                  : modal.type === 'groupPocket'
                    ? 'Agrupar Bolsillo en nueva carpeta'
                    : 'Renombrar elemento'}
            </div>
            <input
              autoFocus
              value={modalInput}
              onChange={(e) => setModalInput(e.target.value)}
              placeholder={modal.type === 'newFile' ? 'ejemplo.txt' : 'Nombre'}
            />
            <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
              <button type="button" className="icon-btn" onClick={() => setModal(null)}>Cancelar</button>
              <button type="submit" className="icon-btn primary">Aceptar</button>
            </div>
          </form>
        </div>
      )}
    </div>
  );
}
