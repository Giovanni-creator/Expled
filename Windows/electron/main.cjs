const { app, BrowserWindow, clipboard, ipcMain, session, shell } = require('electron');
const crypto = require('crypto');
const path = require('path');
const fs = require('fs');
const fsp = require('fs/promises');
const os = require('os');

const isDev = !app.isPackaged;
const DEV_ORIGIN = 'http://127.0.0.1:5173';

function setupSecurityPolicies() {
  // Deny all browser-level permission requests (camera, mic, geolocation, notifications, etc.)
  session.defaultSession.setPermissionRequestHandler((_webContents, _permission, callback) => {
    callback(false);
  });

  // Strict Content Security Policy (zero external network connections)
  const csp = isDev
    ? `default-src 'self' ${DEV_ORIGIN}; script-src 'self' 'unsafe-inline' ${DEV_ORIGIN}; style-src 'self' 'unsafe-inline' ${DEV_ORIGIN}; img-src 'self' data: blob: ${DEV_ORIGIN}; frame-src 'self' data: blob:; connect-src 'self' ${DEV_ORIGIN} ws://127.0.0.1:5173; object-src 'none'; base-uri 'self'; form-action 'self';`
    : "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; frame-src 'self' data: blob:; connect-src 'none'; object-src 'none'; base-uri 'self'; form-action 'self';";

  session.defaultSession.webRequest.onHeadersReceived((details, callback) => {
    callback({
      responseHeaders: {
        ...details.responseHeaders,
        'Content-Security-Policy': [csp]
      }
    });
  });
}

function createWindow() {
  const win = new BrowserWindow({
    width: 1320,
    height: 820,
    minWidth: 980,
    minHeight: 640,
    title: 'Expled — Navegador 3D',
    backgroundColor: '#121418',
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.cjs'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      webSecurity: true,
      allowRunningInsecureContent: false,
      webviewTag: false,
      navigateOnDragDrop: false
    }
  });

  // Block all external navigation, popups and webviews
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  win.webContents.on('will-attach-webview', (event) => {
    event.preventDefault();
  });
  win.webContents.on('will-navigate', (event, targetUrl) => {
    if (isDev && targetUrl.startsWith(DEV_ORIGIN)) return;
    if (!isDev && targetUrl.startsWith('file://')) return;
    event.preventDefault();
  });

  if (isDev) {
    win.loadURL(DEV_ORIGIN);
  } else {
    win.loadFile(path.join(__dirname, '..', 'dist', 'index.html'));
  }
}

app.whenReady().then(() => {
  setupSecurityPolicies();
  createWindow();
  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});

// ---- Input Validation & Helpers ----

function assertValidPath(value, label = 'ruta') {
  if (typeof value !== 'string' || value.length === 0 || value.length > 4096 || value.includes('\0')) {
    throw new Error(`Parámetro inválido (${label}).`);
  }
  return path.resolve(value);
}

function assertSafeEntryName(value) {
  if (typeof value !== 'string') throw new Error('Nombre inválido.');
  const clean = value.trim();
  if (
    !clean ||
    clean.length > 255 ||
    clean === '.' ||
    clean === '..' ||
    clean.includes('/') ||
    clean.includes('\\') ||
    clean.includes('\0')
  ) {
    throw new Error('El nombre contiene caracteres no permitidos.');
  }
  return clean;
}

const ALLOWED_MIMES = new Set([
  'application/pdf',
  'image/png',
  'image/jpeg',
  'image/gif',
  'image/webp',
  'image/bmp',
  'image/svg+xml',
  'image/ico',
  'image/x-icon'
]);

function classify(ext, isDirectory) {
  if (isDirectory) return 'folder';
  const e = (ext || '').toLowerCase().replace(/^\./, '');
  if (['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'svg', 'ico'].includes(e)) return 'image';
  if (e === 'pdf') return 'pdf';
  if ([
    'js', 'jsx', 'ts', 'tsx', 'py', 'rs', 'swift', 'java', 'kt', 'c', 'h', 'cpp', 'hpp',
    'cs', 'go', 'rb', 'php', 'html', 'css', 'scss', 'json', 'yaml', 'yml', 'toml', 'xml',
    'sql', 'ps1', 'bat', 'cmd', 'sh'
  ].includes(e)) return 'code';
  if (['txt', 'md', 'markdown', 'csv', 'log', 'ini', 'conf', 'env', 'gitignore'].includes(e)) return 'text';
  if (['mp3', 'wav', 'm4a', 'flac', 'aac', 'ogg'].includes(e)) return 'audio';
  if (['mp4', 'mov', 'mkv', 'avi', 'webm', 'wmv'].includes(e)) return 'video';
  if (['zip', 'tar', 'gz', '7z', 'rar', 'iso'].includes(e)) return 'archive';
  if (['exe', 'msi', 'lnk'].includes(e)) return 'app';
  return 'other';
}

function getWindowsDrives() {
  if (process.platform !== 'win32') return ['/'];
  const drives = [];
  for (let code = 65; code <= 90; code++) {
    const letter = `${String.fromCharCode(code)}:\\`;
    try {
      if (fs.existsSync(letter)) drives.push(letter);
    } catch {
      // ignore unmounted drive
    }
  }
  return drives.length ? drives : ['C:\\'];
}

function uniquePath(dir, fileName) {
  const safeName = assertSafeEntryName(fileName);
  const candidate = path.join(dir, safeName);
  if (!fs.existsSync(candidate)) return candidate;
  const parsed = path.parse(safeName);
  let idx = 1;
  while (idx < 10000) {
    const suffix = idx === 1 ? ' copia' : ` copia ${idx}`;
    const next = path.join(dir, `${parsed.name}${suffix}${parsed.ext}`);
    if (!fs.existsSync(next)) return next;
    idx++;
  }
  throw new Error('No se pudo generar un nombre único en la carpeta destino.');
}

async function copyRecursive(src, dest, depth = 0) {
  if (depth > 64) throw new Error('Profundidad máxima de copia excedida.');
  const stat = await fsp.lstat(src);
  if (stat.isSymbolicLink()) return;
  if (stat.isDirectory()) {
    await fsp.mkdir(dest, { recursive: true });
    const entries = await fsp.readdir(src);
    for (const entry of entries) {
      await copyRecursive(path.join(src, entry), path.join(dest, entry), depth + 1);
    }
  } else {
    await fsp.copyFile(src, dest);
  }
}

function safeGetAppPath(name, fallback) {
  try {
    const p = app.getPath(name);
    if (p && fs.existsSync(p)) return p;
  } catch {
    // fallback below
  }
  return fallback;
}

function detectCloudFolders(home) {
  const seen = new Set();
  const clouds = [];

  const addCloud = (title, folderPath) => {
    if (!folderPath) return;
    const resolved = path.resolve(folderPath);
    const key = resolved.toLowerCase();
    if (seen.has(key)) return;
    try {
      if (fs.existsSync(resolved) && fs.statSync(resolved).isDirectory()) {
        seen.add(key);
        clouds.push({ title, icon: 'cloud', path: resolved });
      }
    } catch {
      // ignore inaccessible cloud mount
    }
  };

  // Official OneDrive environment variables on Windows
  addCloud('OneDrive', process.env.OneDriveCommercial || process.env.OneDrive);
  if (process.env.OneDriveConsumer && process.env.OneDriveConsumer !== process.env.OneDriveCommercial) {
    addCloud('OneDrive Pers.', process.env.OneDriveConsumer);
  }

  // Box Drive / Box Sync standard paths
  addCloud('Box', path.join(home, 'Box'));
  addCloud('Box Sync', path.join(home, 'Box Sync'));

  // Scan user home for additional OneDrive - <Org>, Box, Google Drive, Dropbox folders
  try {
    const entries = fs.readdirSync(home);
    for (const name of entries) {
      const lower = name.toLowerCase();
      if (lower.startsWith('onedrive')) {
        const label = name.length > 14 ? 'OneDrive' : name;
        addCloud(label, path.join(home, name));
      } else if (lower === 'box' || lower === 'box sync' || lower === 'dropbox' || lower === 'google drive') {
        addCloud(name, path.join(home, name));
      }
    }
  } catch {
    // ignore
  }

  return clouds;
}

// ---- IPC Handlers ----

ipcMain.handle('fs:getSystemRoots', async () => {
  const home = os.homedir();
  const candidates = [
    { title: 'Inicio', icon: 'home', path: home },
    { title: 'Escritorio', icon: 'desktop', path: safeGetAppPath('desktop', path.join(home, 'Desktop')) },
    { title: 'Docs', icon: 'docs', path: safeGetAppPath('documents', path.join(home, 'Documents')) },
    { title: 'Descargas', icon: 'downloads', path: safeGetAppPath('downloads', path.join(home, 'Downloads')) },
    { title: 'Imágenes', icon: 'pictures', path: safeGetAppPath('pictures', path.join(home, 'Pictures')) },
    { title: 'Música', icon: 'music', path: safeGetAppPath('music', path.join(home, 'Music')) }
  ].filter((c) => c.path && fs.existsSync(c.path));

  const clouds = detectCloudFolders(home);

  return {
    home,
    sep: path.sep,
    favorites: [...candidates, ...clouds],
    drives: getWindowsDrives()
  };
});

ipcMain.handle('fs:listDirectory', async (_event, payload = {}) => {
  const dirPath = assertValidPath(payload.dirPath, 'dirPath');
  const showHidden = Boolean(payload.showHidden);
  const sortBy = typeof payload.sortBy === 'string' ? payload.sortBy : 'name';
  const ascending = payload.ascending !== false;

  const entries = await fsp.readdir(dirPath, { withFileTypes: true });
  const items = [];

  for (const entry of entries) {
    const isHidden = entry.name.startsWith('.');
    if (!showHidden && isHidden) continue;

    const fullPath = path.join(dirPath, entry.name);
    let size = 0;
    let modifiedAt = null;
    let isDirectory = entry.isDirectory();

    try {
      const st = await fsp.stat(fullPath);
      size = st.size || 0;
      modifiedAt = st.mtime ? st.mtime.toISOString() : null;
      isDirectory = st.isDirectory();
    } catch {
      // protected system file/folder
    }

    const ext = isDirectory ? '' : path.extname(entry.name).replace(/^\./, '');
    items.push({
      path: fullPath,
      name: entry.name,
      isDirectory,
      isHidden,
      size,
      modifiedAt,
      extension: ext,
      category: classify(ext, isDirectory)
    });
  }

  items.sort((a, b) => {
    if (a.isDirectory !== b.isDirectory) return a.isDirectory ? -1 : 1;
    let cmp = 0;
    if (sortBy === 'date') {
      cmp = (a.modifiedAt || '').localeCompare(b.modifiedAt || '');
    } else if (sortBy === 'size') {
      cmp = a.size - b.size;
    } else if (sortBy === 'kind') {
      cmp = a.category.localeCompare(b.category) || a.name.localeCompare(b.name, undefined, { numeric: true });
    } else {
      cmp = a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: 'base' });
    }
    return ascending ? cmp : -cmp;
  });

  return items;
});

ipcMain.handle('fs:listSubdirectories', async (_event, payload = {}) => {
  const dirPath = assertValidPath(payload.dirPath, 'dirPath');
  const showHidden = Boolean(payload.showHidden);
  try {
    const entries = await fsp.readdir(dirPath, { withFileTypes: true });
    const folders = [];
    for (const e of entries) {
      if (!showHidden && e.name.startsWith('.')) continue;
      const fullPath = path.join(dirPath, e.name);
      let isDir = e.isDirectory();
      // On Windows, OneDrive & Box Drive cloud folders are NTFS reparse points where
      // dirent.isDirectory() can be false until resolved with stat().
      if (!isDir) {
        try {
          const st = await fsp.stat(fullPath);
          isDir = st.isDirectory();
        } catch {
          isDir = false;
        }
      }
      if (isDir) {
        folders.push({ path: fullPath, name: e.name });
      }
    }
    return folders.sort((a, b) => a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: 'base' }));
  } catch {
    return [];
  }
});

ipcMain.handle('fs:searchRecursively', async (_event, payload = {}) => {
  const rootPath = assertValidPath(payload.rootPath, 'rootPath');
  const q = typeof payload.query === 'string' ? payload.query.trim().toLowerCase() : '';
  const showHidden = Boolean(payload.showHidden);
  const maxResults = Math.min(250, Math.max(1, Number(payload.maxResults) || 180));
  if (!q || q.length > 200) return [];

  const results = [];
  const queue = [rootPath];
  let visited = 0;
  const skipDirs = new Set(['node_modules', '.git', '$Recycle.Bin', 'System Volume Information', 'Windows']);

  while (queue.length > 0 && visited < 15000 && results.length < maxResults) {
    const current = queue.shift();
    let entries;
    try {
      entries = await fsp.readdir(current, { withFileTypes: true });
    } catch {
      continue;
    }

    for (const entry of entries) {
      visited++;
      if (visited >= 15000 || results.length >= maxResults) break;
      const isHidden = entry.name.startsWith('.');
      if (!showHidden && isHidden) continue;

      const fullPath = path.join(current, entry.name);
      const isDir = entry.isDirectory();
      if (isDir && !skipDirs.has(entry.name)) {
        queue.push(fullPath);
      }

      if (entry.name.toLowerCase().includes(q)) {
        let size = 0;
        let modifiedAt = null;
        try {
          const st = await fsp.stat(fullPath);
          size = st.size || 0;
          modifiedAt = st.mtime ? st.mtime.toISOString() : null;
        } catch {}
        const ext = isDir ? '' : path.extname(entry.name).replace(/^\./, '');
        results.push({
          path: fullPath,
          name: entry.name,
          isDirectory: isDir,
          isHidden,
          size,
          modifiedAt,
          extension: ext,
          category: classify(ext, isDir)
        });
      }
    }
  }
  return results;
});

ipcMain.handle('fs:createFolder', async (_event, payload = {}) => {
  const dirPath = assertValidPath(payload.dirPath, 'dirPath');
  const clean = assertSafeEntryName(payload.name);
  const target = path.join(dirPath, clean);
  if (fs.existsSync(target)) throw new Error(`Ya existe «${clean}».`);
  await fsp.mkdir(target);
  return target;
});

ipcMain.handle('fs:createFile', async (_event, payload = {}) => {
  const dirPath = assertValidPath(payload.dirPath, 'dirPath');
  const clean = assertSafeEntryName(payload.name);
  const target = path.join(dirPath, clean);
  if (fs.existsSync(target)) throw new Error(`Ya existe «${clean}».`);
  await fsp.writeFile(target, '', 'utf8');
  return target;
});

ipcMain.handle('fs:rename', async (_event, payload = {}) => {
  const itemPath = assertValidPath(payload.itemPath, 'itemPath');
  const clean = assertSafeEntryName(payload.newName);
  const dest = path.join(path.dirname(itemPath), clean);
  if (dest === itemPath) return dest;
  if (fs.existsSync(dest)) throw new Error(`Ya existe «${clean}».`);
  await fsp.rename(itemPath, dest);
  return dest;
});

ipcMain.handle('fs:copy', async (_event, payload = {}) => {
  const itemPath = assertValidPath(payload.itemPath, 'itemPath');
  const targetDir = assertValidPath(payload.targetDir, 'targetDir');
  const dest = uniquePath(targetDir, path.basename(itemPath));
  await copyRecursive(itemPath, dest);
  return dest;
});

ipcMain.handle('fs:move', async (_event, payload = {}) => {
  const itemPath = assertValidPath(payload.itemPath, 'itemPath');
  const targetDir = assertValidPath(payload.targetDir, 'targetDir');
  const dest = uniquePath(targetDir, path.basename(itemPath));
  if (dest === itemPath) return dest;
  try {
    await fsp.rename(itemPath, dest);
  } catch {
    await copyRecursive(itemPath, dest);
    await fsp.rm(itemPath, { recursive: true, force: true });
  }
  return dest;
});

ipcMain.handle('fs:trash', async (_event, payload = {}) => {
  const itemPath = assertValidPath(payload.itemPath, 'itemPath');
  await shell.trashItem(itemPath);
  return true;
});

ipcMain.handle('fs:openDefault', async (_event, payload = {}) => {
  const itemPath = assertValidPath(payload.itemPath, 'itemPath');
  await shell.openPath(itemPath);
  return true;
});

ipcMain.handle('fs:revealInExplorer', async (_event, payload = {}) => {
  const itemPath = assertValidPath(payload.itemPath, 'itemPath');
  shell.showItemInFolder(itemPath);
  return true;
});

ipcMain.handle('fs:readText', async (_event, payload = {}) => {
  const itemPath = assertValidPath(payload.itemPath, 'itemPath');
  const st = await fsp.stat(itemPath);
  if (st.size > 2 * 1024 * 1024) {
    throw new Error('El archivo supera 2 MB. Ábrelo con tu editor predeterminado.');
  }
  return await fsp.readFile(itemPath, 'utf8');
});

ipcMain.handle('fs:writeText', async (_event, payload = {}) => {
  const itemPath = assertValidPath(payload.itemPath, 'itemPath');
  if (typeof payload.content !== 'string' || payload.content.length > 5 * 1024 * 1024) {
    throw new Error('Contenido inválido o demasiado grande.');
  }
  await fsp.writeFile(itemPath, payload.content, 'utf8');
  return true;
});

ipcMain.handle('fs:readFileDataUrl', async (_event, payload = {}) => {
  const itemPath = assertValidPath(payload.itemPath, 'itemPath');
  const mime = ALLOWED_MIMES.has(payload.mime) ? payload.mime : 'application/octet-stream';
  const st = await fsp.stat(itemPath);
  if (st.size > 25 * 1024 * 1024) {
    throw new Error('Archivo demasiado grande para vista previa directa (>25 MB).');
  }
  const buf = await fsp.readFile(itemPath);
  return `data:${mime};base64,${buf.toString('base64')}`;
});

ipcMain.handle('fs:copyText', async (_event, payload = {}) => {
  if (typeof payload.text !== 'string' || payload.text.length > 8192) {
    throw new Error('Texto inválido para portapapeles.');
  }
  clipboard.writeText(payload.text);
  return true;
});

const yieldEventLoop = () => new Promise((resolve) => setImmediate(resolve));

// Fair level-by-level BFS branch discovery (1..12 levels, dynamically scaled up to 750 nodes, non-blocking)
ipcMain.handle('fs:discoverDirectoryTree', async (_event, payload = {}) => {
  const rawRoots = Array.isArray(payload.rootPaths) && payload.rootPaths.length > 0
    ? payload.rootPaths.map((p) => assertValidPath(p, 'rootPath'))
    : [assertValidPath(payload.rootPath, 'rootPath')];
  const maxDepth = Math.max(1, Math.min(12, Number(payload.maxDepth) || 3));
  const showHidden = Boolean(payload.showHidden);
  const dynamicCap = Math.min(750, 150 + maxDepth * 55);
  const maxNodes = Math.max(40, Math.min(800, Number(payload.maxNodes) || dynamicCap));
  const activeHintPath = typeof payload.activePath === 'string' ? payload.activePath.toLowerCase() : '';
  const deadline = Date.now() + 6000;

  const skipNoise = new Set([
    'node_modules', '.git', '.build', '$Recycle.Bin', 'System Volume Information',
    'Windows', 'ProgramData', 'AppData', 'Recovery', 'PerfLogs',
    'Application Data', 'Cookies', 'Local Settings', 'My Documents', 'NetHood',
    'PrintHood', 'Recent', 'SendTo', 'Start Menu', 'Templates'
  ]);

  const result = {};
  let currentLevel = rawRoots;
  let totalDiscovered = rawRoots.length;
  const seenRealPaths = new Set();

  for (let depth = 0; depth < maxDepth; depth++) {
    if (currentLevel.length === 0 || totalDiscovered >= maxNodes || Date.now() > deadline) break;
    const nextLevel = [];
    const remaining = Math.max(0, maxNodes - totalDiscovered);
    const levelsLeft = Math.max(1, maxDepth - depth);
    // Reserve budget for deeper levels so levels 6..12 always receive nodes instead of stopping at depth 5!
    const levelBudget = Math.max(
      currentLevel.length * 2,
      Math.floor(remaining / Math.max(1, Math.min(levelsLeft, 2.4)))
    );
    const perParentCap = depth === 0
      ? 24
      : Math.max(2, Math.min(8, Math.floor(levelBudget / Math.max(1, currentLevel.length)) + 1));

    // Prioritize branches that lead toward the active folder so deep active paths always reach maxDepth
    const orderedLevel = [...currentLevel].sort((a, b) => {
      const aHit = activeHintPath && activeHintPath.startsWith(a.toLowerCase()) ? 0 : 1;
      const bHit = activeHintPath && activeHintPath.startsWith(b.toLowerCase()) ? 0 : 1;
      return aHit - bHit;
    });

    for (const current of orderedLevel) {
      if (totalDiscovered >= maxNodes || Date.now() > deadline) break;
      await yieldEventLoop();

      try {
        const real = await fsp.realpath(current);
        const realKey = real.toLowerCase();
        if (seenRealPaths.has(realKey)) {
          result[current.toLowerCase()] = [];
          continue;
        }
        seenRealPaths.add(realKey);
      } catch {}

      let entries;
      try {
        entries = await fsp.readdir(current, { withFileTypes: true });
      } catch {
        result[current.toLowerCase()] = [];
        continue;
      }

      const subdirs = [];
      for (const e of entries) {
        if (!showHidden && (e.name.startsWith('.') || skipNoise.has(e.name))) continue;
        let isDir = e.isDirectory();
        if (!isDir && !e.isFile()) {
          try {
            const st = await fsp.stat(path.join(current, e.name));
            isDir = st.isDirectory();
          } catch {
            isDir = false;
          }
        }
        if (isDir) subdirs.push({ path: path.join(current, e.name), name: e.name });
      }

      subdirs.sort((a, b) => {
        const aHit = activeHintPath && activeHintPath.startsWith(a.path.toLowerCase()) ? 0 : 1;
        const bHit = activeHintPath && activeHintPath.startsWith(b.path.toLowerCase()) ? 0 : 1;
        if (aHit !== bHit) return aHit - bHit;
        return a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: 'base' });
      });

      const budgetLeft = Math.max(0, maxNodes - totalDiscovered);
      const isOnActivePath = activeHintPath && activeHintPath.startsWith(current.toLowerCase());
      const capHere = isOnActivePath ? Math.max(perParentCap, 8) : perParentCap;
      const capped = subdirs.slice(0, Math.min(capHere, budgetLeft));
      result[current.toLowerCase()] = capped;
      totalDiscovered += capped.length;
      for (const child of capped) nextLevel.push(child.path);
    }

    currentLevel = nextLevel;
  }

  return { treeMap: result, totalNodes: totalDiscovered };
});

async function computeSingleFolderMetric(folderPath, maxEntries, deadline) {
  const skipNoise = new Set(['node_modules', '.git', '.build', '$Recycle.Bin', 'System Volume Information', 'Windows', 'AppData']);
  let totalSize = 0;
  let latestMs = 0;
  let itemCount = 0;

  try {
    const rootStat = await fsp.stat(folderPath);
    if (rootStat.mtimeMs) latestMs = rootStat.mtimeMs;
  } catch {}

  const queue = [folderPath];
  let scanned = 0;

  while (queue.length > 0 && scanned < maxEntries && Date.now() < deadline) {
    const dir = queue.shift();
    let entries;
    try {
      entries = await fsp.readdir(dir, { withFileTypes: true });
    } catch {
      continue;
    }

    for (const e of entries) {
      scanned++;
      if (scanned >= maxEntries || Date.now() >= deadline) break;
      if (scanned % 60 === 0) await yieldEventLoop();
      if (e.name.startsWith('.') || skipNoise.has(e.name)) continue;
      const full = path.join(dir, e.name);
      try {
        const st = await fsp.stat(full);
        if (st.mtimeMs && st.mtimeMs > latestMs) latestMs = st.mtimeMs;
        if (st.isDirectory()) {
          queue.push(full);
        } else {
          totalSize += st.size || 0;
        }
        itemCount++;
      } catch {}
    }
  }

  return {
    totalSize,
    latestModified: latestMs > 0 ? new Date(latestMs).toISOString() : null,
    itemCount
  };
}

// Single-batch non-blocking folder metrics (prevents 36 sequential React/Three.js rebuilds!)
ipcMain.handle('fs:computeFolderMetricsBatch', async (_event, payload = {}) => {
  const rawPaths = Array.isArray(payload.paths) ? payload.paths.slice(0, 45) : [];
  const overallDeadline = Date.now() + 2800;
  const metrics = {};

  for (const raw of rawPaths) {
    if (Date.now() >= overallDeadline) break;
    let folderPath;
    try {
      folderPath = assertValidPath(raw, 'folderPath');
    } catch {
      continue;
    }
    const perFolderDeadline = Math.min(overallDeadline, Date.now() + 220);
    metrics[folderPath] = await computeSingleFolderMetric(folderPath, 500, perFolderDeadline);
    await yieldEventLoop();
  }
  return metrics;
});

ipcMain.handle('fs:computeFolderMetrics', async (_event, payload = {}) => {
  const folderPath = assertValidPath(payload.folderPath, 'folderPath');
  return await computeSingleFolderMetric(folderPath, 800, Date.now() + 500);
});

async function fingerprintFile(filePath, fileSize, fullVerify) {
  const fh = await fsp.open(filePath, 'r');
  try {
    const hash = crypto.createHash('sha256');
    const chunk = 16384;
    if (!fullVerify || fileSize > 40 * 1024 * 1024) {
      // Fast 3-point fingerprint (head + middle + tail) — instant & safe on large/cloud files
      const buf = Buffer.alloc(Math.min(chunk, fileSize));
      const r1 = await fh.read(buf, 0, buf.length, 0);
      hash.update(buf.subarray(0, r1.bytesRead));
      if (fileSize > chunk * 2) {
        const midPos = Math.floor(fileSize / 2) - Math.floor(chunk / 2);
        const r2 = await fh.read(buf, 0, buf.length, Math.max(0, midPos));
        hash.update(buf.subarray(0, r2.bytesRead));
      }
      if (fileSize > chunk) {
        const tailPos = Math.max(0, fileSize - buf.length);
        const r3 = await fh.read(buf, 0, buf.length, tailPos);
        hash.update(buf.subarray(0, r3.bytesRead));
      }
      return hash.digest('hex');
    }
    // Full streamed SHA-256 for files <= 40 MB
    const buf = Buffer.alloc(131072);
    let offset = 0;
    while (offset < fileSize) {
      const r = await fh.read(buf, 0, Math.min(buf.length, fileSize - offset), offset);
      if (r.bytesRead <= 0) break;
      hash.update(buf.subarray(0, r.bytesRead));
      offset += r.bytesRead;
      if (offset % (512 * 1024) === 0) await yieldEventLoop();
    }
    return hash.digest('hex');
  } finally {
    await fh.close();
  }
}

// Fast non-blocking multi-root 3-stage duplicate detector:
// - Resolves OneDrive & Box Drive reparse points safely (realpath cycle protection!)
// - Separate time budgets per stage so Stage 1 NEVER starves Stage 2 & 3 hashing!
// - Scans across ALL provided roots (Desktop, Documents, Downloads, OneDrive, Box, etc.)!
ipcMain.handle('fs:scanDuplicates', async (_event, payload = {}) => {
  const rawRoots = Array.isArray(payload.rootPaths) && payload.rootPaths.length > 0
    ? payload.rootPaths.map((p) => assertValidPath(p, 'rootPath'))
    : [assertValidPath(payload.rootPath, 'rootPath')];
  const showHidden = Boolean(payload.showHidden);
  const maxFiles = Math.min(30000, Math.max(1000, Number(payload.maxFiles) || 20000));

  const skipNoise = new Set([
    'node_modules', '.git', '.build', '$Recycle.Bin', 'System Volume Information',
    'Windows', 'ProgramData', 'AppData', 'Recovery', 'PerfLogs',
    'Application Data', 'Cookies', 'Local Settings', 'My Documents', 'NetHood',
    'PrintHood', 'Recent', 'SendTo', 'Start Menu', 'Templates'
  ]);

  // Deduplicate roots so overlapping roots (e.g. Home + Home\Documents) don't double-count the same file
  const uniqueRoots = [];
  const sortedRoots = [...new Set(rawRoots.map((r) => path.resolve(r)))].sort((a, b) => a.length - b.length);
  for (const r of sortedRoots) {
    const rLow = r.toLowerCase();
    const covered = uniqueRoots.some((u) => {
      const uLow = u.toLowerCase();
      return rLow === uLow || rLow.startsWith(uLow.endsWith('\\') || uLow.endsWith('/') ? uLow : `${uLow}${path.sep}`);
    });
    if (!covered && fs.existsSync(r)) uniqueRoots.push(r);
  }

  const bySize = new Map();
  const seenFiles = new Set();
  const seenDirs = new Set();
  const queue = uniqueRoots.map((r) => ({ dir: r, depth: 0 }));
  let visited = 0;

  // Stage 1: Dedicated 8s budget to discover files across all roots (following OneDrive/Box reparse points safely)
  const stage1Deadline = Date.now() + 8000;
  while (queue.length > 0 && visited < maxFiles && Date.now() < stage1Deadline) {
    const { dir, depth } = queue.shift();
    if (depth > 14) continue;
    await yieldEventLoop();

    try {
      const realDir = (await fsp.realpath(dir)).toLowerCase();
      if (seenDirs.has(realDir)) continue;
      seenDirs.add(realDir);
    } catch {
      const key = dir.toLowerCase();
      if (seenDirs.has(key)) continue;
      seenDirs.add(key);
    }

    let entries;
    try {
      entries = await fsp.readdir(dir, { withFileTypes: true });
    } catch {
      continue;
    }

    for (const e of entries) {
      if (visited >= maxFiles || Date.now() >= stage1Deadline) break;
      if (!showHidden && (e.name.startsWith('.') || skipNoise.has(e.name))) continue;
      const full = path.join(dir, e.name);
      try {
        // Use stat() (NOT lstat!) so OneDrive & Box Drive reparse-point folders and files are resolved!
        const st = await fsp.stat(full);
        if (st.isDirectory()) {
          queue.push({ dir: full, depth: depth + 1 });
        } else if (st.isFile() && st.size > 0) {
          const fKey = full.toLowerCase();
          if (seenFiles.has(fKey)) continue;
          seenFiles.add(fKey);
          visited++;
          if (visited % 80 === 0) await yieldEventLoop();
          if (!bySize.has(st.size)) bySize.set(st.size, []);
          bySize.get(st.size).push(full);
        }
      } catch {
        // skip unreadable or offline-only locked item
      }
    }
  }

  // Stage 2: Dedicated 7s budget for fast 3-point partial hash ONLY for exact same-size candidates
  const stage2Deadline = Date.now() + 7000;
  const partialBuckets = new Map();
  for (const [size, paths] of bySize.entries()) {
    if (paths.length < 2 || Date.now() >= stage2Deadline) continue;
    for (const p of paths) {
      if (Date.now() >= stage2Deadline) break;
      await yieldEventLoop();
      try {
        const pHash = await fingerprintFile(p, size, false);
        const key = `${size}:${pHash}`;
        if (!partialBuckets.has(key)) partialBuckets.set(key, { size, paths: [] });
        partialBuckets.get(key).paths.push(p);
      } catch {}
    }
  }

  // Stage 3: Dedicated 8s budget for full SHA-256 verification
  const stage3Deadline = Date.now() + 8000;
  const fullBuckets = new Map();
  for (const candidate of partialBuckets.values()) {
    if (candidate.paths.length < 2 || Date.now() >= stage3Deadline) continue;
    for (const p of candidate.paths) {
      if (Date.now() >= stage3Deadline) break;
      await yieldEventLoop();
      try {
        const fHash = await fingerprintFile(p, candidate.size, true);
        if (!fullBuckets.has(fHash)) fullBuckets.set(fHash, { size: candidate.size, paths: [] });
        fullBuckets.get(fHash).paths.push(p);
      } catch {}
    }
  }

  const copiesByPath = {};
  const sizeByPath = {};
  let wastedBytes = 0;
  let groupCount = 0;

  for (const group of fullBuckets.values()) {
    if (group.paths.length < 2) continue;
    group.paths.sort((a, b) => a.localeCompare(b));
    groupCount++;
    wastedBytes += group.size * (group.paths.length - 1);
    for (const p of group.paths) {
      copiesByPath[p] = group.paths;
      sizeByPath[p] = group.size;
    }
  }

  return { copiesByPath, sizeByPath, wastedBytes, groupCount, scannedFiles: visited };
});
