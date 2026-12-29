// Testa modo noturno, leitura e tradução no WebKit, no PC.
const fs = require('fs'), path = require('path'), assert = require('assert');
const { webkit } = require('playwright');
const script = fs.readFileSync(path.join(__dirname, '../App/Captura/pagina.js'), 'utf8');
const longo = 'Um parágrafo de notícia com bastante texto para contar como leitura de verdade no teste. '.repeat(3);
(async () => {
  const n = await webkit.launch(), testes = {
    async noturno(p) {
      await p.setContent('<body style="background:white">oi<img>'); await p.evaluate(script);
      const f = () => p.evaluate(() => getComputedStyle(document.documentElement).filter);
      await p.evaluate('garimpo.noite(true)'); assert.match(await f(), /invert/);
      await p.evaluate('garimpo.noite(false)'); assert.equal(await f(), 'none');
      await p.evaluate('document.body.style.background="#111";garimpo.noite(true)'); assert.equal(await f(), 'none', 'site escuro fica como está');
    },
    async leitura(p) {
      await p.setContent(`<nav><p>${longo}</p></nav><article><h1>Título</h1><div><p>${longo}<b>forte</b><script>1</script></p><p onclick="x()">${longo} 1 < 2</p><p>${longo}</p><div class="social share">Compartilhe</div><a href="javascript:x()">mau</a><a href="https://a.com/">bom</a></div></article>`);
      await p.evaluate(script);
      const r = await p.evaluate('garimpo.leitura()');
      assert.equal(r.titulo, 'Título'); assert.doesNotMatch(r.html, /h1/); assert.match(r.html, /<b>forte<\/b>/); assert.match(r.html, /1 &lt; 2/); assert.match(r.html, /href="https:\/\/a.com\/"/);
      assert.doesNotMatch(r.html, /script|onclick|javascript|Compartilhe/);
      assert.equal(await p.evaluate('garimpo.temLeitura()'), true);
      await p.setContent('<p>curto</p>'); assert.equal(await p.evaluate('garimpo.leitura()'), null);
    },
    async rolar(p) {
      await p.setContent('<body style="margin:0"><div style="height:3000px">a</div>'); await p.evaluate(script);
      await p.evaluate(() => { let n = 0; addEventListener('scroll', () => { if (n++ < 1) document.body.insertAdjacentHTML('beforeend', '<div id=fim style="height:1000px">b</div>'); window.maior = Math.max(window.maior || 0, scrollY); }); });
      await p.evaluate('garimpo.rola()');
      assert.ok(await p.evaluate('window.maior + innerHeight >= 3990')); assert.equal(await p.evaluate('scrollY'), 0);
    },
    async traducao(p) {
      await p.setContent('<p>Hello <b>big</b> world</p><script>var a="x y"</script>'); await p.evaluate(script);
      assert.deepEqual(await p.evaluate('garimpo.textos()'), ['Hello', 'big', 'world']);
      await p.evaluate('garimpo.traduz([[0,"Olá"],[2,"mundo"]])'); assert.equal(await p.evaluate('document.querySelector("p").textContent'), 'Olá big mundo');
      await p.evaluate('garimpo.original()'); assert.equal(await p.evaluate('document.querySelector("p").textContent'), 'Hello big world');
    },
  };
  let falhas = 0;
  await Promise.all(Object.entries(testes).map(async ([nome, t]) => {
    try { await t(await n.newPage()); console.log('ok   ', nome); } catch (e) { falhas++; console.log('FALHA', nome, e.message); }
  }));
  await n.close(); process.exit(falhas ? 1 : 0);
})();
