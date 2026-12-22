import * as THREE from 'three';
import { getTheme } from './themes.js';

export const CATEGORY_LABELS = {
  folder: 'CARPETA ▸',
  image: 'IMAGEN',
  pdf: 'PDF',
  code: 'CÓDIGO',
  text: 'TEXTO',
  audio: 'AUDIO',
  video: 'VIDEO',
  archive: 'ARCHIVO',
  app: 'APP',
  other: 'ARCHIVO'
};

export function formatBytes(bytes, isDirectory) {
  if (isDirectory) return 'Carpeta';
  if (!bytes || bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  const idx = Math.min(units.length - 1, Math.floor(Math.log(bytes) / Math.log(1024)));
  const val = bytes / Math.pow(1024, idx);
  return `${val >= 10 || idx === 0 ? val.toFixed(0) : val.toFixed(1)} ${units[idx]}`;
}

export function getRecencyInfo(modifiedAt) {
  if (!modifiedAt) return { bucket: 3, label: 'ANTIGUO', score: 0.08, tag: 'Sin fecha' };
  const ageHours = Math.max(0, (Date.now() - new Date(modifiedAt).getTime()) / 3600000);
  if (ageHours <= 24) return { bucket: 0, label: 'HOY', score: 1.0, tag: 'Hoy' };
  if (ageHours <= 24 * 7) return { bucket: 1, label: '7D', score: 0.76, tag: '7 días' };
  if (ageHours <= 24 * 30) return { bucket: 2, label: '30D', score: 0.48, tag: '30 días' };
  if (ageHours <= 24 * 180) return { bucket: 3, label: 'ANTIGUO', score: 0.25, tag: 'Archivo' };
  return { bucket: 3, label: 'ANTIGUO', score: 0.10, tag: 'Archivo' };
}

export function getClusterTitle(category) {
  switch (category) {
    case 'folder': return 'Carpetas';
    case 'image': return 'Imágenes';
    case 'pdf':
    case 'text': return 'Documentos';
    case 'code': return 'Código';
    case 'audio':
    case 'video': return 'Multimedia';
    default: return 'Otros';
  }
}

function roundRect(ctx, x, y, w, h, r) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

function truncateMiddle(text, maxChars) {
  if (!text || text.length <= maxChars) return text || '';
  const half = Math.floor((maxChars - 1) / 2);
  return `${text.slice(0, half)}…${text.slice(text.length - half)}`;
}

function fontSpec(weight, size, theme) {
  return theme.mono
    ? `${weight} ${size}px ui-monospace, Consolas, monospace`
    : `${weight} ${size}px "Segoe UI", -apple-system, sans-serif`;
}

function makeCrispTexture(canvas) {
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.generateMipmaps = true;
  tex.minFilter = THREE.LinearMipmapLinearFilter;
  tex.magFilter = THREE.LinearFilter;
  tex.anisotropy = 8;
  return tex;
}

function applyCanvasThemeEffects(ctx, w, h, radius, theme) {
  if (theme.id === 'glass') {
    ctx.save();
    roundRect(ctx, 8, 8, w - 16, h - 16, radius);
    ctx.clip();
    const grad = ctx.createLinearGradient(0, 0, w * 0.7, h * 0.65);
    grad.addColorStop(0, 'rgba(255,255,255,0.20)');
    grad.addColorStop(1, 'rgba(255,255,255,0.0)');
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.lineTo(w * 0.72, 0);
    ctx.lineTo(w * 0.25, h * 0.65);
    ctx.lineTo(0, h * 0.45);
    ctx.closePath();
    ctx.fillStyle = grad;
    ctx.fill();
    ctx.restore();
  } else if (theme.id === 'retro') {
    ctx.save();
    roundRect(ctx, 8, 8, w - 16, h - 16, radius);
    ctx.clip();
    ctx.fillStyle = 'rgba(0, 35, 12, 0.28)';
    for (let y = 0; y < h; y += 8) {
      ctx.fillRect(0, y, w, 3);
    }
    ctx.restore();
  }
}

function drawGlyph(ctx, category, cx, cy, accent) {
  ctx.save();
  ctx.translate(cx, cy);
  ctx.strokeStyle = accent;
  ctx.lineWidth = 7;

  if (category === 'folder') {
    roundRect(ctx, -88, -46, 176, 118, 18);
    ctx.fillStyle = 'rgba(255,255,255,0.07)';
    ctx.fill();
    ctx.stroke();
    roundRect(ctx, -88, -64, 78, 30, 10);
    ctx.fillStyle = accent;
    ctx.fill();
  } else {
    roundRect(ctx, -64, -78, 128, 156, 18);
    ctx.fillStyle = 'rgba(255,255,255,0.06)';
    ctx.fill();
    ctx.stroke();
    ctx.fillStyle = '#e0e6f0';
    ctx.font = '700 34px "Segoe UI", sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    const shortTag = category === 'code' ? '</>' : category === 'image' ? 'IMG' : category === 'pdf' ? 'PDF' : category === 'video' ? 'VID' : category === 'audio' ? 'AUD' : 'DOC';
    ctx.fillText(shortTag, 0, 4);
  }
  ctx.restore();
}

export function createCardTexture(
  item,
  {
    isSelected = false,
    isHovered = false,
    isDimmed = false,
    isXRay = false,
    themeId = 'matteDark',
    lensBadge = null,
    overrideSubtitle = null,
    heatIntensity = 0
  } = {}
) {
  const theme = getTheme(themeId);
  const canvas = document.createElement('canvas');
  canvas.width = 880;
  canvas.height = 640;
  const ctx = canvas.getContext('2d');
  const radius = theme.id === 'retro' ? 12 : 44;

  const baseAccent = theme.categoryColors[item.category] || theme.categoryColors.other;
  const accent = heatIntensity > 0.55 && theme.id === 'matteDark'
    ? '#c4946c'
    : isXRay
      ? theme.accent
      : baseAccent;

  const alpha = isDimmed ? 0.45 : theme.id === 'glass' ? 0.80 : 0.98;
  const grad = ctx.createLinearGradient(0, 0, 0, canvas.height);

  if (isXRay) {
    grad.addColorStop(0, `rgba(28, 44, 66, ${alpha})`);
    grad.addColorStop(1, `rgba(17, 27, 44, ${alpha})`);
  } else if (theme.id === 'neon') {
    grad.addColorStop(0, item.isDirectory ? `rgba(19, 30, 62, ${alpha})` : `rgba(16, 20, 44, ${alpha})`);
    grad.addColorStop(1, `rgba(8, 10, 25, ${alpha})`);
  } else if (theme.id === 'glass') {
    grad.addColorStop(0, `rgba(56, 76, 108, ${alpha})`);
    grad.addColorStop(1, `rgba(28, 40, 62, ${alpha})`);
  } else if (theme.id === 'retro') {
    grad.addColorStop(0, `rgba(11, 29, 16, ${alpha})`);
    grad.addColorStop(1, `rgba(5, 16, 9, ${alpha})`);
  } else if (heatIntensity > 0.35) {
    const h = Math.min(1, heatIntensity);
    grad.addColorStop(0, `rgba(${Math.round(36 + 24 * h)}, ${Math.round(38 + 8 * h)}, ${Math.round(44 - 8 * h)}, ${alpha})`);
    grad.addColorStop(1, `rgba(${Math.round(25 + 12 * h)}, 25, 31, ${alpha})`);
  } else {
    grad.addColorStop(0, item.isDirectory ? `rgba(36, 41, 49, ${alpha})` : `rgba(31, 34, 41, ${alpha})`);
    grad.addColorStop(1, item.isDirectory ? `rgba(25, 28, 35, ${alpha})` : `rgba(22, 25, 31, ${alpha})`);
  }

  roundRect(ctx, 8, 8, 864, 624, radius);
  ctx.fillStyle = grad;
  ctx.fill();

  applyCanvasThemeEffects(ctx, 880, 640, radius, theme);

  // Top accent bar
  const barH = theme.id === 'neon' ? 10 : 7;
  roundRect(ctx, 56, 28, 768, barH, barH / 2);
  ctx.fillStyle = accent;
  ctx.globalAlpha = isSelected ? 1 : theme.id === 'neon' ? 0.92 : 0.65;
  ctx.fill();
  ctx.globalAlpha = 1;

  // Border
  roundRect(ctx, 8, 8, 864, 624, radius);
  ctx.lineWidth = isSelected ? 8 : isHovered ? 5.5 : isXRay ? 4 : 3;
  ctx.strokeStyle = isSelected
    ? (theme.id === 'matteDark' ? 'rgba(222,228,236,0.95)' : theme.accent)
    : isHovered
      ? (theme.id === 'neon' || theme.id === 'retro' ? accent : 'rgba(185,194,208,0.85)')
      : isXRay
        ? theme.accent
        : theme.id === 'glass'
          ? 'rgba(255,255,255,0.32)'
          : theme.id === 'retro' || theme.id === 'neon'
            ? accent
            : 'rgba(255,255,255,0.14)';
  if (!isSelected && !isHovered && (theme.id === 'retro' || theme.id === 'neon')) {
    ctx.globalAlpha = 0.45;
  }
  ctx.stroke();
  ctx.globalAlpha = 1;

  // Left lens badge
  const leftBadge = lensBadge || (isXRay ? 'INTERIOR' : null);
  if (leftBadge) {
    ctx.font = '700 26px ui-monospace, Consolas, monospace';
    const bw = ctx.measureText(leftBadge).width + 32;
    roundRect(ctx, 48, 66, bw, 48, theme.id === 'retro' ? 6 : 16);
    ctx.fillStyle = 'rgba(255,255,255,0.12)';
    ctx.fill();
    ctx.fillStyle = theme.id === 'retro' ? accent : '#eef2f7';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(leftBadge, 48 + bw / 2, 91);
  }

  // Right category pill
  const pillText = item.isDirectory
    ? 'CARPETA ▸'
    : (item.extension ? item.extension.toUpperCase().slice(0, 8) : CATEGORY_LABELS[item.category] || 'ARCHIVO');
  ctx.font = fontSpec(700, 26, theme);
  const pw = ctx.measureText(pillText).width + 36;
  roundRect(ctx, 880 - pw - 48, 66, pw, 48, theme.id === 'retro' ? 6 : 16);
  ctx.fillStyle = 'rgba(255,255,255,0.09)';
  ctx.fill();
  ctx.fillStyle = theme.id === 'neon' || theme.id === 'retro' ? accent : '#d4dae4';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(pillText, 880 - pw / 2 - 48, 91);

  // Center icon box
  roundRect(ctx, 310, 148, 260, 244, theme.id === 'retro' ? 10 : 34);
  ctx.fillStyle = theme.id === 'glass' ? 'rgba(255,255,255,0.08)' : 'rgba(255,255,255,0.035)';
  ctx.fill();
  drawGlyph(ctx, item.category, 440, 272, accent);

  // Filename (Retina 2x sharp)
  ctx.fillStyle = theme.id === 'retro'
    ? (isDimmed ? 'rgba(180,250,196,0.55)' : '#b8fac6')
    : (isDimmed ? 'rgba(235,238,244,0.55)' : '#f2f4f8');
  ctx.font = fontSpec(600, 46, theme);
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(truncateMiddle(item.name, 26), 440, 486);

  // Subtitle
  ctx.fillStyle = theme.id === 'retro' ? 'rgba(112,212,138,0.88)' : 'rgba(182,190,202,0.90)';
  ctx.font = fontSpec(500, 30, theme);
  const rawSub = overrideSubtitle || formatBytes(item.size, item.isDirectory);
  ctx.fillText(`${item.isHidden ? 'Oculto · ' : ''}${rawSub}`, 440, 558);

  return makeCrispTexture(canvas);
}

export function createLayerHeaderTexture(title, depthIndex, itemCount, isActive, themeId = 'matteDark', subtitleTag = null) {
  const theme = getTheme(themeId);
  const canvas = document.createElement('canvas');
  canvas.width = 1400;
  canvas.height = 168;
  const ctx = canvas.getContext('2d');
  const radius = theme.id === 'retro' ? 10 : 32;

  roundRect(ctx, 6, 6, 1388, 156, radius);
  ctx.fillStyle = theme.id === 'glass'
    ? `rgba(40, 56, 82, ${isActive ? 0.80 : 0.40})`
    : theme.id === 'neon'
      ? `rgba(12, 20, 42, ${isActive ? 0.94 : 0.45})`
      : theme.id === 'retro'
        ? `rgba(8, 24, 13, ${isActive ? 0.94 : 0.48})`
        : `rgba(28, 31, 38, ${isActive ? 0.94 : 0.48})`;
  ctx.fill();
  applyCanvasThemeEffects(ctx, 1400, 168, radius, theme);

  ctx.lineWidth = isActive ? 3.5 : 2.5;
  ctx.strokeStyle = theme.id === 'matteDark'
    ? `rgba(255,255,255,${isActive ? 0.18 : 0.08})`
    : theme.accent;
  if (theme.id !== 'matteDark') ctx.globalAlpha = isActive ? 0.65 : 0.22;
  ctx.stroke();
  ctx.globalAlpha = 1;

  ctx.font = '700 34px ui-monospace, Consolas, monospace';
  ctx.fillStyle = theme.accent;
  ctx.textAlign = 'left';
  ctx.textBaseline = 'middle';
  ctx.fillText(`Z-${depthIndex}`, 42, 84);

  ctx.font = fontSpec(600, 48, theme);
  ctx.fillStyle = theme.id === 'retro' ? '#b8fac6' : '#f0f3f7';
  ctx.globalAlpha = isActive ? 0.96 : 0.55;
  ctx.fillText(truncateMiddle(title, 32), 184, 84);
  ctx.globalAlpha = 1;

  ctx.font = fontSpec(500, 30, theme);
  ctx.fillStyle = 'rgba(184,192,204,0.88)';
  ctx.textAlign = 'right';
  ctx.fillText(subtitleTag || (itemCount === 1 ? '1 elemento' : `${itemCount} elementos`), 1354, 84);

  return makeCrispTexture(canvas);
}

export function createClusterHeaderTexture(title, count, themeId = 'matteDark') {
  const theme = getTheme(themeId);
  const canvas = document.createElement('canvas');
  canvas.width = 760;
  canvas.height = 128;
  const ctx = canvas.getContext('2d');
  const radius = theme.id === 'retro' ? 8 : 26;

  roundRect(ctx, 6, 6, 748, 116, radius);
  ctx.fillStyle = theme.id === 'glass' ? 'rgba(46,64,92,0.82)' : 'rgba(30,34,44,0.94)';
  ctx.fill();
  ctx.lineWidth = 3;
  ctx.strokeStyle = theme.accent;
  ctx.globalAlpha = 0.4;
  ctx.stroke();
  ctx.globalAlpha = 1;

  ctx.font = fontSpec(600, 42, theme);
  ctx.fillStyle = '#eceff5';
  ctx.textAlign = 'left';
  ctx.textBaseline = 'middle';
  ctx.fillText(title, 36, 64);

  ctx.font = '700 34px ui-monospace, Consolas, monospace';
  ctx.fillStyle = theme.accent;
  ctx.textAlign = 'right';
  ctx.fillText(String(count), 720, 64);

  return makeCrispTexture(canvas);
}

export function createTopographicGroundTexture(themeId = 'matteDark') {
  const theme = getTheme(themeId);
  const canvas = document.createElement('canvas');
  canvas.width = 512;
  canvas.height = 512;
  const ctx = canvas.getContext('2d');

  // Minor 4x4 subdivisions
  ctx.strokeStyle = theme.gridLine;
  ctx.globalAlpha = 0.42;
  ctx.lineWidth = 1.5;
  ctx.beginPath();
  for (let step = 1; step < 4; step++) {
    const p = step * 128;
    ctx.moveTo(p, 0);
    ctx.lineTo(p, 512);
    ctx.moveTo(0, p);
    ctx.lineTo(512, p);
  }
  ctx.stroke();

  // Major border
  ctx.globalAlpha = 0.95;
  ctx.lineWidth = 2.8;
  ctx.beginPath();
  ctx.moveTo(0, 2);
  ctx.lineTo(512, 2);
  ctx.moveTo(2, 0);
  ctx.lineTo(2, 512);
  ctx.stroke();

  // Crosshair tick
  ctx.strokeStyle = theme.accent;
  ctx.globalAlpha = 0.65;
  ctx.lineWidth = 3;
  ctx.beginPath();
  ctx.moveTo(2, 0);
  ctx.lineTo(2, 18);
  ctx.moveTo(0, 2);
  ctx.lineTo(18, 2);
  ctx.stroke();

  const tex = makeCrispTexture(canvas);
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(88, 88);
  return tex;
}

export function createMapNodeTexture({
  name,
  depth,
  isCurrent,
  isOnActivePath,
  isHovered,
  childCount,
  themeId = 'matteDark',
  metricLabel = null,
  elevationRatio = 0.2
}) {
  const theme = getTheme(themeId);
  const canvas = document.createElement('canvas');
  canvas.width = 512;
  canvas.height = 200;
  const ctx = canvas.getContext('2d');
  const radius = theme.id === 'retro' ? 8 : 24;
  const e = Math.max(0, Math.min(1, elevationRatio));

  roundRect(ctx, 5, 5, 502, 190, radius);
  if (theme.id === 'neon') {
    ctx.fillStyle = isCurrent
      ? '#172e57'
      : `rgb(${Math.round(13 + 15 * e)}, ${Math.round(18 + 15 * e)}, ${Math.round(41 + 26 * e)})`;
  } else if (theme.id === 'glass') {
    ctx.fillStyle = `rgba(${Math.round(46 + 20 * e)}, ${Math.round(66 + 20 * e)}, ${Math.round(97 + 20 * e)}, ${isCurrent ? 0.92 : 0.80})`;
  } else if (theme.id === 'retro') {
    ctx.fillStyle = isCurrent
      ? '#0f381c'
      : `rgb(${Math.round(8 + 10 * e)}, ${Math.round(23 + 23 * e)}, ${Math.round(13 + 10 * e)})`;
  } else {
    ctx.fillStyle = isCurrent
      ? '#384559'
      : isOnActivePath
        ? `rgb(${Math.round(41 + 10 * e)}, ${Math.round(48 + 10 * e)}, ${Math.round(61 + 13 * e)})`
        : `rgb(${Math.round(28 + 15 * e)}, ${Math.round(31 + 13 * e)}, ${Math.round(38 + 13 * e)})`;
  }
  ctx.fill();

  ctx.lineWidth = isCurrent ? 5.5 : isHovered ? 4 : isOnActivePath ? 3.5 : 2.5;
  ctx.strokeStyle = isCurrent
    ? (theme.id === 'matteDark' ? 'rgba(232,236,244,0.98)' : theme.accent)
    : isHovered
      ? theme.accent
      : isOnActivePath
        ? theme.accent
        : (theme.id === 'glass' ? 'rgba(255,255,255,0.40)' : 'rgba(255,255,255,0.20)');
  if (!isCurrent && !isHovered && isOnActivePath) ctx.globalAlpha = 0.75;
  ctx.stroke();
  ctx.globalAlpha = 1;

  ctx.font = '700 22px ui-monospace, Consolas, monospace';
  ctx.fillStyle = theme.accent;
  ctx.textAlign = 'left';
  ctx.textBaseline = 'middle';
  ctx.fillText(`N${depth}`, 26, 44);

  const rightLabel = metricLabel || (childCount > 0 ? (childCount === 1 ? '1 rama' : `${childCount} ramas`) : '');
  if (rightLabel) {
    ctx.font = '600 20px ui-monospace, Consolas, monospace';
    ctx.fillStyle = theme.id === 'retro' ? theme.secondary : `rgba(228,234,242,${0.78 + 0.18 * e})`;
    ctx.textAlign = 'right';
    ctx.fillText(rightLabel, 486, 44);
  }

  ctx.font = fontSpec(isCurrent ? 700 : 600, 34, theme);
  ctx.fillStyle = theme.id === 'retro' ? '#bdfccc' : (isCurrent ? '#fafcff' : '#eaedf4');
  ctx.textAlign = 'center';
  ctx.fillText(truncateMiddle(name, 22), 256, 126);

  return makeCrispTexture(canvas);
}
