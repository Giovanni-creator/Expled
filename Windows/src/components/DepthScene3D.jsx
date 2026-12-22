import React, { useEffect, useRef } from 'react';
import * as THREE from 'three';
import {
  createCardTexture,
  createClusterHeaderTexture,
  createLayerHeaderTexture,
  createMapNodeTexture,
  createTopographicGroundTexture,
  formatBytes,
  getClusterTitle,
  getRecencyInfo
} from '../utils/cardTextures.js';
import { getTheme } from '../utils/themes.js';

const LAYER_SPACING = 38;
const CARD_W = 2.45;
const CARD_H = 1.78;
const CARD_D = 0.12;
const SPACING_X = 2.75;
const SPACING_Y = 2.08;
const COLUMNS = 4;

const MAP_NODE_W = 2.55;
const MAP_NODE_D = 1.02;
const MAP_SPACING_X = 2.95;
const MAP_SPACING_Z = 3.25;

function make3DBeam(a, b, thickness, material) {
  const va = new THREE.Vector3(a.x, a.y, a.z);
  const vb = new THREE.Vector3(b.x, b.y, b.z);
  const dir = new THREE.Vector3().subVectors(vb, va);
  const len = Math.max(0.01, dir.length());
  const geo = new THREE.CylinderGeometry(thickness, thickness, len, 6);
  const mesh = new THREE.Mesh(geo, material);
  mesh.position.copy(va).add(vb).multiplyScalar(0.5);
  mesh.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), dir.normalize());
  return mesh;
}

function disposeGroup(group) {
  while (group.children.length > 0) {
    const child = group.children[0];
    group.remove(child);
    child.traverse?.((obj) => {
      if (obj.geometry) obj.geometry.dispose();
      if (Array.isArray(obj.material)) {
        obj.material.forEach((m) => {
          if (m.map) m.map.dispose();
          m.dispose();
        });
      } else if (obj.material) {
        if (obj.material.map) obj.material.map.dispose();
        obj.material.dispose();
      }
    });
  }
}

function pathHasPrefix(fullPath, folderPath) {
  const a = (fullPath || '').toLowerCase();
  const b = (folderPath || '').toLowerCase();
  if (!a || !b) return false;
  if (b === '/' || /^[a-z]:\\$/.test(b)) return a.startsWith(b);
  return a.startsWith(`${b}\\`) || a.startsWith(`${b}/`);
}

export default function DepthScene3D({
  depthStack,
  activeDepthIndex,
  displayedItems,
  selectedItem,
  cameraMode,
  spatialLens,
  topographyMetric,
  themeId,
  treeRoot,
  currentPath,
  mapMaxDepth,
  xRayFolderPath,
  xRayItems,
  folderMetricsCache,
  duplicateIndex,
  isScanningDuplicates,
  cameraResetToken,
  zoomAction,
  onSelectItem,
  onDiveItem,
  onJumpLayer,
  onSelectFromMap,
  onToggleBranchInMap,
  onActivateXRayItem,
  onCloseXRay,
  onOpenContextMenu
}) {
  const hostRef = useRef(null);
  const stateRef = useRef({
    panX: 0,
    panY: 0,
    zoomOffset: 0,
    orbitYaw: 0,
    orbitPitch: -0.04,
    mapPanX: 0,
    mapPanZ: -3,
    mapHeight: 18.5,
    mapTilt: 0.34,
    mapYaw: 0,
    mapCenterCurrent: { x: 0, z: -2 },
    hoveredCardPath: null,
    hoveredXRayPath: null,
    hoveredMapPath: null,
    dragging: false,
    didDrag: false,
    shiftOrbit: false,
    downPos: { x: 0, y: 0 },
    lastPos: { x: 0, y: 0 }
  });

  const threeRef = useRef(null);
  const propsRef = useRef({});
  propsRef.current = {
    depthStack,
    activeDepthIndex,
    displayedItems,
    selectedItem,
    cameraMode,
    spatialLens,
    topographyMetric,
    themeId,
    treeRoot,
    currentPath,
    mapMaxDepth,
    xRayFolderPath,
    xRayItems,
    folderMetricsCache,
    duplicateIndex,
    isScanningDuplicates,
    onSelectItem,
    onDiveItem,
    onJumpLayer,
    onSelectFromMap,
    onToggleBranchInMap,
    onActivateXRayItem,
    onCloseXRay,
    onOpenContextMenu
  };

  // Case-insensitive helpers for Windows paths
  const getMetric = (folderPath) => {
    const cache = propsRef.current.folderMetricsCache || {};
    return cache[folderPath] || cache[(folderPath || '').toLowerCase()] || null;
  };

  const getDupCount = (itemPath, isDir) => {
    const map = propsRef.current.duplicateIndex?.copiesByPath || {};
    if (itemPath === 'virtual://all-roots') {
      return Object.keys(map).length;
    }
    if (!isDir) {
      if (map[itemPath]) return map[itemPath].length;
      const lower = (itemPath || '').toLowerCase();
      for (const [k, v] of Object.entries(map)) {
        if (k.toLowerCase() === lower) return v.length;
      }
      return 0;
    }
    let count = 0;
    for (const p of Object.keys(map)) {
      if (pathHasPrefix(p, itemPath)) count++;
    }
    return count;
  };

  // Initialize Three.js renderer, scene & smooth damped loop once
  useEffect(() => {
    const container = hostRef.current;
    if (!container) return;

    const scene = new THREE.Scene();
    scene.background = new THREE.Color('#121418');
    scene.fog = new THREE.Fog('#121418', 36, 145);

    const camera = new THREE.PerspectiveCamera(48, container.clientWidth / Math.max(1, container.clientHeight), 0.2, 360);
    const cameraRig = new THREE.Group();
    cameraRig.add(camera);
    scene.add(cameraRig);

    const renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.setSize(container.clientWidth, container.clientHeight);
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    container.innerHTML = '';
    container.appendChild(renderer.domElement);

    const ambient = new THREE.AmbientLight('#e2e6ef', 0.92);
    scene.add(ambient);
    const dir = new THREE.DirectionalLight('#f4f6fa', 0.68);
    dir.position.set(10, 18, 14);
    scene.add(dir);

    const frontalTunnelRoot = new THREE.Group();
    const mapEnvironmentRoot = new THREE.Group();
    const layersRoot = new THREE.Group();
    const xRayRoot = new THREE.Group();
    const mapRoot = new THREE.Group();

    mapEnvironmentRoot.visible = false;
    mapRoot.visible = false;

    scene.add(frontalTunnelRoot);
    scene.add(mapEnvironmentRoot);
    scene.add(layersRoot);
    scene.add(xRayRoot);
    scene.add(mapRoot);

    const raycaster = new THREE.Raycaster();
    const pointer = new THREE.Vector2();

    const ctx = {
      scene,
      camera,
      cameraRig,
      renderer,
      frontalTunnelRoot,
      mapEnvironmentRoot,
      layersRoot,
      xRayRoot,
      mapRoot,
      raycaster,
      pointer,
      cardMeshesByPath: new Map(),
      cardMetaByPath: new Map(),
      xRayMeshesByPath: new Map(),
      mapMeshesByPath: new Map(),
      mapMetaByPath: new Map(),
      targetRigPos: new THREE.Vector3(0, 0, 0),
      targetRigRot: new THREE.Euler(-0.04, 0, 0),
      targetCamZ: 14.5
    };
    threeRef.current = ctx;

    const autoFitDistance = () => {
      const w = container.clientWidth || 800;
      const h = container.clientHeight || 600;
      const aspect = Math.max(0.65, w / Math.max(1, h));
      const fovRad = (48 * Math.PI) / 180;
      const tanHalfV = Math.tan(fovRad / 2);
      const tanHalfH = tanHalfV * aspect;
      const effCols = propsRef.current.spatialLens === 'clusters' ? 5.2 : COLUMNS;
      const contentHalfW = ((effCols - 1) * SPACING_X + CARD_W) / 2 + 1.15;
      const neededW = contentHalfW / Math.max(0.25, tanHalfH);
      const neededH = 5.4 / tanHalfV;
      return Math.max(11.8, Math.min(25, Math.max(neededW, neededH)));
    };
    ctx.autoFitDistance = autoFitDistance;

    const updateTargetCamera = () => {
      const p = propsRef.current;
      const s = stateRef.current;
      if (p.cameraMode === 'topDownMap') {
        ctx.targetRigPos.set(s.mapPanX, 0.5, s.mapPanZ);
        ctx.targetRigRot.set(-Math.PI / 2 + s.mapTilt, s.mapYaw, 0);
        ctx.targetCamZ = Math.max(7.5, Math.min(180, s.mapHeight));
      } else {
        const layer = p.depthStack[p.activeDepthIndex];
        const z = -(layer ? layer.depthIndex : 0) * LAYER_SPACING;
        ctx.targetRigPos.set(s.panX, s.panY, z);
        ctx.targetRigRot.set(s.orbitPitch, s.orbitYaw, 0);
        ctx.targetCamZ = Math.max(6, Math.min(30, autoFitDistance() + s.zoomOffset));
      }
    };
    ctx.updateTargetCamera = updateTargetCamera;

    const ro = new ResizeObserver(() => {
      const w = container.clientWidth;
      const h = container.clientHeight;
      if (w < 20 || h < 20) return;
      camera.aspect = w / h;
      camera.updateProjectionMatrix();
      renderer.setSize(w, h);
      updateTargetCamera();
    });
    ro.observe(container);

    let animId = 0;
    const animate = () => {
      animId = requestAnimationFrame(animate);
      const ease = 0.16;
      cameraRig.position.lerp(ctx.targetRigPos, ease);
      cameraRig.rotation.x += (ctx.targetRigRot.x - cameraRig.rotation.x) * ease;
      cameraRig.rotation.y += (ctx.targetRigRot.y - cameraRig.rotation.y) * ease;
      camera.position.z += (ctx.targetCamZ - camera.position.z) * ease;
      camera.position.y += ((propsRef.current.cameraMode === 'topDownMap' ? 0 : 0.2) - camera.position.y) * ease;
      renderer.render(scene, camera);
    };
    animate();

    const setPointerFromEvent = (e) => {
      const rect = renderer.domElement.getBoundingClientRect();
      pointer.x = ((e.clientX - rect.left) / rect.width) * 2 - 1;
      pointer.y = -((e.clientY - rect.top) / rect.height) * 2 + 1;
    };

    const pickHit = (e) => {
      setPointerFromEvent(e);
      raycaster.setFromCamera(pointer, camera);
      if (propsRef.current.cameraMode === 'topDownMap') {
        const hits = raycaster.intersectObjects(mapRoot.children, true);
        return hits.find((h) => h.object.userData && h.object.userData.mapPath);
      }
      // Priority 1: X-Ray interior cards
      if (xRayRoot.children.length > 0) {
        const xHits = raycaster.intersectObjects(xRayRoot.children, true);
        const xCard = xHits.find((h) => h.object.userData && h.object.userData.xRayItem);
        if (xCard) return xCard;
      }
      // Priority 2: Active layer cards
      const hits = raycaster.intersectObjects(layersRoot.children, true);
      const activeCard = hits.find((h) => h.object.userData && h.object.userData.item);
      if (activeCard) return activeCard;
      return hits.find((h) => h.object.userData && h.object.userData.layerIndex !== undefined);
    };

    const dom = renderer.domElement;

    const onPointerDown = (e) => {
      if (e.button !== 0) return;
      const s = stateRef.current;
      s.dragging = true;
      s.didDrag = false;
      s.shiftOrbit = e.shiftKey;
      s.downPos = { x: e.clientX, y: e.clientY };
      s.lastPos = { x: e.clientX, y: e.clientY };

      if (propsRef.current.cameraMode === 'topDownMap' && !s.shiftOrbit) {
        dom.style.cursor = 'grabbing';
      }
    };

    const onPointerMove = (e) => {
      const s = stateRef.current;
      const p = propsRef.current;

      if (s.dragging) {
        const dx = e.clientX - s.lastPos.x;
        const dy = e.clientY - s.lastPos.y;
        if (Math.hypot(e.clientX - s.downPos.x, e.clientY - s.downPos.y) > 4) {
          s.didDrag = true;
        }
        if (s.shiftOrbit) {
          if (p.cameraMode === 'topDownMap') {
            s.mapYaw = Math.max(-0.85, Math.min(0.85, s.mapYaw - dx * 0.005));
            s.mapTilt = Math.max(0.05, Math.min(0.95, s.mapTilt + dy * 0.005));
          } else {
            s.orbitYaw = Math.max(-0.55, Math.min(0.55, s.orbitYaw - dx * 0.004));
            s.orbitPitch = Math.max(-0.4, Math.min(0.28, s.orbitPitch - dy * 0.004));
          }
          updateTargetCamera();
        } else if (p.cameraMode === 'topDownMap') {
          dom.style.cursor = 'grabbing';
          const scale = Math.max(0.015, s.mapHeight / 500);
          s.mapPanX = Math.max(-420, Math.min(420, s.mapPanX - dx * scale));
          s.mapPanZ = Math.max(-280, Math.min(45, s.mapPanZ - dy * scale));
          updateTargetCamera();
        }
        s.lastPos = { x: e.clientX, y: e.clientY };
        return;
      }

      if (p.cameraMode === 'topDownMap') {
        dom.style.cursor = 'grab';
        const hit = pickHit(e);
        const nextPath = hit?.object.userData?.mapPath || null;
        if (nextPath !== s.hoveredMapPath) {
          const prev = s.hoveredMapPath;
          s.hoveredMapPath = nextPath;
          ctx.refreshMapNodeHighlight?.(prev);
          ctx.refreshMapNodeHighlight?.(nextPath);
        }
      } else {
        dom.style.cursor = 'default';
        const hit = pickHit(e);
        const nextXPath = hit?.object.userData?.xRayItem?.path || null;
        if (nextXPath !== s.hoveredXRayPath) {
          const prevX = s.hoveredXRayPath;
          s.hoveredXRayPath = nextXPath;
          ctx.refreshXRayHighlight?.(prevX);
          ctx.refreshXRayHighlight?.(nextXPath);
        }
        if (nextXPath) return;

        const nextPath = hit?.object.userData?.item?.path || null;
        if (nextPath !== s.hoveredCardPath) {
          const prev = s.hoveredCardPath;
          s.hoveredCardPath = nextPath;
          ctx.refreshCardHighlight?.(prev);
          ctx.refreshCardHighlight?.(nextPath);
        }
      }
    };

    const onPointerUp = (e) => {
      if (e.button !== 0) return;
      const s = stateRef.current;
      const p = propsRef.current;
      const wasDrag = s.didDrag;
      const wasOrbit = s.shiftOrbit;
      s.dragging = false;
      s.didDrag = false;
      s.shiftOrbit = false;

      if (p.cameraMode === 'topDownMap') {
        dom.style.cursor = 'grab';
        if (!wasDrag && !wasOrbit) {
          const hit = pickHit(e);
          const targetPath = hit?.object.userData?.mapPath;
          if (targetPath) {
            if (e.altKey) p.onToggleBranchInMap(targetPath);
            else p.onSelectFromMap(targetPath);
          }
        }
        return;
      }

      if (!wasOrbit && !wasDrag) {
        const hit = pickHit(e);
        if (hit?.object.userData?.xRayItem) {
          p.onActivateXRayItem(hit.object.userData.xRayItem);
        } else if (hit?.object.userData?.item) {
          if (p.xRayFolderPath && p.xRayFolderPath !== hit.object.userData.item.path) {
            p.onCloseXRay();
          }
          p.onSelectItem(hit.object.userData.item);
        } else if (hit?.object.userData?.layerIndex !== undefined) {
          p.onJumpLayer(hit.object.userData.layerIndex);
        } else {
          p.onCloseXRay();
          p.onSelectItem(null);
        }
      }
    };

    const onDoubleClick = (e) => {
      if (propsRef.current.cameraMode !== 'frontalDepth') return;
      const hit = pickHit(e);
      if (hit?.object.userData?.item) {
        propsRef.current.onDiveItem(hit.object.userData.item);
      }
    };

    const onWheel = (e) => {
      e.preventDefault();
      const s = stateRef.current;
      const p = propsRef.current;
      if (p.cameraMode === 'topDownMap') {
        if (e.altKey || e.ctrlKey) {
          s.mapHeight = Math.max(7.5, Math.min(180, s.mapHeight + e.deltaY * 0.05));
        } else {
          const panScale = Math.max(0.02, s.mapHeight / 750);
          s.mapPanX = Math.max(-420, Math.min(420, s.mapPanX + e.deltaX * panScale));
          s.mapPanZ = Math.max(-280, Math.min(45, s.mapPanZ + e.deltaY * panScale));
        }
      } else {
        if (e.altKey || e.ctrlKey) {
          s.zoomOffset = Math.max(-7.5, Math.min(14, s.zoomOffset + e.deltaY * 0.015));
        } else {
          const rows = Math.max(1, Math.ceil((p.displayedItems.length || 1) / COLUMNS));
          const minPanY = -Math.max(0, rows - 3) * SPACING_Y - 1.8;
          s.panX = Math.max(-14, Math.min(14, s.panX + e.deltaX * 0.015));
          s.panY = Math.max(minPanY, Math.min(2.6, s.panY - e.deltaY * 0.018));
        }
      }
      updateTargetCamera();
    };

    const onContextMenu = (e) => {
      e.preventDefault();
      const hit = pickHit(e);
      if (propsRef.current.cameraMode === 'topDownMap') {
        const mapPath = hit?.object.userData?.mapPath || null;
        propsRef.current.onOpenContextMenu({ x: e.clientX, y: e.clientY, mode: 'map', mapPath });
        return;
      }
      if (hit?.object.userData?.xRayItem) {
        propsRef.current.onOpenContextMenu({ x: e.clientX, y: e.clientY, mode: 'xray', item: hit.object.userData.xRayItem });
        return;
      }
      const item = hit?.object.userData?.item || null;
      if (item) propsRef.current.onSelectItem(item);
      propsRef.current.onOpenContextMenu({ x: e.clientX, y: e.clientY, mode: 'frontal', item });
    };

    dom.addEventListener('pointerdown', onPointerDown);
    window.addEventListener('pointermove', onPointerMove);
    window.addEventListener('pointerup', onPointerUp);
    dom.addEventListener('dblclick', onDoubleClick);
    dom.addEventListener('wheel', onWheel, { passive: false });
    dom.addEventListener('contextmenu', onContextMenu);

    return () => {
      cancelAnimationFrame(animId);
      ro.disconnect();
      dom.removeEventListener('pointerdown', onPointerDown);
      window.removeEventListener('pointermove', onPointerMove);
      window.removeEventListener('pointerup', onPointerUp);
      dom.removeEventListener('dblclick', onDoubleClick);
      dom.removeEventListener('wheel', onWheel);
      dom.removeEventListener('contextmenu', onContextMenu);
      renderer.dispose();
    };
  }, []);

  // Theme atmosphere: background, fog, 3D depth tunnel & 2D topographic ground plane
  useEffect(() => {
    const ctx = threeRef.current;
    if (!ctx) return;
    const theme = getTheme(themeId);

    ctx.scene.background = new THREE.Color(theme.bgCanvas);
    ctx.scene.fog = new THREE.Fog(theme.bgCanvas, 36, 145);

    // 1) Rebuild 3D Depth Corridor Tunnel (shown only in frontal 3D)
    disposeGroup(ctx.frontalTunnelRoot);
    const grid = new THREE.GridHelper(180, 72, theme.tunnelRib, theme.tunnelRib);
    grid.position.set(0, -6.2, -160);
    if (Array.isArray(grid.material)) {
      grid.material.forEach((m) => { m.transparent = true; m.opacity = theme.id === 'neon' ? 0.30 : 0.16; });
    } else {
      grid.material.transparent = true;
      grid.material.opacity = theme.id === 'neon' ? 0.30 : 0.16;
    }
    ctx.frontalTunnelRoot.add(grid);

    const railMat = new THREE.MeshBasicMaterial({
      color: theme.tunnelRib,
      transparent: true,
      opacity: theme.id === 'neon' ? 0.42 : 0.22
    });
    const halfW = 7.4;
    const topY = 5.4;
    const botY = -5.6;
    [[-halfW, topY], [halfW, topY], [-halfW, botY], [halfW, botY]].forEach(([rx, ry]) => {
      const mesh = new THREE.Mesh(new THREE.BoxGeometry(0.035, 0.035, 440), railMat.clone());
      mesh.position.set(rx, ry, -190);
      ctx.frontalTunnelRoot.add(mesh);
    });

    const ribGeo = new THREE.EdgesGeometry(new THREE.BoxGeometry(halfW * 2, topY - botY, 0.02));
    for (let z = 19; z >= -360; z -= 9.5) {
      const ribMat = new THREE.LineBasicMaterial({
        color: theme.tunnelRib,
        transparent: true,
        opacity: theme.id === 'neon' ? 0.32 : 0.16
      });
      const rib = new THREE.LineSegments(ribGeo.clone(), ribMat);
      rib.position.set(0, (topY + botY) / 2, z);
      ctx.frontalTunnelRoot.add(rib);
    }

    // 2) Rebuild Grounded 2D/Topographic Plane at y = 0 (shown only in Topographic Map)
    disposeGroup(ctx.mapEnvironmentRoot);
    const groundTex = createTopographicGroundTexture(themeId);
    const groundGeo = new THREE.PlaneGeometry(440, 440);
    const groundMat = new THREE.MeshBasicMaterial({
      map: groundTex,
      transparent: true,
      opacity: theme.id === 'neon' ? 0.54 : 0.44,
      side: THREE.DoubleSide
    });
    const groundMesh = new THREE.Mesh(groundGeo, groundMat);
    groundMesh.rotation.x = -Math.PI / 2;
    groundMesh.position.set(0, -0.02, -45);
    ctx.mapEnvironmentRoot.add(groundMesh);

    const axisMat = new THREE.MeshBasicMaterial({ color: theme.accent, transparent: true, opacity: 0.32 });
    const xAxis = new THREE.Mesh(new THREE.BoxGeometry(340, 0.015, 0.035), axisMat);
    xAxis.position.set(0, -0.005, 0);
    const zAxis = new THREE.Mesh(new THREE.BoxGeometry(0.035, 0.015, 340), axisMat.clone());
    zAxis.position.set(0, -0.005, -60);
    ctx.mapEnvironmentRoot.add(xAxis, zAxis);
  }, [themeId]);

  // Rebuild frontal layers OR Topographic 3D Branch Map
  useEffect(() => {
    const ctx = threeRef.current;
    if (!ctx) return;
    const theme = getTheme(themeId);

    ctx.refreshCardHighlight = (itemPath) => {
      if (!itemPath) return;
      const mesh = ctx.cardMeshesByPath.get(itemPath);
      const meta = ctx.cardMetaByPath.get(itemPath);
      if (!mesh || !meta) return;
      const item = mesh.userData.item;
      const isSelected = propsRef.current.selectedItem?.path === itemPath;
      const isHovered = stateRef.current.hoveredCardPath === itemPath;
      const frontMat = mesh.material[4];
      if (frontMat) {
        if (frontMat.map) frontMat.map.dispose();
        frontMat.map = createCardTexture(item, {
          isSelected,
          isHovered,
          isDimmed: false,
          themeId: propsRef.current.themeId,
          lensBadge: meta.badge,
          overrideSubtitle: meta.sub,
          heatIntensity: meta.heat
        });
        frontMat.needsUpdate = true;
      }
      mesh.position.z = meta.baseZ + (isSelected ? 0.48 : isHovered ? 0.28 : 0);
      const sc = isSelected ? 1.035 : isHovered ? 1.018 : 1;
      mesh.scale.set(sc, sc, sc);
    };

    ctx.refreshXRayHighlight = (itemPath) => {
      if (!itemPath) return;
      const mesh = ctx.xRayMeshesByPath.get(itemPath);
      if (!mesh) return;
      const item = mesh.userData.xRayItem;
      const isHovered = stateRef.current.hoveredXRayPath === itemPath;
      const frontMat = mesh.material[4];
      if (frontMat) {
        if (frontMat.map) frontMat.map.dispose();
        frontMat.map = createCardTexture(item, {
          isSelected: false,
          isHovered,
          isXRay: true,
          lensBadge: 'RAYOS X',
          themeId: propsRef.current.themeId
        });
        frontMat.needsUpdate = true;
      }
      mesh.position.z = isHovered ? 0.42 : 0;
      const sc = isHovered ? 0.92 : 0.86;
      mesh.scale.set(sc, sc, sc);
    };

    ctx.refreshMapNodeHighlight = (nodePath) => {
      if (!nodePath) return;
      const mesh = ctx.mapMeshesByPath.get(nodePath);
      const meta = ctx.mapMetaByPath.get(nodePath);
      if (!mesh || !meta) return;
      const cur = propsRef.current.currentPath;
      const isCurrent = nodePath === cur;
      const isOnActivePath = isCurrent || pathHasPrefix(cur, nodePath);
      const isHovered = stateRef.current.hoveredMapPath === nodePath;
      const topMat = mesh.material[2];
      if (topMat) {
        if (topMat.map) topMat.map.dispose();
        topMat.map = createMapNodeTexture({
          name: meta.name,
          depth: meta.depth,
          isCurrent,
          isOnActivePath,
          isHovered,
          childCount: meta.childCount,
          themeId: propsRef.current.themeId,
          metricLabel: meta.metricLabel,
          elevationRatio: meta.elevation
        });
        topMat.needsUpdate = true;
      }
      mesh.position.y = 0.06 + meta.height / 2 + (isHovered ? 0.22 : 0);
      const sc = isHovered ? 1.04 : 1;
      mesh.scale.set(sc, 1, sc);
    };

    if (cameraMode === 'topDownMap') {
      ctx.frontalTunnelRoot.visible = false;
      ctx.layersRoot.visible = false;
      ctx.xRayRoot.visible = false;
      ctx.mapEnvironmentRoot.visible = true;
      ctx.mapRoot.visible = true;
      disposeGroup(ctx.mapRoot);
      ctx.mapMeshesByPath.clear();
      ctx.mapMetaByPath.clear();

      if (treeRoot) {
        // Dynamic BFS budget scaled with slider (1..12 levels -> up to 750 nodes)
        let nodeBudget = Math.min(750, 150 + (mapMaxDepth || 3) * 55);
        const maxDepthLimit = Math.max(12, (mapMaxDepth || 3) + 2);
        const rootL = { node: treeRoot, depth: 0, children: [], leafWeight: 1, x: 0, z: 0 };
        const collectedPaths = [treeRoot.path];

        const queue = [rootL];
        let qIdx = 0;
        while (qIdx < queue.length && nodeBudget > 0) {
          const cur = queue[qIdx++];
          if (cur.depth >= maxDepthLimit) continue;
          const showChildren = cur.depth === 0 || cur.node.isExpanded;
          if (showChildren && cur.node.children) {
            for (const sub of cur.node.children.slice(0, 24)) {
              if (nodeBudget <= 0) break;
              nodeBudget--;
              const childL = { node: sub, depth: cur.depth + 1, children: [], leafWeight: 1, x: 0, z: 0 };
              cur.children.push(childL);
              collectedPaths.push(sub.path);
              queue.push(childL);
            }
          }
        }

        const maxMapLogBytes = Math.max(
          4,
          ...collectedPaths.map((p) => {
            const b = getMetric(p)?.totalSize || 1024;
            return Math.log10(Math.max(1024, b));
          })
        );
        const maxMapDupCount = topographyMetric === 'duplicates'
          ? Math.max(1, ...collectedPaths.map((p) => getDupCount(p, true)))
          : 1;

        const computeWeights = (ln) => {
          if (!ln.children.length) return (ln.leafWeight = 1);
          ln.leafWeight = Math.max(1, ln.children.reduce((acc, c) => acc + computeWeights(c), 0));
          return ln.leafWeight;
        };
        computeWeights(rootL);

        const assignPos = (ln, minX) => {
          const span = ln.leafWeight * MAP_SPACING_X;
          ln.x = minX + span / 2;
          ln.z = -ln.depth * MAP_SPACING_Z;
          let cx = minX;
          for (const c of ln.children) {
            assignPos(c, cx);
            cx += c.leafWeight * MAP_SPACING_X;
          }
        };
        assignPos(rootL, -(rootL.leafWeight * MAP_SPACING_X) / 2);

        stateRef.current.mapCenterCurrent = { x: rootL.x, z: rootL.z - 2.5 };

        const addBeam = (ax, az, bx, bz, highlighted) => {
          const dx = bx - ax;
          const dz = bz - az;
          const len = Math.hypot(dx, dz);
          if (len < 0.01) return;
          const t = highlighted ? 0.07 : 0.04;
          const geo = Math.abs(dx) >= Math.abs(dz)
            ? new THREE.BoxGeometry(len + t, t, t)
            : new THREE.BoxGeometry(t, t, len + t);
          const mat = new THREE.MeshBasicMaterial({
            color: highlighted ? theme.accent : theme.tunnelRib,
            transparent: true,
            opacity: highlighted ? 0.90 : 0.42
          });
          const mesh = new THREE.Mesh(geo, mat);
          mesh.position.set((ax + bx) / 2, 0.04, (az + bz) / 2);
          ctx.mapRoot.add(mesh);
        };

        const renderMap = (ln) => {
          const p = ln.node.path;
          const isCurrent = p === currentPath;
          const onPath = isCurrent || pathHasPrefix(currentPath, p);
          const childCount = ln.node.children ? ln.node.children.length : 0;
          const metric = getMetric(p);

          let elevationRatio = 0.16;
          let metricLabel = null;
          if (topographyMetric === 'activity') {
            if (metric?.latestModified) {
              const rec = getRecencyInfo(metric.latestModified);
              elevationRatio = rec.score;
              metricLabel = rec.tag;
            } else {
              elevationRatio = onPath ? 0.45 : 0.16;
              metricLabel = childCount > 0 ? `${childCount} ramas` : null;
            }
          } else if (topographyMetric === 'size') {
            if (metric) {
              const lv = Math.log10(Math.max(1024, metric.totalSize));
              elevationRatio = Math.max(0.08, Math.min(1, (lv - 3) / Math.max(1, maxMapLogBytes - 3)));
              metricLabel = formatBytes(metric.totalSize, false);
            } else {
              elevationRatio = 0.14;
              metricLabel = '…';
            }
          } else if (topographyMetric === 'duplicates') {
            const dups = getDupCount(p, true);
            if (dups > 0) {
              elevationRatio = Math.max(0.32, Math.min(1, Math.log10(dups + 1) / Math.max(0.301, Math.log10(maxMapDupCount + 1))));
              metricLabel = dups === 1 ? '1 dup' : `${dups} dup`;
            } else {
              elevationRatio = 0.04;
              metricLabel = isScanningDuplicates ? '…' : null;
            }
          }

          const towerHeight = 0.28 + elevationRatio * 3.25;
          if (isCurrent) {
            stateRef.current.mapCenterCurrent = { x: ln.x, z: ln.z };
          }

          // Base pedestal sitting flush at y = 0
          const padMat = new THREE.MeshBasicMaterial({
            color: theme.accent,
            transparent: true,
            opacity: isCurrent ? 0.55 : 0.18 + 0.16 * elevationRatio
          });
          const pad = new THREE.Mesh(new THREE.BoxGeometry(MAP_NODE_W + 0.24, 0.06, MAP_NODE_D + 0.24), padMat);
          pad.position.set(ln.x, 0.03, ln.z);
          ctx.mapRoot.add(pad);

          // Tower body
          const isWarm = (topographyMetric === 'size' && elevationRatio > 0.55) || (topographyMetric === 'duplicates' && elevationRatio > 0.25);
          const sideColor = theme.id === 'retro'
            ? '#133d20'
            : theme.id === 'glass'
              ? '#7ca4cf'
              : theme.id === 'neon'
                ? '#111b36'
                : isWarm
                  ? '#5c4132'
                  : '#272d38';

          const sideMat = new THREE.MeshStandardMaterial({
            color: sideColor,
            roughness: theme.id === 'glass' ? 0.2 : 0.68,
            transparent: theme.id === 'glass',
            opacity: theme.id === 'glass' ? 0.62 : 0.97,
            emissive: theme.id === 'neon' || theme.id === 'retro' ? (isWarm ? theme.secondary : theme.accent) : '#000000',
            emissiveIntensity: theme.id === 'neon' ? 0.22 + 0.22 * elevationRatio : theme.id === 'retro' ? 0.18 : 0
          });

          const topMat = new THREE.MeshBasicMaterial({
            map: createMapNodeTexture({
              name: ln.node.name,
              depth: ln.depth,
              isCurrent,
              isOnActivePath: onPath,
              isHovered: false,
              childCount,
              themeId,
              metricLabel,
              elevationRatio
            }),
            transparent: theme.id === 'glass'
          });

          const geo = new THREE.BoxGeometry(MAP_NODE_W, towerHeight, MAP_NODE_D);
          const mesh = new THREE.Mesh(geo, [sideMat, sideMat, topMat, sideMat, sideMat, sideMat]);
          mesh.position.set(ln.x, 0.06 + towerHeight / 2, ln.z);
          mesh.userData = { mapPath: p };

          // Architectural top rim collar
          const rimMat = new THREE.MeshBasicMaterial({
            color: isWarm ? theme.secondary : theme.accent,
            transparent: true,
            opacity: isCurrent ? 0.95 : 0.45 + 0.30 * elevationRatio
          });
          const rim = new THREE.Mesh(new THREE.BoxGeometry(MAP_NODE_W + 0.06, 0.045, MAP_NODE_D + 0.06), rimMat);
          rim.position.set(0, towerHeight / 2 - 0.03, 0);
          mesh.add(rim);

          ctx.mapRoot.add(mesh);
          ctx.mapMeshesByPath.set(p, mesh);
          ctx.mapMetaByPath.set(p, {
            name: ln.node.name,
            depth: ln.depth,
            childCount,
            metricLabel,
            elevation: elevationRatio,
            height: towerHeight
          });

          for (const c of ln.children) {
            const childOnPath = onPath && (c.node.path === currentPath || pathHasPrefix(currentPath, c.node.path));
            const sz = ln.z - MAP_NODE_D / 2;
            const ez = c.z + MAP_NODE_D / 2;
            const mz = (sz + ez) / 2;
            addBeam(ln.x, sz, ln.x, mz, childOnPath);
            addBeam(ln.x, mz, c.x, mz, childOnPath);
            addBeam(c.x, mz, c.x, ez, childOnPath);
            renderMap(c);
          }
        };
        renderMap(rootL);

        // Parabolic 3D Duplicate Arc Bridges connecting branches that share identical files!
        if (topographyMetric === 'duplicates' && duplicateIndex?.copiesByPath) {
          const sortedTowerPaths = Array.from(ctx.mapMeshesByPath.keys())
            .filter((k) => k !== 'virtual://all-roots')
            .sort((a, b) => b.length - a.length);
          const towerForFile = (filePath) => {
            for (const tp of sortedTowerPaths) {
              if (pathHasPrefix(filePath, tp)) return tp;
            }
            return null;
          };

          const seenGroups = new Set();
          const bridgePairs = new Set();
          let drawn = 0;
          const arcColor = theme.id === 'neon' ? theme.secondary : '#e6a86b';
          const arcMat = new THREE.MeshBasicMaterial({ color: arcColor, transparent: true, opacity: 0.85 });

          for (const group of Object.values(duplicateIndex.copiesByPath)) {
            if (!Array.isArray(group) || group.length < 2) continue;
            const gKey = group.join('|');
            if (seenGroups.has(gKey)) continue;
            seenGroups.add(gKey);

            const towers = Array.from(new Set(group.map(towerForFile).filter(Boolean))).sort();
            if (towers.length < 2) continue;

            for (let i = 0; i < towers.length - 1; i++) {
              if (drawn >= 42) break;
              const aP = towers[i];
              const bP = towers[i + 1];
              const bKey = `${aP}|${bP}`;
              if (bridgePairs.has(bKey)) continue;
              bridgePairs.add(bKey);

              const mA = ctx.mapMeshesByPath.get(aP);
              const mB = ctx.mapMeshesByPath.get(bP);
              const metaA = ctx.mapMetaByPath.get(aP);
              const metaB = ctx.mapMetaByPath.get(bP);
              if (!mA || !mB || !metaA || !metaB) continue;

              const start = { x: mA.position.x, y: 0.06 + metaA.height, z: mA.position.z };
              const end = { x: mB.position.x, y: 0.06 + metaB.height, z: mB.position.z };
              const horiz = Math.hypot(end.x - start.x, end.z - start.z);
              const peakY = Math.max(start.y, end.y) + Math.max(2.2, Math.min(11, horiz * 0.24));

              let prev = start;
              for (let s = 1; s <= 14; s++) {
                const t = s / 14;
                const curr = {
                  x: start.x + (end.x - start.x) * t,
                  y: start.y + (end.y - start.y) * t + (peakY - (start.y + (end.y - start.y) * t)) * (4 * t * (1 - t)),
                  z: start.z + (end.z - start.z) * t
                };
                ctx.mapRoot.add(make3DBeam(prev, curr, 0.036, arcMat));
                prev = curr;
              }
              drawn++;
            }
          }
        }
      }

      ctx.updateTargetCamera();
      return;
    }

    // ---- Frontal Z-Depth Mode + 5 Spatial Lenses ----
    ctx.mapEnvironmentRoot.visible = false;
    ctx.mapRoot.visible = false;
    ctx.frontalTunnelRoot.visible = true;
    ctx.layersRoot.visible = true;
    ctx.xRayRoot.visible = true;
    disposeGroup(ctx.layersRoot);
    ctx.cardMeshesByPath.clear();
    ctx.cardMetaByPath.clear();

    depthStack.forEach((layer, idx) => {
      if (idx < activeDepthIndex || idx - activeDepthIndex > 3) return;
      const isActive = idx === activeDepthIndex;
      const items = isActive ? displayedItems : layer.items.slice(0, 16);

      const group = new THREE.Group();
      group.position.set(0, 0, -layer.depthIndex * LAYER_SPACING);

      const lensTag = isActive && spatialLens !== 'normal'
        ? `Lente: ${spatialLens} · ${items.length}`
        : null;

      const hMesh = new THREE.Mesh(
        new THREE.PlaneGeometry(8.8, 1.04),
        new THREE.MeshBasicMaterial({
          map: createLayerHeaderTexture(layer.title, layer.depthIndex, items.length, isActive, themeId, lensTag),
          transparent: true,
          side: THREE.DoubleSide
        })
      );
      hMesh.position.set(0, 4.08, 0);
      hMesh.userData = { layerIndex: idx };
      group.add(hMesh);

      const frame = new THREE.LineSegments(
        new THREE.EdgesGeometry(new THREE.BoxGeometry(12.6, 9.4, 0.05)),
        new THREE.LineBasicMaterial({
          color: theme.accent,
          transparent: true,
          opacity: isActive ? (theme.id === 'neon' ? 0.50 : 0.24) : 0.10
        })
      );
      frame.position.set(0, 0.05, -0.3);
      group.add(frame);

      const addCard = (item, x, y, baseZ, depthLen, badge, sub, heat, cardOpacity) => {
        const isSelected = isActive && selectedItem?.path === item.path;
        const sideColor = theme.id === 'retro'
          ? '#144724'
          : theme.id === 'glass'
            ? '#8ab2db'
            : heat > 0.45 && theme.id === 'matteDark'
              ? '#5c4132'
              : '#22262e';

        const sideMat = new THREE.MeshStandardMaterial({
          color: sideColor,
          roughness: theme.id === 'glass' ? 0.2 : 0.76,
          transparent: !isActive || cardOpacity < 1,
          opacity: cardOpacity
        });
        const frontMat = new THREE.MeshBasicMaterial({
          map: createCardTexture(item, {
            isSelected,
            isHovered: false,
            isDimmed: !isActive,
            themeId,
            lensBadge: badge,
            overrideSubtitle: sub,
            heatIntensity: heat
          }),
          transparent: true,
          opacity: cardOpacity
        });

        const mesh = new THREE.Mesh(
          new THREE.BoxGeometry(CARD_W, CARD_H, depthLen),
          [sideMat, sideMat, sideMat, sideMat, frontMat, sideMat]
        );
        mesh.position.set(x, y, baseZ + (isSelected ? 0.48 : 0));
        if (isActive) {
          mesh.userData = { item };
          ctx.cardMeshesByPath.set(item.path, mesh);
          ctx.cardMetaByPath.set(item.path, { baseZ, badge, sub, heat, defaultOpacity: cardOpacity });
        } else {
          mesh.userData = { layerIndex: idx };
        }
        group.add(mesh);
      };

      // Clusters Lens (Islands by category)
      if (isActive && spatialLens === 'clusters') {
        const order = ['Carpetas', 'Imágenes', 'Documentos', 'Código', 'Multimedia', 'Otros'];
        const buckets = new Map();
        for (const it of items) {
          const t = getClusterTitle(it.category);
          if (!buckets.has(t)) buckets.set(t, []);
          buckets.get(t).push(it);
        }
        const activeGroups = order.filter((k) => buckets.has(k)).map((k) => [k, buckets.get(k)]);
        const islandSpacing = 3.15;
        const totalW = Math.max(0, activeGroups.length - 1) * islandSpacing;

        activeGroups.forEach(([title, list], gIdx) => {
          const x = gIdx * islandSpacing - totalW / 2;
          const plaque = new THREE.Mesh(
            new THREE.PlaneGeometry(2.55, 0.44),
            new THREE.MeshBasicMaterial({ map: createClusterHeaderTexture(title, list.length, themeId), transparent: true })
          );
          plaque.position.set(x, 3.18, 0.25);
          group.add(plaque);

          list.forEach((item, rIdx) => {
            const dupCount = getDupCount(item.path, item.isDirectory);
            const badge = dupCount > 0 ? (item.isDirectory ? `${dupCount} DUP` : `×${dupCount} COPIAS`) : null;
            addCard(item, x, 1.85 - rIdx * SPACING_Y, 0, item.isDirectory ? CARD_D * 1.45 : CARD_D, badge, null, dupCount > 0 ? 0.62 : 0, theme.cardOpacity);
          });
        });

        ctx.layersRoot.add(group);
        return;
      }

      const maxLogSize = isActive && spatialLens === 'size'
        ? Math.max(4, ...items.map((it) => Math.log10(Math.max(1024, it.isDirectory ? (getMetric(it.path)?.totalSize || 0) : (it.size || 0)))))
        : 4;

      const cols = Math.min(COLUMNS, Math.max(1, items.length));
      const totalW = (cols - 1) * SPACING_X;

      items.forEach((item, index) => {
        const col = index % COLUMNS;
        const row = Math.floor(index / COLUMNS);
        const x = col * SPACING_X - totalW / 2;
        const y = 2.10 - row * SPACING_Y;

        let baseZ = 0;
        let depthLen = item.isDirectory ? CARD_D * 1.45 : CARD_D;
        let badge = null;
        let sub = null;
        let heat = 0;
        let opacity = isActive ? theme.cardOpacity : 0.34;

        if (isActive) {
          const dupCount = getDupCount(item.path, item.isDirectory);
          if (spatialLens === 'normal') {
            if (dupCount > 0) {
              badge = item.isDirectory ? `${dupCount} DUP` : `×${dupCount} COPIAS`;
              heat = 0.62;
            }
          } else if (spatialLens === 'recency') {
            const rec = getRecencyInfo(item.modifiedAt);
            badge = dupCount > 0 && !item.isDirectory ? `×${dupCount} · ${rec.label}` : rec.label;
            if (rec.bucket === 0) baseZ = 2.15;
            else if (rec.bucket === 1) baseZ = 0.55;
            else if (rec.bucket === 2) baseZ = -1.35;
            else { baseZ = -3.4; opacity = theme.cardOpacity * 0.68; }
          } else if (spatialLens === 'size') {
            const m = item.isDirectory ? getMetric(item.path) : null;
            const bytes = item.isDirectory ? (m?.totalSize || 0) : (item.size || 0);
            const ratio = Math.max(0, Math.min(1, (Math.log10(Math.max(1024, bytes)) - 3) / Math.max(1, maxLogSize - 3)));
            depthLen = 0.16 + ratio * 2.55;
            baseZ = depthLen / 2;
            heat = ratio;
            if (item.isDirectory) {
              sub = m ? formatBytes(bytes, false) : 'Calculando...';
              badge = dupCount > 0 ? `${dupCount} DUP` : ratio > 0.65 ? 'PESADO' : null;
            } else if (dupCount > 0) {
              badge = `×${dupCount} COPIAS`;
            } else if (ratio > 0.65) {
              badge = 'PESADO';
            }
          } else if (spatialLens === 'duplicates') {
            if (dupCount > 0) {
              baseZ = 2.25;
              heat = 0.85;
              if (item.isDirectory) {
                badge = `${dupCount} DUP`;
                sub = dupCount === 1 ? '1 archivo repetido dentro' : `${dupCount} archivos repetidos dentro`;
              } else {
                badge = `×${dupCount} COPIAS`;
                sub = `${formatBytes(item.size, false)} · +${formatBytes(item.size * (dupCount - 1), false)} extra`;
              }
            } else {
              baseZ = -3.4;
              opacity = theme.cardOpacity * 0.28;
            }
          }
        }

        addCard(item, x, y, baseZ, depthLen, badge, sub, heat, opacity);
      });

      ctx.layersRoot.add(group);
    });

    ctx.updateTargetCamera();
  }, [
    depthStack,
    activeDepthIndex,
    displayedItems,
    cameraMode,
    spatialLens,
    topographyMetric,
    themeId,
    treeRoot,
    currentPath,
    mapMaxDepth,
    folderMetricsCache,
    duplicateIndex,
    isScanningDuplicates
  ]);

  // X-Ray Peek-Through overlay in -Z
  useEffect(() => {
    const ctx = threeRef.current;
    if (!ctx) return;
    disposeGroup(ctx.xRayRoot);
    ctx.xRayMeshesByPath.clear();

    const theme = getTheme(themeId);
    if (cameraMode !== 'frontalDepth' || !xRayFolderPath || !ctx.cardMeshesByPath.has(xRayFolderPath)) {
      ctx.cardMeshesByPath.forEach((mesh, p) => {
        const meta = ctx.cardMetaByPath.get(p);
        const op = meta?.defaultOpacity ?? theme.cardOpacity;
        mesh.material.forEach((m) => { m.opacity = op; });
      });
      return;
    }

    // Dim siblings
    ctx.cardMeshesByPath.forEach((mesh, p) => {
      const op = p === xRayFolderPath ? theme.cardOpacity : 0.22;
      mesh.material.forEach((m) => { m.transparent = true; m.opacity = op; });
    });

    const sourceMesh = ctx.cardMeshesByPath.get(xRayFolderPath);
    const activeLayer = depthStack[activeDepthIndex];
    const activeZ = -(activeLayer ? activeLayer.depthIndex : 0) * LAYER_SPACING;
    const xRayZ = activeZ - 5.4;

    const srcWorld = { x: sourceMesh.position.x, y: sourceMesh.position.y, z: activeZ };
    const rayMat = new THREE.MeshBasicMaterial({ color: theme.accent, transparent: true, opacity: 0.30 });
    [
      { x: -4.6, y: 2.7, z: xRayZ },
      { x: 4.6, y: 2.7, z: xRayZ },
      { x: -4.6, y: -2.5, z: xRayZ },
      { x: 4.6, y: -2.5, z: xRayZ }
    ].forEach((endPt) => ctx.xRayRoot.add(make3DBeam(srcWorld, endPt, 0.022, rayMat)));

    const container = new THREE.Group();
    container.position.set(0, 0, xRayZ);

    const folderName = xRayFolderPath.split(/[\\/]/).filter(Boolean).pop() || xRayFolderPath;
    const header = new THREE.Mesh(
      new THREE.PlaneGeometry(7.4, 0.8),
      new THREE.MeshBasicMaterial({
        map: createLayerHeaderTexture(`Rayos X · ${folderName}`, (activeLayer?.depthIndex ?? 0) + 1, xRayItems.length, true, themeId, 'Clic directo · Espacio: cerrar'),
        transparent: true
      })
    );
    header.position.set(0, 3.25, 0);
    container.add(header);

    const cols = Math.min(4, Math.max(1, xRayItems.length));
    const totalW = (cols - 1) * 2.38;
    xRayItems.forEach((item, idx) => {
      const col = idx % 4;
      const row = Math.floor(idx / 4);
      const x = col * 2.38 - totalW / 2;
      const y = 1.65 - row * 1.78;
      const sideMat = new THREE.MeshStandardMaterial({ color: '#263447', roughness: 0.7 });
      const frontMat = new THREE.MeshBasicMaterial({
        map: createCardTexture(item, { isXRay: true, lensBadge: 'RAYOS X', themeId }),
        transparent: true
      });
      const mesh = new THREE.Mesh(
        new THREE.BoxGeometry(CARD_W, CARD_H, 0.10),
        [sideMat, sideMat, sideMat, sideMat, frontMat, sideMat]
      );
      mesh.scale.set(0.86, 0.86, 0.86);
      mesh.position.set(x, y, 0);
      mesh.userData = { xRayItem: item };
      container.add(mesh);
      ctx.xRayMeshesByPath.set(item.path, mesh);
    });

    ctx.xRayRoot.add(container);
  }, [xRayFolderPath, xRayItems, cameraMode, themeId, depthStack, activeDepthIndex]);

  // Selection highlight update without full rebuild
  useEffect(() => {
    const ctx = threeRef.current;
    if (!ctx || cameraMode !== 'frontalDepth') return;
    ctx.cardMeshesByPath.forEach((_mesh, p) => ctx.refreshCardHighlight?.(p));
  }, [selectedItem, cameraMode]);

  // Always re-center frontal 3D pan/zoom cleanly whenever navigating to another folder or depth level!
  useEffect(() => {
    const ctx = threeRef.current;
    if (!ctx) return;
    if (cameraMode === 'frontalDepth') {
      stateRef.current.panX = 0;
      stateRef.current.panY = 0;
      stateRef.current.zoomOffset = 0;
      ctx.updateTargetCamera();
    }
  }, [currentPath, activeDepthIndex, cameraMode]);

  // Center map camera when entering topDownMap or pressing Centrar
  useEffect(() => {
    const ctx = threeRef.current;
    if (!ctx) return;
    const s = stateRef.current;
    if (cameraMode === 'topDownMap') {
      s.mapPanX = s.mapCenterCurrent.x;
      s.mapPanZ = s.mapCenterCurrent.z;
      s.mapHeight = 18.5;
      s.mapTilt = 0.34;
      s.mapYaw = 0;
    } else {
      s.panX = 0;
      s.panY = 0;
      s.zoomOffset = 0;
      s.orbitYaw = 0;
      s.orbitPitch = -0.04;
    }
    ctx.updateTargetCamera();
  }, [cameraMode, cameraResetToken]);

  // Zoom +/- buttons
  useEffect(() => {
    const ctx = threeRef.current;
    if (!ctx || !zoomAction) return;
    const s = stateRef.current;
    if (cameraMode === 'topDownMap') {
      s.mapHeight = Math.max(7.5, Math.min(180, s.mapHeight + zoomAction.delta * 6.5));
    } else {
      s.zoomOffset = Math.max(-7.5, Math.min(14, s.zoomOffset + zoomAction.delta * 2.2));
    }
    ctx.updateTargetCamera();
  }, [zoomAction, cameraMode]);

  return <div ref={hostRef} className="scene-canvas-host" />;
}
