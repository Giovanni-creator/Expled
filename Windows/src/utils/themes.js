export const THEMES = {
  matteDark: {
    id: 'matteDark',
    label: 'Oscuro Mate',
    bgCanvas: '#121418',
    bgPanel: '#16181e',
    bgToolbar: '#191c22',
    accent: '#8fa4bc',
    secondary: '#bd9470',
    gridLine: 'rgba(112, 118, 128, 0.28)',
    tunnelRib: '#5c6472',
    cardOpacity: 1.0,
    mono: false,
    categoryColors: {
      folder: '#7891ad',
      image: '#a8828c',
      pdf: '#ad7873',
      code: '#759e8c',
      text: '#949ead',
      audio: '#9182a3',
      video: '#ad8f70',
      archive: '#a39473',
      app: '#828cab',
      other: '#858a94'
    }
  },
  neon: {
    id: 'neon',
    label: 'Neón',
    bgCanvas: '#070a14',
    bgPanel: '#0b0e1b',
    bgToolbar: '#0e1221',
    accent: '#38dcff',
    secondary: '#f04cc2',
    gridLine: 'rgba(52, 184, 255, 0.36)',
    tunnelRib: '#38bfff',
    cardOpacity: 1.0,
    mono: false,
    categoryColors: {
      folder: '#38d9ff',
      image: '#ff57bd',
      pdf: '#ff6157',
      code: '#3df5b8',
      text: '#9ec2ff',
      audio: '#bd70ff',
      video: '#ffa33d',
      archive: '#fad142',
      app: '#709eff',
      other: '#a3b8d6'
    }
  },
  glass: {
    id: 'glass',
    label: 'Cristal',
    bgCanvas: '#141c29',
    bgPanel: '#1a2333',
    bgToolbar: '#1e2839',
    accent: '#b8dcfa',
    secondary: '#e0edff',
    gridLine: 'rgba(178, 214, 245, 0.26)',
    tunnelRib: '#b8d4f0',
    cardOpacity: 0.84,
    mono: false,
    categoryColors: {
      folder: '#a3d1fa',
      image: '#e6b8d6',
      pdf: '#f0adad',
      code: '#a3e6d1',
      text: '#c7dbf2',
      audio: '#cbb8e6',
      video: '#ebd1b3',
      archive: '#e6dbb8',
      app: '#b8cbf2',
      other: '#c7d9eb'
    }
  },
  retro: {
    id: 'retro',
    label: 'Retro',
    bgCanvas: '#08100a',
    bgPanel: '#0a140d',
    bgToolbar: '#0d1910',
    accent: '#47eb7a',
    secondary: '#f2bd3d',
    gridLine: 'rgba(56, 209, 107, 0.34)',
    tunnelRib: '#3dd970',
    cardOpacity: 1.0,
    mono: true,
    categoryColors: {
      folder: '#47f07a',
      image: '#6be08f',
      pdf: '#f2bd3d',
      code: '#47f07a',
      text: '#7ae89b',
      audio: '#6be08f',
      video: '#f2bd3d',
      archive: '#f2bd3d',
      app: '#6be08f',
      other: '#5ec97e'
    }
  }
};

export const THEME_LIST = Object.values(THEMES);

export function getTheme(id) {
  return THEMES[id] || THEMES.matteDark;
}

export function applyThemeCssVars(theme) {
  const root = document.documentElement;
  root.style.setProperty('--bg-canvas', theme.bgCanvas);
  root.style.setProperty('--bg-panel', theme.bgPanel);
  root.style.setProperty('--bg-toolbar', theme.bgToolbar);
  root.style.setProperty('--accent-slate', theme.accent);
}
