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
