// Testa o script de captura no WebKit (motor do Safari), no PC e de graça.
// Uso: NODE_PATH=<pasta com playwright>/node_modules node testes/captura.cjs
const http = require('http'), fs = require('fs'), path = require('path'), assert = require('assert');
const { webkit } = require('playwright');
const script = fs.readFileSync(path.join(__dirname, '../App/Captura/captura.js'), 'utf8');

const HLS = 'application/vnd.apple.mpegurl';
const arquivos = {
  '/mestre.m3u8': [HLS, '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\n720.m3u8\n'],
  '/720.m3u8': [HLS, '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k"\n#EXTINF:4,\na.ts\n#EXT-X-ENDLIST'],
  '/vivo.m3u8': [HLS, '#EXTM3U\n#EXTINF:4,\na.ts\n'],
  '/semnome': [HLS, '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nx\n'],
  '/drm.mpd': ['application/dash+xml', '<?xml version="1.0"?><MPD type="static"><ContentProtection/></MPD>'],
  '/dados.json': ['application/json', '{"ok":1}'],
};
const paginas = {
  '/video': `<title>Meu vídeo</title><video src="/filme.mp4?token=1#t=3"></video><video><source src="/b.webm"><source src="/c" type="${HLS}"></video>`,
  '/fetch': `<script>onload=async()=>{window.t=await(await fetch('/mestre.m3u8')).text();await fetch('/720.m3u8');await fetch('/semnome');await fetch('/drm.mpd');window.j=await(await fetch('/dados.json')).json();window.fim=1}</script>`,
  '/xhr': `<script>onload=()=>{const x=new XMLHttpRequest();x.open('GET','/vivo.m3u8');x.responseType='arraybuffer';x.onload=()=>{window.n=x.response.byteLength;window.fim=1};x.send()}</script>`,
  '/tarde': `<script>setTimeout(()=>{const v=document.createElement('video');document.body.append(v);v.src='/tarde.mp4';new Audio('/som.mp3').play().catch(()=>{});window.fim=1},100)</script><body>`,
  '/blob': `<video></video><script>onload=()=>{document.querySelector('video').src=URL.createObjectURL(new Blob(['x'],{type:'video/mp4'}));window.fim=1}</script>`,
  '/pedacos': `<script>onload=async()=>{for(const u of ['/seg-1.mp4','/init.mp4','/video/chunk_22.m4a','/segredo.mp4'])await fetch(u).catch(()=>{});window.fim=1}</script>`,
  '/fora': `<iframe src="OUTRO/video"></iframe>`,
};
function servidor(outro) {
  return http.createServer((q, r) => {
    const p = q.url.split('?')[0];
    if (paginas[p]) { r.setHeader('content-type', 'text/html; charset=utf-8'); return r.end('<!doctype html>' + paginas[p].replace('OUTRO', outro())); }
    if (arquivos[p]) { r.setHeader('content-type', arquivos[p][0]); return r.end(arquivos[p][1]); }
    r.statusCode = /\.(mp4|webm|m4a|mp3)$/.test(p) ? 200 : 404; r.end('x');
  });
}

(async () => {
  let porta2;
  const s1 = servidor(() => `http://localhost:${porta2}`), s2 = servidor(() => '');
  await new Promise((f) => s1.listen(0, f)); await new Promise((f) => s2.listen(0, f));
  porta2 = s2.address().port;
  const base = `http://127.0.0.1:${s1.address().port}`;
  const nav = await webkit.launch();
  // Cada página tem o próprio contexto, para os testes rodarem ao mesmo tempo sem se misturar
  async function abre(p) {
    const ctx = await nav.newContext();
    const recebidas = [];
    await ctx.exposeFunction('__recebe', (m) => { recebidas.push(m); });
    // Imita o canal do iPhone
    await ctx.addInitScript({ content: `Object.defineProperty(window,'webkit',{value:{messageHandlers:{garimpo:{postMessage(m){window.__recebe(m)}}}}});\n${script}` });
    const pg = await ctx.newPage();
    const erros = []; pg.on('pageerror', (e) => erros.push(e.message));
    await pg.goto(base + p);
    if (!/^\/(video|fora)$/.test(p)) await pg.waitForFunction('window.fim === 1', null, { timeout: 15000 });
    await pg.waitForTimeout(900); // o script junta mudanças por 400 ms
    const ultimas = {};
    for (const m of recebidas) if (m.evento === 'midia') ultimas[new URL(m.url).pathname + new URL(m.url).search] = m;
    return { pg, erros, m: ultimas, sinais: recebidas.filter((m) => m.evento !== 'midia').map((m) => m.evento) };
  }
  const testes = {
    async 'vídeo na página e <source>'() {
      const { m } = await abre('/video');
      assert.equal(m['/filme.mp4?token=1'].tipo, 'video');
      assert.equal(m['/filme.mp4?token=1'].titulo, 'Meu vídeo');
      assert.equal(m['/b.webm'].tipo, 'video');
      assert.equal(m['/c'].tipo, 'hls');
    },
    async 'fetch lê as listas sem estragar a resposta do site'() {
      const { pg, m, erros } = await abre('/fetch');
      assert.equal(m['/mestre.m3u8'].principal, true);
      assert.equal(m['/720.m3u8'].cifrada, true);
      assert.ok(!m['/720.m3u8'].aoVivo);
      assert.equal(m['/semnome'].tipo, 'hls');
      assert.equal(m['/drm.mpd'].protegida, true);
      assert.ok(!m['/dados.json']);
      assert.ok((await pg.evaluate('t')).startsWith('#EXTM3U'));
      assert.equal(await pg.evaluate('j.ok'), 1);
      assert.deepEqual(erros, []);
    },
    async 'XHR em arraybuffer e ao vivo'() {
      const { pg, m } = await abre('/xhr');
      assert.equal(m['/vivo.m3u8'].aoVivo, true);
      assert.ok((await pg.evaluate('n')) > 0);
    },
    async 'vídeo criado depois e áudio fora da página'() {
      const { m } = await abre('/tarde');
      assert.equal(m['/tarde.mp4'].tipo, 'video');
      assert.equal(m['/som.mp3'].tipo, 'audio');
    },
    async 'blob vira aviso, não link'() {
      const { m, sinais } = await abre('/blob');
      assert.deepEqual(Object.keys(m), []);
      assert.deepEqual(sinais, ['blob']);
    },
    async 'pedaços ficam de fora'() {
      const { m } = await abre('/pedacos');
      assert.deepEqual(Object.keys(m), ['/segredo.mp4']);
    },
    async 'quadro de outro site'() {
      const { m } = await abre('/fora');
      assert.ok(m['/filme.mp4?token=1'].pagina.includes(`:${porta2}/`));
    },
  };
  let falhas = 0;
  await Promise.all(Object.entries(testes).map(async ([nome, t]) => {
    try { await t(); console.log('ok   ', nome); } catch (e) { falhas++; console.log('FALHA', nome, '\n', e.message); }
  }));
  await nav.close(); s1.close(); s2.close();
  process.exit(falhas ? 1 : 0);
})();
