(() => {
  let theme = 'dark';
  // erslog-* keys; parchment-* are read once from before the rename.
  const read = key => { try { return localStorage.getItem(`erslog-${key}`) ?? localStorage.getItem(`parchment-${key}`); } catch { return null; } };
  if (read('theme') === 'light') theme = 'light';
  document.documentElement.dataset.theme = theme;
  // Accent colour (Settings › Display); 'auto' or unknown values keep the default look.
  try {
    const accent = read('accent');
    if (['pink', 'yellow', 'blue', 'orange', 'green', 'gray', 'white', 'neon-lime', 'neon-cyan', 'neon-magenta', 'neon-violet', 'neon-red', 'neon-mint', 'neon-orange'].includes(accent)) document.documentElement.dataset.accent = accent;
  } catch { /* Storage may be disabled. */ }
  document.querySelector('meta[name="theme-color"]')?.setAttribute('content', theme === 'dark' ? '#101317' : '#f3f3ed');
})();
