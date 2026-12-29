// Script que o Garimpo põe em cada página (e em cada quadro dentro dela) antes de tudo.
// Ele observa o que a página carrega e avisa o app quando vê vídeo ou áudio.
// Não baixa nada e não muda o comportamento do site.
(function () {
  'use strict';
  const canal = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.garimpo;
  if (!canal || window.__garimpo) return;
  Object.defineProperty(window, '__garimpo', { value: true });

  const envia = canal.postMessage.bind(canal);
  const vistos = new Map(); // endereço -> última versão enviada
  const LIMITE = 300;

  // ---------- Reconhecer pelo nome ou pelo tipo ----------
  const POR_FINAL = {
    m3u8: 'hls', m3u: 'hls', mpd: 'dash',
    mp4: 'video', m4v: 'video', mov: 'video', webm: 'video', mkv: 'video', avi: 'video', '3gp': 'video', ogv: 'video',
    mp3: 'audio', m4a: 'audio', aac: 'audio', wav: 'audio', flac: 'audio', ogg: 'audio', oga: 'audio', opus: 'audio',
  };

  function endereco(u) {
    try {
      const url = new URL(String(u), document.baseURI);
      if (url.protocol !== 'http:' && url.protocol !== 'https:') return null;
      url.hash = '';
      return url;
    } catch (e) { return null; }
  }

  function tipoPeloNome(url) {
    const m = /\.([a-z0-9]{2,4})$/i.exec(url.pathname);
    return (m && POR_FINAL[m[1].toLowerCase()]) || null;
  }

  function listaPeloMime(mime) {
    mime = (mime || '').toLowerCase();
    if (mime.includes('mpegurl')) return 'hls';
    if (mime.includes('dash+xml')) return 'dash';
    return null;
  }

  // Pedacinhos de um vídeo dividido não interessam: o que vale é a lista (.m3u8 ou .mpd)
  function ehPedaco(url) {
    return /(^|[\/_.-])(init|seg(ment)?|chunk|frag(ment)?)([-_\d][^\/]*)?\.(mp4|m4v|m4a|aac|webm)$/i.test(url.pathname);
  }

  function titulo() {
    const m = navigator.mediaSession && navigator.mediaSession.metadata;
    return (m && m.title) || document.title || '';
  }

  // ---------- Avisar o app ----------
  function avisa(u, tipo, extra) {
    const url = endereco(u);
    if (!url || !tipo) return;
    const antes = vistos.get(url.href);
    if (!antes && vistos.size >= LIMITE) return;
    const m = Object.assign({ evento: 'midia', titulo: '' }, antes, { url: url.href, pagina: location.href });
    // Quem achou primeiro define o tipo; uma lista confirmada pelo conteúdo vale mais
    if (!antes || (extra && extra.confirmado)) m.tipo = tipo;
    if (!m.titulo) m.titulo = titulo();
    for (const c of ['largura', 'altura', 'duracao']) if (extra && extra[c] > 0 && isFinite(extra[c])) m[c] = extra[c];
    for (const c of ['principal', 'protegida', 'cifrada', 'aoVivo']) if (extra && extra[c]) m[c] = true;
    if (antes && JSON.stringify(antes) === JSON.stringify(m)) return;
    vistos.set(url.href, m);
    try { envia(m); } catch (e) {}
  }

  const sinais = new Set();
  function sinaliza(evento) {
    if (sinais.has(evento)) return;
    sinais.add(evento);
    try { envia({ evento: evento }); } catch (e) {}
  }

  // ---------- Vídeos e áudios da página ----------
  function olhaElemento(el) {
    if (!(el instanceof HTMLMediaElement)) return;
    const padrao = el instanceof HTMLAudioElement ? 'audio' : 'video';
    const extra = { duracao: el.duration, largura: el.videoWidth, altura: el.videoHeight };
    const atual = el.currentSrc || el.src || '';
    if (atual.startsWith('blob:') || (!atual && el.srcObject)) sinaliza('blob');
    for (const u of new Set([atual, el.src])) {
      const url = u && endereco(u);
      if (url) avisa(url, tipoPeloNome(url) || padrao, extra);
    }
    for (const s of el.querySelectorAll('source')) {
      const url = s.src && endereco(s.src);
      if (url) avisa(url, listaPeloMime(s.type) || tipoPeloNome(url) || padrao, url.href === atual ? extra : null);
    }
  }

  function varre() { document.querySelectorAll('video, audio').forEach(olhaElemento); }

  // Eventos de mídia não sobem, mas passam pelo documento na fase de captura
  for (const e of ['loadstart', 'loadedmetadata', 'durationchange', 'play', 'resize']) {
    document.addEventListener(e, (ev) => olhaElemento(ev.target), true);
  }
  document.addEventListener('encrypted', () => sinaliza('drm'), true);

  // Pega também players fora da página (new Audio) ou escondidos em componentes
  const tocar = HTMLMediaElement.prototype.play;
  HTMLMediaElement.prototype.play = function () {
    try { olhaElemento(this); } catch (e) {}
    return tocar.apply(this, arguments);
  };

  let marcado = 0;
  new MutationObserver((mudancas) => {
    if (marcado || !mudancas.some((m) => m.addedNodes.length || m.type === 'attributes')) return;
    marcado = setTimeout(() => { marcado = 0; varre(); }, 400);
  }).observe(document, { childList: true, subtree: true, attributes: true, attributeFilter: ['src'] });

  // ---------- O que a página carrega ----------
  function olhaCarregado(u) {
    const url = endereco(u);
    const tipo = url && tipoPeloNome(url);
    if (tipo && !ehPedaco(url)) avisa(url, tipo);
  }

  try {
    new PerformanceObserver((l) => l.getEntries().forEach((e) => olhaCarregado(e.name)))
      .observe({ type: 'resource', buffered: true });
  } catch (e) {}

  // Lê uma lista para saber se tem várias qualidades, proteção ou se é ao vivo
  function leLista(u, texto) {
    const t = String(texto || '').slice(0, 2000000);
    if (/^\uFEFF?\s*#EXTM3U/.test(t)) {
      const principal = /#EXT-X-STREAM-INF/.test(t);
      const chaves = t.match(/#EXT-X-(SESSION-)?KEY:[^\n]*/g) || [];
      avisa(u, 'hls', {
        confirmado: true,
        principal: principal,
        protegida: chaves.some((c) => /SAMPLE-AES|streamingkeydelivery|widevine|playready|edef8ba9|9a04f079/i.test(c)),
        cifrada: chaves.some((c) => /METHOD=AES-128/i.test(c)),
        aoVivo: !principal && /#EXTINF/.test(t) && !/#EXT-X-ENDLIST/.test(t),
      });
    } else if (/<MPD[\s>]/.test(t.slice(0, 3000))) {
      avisa(u, 'dash', {
        confirmado: true,
        principal: true,
        protegida: /<([a-z0-9]+:)?ContentProtection/i.test(t),
        aoVivo: /<MPD[^>]*type=["']dynamic/.test(t),
      });
    }
  }

  function pareceLista(u, mime) {
    const url = endereco(u);
    if (!url) return false;
    const nome = tipoPeloNome(url);
    return nome === 'hls' || nome === 'dash' || !!listaPeloMime(mime);
  }

  const buscar = window.fetch;
  if (buscar) {
    window.fetch = function (pedido) {
      const promessa = buscar.apply(this === undefined ? window : this, arguments);
      promessa.then((r) => {
        const u = r.url || (pedido && pedido.url) || pedido;
        // A cópia precisa ser feita já, antes de o site ler a resposta
        if (r.ok && pareceLista(u, r.headers.get('content-type'))) {
          r.clone().text().then((t) => leLista(u, t)).catch(() => {});
        }
      }).catch(() => {});
      return promessa;
    };
  }

  const mandar = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.send = function () {
    this.addEventListener('load', () => {
      try {
        if (!pareceLista(this.responseURL, this.getResponseHeader('content-type'))) return;
        let t = '';
        if (this.responseType === '' || this.responseType === 'text') t = this.responseText;
        else if (this.responseType === 'arraybuffer') t = new TextDecoder().decode(this.response);
        else if (this.responseType === 'document') t = new XMLSerializer().serializeToString(this.response);
        leLista(this.responseURL, t);
      } catch (e) {}
    }, { once: true });
    return mandar.apply(this, arguments);
  };

  // ---------- Tocar e segurar ----------
  // O menu do iPhone só conhece links. Aqui olhamos tudo o que está embaixo do dedo,
  // mesmo com uma camada do site por cima do vídeo.
  let inicio = null, espera = 0, segurou = false;

  function semMenuDoSistema() {
    const raiz = document.documentElement;
    if (raiz) raiz.style.setProperty('-webkit-touch-callout', 'none', 'important');
  }

  function sobODedo(x, y) {
    const pilha = [];
    (function desce(raiz) {
      for (const e of raiz.elementsFromPoint(x, y)) {
        if (pilha.includes(e)) continue;
        pilha.push(e);
        if (e.shadowRoot) desce(e.shadowRoot);
      }
    })(document);
    return pilha;
  }

  // A maior versão da foto, quando o site oferece várias
  function melhorImagem(img) {
    let melhor = img.currentSrc || img.src, nota = 0;
    for (const m of (img.srcset || '').matchAll(/(\S+)\s+(\d+(?:\.\d+)?)[wx]/g)) {
      if (+m[2] > nota) { nota = +m[2]; melhor = m[1].replace(/^,/, ''); }
    }
    return melhor;
  }

  function imagemDe(pilha, video) {
    const img = pilha.find((e) => e instanceof HTMLImageElement && (e.currentSrc || e.src));
    if (img) return melhorImagem(img);
    if (video) return video.poster || '';
    for (const e of pilha) {
      if (e === document.body || e === document.documentElement) continue;
      const m = /url\(["']?(https?:[^"')]+)/.exec(getComputedStyle(e).backgroundImage || '');
      if (m) return m[1];
    }
    return '';
  }

  function segura() {
    espera = 0;
    if (!inicio) return;
    const pilha = sobODedo(inicio.x, inicio.y);
    const video = pilha.find((e) => e instanceof HTMLMediaElement);
    const ancora = pilha.map((e) => e.closest('a[href]')).find(Boolean);
    const texto = (u) => { const url = u && endereco(u); return url ? url.href : ''; };
    const m = {
      evento: 'toque',
      temVideo: !!video,
      video: video ? texto(video.currentSrc || video.src) : '',
      imagem: texto(imagemDe(pilha, video)),
      link: ancora ? texto(ancora.href) : '',
      texto: ancora ? (ancora.innerText || ancora.title || '').trim().slice(0, 200) : '',
      pagina: location.href,
    };
    if (!m.temVideo && !m.imagem && !m.link) return; // texto comum: deixa selecionar
    if (video) olhaElemento(video);
    segurou = true;
    const s = window.getSelection && window.getSelection();
    if (s) s.removeAllRanges();
    try { envia(m); } catch (e) {}
  }

  function desiste() { clearTimeout(espera); espera = 0; }

  document.addEventListener('touchstart', (e) => {
    desiste();
    segurou = false;
    if (e.touches.length !== 1) return;
    semMenuDoSistema();
    inicio = { x: e.touches[0].clientX, y: e.touches[0].clientY };
    espera = setTimeout(segura, 420);
  }, { capture: true, passive: true });
  document.addEventListener('touchmove', (e) => {
    const t = e.touches[0];
    if (espera && inicio && t && Math.hypot(t.clientX - inicio.x, t.clientY - inicio.y) > 10) desiste();
  }, { capture: true, passive: true });
  document.addEventListener('touchcancel', desiste, true);
  // Depois de segurar, soltar o dedo não pode abrir o link nem dar play
  function engole(e) {
    desiste();
    if (!segurou) return;
    e.preventDefault();
    e.stopImmediatePropagation();
  }
  document.addEventListener('touchend', engole, { capture: true, passive: false });
  document.addEventListener('click', engole, true);
  document.addEventListener('selectstart', (e) => { if (segurou) e.preventDefault(); }, true);
  semMenuDoSistema();

  // Voltou pela seta: a página acorda da memória e o app já tinha esquecido a lista
  window.addEventListener('pageshow', (e) => {
    if (!e.persisted) return;
    vistos.forEach((m) => { try { envia(m); } catch (x) {} });
    sinais.forEach((s) => { try { envia({ evento: s }); } catch (x) {} });
  });
  document.addEventListener('DOMContentLoaded', () => { semMenuDoSistema(); varre(); });
  window.addEventListener('load', varre);
})();
