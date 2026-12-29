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
    async cadastro(p) {
      const feed = '<main>' + '<p>conteúdo do site</p>'.repeat(200) + '</main>';
      const monta = async (corpo, antes = '') => { await p.goto('about:blank'); await p.setContent(`<body style="margin:0;overflow:hidden">${antes}${feed}${corpo}`); await p.evaluate(script); await p.evaluate('garimpo.livre(true)'); await p.waitForTimeout(500); };
      const ve = (s) => p.evaluate((x) => document.querySelector(x).offsetWidth > 0, s);
      const cx = 'position:fixed;inset:20% 5%;background:#fff';
      const fundo = '<div id=f style="position:fixed;inset:0;background:#0008"></div>';
      await monta(`${fundo}<div id=a style="${cx}">Crie sua conta para continuar</div>`, '<header id=h style="position:fixed;top:0;left:0;right:0;height:50px"><button>Entrar</button></header>');
      assert.equal(await ve('#a'), false); assert.equal(await ve('#f'), false); assert.equal(await ve('#h'), true); assert.equal(await ve('main'), true);
      await p.evaluate('scrollTo(0,500)'); assert.equal(await p.evaluate('scrollY'), 500, 'a rolagem tem que voltar');
      // Aviso que aparece depois
      await p.evaluate((c) => document.body.insertAdjacentHTML('beforeend', `<div id=b style="${c}">Sign up to keep watching</div>`), cx); await p.waitForTimeout(700);
      assert.equal(await ve('#b'), false);
      // O que fica
      for (const t of ['Você tem mais de 18 anos? Entrar no site', 'Assine por R$ 9,90 e faça login', 'Usamos cookies. Entre para aceitar']) {
        await monta(`${fundo}<div id=a style="${cx}">${t}</div>`); assert.equal(await ve('#a'), true, t); assert.equal(await ve('#f'), true, t);
      }
      // O site inteiro dentro de uma caixa fixa
      await p.goto('about:blank'); await p.setContent(`<div id=a style="position:fixed;inset:0">Entrar com Google<video></video></div>`); await p.evaluate(script); await p.evaluate('garimpo.livre(true)'); assert.equal(await ve('#a'), true);
      // Quem tocou em Entrar vê a tela de conta
      await monta('', '<button id=e>Entrar</button>'); await p.click('#e');
      await p.evaluate((c) => document.body.insertAdjacentHTML('beforeend', `<div id=b style="${c}">Faça login</div>`), cx); await p.waitForTimeout(700); assert.equal(await ve('#b'), true);
      // Desligado não mexe em nada
      await p.goto('about:blank'); await p.setContent(`<div id=a style="${cx}">Crie sua conta</div>`); await p.evaluate(script); await p.evaluate('garimpo.livre(false)'); await p.waitForTimeout(500); assert.equal(await ve('#a'), true);
    },
    async bloquear(p) {
      const html = `<body style="margin:0"><div class=lista>${[1, 2, 3].map((i) => `<div class="cartao css-9x8f7a2" style="height:100px;padding:10px"><p class=t style="margin:0;height:40px" onclick="window.abriu=1">item ${i}</p><button>x</button></div>`).join('')}</div><iframe id=propaganda srcdoc="oi" style="height:60px"></iframe><div style="height:3000px"></div>`;
      const abre = async (h) => { await p.goto('about:blank'); await p.setContent(h); await p.evaluate(script); };
      const visiveis = () => p.evaluate(() => [...document.querySelectorAll('.cartao')].filter((e) => e.offsetHeight).length);
      await abre(html);
      await p.evaluate('garimpo.apagar(true)'); await p.mouse.click(30, 150);
      assert.equal(await p.evaluate('window.abriu'), undefined, 'o site não pode ser acionado');
      let e = await p.evaluate('garimpo.ajusta(0,false)'); assert.equal(e.altura, 40);
      e = await p.evaluate('garimpo.ajusta(1,false)'); assert.equal(e.altura, 120); assert.equal(e.parecidos, 3);
      // Só o do meio
      const um = await p.evaluate('garimpo.regraDoAlvo()'); assert.doesNotMatch(um, /css-9x/);
      await p.evaluate((r) => garimpo.regras([r]), um); assert.equal(await visiveis(), 2); assert.ok(await p.evaluate("document.querySelectorAll('.cartao')[1].offsetHeight===0"));
      await p.evaluate('garimpo.regras([])'); assert.equal(await visiveis(), 3, 'desfazer');
      // Todos parecidos
      await p.mouse.click(30, 150); await p.evaluate('garimpo.ajusta(1,true)');
      const todos = await p.evaluate('garimpo.regraDoAlvo()'); assert.equal(todos, 'div.cartao');
      await p.evaluate((r) => garimpo.regras(['regra{quebrada', r]), todos); assert.equal(await visiveis(), 0, 'uma regra ruim não derruba as outras');
      // Propaganda em quadro
      await p.evaluate('garimpo.regras([])'); await p.mouse.click(30, 390); assert.equal(await p.evaluate('garimpo.regraDoAlvo()'), '#propaganda');
      await p.evaluate('garimpo.apagar(false)'); await p.mouse.click(30, 30); assert.equal(await p.evaluate('window.abriu'), 1);
      // Janela que cobria a página: ao abrir de novo, a regra guardada devolve a rolagem
      const janela = '<body style="margin:0;overflow:hidden"><div style="height:3000px">a</div><div id=janela style="position:fixed;inset:10%">oi</div>';
      await abre(janela); await p.evaluate('garimpo.apagar(true)'); await p.mouse.click(300, 300);
      const r = await p.evaluate('garimpo.regraDoAlvo()'); assert.equal(r, '!#janela');
      await abre(janela); await p.evaluate((x) => garimpo.regras([x]), r); await p.evaluate('scrollTo(0,400)'); assert.equal(await p.evaluate('scrollY'), 400);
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
    try { await t(await n.newPage()); console.log('ok   ', nome); } catch (e) { falhas++; console.log('FALHA', nome, e.message, (e.stack || '').split('\n').filter((l) => l.includes('pagina.cjs'))[0] || ''); }
  }));
  await n.close(); process.exit(falhas ? 1 : 0);
})();
