(function () {
  try {
    if (localStorage.getItem('spytify_xmas_default_v133') !== '1') {
      localStorage.setItem('spytify_seasonal_theme', 'christmas');
      localStorage.setItem('spytify_theme_mode', 'dark');
      localStorage.setItem('spytify_xmas_default_v133', '1');
    }
    var saved = localStorage.getItem('spytify_theme_mode');
    var mode = saved === 'dark' || saved === 'light' ? saved : 'dark';
    var savedSeasonal = localStorage.getItem('spytify_seasonal_theme');
    var seasonal = savedSeasonal === 'none' || savedSeasonal === 'christmas' ? savedSeasonal : 'christmas';
    document.documentElement.setAttribute('data-theme', mode);
    document.documentElement.setAttribute('data-seasonal-theme', seasonal);
    if (mode === 'light') {
      document.documentElement.classList.add('light-mode');
    } else {
      document.documentElement.classList.remove('light-mode');
    }
    if (seasonal === 'christmas') {
      document.documentElement.classList.add('christmas-theme');
    } else {
      document.documentElement.classList.remove('christmas-theme');
    }
    var isLiquidGlass = localStorage.getItem('spytify_liquid_glass') === '1' && seasonal !== 'christmas';
    if (isLiquidGlass) {
      document.documentElement.classList.add('liquid-glass');
      document.documentElement.setAttribute('data-liquid-glass', 'true');
    } else {
      document.documentElement.classList.remove('liquid-glass');
      document.documentElement.removeAttribute('data-liquid-glass');
    }
    var perfMode = localStorage.getItem('spytify_performance_mode');
    var isLowPerf = perfMode === 'low' || (!perfMode && localStorage.getItem('spytify_low_power_mode') === 'true');
    if (isLowPerf) {
      document.documentElement.classList.add('low-power-mode');
    } else {
      document.documentElement.classList.remove('low-power-mode');
    }
    var meta = document.querySelector('meta[name="theme-color"]');
    if (meta) {
      meta.setAttribute(
        'content',
        seasonal === 'christmas'
          ? (mode === 'light' ? '#edf2f8' : '#06110d')
          : isLiquidGlass
          ? (mode === 'light' ? '#e8effa' : '#080b14')
          : (mode === 'light' ? '#ece9e2' : '#060608')
      );
    }
  } catch (e) {}
})();
