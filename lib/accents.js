// Accent colours for Settings › Display. `auto` keeps the original look (neon orange in dark mode, blue in light mode).
// Each accent has a dark- and a light-mode variant so text keeps its contrast; the CSS tokens live in styles/tokens.css
// and the iOS copy in ios/Shared/Theme.swift. Keep all three in sync.
//   emphasis/emphasisHover: words, headings, active states.  fill: primary buttons, logo tile, structural accents.
//   highlight/highlightLine: tinted backgrounds and borders.
export const ACCENTS = [
  { id: 'auto', label: 'Auto', dark: { emphasis: '#ff7a2b', emphasisHover: '#ff9454', fill: '#ff7a2b', highlight: '#30231b', highlightLine: '#885334' },
    light: { emphasis: '#006b96', emphasisHover: '#005475', fill: '#00b8ff', highlight: '#e7f6ff', highlightLine: '#9bd8f1' } },
  { id: 'pink', label: 'Pink', dark: { emphasis: '#ff5fa8', emphasisHover: '#ff86be', fill: '#ff5fa8', highlight: '#35192a', highlightLine: '#8c3d64' },
    light: { emphasis: '#b0246a', emphasisHover: '#8e1c55', fill: '#ff6fb0', highlight: '#ffeaf4', highlightLine: '#f3b2d2' } },
  { id: 'yellow', label: 'Yellow', dark: { emphasis: '#ffd23f', emphasisHover: '#ffdd6b', fill: '#ffd23f', highlight: '#332b12', highlightLine: '#8a7329' },
    light: { emphasis: '#8a6a00', emphasisHover: '#6e5400', fill: '#ffd23f', highlight: '#fff8dc', highlightLine: '#ecd681' } },
  { id: 'blue', label: 'Blue', dark: { emphasis: '#4cc3ff', emphasisHover: '#7ad2ff', fill: '#00b8ff', highlight: '#13293a', highlightLine: '#2f6f94' },
    light: { emphasis: '#006b96', emphasisHover: '#005475', fill: '#00b8ff', highlight: '#e7f6ff', highlightLine: '#9bd8f1' } },
  { id: 'orange', label: 'Orange', dark: { emphasis: '#ff7a2b', emphasisHover: '#ff9454', fill: '#ff7a2b', highlight: '#30231b', highlightLine: '#885334' },
    light: { emphasis: '#b4500f', emphasisHover: '#8f3f0b', fill: '#ff8a3d', highlight: '#fff1e6', highlightLine: '#f2c29f' } },
  { id: 'green', label: 'Green', dark: { emphasis: '#3ddc84', emphasisHover: '#6be59f', fill: '#3ddc84', highlight: '#15301f', highlightLine: '#2f7a4c' },
    light: { emphasis: '#1a7a43', emphasisHover: '#135f34', fill: '#3ddc84', highlight: '#e6f7ec', highlightLine: '#a6dcb9' } },
  { id: 'gray', label: 'Gray', dark: { emphasis: '#b8c2cf', emphasisHover: '#ced6e0', fill: '#b8c2cf', highlight: '#252b33', highlightLine: '#56606c' },
    light: { emphasis: '#4b5563', emphasisHover: '#374151', fill: '#c5ccd5', highlight: '#eef0f2', highlightLine: '#c5cad1' } },
  // White would vanish on light paper, so light mode uses charcoal text with a pale fill.
  { id: 'white', label: 'White', dark: { emphasis: '#ffffff', emphasisHover: '#e6e9ee', fill: '#f4f6f8', highlight: '#262c34', highlightLine: '#69737f' },
    light: { emphasis: '#1f2328', emphasisHover: '#000000', fill: '#e3e6ea', highlight: '#ececea', highlightLine: '#bdbdb6' } },
  // Bright neon accents (added later; the colours above are unchanged).
  { id: 'neon-lime', label: 'Neon Lime', dark: { emphasis: '#b6ff00', emphasisHover: '#ccff4c', fill: '#b6ff00', highlight: '#2c3a1e', highlightLine: '#668e11' },
    light: { emphasis: '#4a7300', emphasisHover: '#3b5c00', fill: '#b6ff00', highlight: '#f6ffe0', highlightLine: '#deff8c' } },
  { id: 'neon-cyan', label: 'Neon Cyan', dark: { emphasis: '#00f0ff', emphasisHover: '#4cf4ff', fill: '#00f0ff', highlight: '#14383f', highlightLine: '#0c8690' },
    light: { emphasis: '#00707a', emphasisHover: '#005a62', fill: '#00f0ff', highlight: '#e0fdff', highlightLine: '#8cf8ff' } },
  { id: 'neon-magenta', label: 'Neon Magenta', dark: { emphasis: '#ff2bd6', emphasisHover: '#ff6be2', fill: '#ff2bd6', highlight: '#351e39', highlightLine: '#8b247c' },
    light: { emphasis: '#a1007f', emphasisHover: '#810066', fill: '#ff2bd6', highlight: '#ffe6fa', highlightLine: '#ffa0ed' } },
  { id: 'neon-violet', label: 'Neon Violet', dark: { emphasis: '#b44cff', emphasisHover: '#ca82ff', fill: '#b44cff', highlight: '#2b223f', highlightLine: '#663490' },
    light: { emphasis: '#6a1bb0', emphasisHover: '#55168d', fill: '#b44cff', highlight: '#f6eaff', highlightLine: '#ddaeff' } },
  { id: 'neon-red', label: 'Neon Red', dark: { emphasis: '#ff3355', emphasisHover: '#ff7088', fill: '#ff3355', highlight: '#351f29', highlightLine: '#8b283c' },
    light: { emphasis: '#b5002a', emphasisHover: '#910022', fill: '#ff3355', highlight: '#ffe7eb', highlightLine: '#ffa3b2' } },
  { id: 'neon-mint', label: 'Neon Mint', dark: { emphasis: '#2bffb1', emphasisHover: '#6bffc8', fill: '#2bffb1', highlight: '#1a3a35', highlightLine: '#218e6a' },
    light: { emphasis: '#00805a', emphasisHover: '#006648', fill: '#2bffb1', highlight: '#e6fff6', highlightLine: '#a0ffdc' } },
  { id: 'neon-orange', label: 'Neon Tangerine', dark: { emphasis: '#ff9f1a', emphasisHover: '#ffbc5f', fill: '#ff9f1a', highlight: '#352d21', highlightLine: '#8b5e1e' },
    light: { emphasis: '#a35a00', emphasisHover: '#824800', fill: '#ff9f1a', highlight: '#fff3e4', highlightLine: '#ffd498' } },
];
export const accentIds = ACCENTS.map(accent => accent.id);
export const normalizeAccent = value => accentIds.includes(value) ? value : 'auto';
