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
  '/vivo-mestre': ['text/plain', '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="som/x"\n#EXT-X-STREAM-INF:BANDWIDTH=1\nvivo.m3u8\n'],
  '/canais.m3u': ['text/plain', '#EXTM3U\n#EXTINF:-1,Canal\nhttp://a/b\n'],
  '/dados.json': ['application/json', '{"ok":1}'],
};
const paginas = {
  '/video': `<title>Meu vídeo</title><video src="/filme.mp4?token=1#t=3"></video><video><source src="/b.webm"><source src="/c" type="${HLS}"></video>`,
  '/fetch': `<script>onload=async()=>{window.t=await(await fetch('/mestre.m3u8')).text();await fetch('/720.m3u8');await fetch('/semnome');await fetch('/drm.mpd');window.j=await(await fetch('/dados.json')).json();window.fim=1}</script>`,
  '/xhr': `<script>onload=()=>{const x=new XMLHttpRequest();x.open('GET','/vivo.m3u8');x.responseType='arraybuffer';x.onload=()=>{window.n=x.response.byteLength;window.fim=1};x.send()}</script>`,
  '/tarde': `<script>setTimeout(()=>{const v=document.createElement('video');document.body.append(v);v.src='/tarde.mp4';new Audio('/som.mp3').play().catch(()=>{});window.fim=1},100)</script><body>`,
  '/blob': `<video></video><script>onload=()=>{document.querySelector('video').src=URL.createObjectURL(new Blob(['x'],{type:'video/mp4'}));window.fim=1}</script>`,
  '/live': `<style>*{margin:0}</style><div style="height:200px"><video style="width:300px;height:200px;pointer-events:none"></video></div><script>onload=async()=>{
    await(await fetch('/leva?x=1')).arrayBuffer();await(await fetch('/vivo.m3u8')).text();await(await fetch('/canais.m3u')).text();await fetch('/pedaco9.mp4');
    document.querySelector('video').src=URL.createObjectURL(new Blob(['x']));window.fim=1}</script>`,
  '/espera': `<video src="/js/preloader.mp4"></video><video src="/a/loading_2.mp4"></video><video src="/downloader.mp4"></video><video src="/blackbird.mp4"></video><script>window.fim=1</script>`,
  '/soquete': `<video></video><script>const w=new WebSocket('ws://127.0.0.1:1/');window.certo=w instanceof WebSocket&&WebSocket.OPEN===1;w.onerror=()=>{};
    for(let i=0;i<6;i++)w.dispatchEvent(new MessageEvent('message',{data:new ArrayBuffer(100000)}));window.fim=1</script>`,
  '/grava': `<video id=v style="width:300px;height:200px"></video><video id=p style="width:200px;height:100px"></video><script>
    window.MediaStream=class{constructor(t){this.t=t||[{kind:'video'},{kind:'audio'}]}getTracks(){return this.t}getAudioTracks(){return this.t.filter((x)=>x.kind==='audio')}};
    window.MediaRecorder=class{constructor(s,o){window.gravador=this;this.s=s;this.mimeType=o.mimeType;this.state='inactive'}static isTypeSupported(t){return t==='video/mp4'}
      start(){this.state='recording';for(const x of ['um','dois','tres'])this.ondataavailable({data:new Blob([x])})}stop(){this.state='inactive';this.ondataavailable({data:new Blob(['fim'])});this.onstop()}};
    for(const e of [v,p])Object.defineProperties(e,{paused:{value:false},readyState:{value:4},srcObject:{value:e===v?new MediaStream():null}});window.fim=1</script>`,
  '/parte': `<script>onload=async()=>{for(const p of ['362&_HLS_part=2','363&_HLS_part=0'])await(await fetch('/vivo.m3u8?a=x%2By&b=1+2&_HLS_msn='+p)).text();window.fim=1}</script>`,
  '/worker': `<script>onload=()=>{const u=URL.createObjectURL(new Blob(["fetch('"+location.origin+"/vivo.m3u8').then(r=>r.text()).then(t=>postMessage(t.length))"]));const w=new Worker(u);URL.revokeObjectURL(u);
    w.onmessage=(e)=>{window.n=e.data;window.w=w instanceof Worker;window.fim=1}}</script>`,
  '/codigo': `<script>window.cfg={"hls":"https:\\/\\/a.com\\/x\\/ao-vivo.m3u8?t=1\\u0026b=2"};window.fim=1</script>`,
  '/pedacos': `<script>onload=async()=>{for(const u of ['/seg-1.mp4','/init.mp4','/video/chunk_22.m4a','/segredo.mp4'])await fetch(u).catch(()=>{});window.fim=1}</script>`,
  '/toque': `<style>*{margin:0}.c{position:relative;height:100px;width:300px}.c>*{position:absolute;inset:0;width:300px;height:100px}</style>
    <div class=c><video src="/v.mp4" poster="/capa.jpg"></video><div onclick="window.abriu=1"></div></div>
    <a class=c style="display:block" href="/pagina" onclick="window.abriu=1;return false"><img src="/p.jpg" srcset="/p.jpg 300w, /g.jpg 1200w">Foto</a>
    <div class=c style="background-image:url(/fundo.png)"></div><p style="height:100px">só texto</p>
    <div class=c id=h></div><script>h.attachShadow({mode:'open'}).innerHTML='<video src="/oculto.mp4" style="width:300px;height:100px"></video>';window.fim=1</script>`,
  '/dificil': `<style>*{margin:0}.c{position:relative;height:100px;width:300px}.c>*{position:absolute;inset:0;width:300px;height:100px}</style>
    <div class=c><img id=a src="/mini.jpg" data-original="grande.jpg" style="pointer-events:none"><div onclick="window.abriu=1"></div></div>
    <div class=c><canvas id=t width=30 height=10></canvas></div>
    <div class=c><img id=b></div>
    <p class=c>texto</p>
    <a class=c style="display:block" href="/foto-cheia.png" onclick="window.abriu=1;return false"><img src="/mini2.jpg"></a>
    <script>for (const n of ['touchstart','touchend','pointerdown','click']) window.addEventListener(n,(e)=>{window.site=(window.site||0)+1;e.stopImmediatePropagation()},true);
    const c=document.querySelector('canvas');c.getContext('2d').fillRect(0,0,9,9);
    c.toBlob((x)=>{const i=document.querySelector('#b');i.onload=()=>{window.fim=1};i.src=URL.createObjectURL(x)});</script>`,
  '/quadros': `<img src="/fora.jpg"><iframe src="OUTRO/toque"></iframe><script>onload=()=>setTimeout(()=>{window.fim=1},500)</script>`,
  '/fora': `<iframe src="OUTRO/video"></iframe>`,
};
function servidor(outro) {
  return http.createServer((q, r) => {
    const p = q.url.split('?')[0];
    if (paginas[p]) { r.setHeader('content-type', 'text/html; charset=utf-8'); return r.end('<!doctype html>' + paginas[p].replace('OUTRO', outro())); }
    if (p === '/leva') { r.statusCode = 302; r.setHeader('location', '/vivo-mestre'); return r.end(); }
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
    return { pg, erros, brutas: recebidas, m: ultimas, sinais: recebidas.filter((m) => m.evento !== 'midia' && m.evento !== 'toque' && m.evento !== 'fotos').map((m) => m.evento) };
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
    async 'live montada pela página: acha o mestre e liga o vídeo a ele'() {
      const { pg, m, brutas, sinais, erros } = await abre('/live');
      const mestre = m['/leva?x=1'];
      assert.ok(mestre && mestre.principal, 'o link é o que o player pediu');
      assert.deepEqual(mestre.filhas.map((u) => new URL(u).pathname).sort(), ['/som/x', '/vivo.m3u8']);
      assert.equal(m['/vivo.m3u8'].aoVivo, true);
      assert.ok(!m['/canais.m3u'] || !m['/canais.m3u'].aoVivo);
      assert.equal(m['/pedaco9.mp4'].buscada, true);
      assert.ok(sinais.includes('blob'));
      await pg.evaluate(async () => { const e = new Event('touchstart', { bubbles: true }); e.touches = [{ clientX: 50, clientY: 50 }]; document.body.dispatchEvent(e); await new Promise((f) => setTimeout(f, 500)); });
      const t = brutas.find((x) => x.evento === 'toque');
      assert.equal(t.temVideo, true); assert.equal(t.montado, true); assert.ok(t.lista.endsWith('.m3u8') || t.lista.endsWith('.m3u'), t.lista);
      assert.deepEqual(erros, []);
    },
    async 'pedacinho da live vira o link inteiro, sem mexer no resto'() {
      const { m } = await abre('/parte');
      assert.deepEqual(Object.keys(m), ['/vivo.m3u8?a=x%2By&b=1+2']);
    },
    async 'no iPhone o site usa o player que mostra o link'() {
      for (const [ua, tem] of [['Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15', false], [undefined, true]]) {
        const ctx = await nav.newContext(ua ? { userAgent: ua } : {});
        await ctx.addInitScript({ content: `window.ManagedMediaSource=window.ManagedMediaSource||class{};Object.defineProperty(window,'webkit',{value:{messageHandlers:{garimpo:{postMessage(){}}}}});\n${script}` });
        const pg = await ctx.newPage(); await pg.goto(base + '/video');
        assert.deepEqual(await pg.evaluate("['ManagedMediaSource' in window, 'MediaSource' in window && !!window.MediaSource]"), tem ? [true, await pg.evaluate("!!window.MediaSource")] : [false, false]);
        await ctx.close();
      }
    },
    async 'lista buscada por um worker'() {
      const { pg, m, erros } = await abre('/worker');
      assert.equal(m['/vivo.m3u8'] && m['/vivo.m3u8'].aoVivo, true);
      assert.ok((await pg.evaluate('n')) > 0); assert.equal(await pg.evaluate('w'), true);
      assert.deepEqual(erros, []);
    },
    async 'endereço escrito no código'() {
      const { m } = await abre('/codigo');
      assert.equal(m['/x/ao-vivo.m3u8?t=1&b=2'].suposta, true);
    },
    async 'as funções do site continuam com a mesma cara'() {
      const { pg } = await abre('/tarde');
      assert.ok(await pg.evaluate("[fetch, Worker, XMLHttpRequest.prototype.open, HTMLMediaElement.prototype.play, Response.prototype.text].every(f => /native code/.test(Function.prototype.toString.call(f)))"));
      assert.equal(await pg.evaluate('fetch.name + fetch.length'), 'fetch1');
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
    async 'tocar e segurar'() {
      const { pg, brutas } = await abre('/toque');
      const segura = async (y, { mexe = 0, tempo = 500 } = {}) => {
        const antes = brutas.length;
        const cancelou = await pg.evaluate(async ([y, mexe, tempo]) => {
          const alvo = document.elementFromPoint(50, y);
          const ev = (n, yy) => { const e = new Event(n, { bubbles: true, cancelable: true }); e.touches = n === 'touchend' ? [] : [{ clientX: 50, clientY: yy }]; alvo.dispatchEvent(e); return e.defaultPrevented; };
          ev('touchstart', y); if (mexe) ev('touchmove', y + mexe);
          await new Promise((f) => setTimeout(f, tempo));
          const c = ev('touchend'); alvo.click(); return c;
        }, [y, mexe, tempo]);
        await pg.waitForTimeout(80);
        return { cancelou, m: brutas.slice(antes).find((x) => x.evento === 'toque') };
      };
      const fim = (u) => u && new URL(u).pathname;
      let r = await segura(50); // vídeo com camada por cima
      assert.equal(fim(r.m.video), '/v.mp4'); assert.equal(fim(r.m.imagem), '/capa.jpg'); assert.ok(r.cancelou);
      r = await segura(150); // foto dentro de link: maior versão
      assert.equal(fim(r.m.imagem), '/g.jpg'); assert.equal(fim(r.m.link), '/pagina'); assert.equal(r.m.temVideo, false);
      assert.equal(await pg.evaluate('window.abriu'), undefined, 'soltar não pode clicar');
      r = await segura(250); assert.equal(fim(r.m.imagem), '/fundo.png');
      r = await segura(350); assert.equal(r.m, undefined); assert.equal(r.cancelou, false);
      r = await segura(450); assert.equal(fim(r.m.video), '/oculto.mp4');
      r = await segura(50, { mexe: 40 }); assert.equal(r.m, undefined, 'rolar não é segurar');
      r = await segura(150, { tempo: 50 }); assert.equal(r.m, undefined);
      assert.equal(await pg.evaluate('window.abriu'), 1, 'toque normal continua clicando');
    },
    async 'mira: captura até o que o site esconde e não deixa o toque passar'() {
      const { pg, brutas, erros } = await abre('/dificil');
      const toca = async (y) => {
        const antes = brutas.length;
        await pg.evaluate((y) => {
          const alvo = document.elementFromPoint(50, y);
          const ev = (n) => { const e = new Event(n, { bubbles: true, cancelable: true }); e.touches = n === 'touchend' ? [] : [{ clientX: 50, clientY: y }]; alvo.dispatchEvent(e); };
          ev('touchstart'); ev('touchend'); alvo.click();
        }, y);
        await pg.waitForTimeout(400);
        return brutas.slice(antes).filter((x) => x.evento === 'toque');
      };
      assert.equal((await toca(50)).length, 0, 'sem a mira, toque curto é do site');
      const doSite = await pg.evaluate('window.site');
      await pg.evaluate("document.dispatchEvent(new CustomEvent('garimpo:ordem',{detail:'mira1'}))");
      const nomes = (t) => t.imagens.map((u) => new URL(u).pathname);
      let [t, outro] = await toca(50);
      assert.equal(outro, undefined, 'um toque, uma captura');
      assert.deepEqual(nomes(t), ['/mini.jpg', '/grande.jpg']); assert.deepEqual(t.quadro, [0, 0, 300, 100]);
      [t] = await toca(150); assert.match(t.dados, /^data:image\/png/);
      [t] = await toca(250); assert.match(t.dados, /^data:image\/png/);
      [t] = await toca(350); assert.equal(t.mira, true); assert.equal(t.dados + t.imagem, '');
      [t] = await toca(450); assert.deepEqual(nomes(t), ['/mini2.jpg', '/foto-cheia.png']);
      assert.equal(await pg.evaluate('window.site'), doSite, 'o site não pode ver os toques da mira');
      await pg.evaluate("document.dispatchEvent(new CustomEvent('garimpo:ordem',{detail:'mira0'}))");
      assert.equal((await toca(50)).length, 0);
      assert.ok((await pg.evaluate('window.site')) > doSite);
      assert.deepEqual(erros, []);
    },
    async 'todas as fotos, inclusive nos quadros'() {
      const { pg, brutas } = await abre('/quadros');
      await pg.evaluate("document.dispatchEvent(new CustomEvent('garimpo:ordem',{detail:'fotos'}))");
      await pg.waitForTimeout(500);
      const f = brutas.filter((x) => x.evento === 'fotos').flatMap((x) => x.fotos).map((x) => new URL(x.urls[0]).pathname);
      for (const n of ['/fora.jpg', '/capa.jpg', '/g.jpg', '/fundo.png']) assert.ok(f.includes(n), n + ' em ' + f);
    },
    async 'vídeo de carregando é marcado'() {
      const { m } = await abre('/espera');
      assert.equal(m['/js/preloader.mp4'].espera, true);
      assert.equal(m['/a/loading_2.mp4'].espera, true);
      assert.ok(!m['/downloader.mp4'].espera && !m['/blackbird.mp4'].espera);
    },
    async 'live por WebSocket é avisada'() {
      const { pg, sinais } = await abre('/soquete');
      assert.equal(await pg.evaluate('certo'), true);
      assert.ok(sinais.includes('direta'));
    },
    async 'grava a live sem link, em ordem'() {
      const { pg, brutas } = await abre('/grava');
      const manda = (o) => pg.evaluate((d) => document.dispatchEvent(new CustomEvent('garimpo:ordem', { detail: d })), o);
      const g = () => brutas.filter((x) => x.evento === 'gravacao');
      await manda('grava1'); await pg.waitForTimeout(400);
      assert.equal(g()[0].estado, 'comecou'); assert.equal(g()[0].som, true); assert.equal(g()[0].tipo, 'video/mp4');
      await manda('fica:' + g()[0].id); await manda('grava1'); await pg.waitForTimeout(200); // não começa duas vezes
      assert.equal(await pg.evaluate('gravador.state'), 'recording');
      await manda('grava0'); await pg.waitForTimeout(400);
      assert.deepEqual(g().map((x) => x.estado), ['comecou', 'dados', 'dados', 'dados', 'dados', 'fim']);
      assert.equal(g().filter((x) => x.dados).map((x) => Buffer.from(x.dados, 'base64')).join(''), 'umdoistresfim');
      // Quadro que não foi o escolhido para
      await manda('grava1'); await pg.waitForTimeout(200); await manda('fica:outro'); assert.equal(await pg.evaluate('gravador.state'), 'inactive');
      // Com DRM, nem começa
      await pg.evaluate("document.dispatchEvent(new Event('encrypted'))"); await manda('grava1'); await pg.waitForTimeout(200);
      assert.equal(g().at(-1).motivo, 'drm');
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
