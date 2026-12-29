// Gera o ícone do app a partir de icone.html. Precisa do playwright (NODE_PATH).
const path = require('path'), { chromium } = require('playwright');
(async () => {
  const n = await chromium.launch(), p = await n.newPage({ viewport: { width: 1024, height: 1024 } });
  await p.goto('file://' + path.join(__dirname, 'icone.html').replace(/\\/g, '/'));
  await p.screenshot({ path: path.join(__dirname, '../App/Assets.xcassets/AppIcon.appiconset/icone.png') });
  await n.close();
})();
