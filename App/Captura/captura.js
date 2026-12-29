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
    if (extra && extra.filhas && extra.filhas.length) m.filhas = extra.filhas;
    if (extra && extra.capa) m.capa = extra.capa;
    // Pedida pelo código do site, e não por um player: pode ser só um pedaço
    if (extra && extra.buscada && !antes) m.buscada = true; else if (extra && extra.tocando) delete m.buscada;
    for (const c of ['largura', 'altura', 'duracao']) if (extra && extra[c] > 0 && isFinite(extra[c])) m[c] = extra[c];
    if (extra && extra.suposta && !antes) m.suposta = true; else if (extra && !extra.suposta) delete m.suposta;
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
    const capa = el.poster && endereco(el.poster);
    const extra = { duracao: el.duration, largura: el.videoWidth, altura: el.videoHeight, tocando: true, aoVivo: el.duration === Infinity, capa: capa ? capa.href : '' };
    const atual = el.currentSrc || el.src || '';
    if (montado(el)) sinaliza('blob');
    // Chamada de vídeo e lives de baixíssimo atraso: o vídeo chega direto, sem endereço nenhum
    if (window.MediaStream && el.srcObject instanceof MediaStream) sinaliza('direta');
    for (const u of new Set([atual, el.src])) {
      const url = u && endereco(u);
      // Vídeo sem fim num endereço comum: no iPhone, só pode ser transmissão em HLS
      const vivo = padrao === 'video' && extra.aoVivo && !montado(el);
      if (url) avisa(url, vivo ? 'hls' : tipoPeloNome(url) || padrao, vivo ? Object.assign({ confirmado: true }, extra) : extra);
    }
    for (const s of el.querySelectorAll('source')) {
      const url = s.src && endereco(s.src);
      if (url) avisa(url, listaPeloMime(s.type) || tipoPeloNome(url) || padrao, url.href === atual ? extra : null);
    }
  }

  // O vídeo vem de dentro da página (MediaSource), não de um endereço
  function montado(el) { return !!el.srcObject || (el.currentSrc || el.src || '').startsWith('blob:'); }

  function varre() { document.querySelectorAll('video, audio').forEach(olhaElemento); }

  // Eventos de mídia não sobem, mas passam pelo documento na fase de captura
  for (const e of ['loadstart', 'loadedmetadata', 'durationchange', 'play', 'resize']) {
    document.addEventListener(e, (ev) => olhaElemento(ev.target), true);
  }
  document.addEventListener('encrypted', () => sinaliza('drm'), true);

  // Pega também players fora da página (new Audio) ou escondidos em componentes
  // Proxy: para o site a função continua com a cara da original
  HTMLMediaElement.prototype.play = new Proxy(HTMLMediaElement.prototype.play, {
    apply(f, el, a) { try { olhaElemento(el); } catch (e) {} return Reflect.apply(f, el, a); },
  });

  let marcado = 0;
  new MutationObserver((mudancas) => {
    if (marcado || !mudancas.some((m) => m.addedNodes.length || m.type === 'attributes')) return;
    marcado = setTimeout(() => { marcado = 0; varre(); }, 400);
  }).observe(document, { childList: true, subtree: true, attributes: true, attributeFilter: ['src'] });

  // ---------- O que a página carrega ----------
  let ultimaLista = '';
  function olhaCarregado(e) {
    const url = endereco(e.name);
    const tipo = url && tipoPeloNome(url);
    if (!tipo || ehPedaco(url)) return;
    if (/\.(m3u8|mpd)$/i.test(url.pathname)) ultimaLista = url.href;
    avisa(url, tipo, { buscada: (tipo === 'video' || tipo === 'audio') && /^(fetch|xmlhttprequest)$/.test(e.initiatorType) });
  }

  try {
    new PerformanceObserver((l) => l.getEntries().forEach(olhaCarregado))
      .observe({ type: 'resource', buffered: true });
  } catch (e) {}

  // Lê uma lista para saber se tem várias qualidades, proteção ou se é ao vivo.
  // `u` é o endereço que o player pediu (o link de verdade); `final`, para onde o servidor levou.
  function leLista(u, final, texto) {
    const t = String(texto || '').slice(0, 2000000);
    const base = endereco(final || u), dono = endereco(u) || base;
    if (!base) return;
    if (/^\uFEFF?\s*#EXTM3U/.test(t)) {
      const principal = /#EXT-X-STREAM-INF/.test(t);
      // Lista de canais (IPTV) também começa assim, mas não é um vídeo
      if (!principal && !/#EXT-X-(TARGETDURATION|MEDIA-SEQUENCE)/.test(t) && !/#EXTINF:\s*[\d.]*[1-9]/.test(t)) return;
      const chaves = t.match(/#EXT-X-(SESSION-)?KEY:[^\n]*/g) || [];
      const filhas = [];
      const filha = (x) => { try { const f = new URL(x.trim(), base); f.hash = ''; filhas.push(f.href); } catch (e) {} };
      if (principal) {
        for (const m of t.matchAll(/#EXT-X-STREAM-INF:[^\n]*\n(?:\s*#[^\n]*\n|\s*\n)*([^#\s][^\n]*)/g)) filha(m[1]);
        for (const m of t.matchAll(/#EXT-X-MEDIA:[^\n]*URI="([^"]+)"/g)) filha(m[1]);
      }
      const acaba = /#EXT-X-ENDLIST/.test(t);
      let soma = 0;
      if (acaba) for (const m of t.matchAll(/#EXTINF:\s*([\d.]+)/g)) soma += +m[1] || 0;
      ultimaLista = dono.href;
      avisa(dono, 'hls', {
        confirmado: true,
        principal: principal,
        filhas: filhas.slice(0, 60),
        duracao: soma,
        protegida: chaves.some((c) => /SAMPLE-AES|streamingkeydelivery|widevine|playready|edef8ba9|9a04f079/i.test(c)),
        cifrada: chaves.some((c) => /METHOD=AES-128/i.test(c)),
        aoVivo: !principal && /#EXTINF/.test(t) && !acaba,
      });
    } else if (/<MPD[\s>]/.test(t.slice(0, 3000))) {
      ultimaLista = dono.href;
      avisa(dono, 'dash', {
        confirmado: true,
        principal: true,
        protegida: /<([a-z0-9]+:)?ContentProtection/i.test(t),
        aoVivo: /<MPD[^>]*type=["']dynamic/.test(t),
      });
    }
  }

  // Olha as respostas que o site lê, sem gastar outra conexão. Reconhece a lista pelo começo do texto,
  // porque muitos sites escondem o ".m3u8" do endereço. Roda também dentro dos workers: não pode usar nada de fora.
  function vigiaRede(raiz, achou) {
    const pedidos = new WeakMap();
    const olha = (u, final, corpo) => {
      try {
        let t = corpo;
        if (corpo instanceof ArrayBuffer || ArrayBuffer.isView(corpo)) {
          if (corpo.byteLength < 7 || corpo.byteLength > 5000000) return;
          const b = corpo instanceof ArrayBuffer ? new Uint8Array(corpo) : new Uint8Array(corpo.buffer, corpo.byteOffset, corpo.byteLength);
          const c = b[0] === 0xEF ? b[3] : b[0];
          if (c !== 35 && c !== 60) return; // "#" ou "<"
          t = new TextDecoder().decode(b);
        }
        if (typeof t !== 'string' || t.length > 5000000 || !/^\uFEFF?\s*(#EXTM3U|<\?xml|<MPD)/.test(t.slice(0, 200))) return;
        achou(String(u || final), String(final || u), t);
      } catch (e) {}
    };
    const troca = (dono, nome, apply) => {
      if (dono && typeof dono[nome] === 'function') dono[nome] = new Proxy(dono[nome], { apply });
    };
    const R = raiz.Response && raiz.Response.prototype;
    const copiar = R && R.clone, ler = R && R.text;
    troca(raiz, 'fetch', (f, eu, a) => {
      const p = Reflect.apply(f, eu, a);
      p.then((r) => {
        const u = new URL((a[0] && a[0].url) || a[0], raiz.document ? raiz.document.baseURI : raiz.location.href).href;
        pedidos.set(r, u);
        // Com cara de lista: copia já, porque o site pode ler aos poucos e não passar por text()
        if (r.ok && (/\.(m3u8|mpd)([?#]|$)/i.test(u) || /mpegurl|dash\+xml/i.test(r.headers.get('content-type') || ''))) {
          ler.call(copiar.call(r)).then((t) => olha(u, r.url, t)).catch(() => {});
        }
      }).catch(() => {});
      return p;
    });
    troca(R, 'clone', (f, eu, a) => { const c = Reflect.apply(f, eu, a); if (pedidos.has(eu)) pedidos.set(c, pedidos.get(eu)); return c; });
    for (const nome of ['text', 'arrayBuffer']) {
      troca(R, nome, (f, eu, a) => {
        const p = Reflect.apply(f, eu, a);
        p.then((c) => olha(pedidos.get(eu), eu.url, c)).catch(() => {});
        return p;
      });
    }
    const X = raiz.XMLHttpRequest && raiz.XMLHttpRequest.prototype;
    troca(X, 'open', (f, eu, a) => {
      try { pedidos.set(eu, new URL(a[1], raiz.document ? raiz.document.baseURI : raiz.location.href).href); } catch (e) {}
      return Reflect.apply(f, eu, a);
    });
    troca(X, 'send', (f, eu, a) => {
      try {
        eu.addEventListener('load', () => {
          try {
            const c = eu.responseType === 'document' ? new XMLSerializer().serializeToString(eu.response) : eu.responseType === '' || eu.responseType === 'text' ? eu.responseText : eu.response;
            olha(pedidos.get(eu), eu.responseURL, c);
          } catch (e) {}
        }, { once: true });
      } catch (e) {}
      return Reflect.apply(f, eu, a);
    });
  }
  vigiaRede(window, leLista);

  // Alguns players buscam a lista num worker, que não enxerga este script.
  // Quando o worker nasce de um texto da própria página, o vigia entra junto.
  try {
    const canalDosWorkers = 'g' + Math.random().toString(36).slice(2);
    const textos = new Map();
    new BroadcastChannel(canalDosWorkers).onmessage = (e) => { if (Array.isArray(e.data)) leLista(e.data[0], e.data[1], e.data[2]); };
    const vigia = `try{const c=new BroadcastChannel(${JSON.stringify(canalDosWorkers)});(${vigiaRede})(self,(u,f,t)=>c.postMessage([u,f,t]))}catch(e){}\n`;
    URL.createObjectURL = new Proxy(URL.createObjectURL, {
      apply(f, eu, a) {
        const u = Reflect.apply(f, eu, a);
        if (a[0] instanceof Blob && a[0].size < 5000000 && /^$|javascript|ecmascript/i.test(a[0].type)) textos.set(u, a[0]);
        return u;
      },
    });
    URL.revokeObjectURL = new Proxy(URL.revokeObjectURL, { apply(f, eu, a) { textos.delete(String(a[0])); return Reflect.apply(f, eu, a); } });
    window.Worker = new Proxy(window.Worker, {
      construct(F, a, novo) {
        const b = textos.get(String(a[0]));
        if (b) a = [URL.createObjectURL(new Blob([vigia, b], { type: b.type || 'text/javascript' })), ...a.slice(1)];
        return Reflect.construct(F, a, novo === window.Worker ? F : novo);
      },
    });
  } catch (e) {}

  // Último recurso: o endereço escrito no código da página, antes mesmo do play
  function procuraNoCodigo() {
    for (const s of document.scripts) {
      if (s.src || s.textContent.length > 3000000) continue;
      const t = s.textContent.replace(/\\u002[fF]/g, '/').replace(/\\u0026/g, '&').replace(/\\\//g, '/');
      for (const m of [...t.matchAll(/https?:\/\/[^"'`\s<>\\]+?\.m3u8[^"'`\s<>\\]*/g)].slice(0, 10)) avisa(m[0], 'hls', { suposta: true });
    }
  }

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
    // Alguns sites deixam o vídeo "invisível" ao toque: aí vale o que está desenhado naquele ponto
    const video = pilha.find((e) => e instanceof HTMLMediaElement) || [...document.querySelectorAll('video')].find((v) => {
      const q = v.getBoundingClientRect();
      return q.width > 80 && inicio.x >= q.left && inicio.x <= q.right && inicio.y >= q.top && inicio.y <= q.bottom;
    });
    if (video && montado(video) && !ultimaLista) procuraNoCodigo();
    const ancora = pilha.map((e) => e.closest('a[href]')).find(Boolean);
    const texto = (u) => { const url = u && endereco(u); return url ? url.href : ''; };
    const m = {
      evento: 'toque',
      temVideo: !!video,
      video: video ? texto(video.currentSrc || video.src) : '',
      montado: !!video && montado(video),
      lista: video ? ultimaLista : '',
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
  window.addEventListener('load', () => { varre(); procuraNoCodigo(); });
})();
