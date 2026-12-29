// Script que o Garimpo põe em cada página (e em cada quadro dentro dela) antes de tudo.
// Ele observa o que a página carrega e avisa o app quando vê vídeo ou áudio.
// Não baixa nada e não muda o comportamento do site.
(function () {
  'use strict';
  const canal = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.garimpo;
  if (!canal || window.__garimpo) return;
  Object.defineProperty(window, '__garimpo', { value: true });

  // No iPhone há dois jeitos de tocar: a página montar o vídeo pedaço por pedaço (ManagedMediaSource, sem link nenhum)
  // ou entregar o link ao próprio iPhone. Sem o primeiro, como era até o iOS 17.0, o site usa o segundo e o link de verdade aparece.
  // Se algum site precisar mesmo dele, "Site para computador" traz de volta.
  if (/iPhone|iPod/.test(navigator.userAgent)) {
    for (const n of ['ManagedMediaSource', 'ManagedSourceBuffer', 'ManagedSourceBufferList', 'MediaSource', 'WebKitMediaSource']) {
      try { delete window[n]; } catch (e) {}
    }
  }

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
      // "_HLS_msn=362&_HLS_part=2" pede só um pedacinho da live; o link que vale é sem isso.
      // Mexe só neles: o resto pode estar assinado e tem de ficar letra por letra.
      if (url.search.includes('_HLS_')) url.search = url.search.slice(1).split('&').filter((p) => !/^_HLS_(msn|part|skip)=/.test(p)).join('&');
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

  // Vídeo que o site toca só enquanto o de verdade não chega ("carregando", tela preta…)
  function ehEspera(url) {
    return /(^|[_.-])(pre-?load(er|ing)?|load(er|ing)|placeholder|spinner|blank|empty|dummy|silence|silent)([_.-]?\d*)\.(mp4|m4v|mov|webm|mp3|m4a|wav)$/i.test(url.pathname.split('/').pop());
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
    if (ehEspera(url)) m.espera = true;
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

  // Live que chega por uma conexão contínua (WebSocket), aos pedaços: não existe um link para copiar.
  // Só vale se passar muita coisa e a página tiver um vídeo.
  try {
    window.WebSocket = new Proxy(window.WebSocket, {
      construct(F, a, novo) {
        const s = Reflect.construct(F, a, novo === window.WebSocket ? F : novo);
        let soma = 0;
        const conta = (e) => {
          soma += (e.data && (e.data.byteLength || e.data.size)) || 0;
          if (soma < 500000) return;
          s.removeEventListener('message', conta);
          if (document.querySelector('video')) sinaliza('direta');
        };
        s.addEventListener('message', conta);
        return s;
      },
    });
  } catch (e) {}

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
  let inicio = null, espera = 0, segurou = false, mira = false, andou = false;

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

  const FOTO = /\.(jpe?g|png|gif|webp|avif|heic|bmp|svg)$/i;
  const web = (u) => { const url = u && !/^(data|blob):/i.test(u) && endereco(u); return url ? url.href : ''; };

  function doConjunto(t) {
    let melhor = '', nota = 0;
    for (const m of (t || '').matchAll(/(\S+)\s+(\d+(?:\.\d+)?)[wx]/g)) {
      if (+m[2] > nota) { nota = +m[2]; melhor = m[1].replace(/^,/, ''); }
    }
    return melhor;
  }

  // A maior versão da foto, quando o site oferece várias
  function melhorImagem(img) { return doConjunto(img.srcset) || img.currentSrc || img.src; }

  // Todos os endereços onde pode haver uma versão maior; o app mede e fica com a melhor
  function versoes(img) {
    const l = [melhorImagem(img)];
    if (img.closest('picture')) for (const f of img.closest('picture').querySelectorAll('source')) l.push(doConjunto(f.srcset));
    for (const a of img.attributes) {
      if (!/^data-/.test(a.name) || !a.value || a.value.length > 8000) continue;
      if (/srcset/.test(a.name)) l.push(doConjunto(a.value));
      else if ((/^(https?:|\/|\.)/.test(a.value) || FOTO.test(a.value.split(/[?#]/)[0])) && /src|orig|full|large|zoom|hi-?res|image|img|url|big/.test(a.name)) l.push(a.value);
    }
    const link = img.closest('a[href]');
    if (link && FOTO.test(link.pathname || '')) l.push(link.href);
    l.push(img.currentSrc, img.src);
    return [...new Set(l.map(web).filter(Boolean))].slice(0, 10);
  }

  // Foto que não tem endereço (blob:, data:, canvas, desenho): vai o próprio conteúdo
  async function conteudo(pilha, img) {
    try {
      if (img && /^data:image\//i.test(img.currentSrc || img.src)) return img.currentSrc || img.src;
      if (img && /^blob:/i.test(img.currentSrc || img.src)) {
        const b = await (await fetch(img.currentSrc || img.src)).blob();
        if (b.size > 40000000 || !/^image\//.test(b.type)) return '';
        return await new Promise((f) => { const l = new FileReader(); l.onload = () => f(l.result); l.onerror = () => f(''); l.readAsDataURL(b); });
      }
      if (img) return '';
      const tela = pilha.find((e) => e instanceof HTMLCanvasElement && e.width > 1);
      if (tela) return tela.toDataURL('image/png');
      const svg = pilha.map((e) => e.closest('svg')).find(Boolean);
      if (svg) {
        const c = svg.cloneNode(true), q = svg.getBoundingClientRect();
        c.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
        if (!c.getAttribute('width')) { c.setAttribute('width', q.width); c.setAttribute('height', q.height); }
        const t = new XMLSerializer().serializeToString(c);
        return t.length < 5000000 ? 'data:image/svg+xml;base64,' + btoa(unescape(encodeURIComponent(t))) : '';
      }
    } catch (e) {}
    return '';
  }

  function fundoDe(e) {
    if (e === document.body || e === document.documentElement) return '';
    for (const parte of [null, '::before', '::after']) {
      const m = /url\(["']?((?:https?|data|blob):[^"')]+)/.exec(getComputedStyle(e, parte).backgroundImage || '');
      if (m) return m[1];
    }
    return '';
  }

  async function segura() {
    espera = 0;
    if (!inicio) return;
    const ponto = inicio;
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
      imagem: '',
      imagens: [],
      dados: '',
      mira: mira,
      link: ancora ? texto(ancora.href) : '',
      texto: ancora ? (ancora.innerText || ancora.title || '').trim().slice(0, 200) : '',
      pagina: location.href,
    };
    const img = pilha.find((e) => e instanceof HTMLImageElement && (e.currentSrc || e.src))
      // Foto embaixo de uma camada do site, às vezes com o toque desligado
      || [...document.images].find((e) => {
        const q = e.getBoundingClientRect();
        return !video && q.width > 60 && q.height > 60 && ponto.x >= q.left && ponto.x <= q.right && ponto.y >= q.top && ponto.y <= q.bottom && (e.currentSrc || e.src) && getComputedStyle(e).visibility !== 'hidden';
      });
    const fundo = img || video ? '' : pilha.map(fundoDe).find(Boolean) || '';
    if (img) m.imagens = versoes(img);
    else if (video) m.imagens = [web(video.poster)].filter(Boolean);
    else if (fundo) m.imagens = [web(fundo)].filter(Boolean);
    m.imagem = m.imagens[0] || '';
    const desenho = pilha.some((e) => e instanceof HTMLCanvasElement || (mira && e.closest('svg')));
    const semEndereco = !m.imagem && (img || desenho || /^data:/i.test(fundo));
    if (!m.temVideo && !m.imagem && !m.link && !semEndereco && !mira) return; // texto comum: deixa selecionar
    const alvo = img || video || pilha.find((e) => fundo && fundoDe(e)) || pilha[0];
    if (alvo && window === window.top) {
      const q = alvo.getBoundingClientRect();
      m.quadro = [q.left, q.top, q.width, q.height];
    }
    if (mira && alvo) pisca(alvo);
    if (video) olhaElemento(video);
    segurou = true;
    travaTexto(true);
    const s = window.getSelection && window.getSelection();
    if (s) s.removeAllRanges();
    if (semEndereco) m.dados = /^data:/i.test(fundo) ? fundo : await Promise.race([conteudo(pilha, img), new Promise((f) => setTimeout(f, 3000, ''))]);
    try { envia(m); } catch (e) {}
  }

  // Mostra rapidinho o que foi capturado
  function pisca(e) {
    try { e.animate([{ outline: '4px solid #F2C14E', outlineOffset: '-4px' }, { outline: '4px solid transparent', outlineOffset: '-4px' }], { duration: 900 }); } catch (x) {}
  }

  // Enquanto o menu do Garimpo abre, o iPhone não pode marcar o texto que estiver por perto
  let solta = null;
  function travaTexto(sim) {
    const st = document.documentElement && document.documentElement.style;
    if (!st) return;
    if (sim && !solta) {
      const v = st.getPropertyValue('-webkit-user-select'), p = st.getPropertyPriority('-webkit-user-select');
      st.setProperty('-webkit-user-select', 'none', 'important');
      solta = () => { solta = null; if (v) st.setProperty('-webkit-user-select', v, p); else st.removeProperty('-webkit-user-select'); };
    } else if (!sim && solta) setTimeout(() => { if (solta) solta(); }, 500);
  }

  function desiste() { clearTimeout(espera); espera = 0; }

  // Na janela e não no documento: assim passamos na frente do site, mesmo quando ele segura os toques
  window.addEventListener('touchstart', (e) => {
    desiste();
    segurou = false;
    andou = false;
    inicio = null;
    if (e.touches.length !== 1) return;
    semMenuDoSistema();
    inicio = { x: e.touches[0].clientX, y: e.touches[0].clientY };
    if (mira) e.stopImmediatePropagation(); else espera = setTimeout(segura, 420);
  }, { capture: true, passive: true });
  window.addEventListener('touchmove', (e) => {
    const t = e.touches[0];
    if (inicio && t && Math.hypot(t.clientX - inicio.x, t.clientY - inicio.y) > 10) { andou = true; desiste(); }
  }, { capture: true, passive: true });
  window.addEventListener('touchcancel', () => { andou = true; desiste(); travaTexto(false); }, true);
  // Depois de segurar, soltar o dedo não pode abrir o link nem dar play. Na mira, nenhum toque chega ao site.
  function engole(e) {
    desiste();
    if (mira && e.type === 'touchend' && inicio && !andou && !segurou) segura();
    if (e.type === 'touchend') travaTexto(false);
    if (!segurou && !mira) return;
    if (e.cancelable) e.preventDefault();
    e.stopImmediatePropagation();
  }
  window.addEventListener('touchend', engole, { capture: true, passive: false });
  window.addEventListener('click', engole, true);
  for (const t of ['pointerdown', 'pointerup', 'mousedown', 'mouseup', 'dblclick', 'contextmenu']) {
    window.addEventListener(t, (e) => { if (mira) { e.stopImmediatePropagation(); if (t !== 'pointerdown' && e.cancelable) e.preventDefault(); } }, true);
  }
  window.addEventListener('selectstart', (e) => { if (segurou || mira) e.preventDefault(); }, true);

  // ---------- Ordens do app ----------
  // Chegam na página principal e seguem para os quadros de dentro, inclusive de outros sites
  function ordem(o) {
    if (o === 'mira1' || o === 'mira0') mira = o === 'mira1';
    else if (o === 'fotos') mandaFotos();
    else if (o === 'grava1') gravaDaPagina();
    else if (o === 'grava0') paraGravacao();
    else if (/^fica:\w+$/.test(o)) { if (gravacao && gravacao.id !== o.slice(5)) paraGravacao(); }
    else return;
    for (let i = 0; i < window.frames.length; i++) { try { window.frames[i].postMessage({ garimpo: o }, '*'); } catch (e) {} }
  }
  // Quadro que nasceu com a mira já ligada também precisa saber
  document.addEventListener('load', (e) => { if (mira && e.target instanceof HTMLIFrameElement) { try { e.target.contentWindow.postMessage({ garimpo: 'mira1' }, '*'); } catch (x) {} } }, true);
  document.addEventListener('garimpo:ordem', (e) => ordem(String(e.detail)));
  window.addEventListener('message', (e) => {
    if (!e.data || typeof e.data !== 'object' || typeof e.data.garimpo !== 'string' || e.source !== window.parent) return;
    e.stopImmediatePropagation();
    ordem(e.data.garimpo);
  }, true);

  // ---------- Gravar o que está tocando ----------
  // Para a live que chega sem link nenhum: grava a imagem e o som do próprio vídeo da página.
  // Vídeo com DRM fica de fora: o iPhone não entrega a imagem dele, e o Garimpo nem tenta.
  let gravacao = null;
  async function gravaDaPagina() {
    if (gravacao) return;
    const g = (gravacao = { id: 'g' + Math.random().toString(36).slice(2), fila: Promise.resolve(), limpa: [] });
    const diz = (estado, mais) => { try { envia(Object.assign({ evento: 'gravacao', id: g.id, estado: estado }, mais)); } catch (e) {} };
    const solta = () => { g.limpa.forEach((f) => { try { f(); } catch (e) {} }); if (gravacao === g) gravacao = null; };
    const area = (v) => v.offsetWidth * v.offsetHeight;
    const v = [...document.querySelectorAll('video')].filter((x) => area(x) > 10000 && !x.paused && x.readyState > 1).sort((a, b) => area(b) - area(a))[0];
    if (!v) { gravacao = null; return; }
    try {
      if (v.mediaKeys || v.webkitKeys || sinais.has('drm')) throw 'drm';
      if (!window.MediaRecorder) throw 'sem-gravador';
      const s = (window.MediaStream && v.srcObject instanceof MediaStream) ? new MediaStream(v.srcObject.getTracks()) : await imagemESom(v, g);
      const tipo = ['video/mp4', 'video/webm'].find((t) => MediaRecorder.isTypeSupported(t)) || '';
      const r = (g.r = new MediaRecorder(s, Object.assign({ videoBitsPerSecond: 5000000 }, tipo ? { mimeType: tipo } : {})));
      r.ondataavailable = (e) => {
        if (!e.data || !e.data.size) return;
        // Um depois do outro: fora de ordem o arquivo estraga
        g.fila = g.fila.then(() => new Promise((f) => {
          const l = new FileReader();
          l.onload = () => { diz('dados', { dados: String(l.result).split(',')[1] || '' }); f(); };
          l.onerror = () => f();
          l.readAsDataURL(e.data);
        }));
      };
      r.onstop = () => { g.fila.then(() => diz('fim')); solta(); };
      r.onerror = () => { try { r.stop(); } catch (e) {} };
      diz('comecou', { som: s.getAudioTracks().length > 0, tipo: r.mimeType || tipo });
      r.start(1000);
    } catch (e) {
      solta();
      diz('erro', { motivo: e === 'drm' ? 'drm' : e === 'sem-gravador' ? 'sem-gravador' : e && e.name === 'SecurityError' ? 'outro-site' : 'falhou' });
    }
  }
  function paraGravacao() {
    const r = gravacao && gravacao.r;
    if (r && r.state !== 'inactive') r.stop();
  }

  // Vídeo montado pela página: redesenha cada quadro e grava o desenho
  async function imagemESom(v, g) {
    const c = document.createElement('canvas'), x = c.getContext('2d');
    c.width = v.videoWidth; c.height = v.videoHeight;
    x.drawImage(v, 0, 0);
    x.getImageData(0, 0, 1, 1); // vídeo de outro site sem permissão: falha aqui, antes de começar
    const t = setInterval(() => { if (v.readyState > 1) x.drawImage(v, 0, 0, c.width, c.height); }, 1000 / 30);
    g.limpa.push(() => clearInterval(t));
    const s = c.captureStream(30);
    // O som só entra se o iPhone deixar ligar o áudio agora; do contrário a página ficaria muda
    try {
      const a = v.__garimpoSom || new (window.AudioContext || window.webkitAudioContext)();
      if (a.state !== 'running') await Promise.race([a.resume(), new Promise((f) => setTimeout(f, 600))]);
      if (a.state === 'running') {
        if (!v.__garimpoSom) {
          a.saidaDoGarimpo = a.createMediaElementSource(v);
          a.saidaDoGarimpo.connect(a.destination);
          Object.defineProperty(v, '__garimpoSom', { value: a });
        }
        const d = a.createMediaStreamDestination();
        a.saidaDoGarimpo.connect(d);
        g.limpa.push(() => a.saidaDoGarimpo.disconnect(d));
        d.stream.getAudioTracks().forEach((f) => s.addTrack(f));
      } else a.close();
    } catch (e) {}
    return s;
  }

  // Todas as fotos da página: imagens, fundos, capas e links que levam a uma foto
  function mandaFotos() {
    const lista = [], ja = new Set();
    const poe = (urls, l, a) => {
      urls = urls.filter(Boolean);
      if (!urls.length || ja.has(urls[0]) || lista.length >= 600) return;
      urls.forEach((u) => ja.add(u));
      lista.push({ urls: urls, largura: Math.round(l || 0), altura: Math.round(a || 0) });
    };
    (function anda(raiz) {
      for (const e of raiz.querySelectorAll('*')) {
        if (e.shadowRoot) anda(e.shadowRoot);
        if (e instanceof HTMLImageElement) {
          // Pontinhos de rastreio e ícones ficam de fora
          if (e.complete && e.naturalWidth && (e.naturalWidth < 60 || e.naturalHeight < 60)) continue;
          poe(versoes(e), e.naturalWidth, e.naturalHeight);
        } else if (e instanceof HTMLVideoElement) poe([web(e.poster)], e.videoWidth, e.videoHeight);
        else if (e instanceof HTMLAnchorElement && FOTO.test(e.pathname || '')) poe([web(e.href)]);
        else if (e instanceof HTMLElement && e.offsetWidth >= 60 && e.offsetHeight >= 60) poe([web(fundoDe(e))], 0, 0);
      }
    })(document);
    const capa = document.querySelector('meta[property="og:image"]');
    if (capa) poe([web(capa.content)]);
    try { envia({ evento: 'fotos', pagina: location.href, fotos: lista }); } catch (e) {}
  }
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
