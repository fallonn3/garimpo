// Ferramentas da página: modo noturno, leitura e tradução.
// Roda num mundo separado do site: ele não vê nem mexe nestas funções.
(function () {
  'use strict';
  if (window.garimpo) return;
  const g = (window.garimpo = {});

  // ---------- Modo noturno ----------
  const folha = new CSSStyleSheet();
  let noite = false;
  const midia = 'img,video,picture,canvas,iframe,embed,object,svg image,[style*="background-image"]';
  function pinta() {
    if (!noite) { folha.replaceSync(''); return; }
    // Site que já é escuro fica como está
    if (document.body) {
      folha.replaceSync('');
      if (escuro()) return;
    }
    folha.replaceSync(`html{filter:invert(.92) hue-rotate(180deg)!important;background:#fff!important}
      ${midia}{filter:invert(1) hue-rotate(180deg)!important}
      :is(${midia}) :is(${midia}){filter:none!important}
      :fullscreen,:fullscreen *{filter:none!important}`);
  }
  function escuro() {
    for (const e of [document.body, document.documentElement]) {
      const c = (getComputedStyle(e).backgroundColor.match(/[\d.]+/g) || []).map(Number);
      if (c.length >= 3 && (c.length < 4 || c[3] > 0.5)) return c[0] * 0.3 + c[1] * 0.59 + c[2] * 0.11 < 110;
    }
    return false;
  }
  g.noite = function (liga) {
    noite = liga;
    if (!document.adoptedStyleSheets.includes(folha)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, folha];
    pinta();
  };
  document.addEventListener('DOMContentLoaded', () => noite && pinta());
  window.addEventListener('load', () => noite && pinta());

  // ---------- Sem aviso de cadastro ----------
  // Tira a janela de "crie sua conta" que cobre a página e devolve a rolagem.
  // Só mexe no que já está na tela: confirmação de idade, cookies e conteúdo pago ficam como estão.
  const CONTA = /cri(e|ar) (sua |uma )?conta|cadastr|registre-se|inscreva-se|fa(ça|zer) login|\b(entrar|entre) (com|na|no|para)\b|\blog ?in\b|\bsign ?(up|in)\b|create (an |a |your )?(free )?account|\bregister\b|join (now|free|for)|continu(e|ar) (with|com|no app|in app)|(open|abrir) (in|no) (the )?app|(get|baixe) (the|o) app|reg[ií]strate|inicia(r)? sesi[oó]n/i;
  const DEIXA = /\b18\b|\b21\b|maior(es)? de idade|years (old|of age)|your age|sua idade|mayor de edad|cookies?\b|captcha|rob[oô]|human|r\$|us\$|€|£|\$ ?\d|assin(e|ar|ante|atura)|subscri|premium|pagamento|payment/i;
  const TELA_DE_CONTA = /\/(login|log-in|signin|sign-in|signup|sign-up|register|cadastro|entrar|accounts?|auth|oauth)([\/?]|$)/i;
  let livre = false, vigia = null, marcado = 0, querEntrar = false, parou = { v: null, quando: 0 };
  const some = (e) => e.style.setProperty('display', 'none', 'important');

  function flutuantes() {
    const l = [];
    (function anda(raiz) {
      for (const e of raiz.querySelectorAll('*')) {
        if (e.shadowRoot) anda(e.shadowRoot);
        if (!(e instanceof HTMLElement) || !e.offsetWidth) continue;
        const c = getComputedStyle(e);
        if (c.position !== 'fixed' && c.position !== 'sticky' && !(c.position === 'absolute' && +c.zIndex >= 50) && e.tagName !== 'DIALOG') continue;
        const q = e.getBoundingClientRect();
        const l1 = Math.min(q.right, innerWidth) - Math.max(q.left, 0), a1 = Math.min(q.bottom, innerHeight) - Math.max(q.top, 0);
        if (l1 > 0 && a1 > 0) l.push({ e, parte: (l1 * a1) / (innerWidth * innerHeight), texto: (e.innerText || '').trim() });
      }
    })(document);
    return l;
  }

  // O próprio site dentro de uma caixa fixa não é um aviso
  function ehSite(e) {
    return !!e.querySelector('main,article,video') || [...e.querySelectorAll('img')].filter((i) => i.offsetWidth > 100 && i.offsetHeight > 100).length > 4;
  }

  function tira() {
    marcado = 0;
    if (!livre || querEntrar || !document.body || TELA_DE_CONTA.test(location.pathname)) return 0;
    const l = flutuantes();
    // Uma confirmação de idade ou de pagamento na tela: não mexe em nada
    if (l.some((x) => x.parte > 0.15 && x.texto.length < 1500 && /\b18\b|\b21\b|idade|\bage\b|edad/i.test(x.texto) && DEIXA.test(x.texto) && !ehSite(x.e))) return 0;
    const avisos = l.filter((x) => x.parte >= 0.18 && x.texto.length < 900 && CONTA.test(x.texto) && !DEIXA.test(x.texto) && !ehSite(x.e));
    if (!avisos.length) return 0;
    avisos.forEach((x) => { if (x.e.tagName === 'DIALOG' && x.e.open) try { x.e.close(); } catch (e) {} some(x.e); });
    // O fundo escuro que ficava atrás do aviso
    l.filter((x) => x.parte > 0.85 && x.texto.length < 5 && !x.e.querySelector('img,video,canvas,iframe,input')
      && !/^(IMG|VIDEO|CANVAS|IFRAME)$/.test(x.e.tagName)).forEach((x) => some(x.e));
    solta();
    return avisos.length;
  }

  function solta() {
    let topo = 0;
    for (const e of [document.documentElement, document.body]) {
      const c = getComputedStyle(e);
      if (c.position === 'fixed') { topo = Math.max(topo, -parseFloat(c.top) || 0); e.style.setProperty('position', 'static', 'important'); }
      if (/hidden|clip/.test(c.overflowY)) {
        e.style.setProperty('overflow', 'visible', 'important');
        e.style.setProperty('height', 'auto', 'important');
      }
      if (c.touchAction === 'none') e.style.setProperty('touch-action', 'auto', 'important');
    }
    if (topo) window.scrollTo(0, topo);
    // Página embaçada atrás do aviso
    for (const e of document.querySelectorAll('body, body > *, body > * > *, main, main > *')) {
      if (/blur/.test(getComputedStyle(e).filter) && e.offsetWidth > innerWidth * 0.6) e.style.setProperty('filter', 'none', 'important');
    }
    // O vídeo que o aviso acabou de parar
    const { v, quando } = parou;
    parou = { v: null, quando: 0 };
    if (v && v.isConnected && v.paused && !v.ended && Date.now() - quando < 4000) v.play().catch(() => {});
  }

  const logo = () => { if (livre && !marcado) marcado = setTimeout(tira, 350); };
  g.livre = function (liga) {
    livre = liga;
    if (!liga) { if (vigia) vigia.disconnect(); vigia = null; return 0; }
    if (!vigia) {
      vigia = new MutationObserver(logo);
      vigia.observe(document, { childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'style', 'open'] });
    }
    return tira();
  };
  document.addEventListener('pause', (e) => { if (e.target instanceof HTMLVideoElement) parou = { v: e.target, quando: Date.now() }; }, true);
  // Tocou em "Entrar": a pessoa quer a tela de conta, então ela pode aparecer
  document.addEventListener('click', (e) => {
    const b = e.isTrusted && e.target instanceof Element && e.target.closest('a,button,[role=button]');
    if (b && /^\s*(entrar|login|log in|sign in|sign up|criar conta|cadastr\S*|register|iniciar sesi[oó]n)\s*$/i.test(b.innerText || '')) querEntrar = true;
  }, true);

  // ---------- Bloquear o que a pessoa tocar ----------
  const canal = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.garimpo;
  const escondidos = new CSSStyleSheet();
  let regras = [], rede = null, caixas = [], cadeia = [], nivel = 0, iguais = false;

  // "!" na frente: cobria a página, então a rolagem precisa ser devolvida também
  function aplica() {
    if (!document.adoptedStyleSheets.includes(escondidos)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, escondidos];
    escondidos.replaceSync('');
    for (const r of regras) try { escondidos.insertRule(`${r.replace(/^!/, '')}{display:none!important}`); } catch (e) {}
    destrava();
  }
  function destrava() {
    if (!document.body || !regras.some((r) => { try { return r[0] === '!' && document.querySelector(r.slice(1)); } catch (e) { return false; } })) return;
    if ([document.documentElement, document.body].some((e) => /hidden|clip/.test(getComputedStyle(e).overflowY) || getComputedStyle(e).position === 'fixed')) solta();
  }
  g.regras = (l) => { regras = l; aplica(); };
  document.addEventListener('DOMContentLoaded', destrava);
  window.addEventListener('load', () => { destrava(); setTimeout(destrava, 1500); setTimeout(destrava, 5000); });

  // Nomes sorteados pelo site a cada versão ("css-1x9f2k") não servem para reconhecer depois
  const firme = (n) => n.length < 40 && !/\d{3,}|\d[a-z]+\d|^css-|^sc-|[A-Z][a-z]?\d[A-Za-z]|__[A-Za-z0-9]{5,}$/.test(n);
  function parte(e) {
    const c = [...e.classList].filter(firme).slice(0, 3).map((n) => '.' + CSS.escape(n)).join('');
    return e.tagName.toLowerCase().replace(/[^a-z0-9-]/g, '\\$&') + c;
  }
  function conta(s) { try { return document.querySelectorAll(s).length; } catch (e) { return 0; } }
  function soEste(e) {
    let s = '';
    for (let x = e; x && x !== document.body && x !== document.documentElement; x = x.parentElement) {
      if (x.id && firme(x.id) && conta('#' + CSS.escape(x.id)) === 1) return '#' + CSS.escape(x.id) + s;
      let p = parte(x);
      if (!s && conta(p) === 1 && p.includes('.')) return p;
      const irmaos = x.parentElement ? [...x.parentElement.children].filter((i) => i.tagName === x.tagName) : [];
      if (irmaos.length > 1) p += `:nth-of-type(${irmaos.indexOf(x) + 1})`;
      s = ' > ' + p + s;
    }
    return 'body' + s;
  }
  // Os outros do mesmo jeito: precisa de uma classe, senão "div" esconderia o site inteiro
  function comoEste(e) { const p = parte(e); return p.includes('.') ? p : ''; }

  function estado() {
    const e = cadeia[nivel];
    if (!e) return null;
    const s = comoEste(e), q = e.getBoundingClientRect();
    return { nivel, total: cadeia.length, parecidos: s ? conta(s) : 1, iguais, largura: Math.round(q.width), altura: Math.round(q.height), tudo: q.width * q.height > innerWidth * innerHeight * 0.9 };
  }
  function desenha() {
    caixas.forEach((c) => c.remove());
    caixas = [];
    const e = cadeia[nivel];
    if (!rede || !e) return;
    const s = iguais && comoEste(e);
    for (const x of (s ? [...document.querySelectorAll(s)] : [e]).slice(0, 80)) {
      const q = x.getBoundingClientRect(), c = document.createElement('div');
      if (!q.width || !q.height) continue;
      c.style.cssText = `all:initial;position:absolute;pointer-events:none;box-sizing:border-box;border:3px solid #F2C14E;background:rgba(242,193,78,.28);border-radius:6px;left:${q.left}px;top:${q.top}px;width:${q.width}px;height:${q.height}px`;
      rede.append(c);
      caixas.push(c);
    }
  }
  function escolhe(x, y) {
    rede.style.setProperty('pointer-events', 'none', 'important');
    let e = document.elementFromPoint(x, y);
    rede.style.setProperty('pointer-events', 'auto', 'important');
    cadeia = [];
    let antes = null;
    for (; e && e !== document.body && e !== document.documentElement; e = e.parentElement) {
      if (!(e instanceof HTMLElement)) continue;
      const q = e.getBoundingClientRect();
      // Caixa do mesmo tamanho da de dentro não muda nada para quem vê: fica a de fora
      if (antes && Math.abs(q.width - antes.width) < 3 && Math.abs(q.height - antes.height) < 3) cadeia[cadeia.length - 1] = e; else cadeia.push(e);
      antes = q;
    }
    nivel = 0;
    iguais = false;
    desenha();
    return estado();
  }

  // Uma folha invisível por cima da página recebe os toques: nada do site é acionado, nem dentro de propagandas
  g.apagar = function (liga) {
    if (rede) rede.remove();
    rede = null; caixas = []; cadeia = [];
    if (!liga) return true;
    rede = document.createElement('div');
    rede.style.cssText = 'all:initial;position:fixed;inset:0;z-index:2147483647;pointer-events:auto;overflow:hidden';
    rede.addEventListener('click', (ev) => {
      ev.preventDefault(); ev.stopImmediatePropagation();
      const s = escolhe(ev.clientX, ev.clientY);
      if (canal) canal.postMessage({ evento: 'alvo', alvo: s });
    });
    document.documentElement.append(rede);
    return true;
  };
  g.ajusta = function (n, todos) {
    nivel = Math.max(0, Math.min(cadeia.length - 1, n));
    iguais = todos && !!comoEste(cadeia[nivel] || document.createElement('i'));
    desenha();
    return estado();
  };
  g.regraDoAlvo = function () {
    const e = cadeia[nivel];
    if (!e) return '';
    const q = e.getBoundingClientRect(), p = getComputedStyle(e).position;
    const cobria = (p === 'fixed' || p === 'absolute' || p === 'sticky') && q.width * q.height > innerWidth * innerHeight * 0.15;
    const r = (cobria ? '!' : '') + (iguais ? comoEste(e) : soEste(e));
    cadeia = [];
    desenha();
    return r;
  };
  window.addEventListener('scroll', () => { if (rede && cadeia.length) desenha(); }, { capture: true, passive: true });

  // ---------- Modo leitura ----------
  // Procura o bloco com mais texto corrido e leva só parágrafos, títulos, listas e fotos
  const ACEITA = new Set(['P', 'H1', 'H2', 'H3', 'H4', 'UL', 'OL', 'LI', 'BLOCKQUOTE', 'PRE', 'CODE', 'B', 'STRONG', 'I', 'EM', 'A', 'BR', 'FIGURE', 'FIGCAPTION', 'IMG', 'TABLE', 'TBODY', 'THEAD', 'TR', 'TD', 'TH']);
  const FORA = /^(SCRIPT|STYLE|NOSCRIPT|NAV|ASIDE|FOOTER|FORM|BUTTON|IFRAME|SVG|VIDEO|AUDIO|INPUT|SELECT|TEXTAREA)$/i;
  const RUIM = /(^|[\s_-])(ad|ads|advert|promo|share|social|related|relacionad\w*|comment\w*|sidebar|newsletter|menu|breadcrumb|cookie\w*|publicidade)([\s_-]|$)/i;
  const esc = (t) => t.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

  function limpo(no) {
    if (no.nodeType === 3) return esc(no.data);
    if (no.nodeType !== 1 || FORA.test(no.tagName) || RUIM.test(`${no.className && no.className.baseVal === undefined ? no.className : ''} ${no.id}`)) return '';
    if (no !== document.body && getComputedStyle(no).display === 'none') return '';
    const dentro = [...no.childNodes].map(limpo).join('');
    if (!ACEITA.has(no.tagName)) return /^(DIV|SECTION|ARTICLE)$/.test(no.tagName) && dentro.trim() && !/<(p|h\d|ul|ol|figure|blockquote|table)/.test(dentro) ? `<p>${dentro}</p>` : dentro;
    const t = no.tagName.toLowerCase();
    if (t === 'br') return '<br>';
    if (t === 'img') {
      const u = no.currentSrc || no.src;
      return /^https?:/.test(u) && (no.naturalWidth === 0 || no.naturalWidth > 120) ? `<img src="${esc(u)}" alt="${esc(no.alt || '')}">` : '';
    }
    if (t === 'a') return /^https?:/.test(no.href) ? `<a href="${esc(no.href)}">${dentro}</a>` : dentro;
    return dentro.trim() ? `<${t}>${dentro}</${t}>` : '';
  }

  g.leitura = function () {
    const notas = new Map();
    for (const p of document.querySelectorAll('p, blockquote, pre')) {
      const n = p.innerText ? p.innerText.trim().length : 0;
      if (n < 40 || !p.parentElement) continue;
      const links = [...p.querySelectorAll('a')].reduce((s, a) => s + a.innerText.length, 0);
      const vale = (n - links * 1.5) / 100 + 1;
      notas.set(p.parentElement, (notas.get(p.parentElement) || 0) + vale);
      const avo = p.parentElement.parentElement;
      if (avo) notas.set(avo, (notas.get(avo) || 0) + vale / 2);
    }
    let melhor = document.querySelector('article'), nota = melhor ? notas.get(melhor) || 1 : 0;
    notas.forEach((n, e) => { if (n > nota * 1.2) { nota = n; melhor = e; } });
    if (!melhor || melhor.innerText.trim().length < 250) return null;
    const h1 = document.querySelector('h1');
    const titulo = (h1 && h1.innerText.trim()) || document.title;
    // O título já vai em cima: tira o repetido de dentro do texto
    const html = limpo(melhor).replace(/<h1>([\s\S]*?)<\/h1>/, (tudo, t) => (t.replace(/<[^>]*>/g, '').trim() === esc(titulo) ? '' : tudo));
    return { titulo, html, idioma: document.documentElement.lang || '' };
  };
  g.temLeitura = () => [...document.querySelectorAll('p')].filter((p) => p.innerText.length > 120).length >= 3;

  // ---------- Captura ----------
  // O script de captura vive no mundo do site; o recado passa pelo documento
  g.ordem = (o) => { document.dispatchEvent(new CustomEvent('garimpo:ordem', { detail: o })); };

  // Rola até o fim para o site carregar as fotos que só aparecem ao descer, e volta
  g.rola = async function () {
    const volta = window.scrollY, limite = Date.now() + 20000;
    let parado = 0;
    while (parado < 4 && Date.now() < limite) {
      const antes = window.scrollY, alto = document.documentElement.scrollHeight;
      window.scrollBy(0, window.innerHeight * 0.9);
      await new Promise((f) => setTimeout(f, 280));
      parado = window.scrollY === antes && document.documentElement.scrollHeight === alto ? parado + 1 : 0;
    }
    window.scrollTo(0, volta);
    return true;
  };

  // ---------- Tradução ----------
  let textos = [];
  g.textos = function () {
    textos = [];
    const anda = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
      acceptNode: (n) => n.data.trim().length > 1 && /\p{L}/u.test(n.data) && n.parentElement && !/^(SCRIPT|STYLE|NOSCRIPT|CODE|PRE|TEXTAREA)$/.test(n.parentElement.tagName)
        ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT,
    });
    while (anda.nextNode() && textos.length < 3000) textos.push({ no: anda.currentNode, antes: anda.currentNode.data });
    return textos.map((t) => t.antes.trim());
  };
  g.traduz = function (partes) {
    for (const [i, novo] of partes) {
      const t = textos[i];
      if (!t) continue;
      // Guarda os espaços das pontas, senão as palavras grudam
      t.no.data = /^\s*/.exec(t.antes)[0] + novo + /\s*$/.exec(t.antes)[0];
    }
  };
  g.original = () => textos.forEach((t) => { t.no.data = t.antes; });
})();
