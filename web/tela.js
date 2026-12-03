// Tela：运行在 App 内 youtube.com 页面里的规则。
// Swift 会在这个文件之前插入一行 `const TELA_CSS = "...";`，内容就是 estilo.css。
(() => {
  if (window.__tela) return;
  window.__tela = true;

  const INICIO = '/feed/subscriptions';
  let TESTE = ''; try { TESTE = localStorage.getItem('tela-teste') || ''; } catch (e) {}

  // ---------- 路径：首页改成订阅，Shorts 改成普通视频 ----------
  function destino(url) {
    let u;
    try { u = new URL(url, location.href); } catch (e) { return null; }
    if (!/(^|\.)youtube\.com$/.test(u.hostname)) return null;
    // YouTube 的首页本身就是「推荐」，所以这里不再重定向
    const m = u.pathname.match(/^\/shorts\/([\w-]{6,})/);
    if (m) return '/watch?v=' + m[1];
    if (u.pathname === '/feed/shorts') return INICIO;
    return null;
  }
  const agora = destino(location.href);
  if (agora) { location.replace(agora); return; }

  // 固定深色 + 剧院模式（播放器在上，下面两栏）
  document.cookie = 'wide=1; domain=.youtube.com; path=/; max-age=31536000; secure';
  // 主题：默认深色；原生工具栏的太阳/月亮按钮切换（Swift 会先插入 TELA_CLARO）
  const html = document.documentElement;
  let claro = typeof TELA_CLARO !== 'undefined' && TELA_CLARO === true;
  const aplicarTema = () => {
    if (claro) {
      if (html.hasAttribute('dark')) html.removeAttribute('dark');
      if (!html.hasAttribute('tela-claro')) html.setAttribute('tela-claro', '');
    } else {
      if (!html.hasAttribute('dark')) html.setAttribute('dark', '');
      if (html.hasAttribute('tela-claro')) html.removeAttribute('tela-claro');
    }
  };
  aplicarTema();
  new MutationObserver(aplicarTema).observe(html, { attributes: true, attributeFilter: ['dark', 'tela-claro'] });
  window.telaTema = (c) => { claro = !!c; aplicarTema(); };

  // 视频页的「接下来播放」栏：Swift 插入 TELA_SEM_REC，telaRecomendacoes(true/false) 即时切换
  let semRec = typeof TELA_SEM_REC !== 'undefined' && TELA_SEM_REC === true;
  const aplicarRec = () => { if (semRec) html.setAttribute('tela-sem-recomendacoes', ''); else html.removeAttribute('tela-sem-recomendacoes'); };
  aplicarRec();
  window.telaRecomendacoes = (mostrar) => { semRec = !mostrar; aplicarRec(); };

  // 样式
  function porEstilo() {
    if (TESTE.includes('semcss') || document.getElementById('tela-estilo')) return;
    const s = document.createElement('style');
    s.id = 'tela-estilo';
    let css = typeof TELA_CSS === 'string' ? TELA_CSS : '';
    const faixa = TESTE.match(/css(\d+)-(\d+)/);
    if (faixa) { // 调试：只套用第 a 到第 b 条规则
      const regras = []; let prof = 0, ini = 0;
      const limpo = css.replace(/\/\*[\s\S]*?\*\//g, '');
      for (let i = 0; i < limpo.length; i++) {
        if (limpo[i] === '{') prof++;
        else if (limpo[i] === '}') { prof--; if (prof === 0) { regras.push(limpo.slice(ini, i + 1)); ini = i + 1; } }
      }
      window.__telaRegras = regras;
      css = regras.slice(+faixa[1], +faixa[2]).join('\n');
    }
    s.textContent = css;
    (document.head || html).appendChild(s);
  }
  porEstilo();
  document.addEventListener('DOMContentLoaded', porEstilo);

  // 点到 Shorts 链接或 Logo：抢在 YouTube 导航之前改道
  document.addEventListener('click', (ev) => {
    const a = ev.target.closest && ev.target.closest('a[href]');
    if (!a) return;
    const d = destino(a.href);
    if (!d) return;
    ev.preventDefault();
    ev.stopImmediatePropagation();
    ir(d);
  }, true);

  function ir(caminho) { location.assign(caminho); }
  window.telaIr = ir;

  // YouTube 站内导航（不整页重载）
  window.addEventListener('yt-navigate-start', (ev) => {
    const url = ev.detail && (ev.detail.url || (ev.detail.endpoint && ev.detail.endpoint.commandMetadata && ev.detail.endpoint.commandMetadata.webCommandMetadata.url));
    const d = url && destino(url);
    if (d) { location.replace(d); }
  });

  // ---------- 收拾每个页面 ----------
  function teatro() {
    const flexy = document.querySelector('ytd-watch-flexy:not([hidden])');
    if (!flexy || location.pathname !== '/watch') return true;
    if (flexy.hasAttribute('theater') || flexy.hasAttribute('fullscreen')) return true;
    const b = document.querySelector('.ytp-size-button');
    if (b) { b.click(); return flexy.hasAttribute('theater'); }
    return false;
  }

  // 高清封面：稍后观看页 YouTube 给的是小图（为窄列表准备的）
  function capaBoa(img) {
    const m = (img.getAttribute('src') || '').match(/^https:\/\/i\.ytimg\.com\/vi(?:_webp)?\/([\w-]{11})\/(?!hq720)/);
    if (!m || !img.closest('ytd-playlist-video-renderer')) return;
    const id = m[1];
    const baixa = () => { if (img.dataset.telaCapa === 'baixa') return; img.dataset.telaCapa = 'baixa'; img.src = 'https://i.ytimg.com/vi/' + id + '/hqdefault.jpg'; };
    // 监听器和 YouTube 自己的并存而不是顶替：它要靠 load 事件显示封面
    if (!img.dataset.telaOuve) {
      img.dataset.telaOuve = '1';
      img.addEventListener('error', baixa);
      // 没有高清图时，YouTube 有时不报错，而是回一张 120 px 的灰图
      img.addEventListener('load', () => { if (img.naturalWidth && img.naturalWidth < 400 && /hq720/.test(img.src)) baixa(); });
    }
    if (img.dataset.telaCapa !== 'baixa') img.src = 'https://i.ytimg.com/vi/' + id + '/hq720.jpg';
  }
  const olheiroCapas = new MutationObserver((ms) => {
    for (const m of ms) {
      if (m.type === 'attributes' && m.target.tagName === 'IMG') capaBoa(m.target);
      else for (const n of m.addedNodes) if (n.nodeType === 1) {
        if (n.tagName === 'IMG') capaBoa(n); else if (n.querySelectorAll) n.querySelectorAll('ytd-playlist-video-renderer img').forEach(capaBoa);
      }
    }
  });

  // 稍后观看卡片上的频道头像：这页 YouTube 不下发，
  // 所以每个频道只取一次，缓存进 localStorage
  const AVATARES = 'tela-avatares';
  let avatares = {};
  try { avatares = JSON.parse(localStorage.getItem(AVATARES) || '{}'); } catch (e) {}
  const buscando = {};
  let gravar = null;
  function guardarAvatares() {
    clearTimeout(gravar);
    gravar = setTimeout(() => { try { localStorage.setItem(AVATARES, JSON.stringify(avatares)); } catch (e) {} }, 800);
  }
  let emCurso = 0; const fila = [];
  const vez = () => new Promise((ok) => { if (emCurso < 3) { emCurso++; ok(); } else fila.push(ok); });
  const liberar = () => { const prox = fila.shift(); if (prox) prox(); else emCurso--; };
  async function buscarAvatar(id) {
    if (buscando[id]) return buscando[id];
    buscando[id] = (async () => {
      await vez();
      try {
      const ctx = window.ytcfg && ytcfg.get && ytcfg.get('INNERTUBE_CONTEXT');
      if (!ctx) return null;
      const r = await fetch('/youtubei/v1/browse?prettyPrint=false', {
        method: 'POST', credentials: 'omit', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ context: ctx, browseId: id }),
      });
      const t = await r.text();
      const m = t.match(/"avatar":\{(?:"avatarViewModel":\{"image":\{"sources"|"thumbnails"):\[\{"url":"([^"]+)"/);
      if (!m) return null;
      const url = m[1].replace(/=s\d+-/, '=s88-');
      avatares[id] = url; guardarAvatares();
      return url;
      } finally { liberar(); }
    })().catch(() => null);
    return buscando[id];
  }
  function canalDoCartao(el) {
    const d = el.data || (el.__data && el.__data.data);
    const run = d && d.shortBylineText && d.shortBylineText.runs && d.shortBylineText.runs[0];
    const id = run && run.navigationEndpoint && run.navigationEndpoint.browseEndpoint && run.navigationEndpoint.browseEndpoint.browseId;
    return id && /^UC[\w-]{22}$/.test(id) ? id : null;
  }
  function porAvatares() {
    if (location.pathname !== '/playlist') return;
    document.querySelectorAll('ytd-browse:not([hidden]) ytd-playlist-video-renderer').forEach((el) => {
      const id = canalDoCartao(el);
      const meta = el.querySelector('#meta');
      let a = el.querySelector('a.tela-avatar');
      if (!id || !meta) { if (a) a.remove(); return; }
      if (!a || a.parentElement !== meta) {
        if (a) a.remove();
        a = document.createElement('a'); a.className = 'tela-avatar';
        a.appendChild(document.createElement('img'));
        meta.prepend(a);
      }
      if (a.dataset.canal === id) return;   // YouTube 会把同一个卡片复用给别的视频：每次都得核对
      a.dataset.canal = id;
      a.href = '/channel/' + id;
      const img = a.firstChild;
      img.removeAttribute('src');
      const usar = (url) => { if (url && a.dataset.canal === id) img.src = url; };
      if (avatares[id]) usar(avatares[id]); else buscarAvatar(id).then(usar);
    });
  }
  // 高清封面和频道头像只在播放列表页生效，其它页面一律关掉
  let relogioAvatares = null, olhandoCapas = false;
  function ligarPlaylist() {
    const naPlaylist = location.pathname === '/playlist';
    if (naPlaylist && !olhandoCapas) {
      olheiroCapas.observe(document, { subtree: true, childList: true, attributes: true, attributeFilter: ['src'] });
      olhandoCapas = true;
      document.querySelectorAll('ytd-playlist-video-renderer img').forEach(capaBoa);
      porAvatares();
      relogioAvatares = setInterval(porAvatares, 1200);
    } else if (!naPlaylist && olhandoCapas) {
      olheiroCapas.disconnect(); olhandoCapas = false;
      clearInterval(relogioAvatares); relogioAvatares = null;
    }
  }
  window.addEventListener('yt-navigate-finish', ligarPlaylist);
  document.addEventListener('DOMContentLoaded', ligarPlaylist);

  // ---------- 影院模式：窗口里只剩视频，控制条走 Apple TV 风格 ----------
  // 由 Swift 打开（工具栏的 TV 按钮、⌘⇧C）。页面通过 "tela" 通道回报给 Swift。
  const avisar = (msg) => { try { window.webkit.messageHandlers.tela.postMessage(msg); } catch (e) {} };
  const player = () => document.getElementById('movie_player');
  let cinema = false, painel = null, sumir = null, relogio = null, arrastando = false;
  // YouTube 页面禁止把字符串拼成 HTML（Trusted Types），所以全部逐个元素创建
  const SVG = 'http://www.w3.org/2000/svg';
  const ICONES = {
    voltar: { p: ['M11.5 4.5V2L7 5.5l4.5 3.5V6.5a6.5 6.5 0 1 1-6.36 7.8 1 1 0 1 0-1.96.4A8.5 8.5 0 1 0 11.5 4.5z'], t: '10' },
    avancar: { p: ['M12.5 4.5V2L17 5.5l-4.5 3.5V6.5a6.5 6.5 0 1 0 6.36 7.8 1 1 0 1 1 1.96.4A8.5 8.5 0 1 1 12.5 4.5z'], t: '10' },
    tocar: { p: ['M8 5.2v13.6c0 .8.9 1.3 1.6.8l10.2-6.8a1 1 0 0 0 0-1.6L9.6 4.4C8.9 3.9 8 4.4 8 5.2z'] },
    pausar: { p: ['M7.2 4.5h1.8c.66 0 1.2.54 1.2 1.2v12.6c0 .66-.54 1.2-1.2 1.2H7.2c-.66 0-1.2-.54-1.2-1.2V5.7c0-.66.54-1.2 1.2-1.2z', 'M15 4.5h1.8c.66 0 1.2.54 1.2 1.2v12.6c0 .66-.54 1.2-1.2 1.2H15c-.66 0-1.2-.54-1.2-1.2V5.7c0-.66.54-1.2 1.2-1.2z'] },
    sair: { p: ['M6.4 5 5 6.4 10.6 12 5 17.6 6.4 19l5.6-5.6 5.6 5.6 1.4-1.4-5.6-5.6L19 6.4 17.6 5 12 10.6z'] },
  };
  function icone(nome) {
    const d = ICONES[nome], svg = document.createElementNS(SVG, 'svg');
    svg.setAttribute('viewBox', '0 0 24 24');
    d.p.forEach((c) => { const path = document.createElementNS(SVG, 'path'); path.setAttribute('d', c); svg.appendChild(path); });
    if (d.t) {
      const t = document.createElementNS(SVG, 'text');
      t.setAttribute('x', '12'); t.setAttribute('y', '16.2'); t.setAttribute('text-anchor', 'middle');
      t.textContent = d.t; svg.appendChild(t);
    }
    return svg;
  }
  function el(tag, classe, filhos, titulo) {
    const e = document.createElement(tag);
    if (classe) e.className = classe;
    if (titulo) e.title = titulo;
    (filhos || []).forEach((f) => e.appendChild(typeof f === 'string' ? document.createTextNode(f) : f));
    return e;
  }
  const relogioTexto = (t) => {
    t = Math.max(0, Math.floor(t || 0));
    const h = Math.floor(t / 3600), m = Math.floor((t % 3600) / 60), sg = t % 60;
    return (h ? h + ':' + String(m).padStart(2, '0') : m) + ':' + String(sg).padStart(2, '0');
  };
  function tocando() { const p = player(); return p && p.getPlayerState ? p.getPlayerState() === 1 : false; }
  function alternarPlay() { const p = player(); if (!p) return; tocando() ? p.pauseVideo() : p.playVideo(); atualizarPainel(); mostrarControles(); }
  function pular(seg) { const p = player(); if (!p || !p.getCurrentTime) return; p.seekTo(Math.max(0, p.getCurrentTime() + seg), true); atualizarPainel(); mostrarControles(); }
  function montarPainel() {
    if (painel) return painel;
    const bSair = el('button', 'tc-sair', [icone('sair')], '退出影院模式（Esc）');
    const bVolta = el('button', 'tc-pulo', [icone('voltar')], '后退 10 秒（←）'); bVolta.dataset.seg = '-10';
    const bPlay = el('button', 'tc-play', [], '播放或暂停（空格）');
    const bAvanca = el('button', 'tc-pulo', [icone('avancar')], '前进 10 秒（→）'); bAvanca.dataset.seg = '10';
    painel = el('div', '', [
      el('div', 'tc-topo', [bSair, el('div', 'tc-titulo')]),
      el('div', 'tc-meio', [bVolta, bPlay, bAvanca]),
      el('div', 'tc-base', [el('span', 'tc-agora', ['0:00']), el('div', 'tc-trilho', [el('div', 'tc-feito'), el('div', 'tc-bola')]), el('span', 'tc-resta', ['0:00'])]),
    ]);
    painel.id = 'tela-cinema';
    painel.querySelector('.tc-sair').onclick = (e) => { e.stopPropagation(); avisar({ acao: 'sairCinema' }); };
    painel.querySelector('.tc-play').onclick = (e) => { e.stopPropagation(); alternarPlay(); };
    painel.querySelectorAll('.tc-pulo').forEach((b) => { b.onclick = (e) => { e.stopPropagation(); pular(+b.dataset.seg); }; });
    // 点视频=播放/暂停；双击=把窗口切到全屏
    painel.addEventListener('click', (e) => { if (e.target === painel || e.target.classList.contains('tc-meio')) alternarPlay(); });
    painel.addEventListener('dblclick', (e) => { if (e.target === painel || e.target.classList.contains('tc-meio')) { alternarPlay(); avisar({ acao: 'telaCheia' }); } });
    painel.addEventListener('mousemove', mostrarControles);
    const trilho = painel.querySelector('.tc-trilho');
    const irPara = (e) => {
      const p = player(); if (!p || !p.getDuration) return;
      const r = trilho.getBoundingClientRect();
      const f = Math.min(1, Math.max(0, (e.clientX - r.left) / r.width));
      p.seekTo(f * p.getDuration(), true); atualizarPainel(f);
    };
    trilho.addEventListener('mousedown', (e) => { e.stopPropagation(); arrastando = true; irPara(e); });
    window.addEventListener('mousemove', (e) => { if (arrastando) irPara(e); });
    window.addEventListener('mouseup', () => { arrastando = false; });
    trilho.addEventListener('click', (e) => e.stopPropagation());
    document.body.appendChild(painel);
    return painel;
  }
  function atualizarPainel(fracao) {
    if (!painel) return;
    const p = player();
    const dur = p && p.getDuration ? p.getDuration() : 0;
    const agora = p && p.getCurrentTime ? p.getCurrentTime() : 0;
    const f = fracao != null ? fracao : (dur ? agora / dur : 0);
    painel.querySelector('.tc-feito').style.width = (f * 100) + '%';
    painel.querySelector('.tc-bola').style.left = (f * 100) + '%';
    painel.querySelector('.tc-agora').textContent = relogioTexto(fracao != null ? f * dur : agora);
    painel.querySelector('.tc-resta').textContent = '-' + relogioTexto(dur - (fracao != null ? f * dur : agora));
    const play = painel.querySelector('.tc-play');
    const est = tocando() ? 'pausar' : 'tocar';
    if (play.dataset.est !== est) { play.dataset.est = est; play.replaceChildren(icone(est)); }
    const titulo = (document.querySelector('ytd-watch-metadata h1') || {}).textContent || document.title.replace(/ - YouTube$/, '');
    painel.querySelector('.tc-titulo').textContent = titulo.trim();
  }
  function mostrarControles() {
    if (!cinema) return;
    html.setAttribute('tela-cinema-controles', '');
    avisar({ acao: 'controles', ver: true });
    clearTimeout(sumir);
    sumir = setTimeout(() => {
      if (!cinema || arrastando || !tocando()) return;
      if (painel && painel.matches(':hover') && document.querySelector('#tela-cinema button:hover, #tela-cinema .tc-trilho:hover')) { mostrarControles(); return; }
      html.removeAttribute('tela-cinema-controles');
      avisar({ acao: 'controles', ver: false });
    }, 2600);
  }
  function teclasCinema(e) {
    if (!cinema || e.metaKey || e.ctrlKey || e.altKey) return;
    const k = e.key;
    let usou = true;
    if (k === ' ' || k === 'k' || k === 'K') alternarPlay();
    else if (k === 'ArrowLeft' || k === 'j' || k === 'J') pular(-10);
    else if (k === 'ArrowRight' || k === 'l' || k === 'L') pular(10);
    else if (k === 'Escape') avisar({ acao: 'sairCinema' });
    else usou = false;
    if (usou) { e.preventDefault(); e.stopImmediatePropagation(); }
  }
  window.addEventListener('keydown', teclasCinema, true);
  window.telaMostrarControles = mostrarControles;
  window.telaCinema = (ligar) => {
    ligar = !!ligar && location.pathname === '/watch';
    if (ligar === cinema) return cinema;
    if (ligar) { try { montarPainel(); } catch (e) { painel = null; return false; } }
    cinema = ligar;
    if (ligar) {
      html.setAttribute('tela-cinema', '');
      if (document.activeElement && document.activeElement.blur) document.activeElement.blur();
      atualizarPainel();
      relogio = setInterval(() => { if (html.hasAttribute('tela-cinema-controles')) atualizarPainel(); }, 250);
      mostrarControles();
    } else {
      html.removeAttribute('tela-cinema');
      html.removeAttribute('tela-cinema-controles');
      clearInterval(relogio); clearTimeout(sumir);
      avisar({ acao: 'controles', ver: true });
    }
    // YouTube 播放器只在 resize 时重算视频尺寸
    setTimeout(() => window.dispatchEvent(new Event('resize')), 30);
    setTimeout(() => window.dispatchEvent(new Event('resize')), 300);
    return cinema;
  };
  window.addEventListener('yt-navigate-start', () => { if (cinema) avisar({ acao: 'sairCinema' }); });

  // 悬停彩色光晕：YouTube 会把从封面取的颜色写到卡片上（用来铺背景，
  // 这里被样式清掉了）。这里把该颜色转存到 --tela-brilho，封面阴影用它。
  // 属性过滤让观察器只在卡片进出悬停时才醒。
  // YouTube 会在鼠标进入后过一会儿才写颜色（按属性还是按 class，
  // 各版本不一样），所以鼠标进卡片时直接读，不用全页观察器
  function lerBrilho(el) {
    const c = (el.style.backgroundColor || '').match(/rgba?\((\d+),\s*(\d+),\s*(\d+)/);
    if (c) el.style.setProperty('--tela-brilho', c[1] + ',' + c[2] + ',' + c[3]);
    return !!c;
  }
  let cartaoAtual = null;
  document.addEventListener('mouseover', (e) => {
    const el = e.target.closest && e.target.closest('ytd-rich-item-renderer');
    if (!el || el === cartaoAtual) return;
    cartaoAtual = el;
    if (!lerBrilho(el)) [80, 250, 600].forEach((t) => setTimeout(() => { if (cartaoAtual === el) lerBrilho(el); }, t));
  }, { passive: true, capture: true });

  // ---------- 站内切标签（不重载整个 YouTube） ----------
  // 工具栏标签调用 telaNavegar(caminho)：用和点击站内链接一样的方式让 YouTube 自己换页，
  // 然后等地址变化。2.5 秒内没变就返回 false，
  // 由 Swift 按老办法整页加载。
  const PAGINAS = {
    '/feed/subscriptions': { id: 'FEsubscriptions', tipo: 'WEB_PAGE_TYPE_BROWSE' },
    '/': { id: 'FEwhat_to_watch', tipo: 'WEB_PAGE_TYPE_BROWSE' },
    '/playlist?list=WL': { id: 'VLWL', tipo: 'WEB_PAGE_TYPE_PLAYLIST' },
    '/feed/history': { id: 'FEhistory', tipo: 'WEB_PAGE_TYPE_BROWSE' },
    '/feed/playlists': { id: 'FEplaylist_aggregation', tipo: 'WEB_PAGE_TYPE_BROWSE' },
    '/feed/channels': { id: 'FEchannels', tipo: 'WEB_PAGE_TYPE_CHANNELS' },
  };
  const aqui = () => location.pathname + location.search;
  window.telaNavegar = (caminho) => new Promise((pronto) => {
    const p = PAGINAS[caminho];
    const app = document.querySelector('ytd-app');
    if (!p || !app) return pronto(false);
    // 点的是当前标签：回到顶部，和 Apple 自家 App 一样
    if (aqui() === caminho) { window.scrollTo({ top: 0, behavior: 'smooth' }); return pronto(true); }
    const endpoint = {
      commandMetadata: { webCommandMetadata: { url: caminho, webPageType: p.tipo, rootVe: 0 } },
      browseEndpoint: { browseId: p.id },
    };
    try {
      app.dispatchEvent(new CustomEvent('yt-navigate', { bubbles: true, composed: true, detail: { endpoint } }));
    } catch (e) { return pronto(false); }
    const inicio = Date.now();
    const olhar = setInterval(() => {
      if (aqui() === caminho) { clearInterval(olhar); pronto(true); }
      else if (Date.now() - inicio > 2500) { clearInterval(olhar); pronto(false); }
    }, 50);
  });

  // 播放器全屏：进入/退出由浏览器通知，样式挂在 html[tela-tela-cheia] 上。
  // （App 内 YouTube 不会给 ytd-watch-flexy 打 fullscreen 标记，不能依赖它）
  function marcarTelaCheia() {
    const el = document.fullscreenElement || document.webkitFullscreenElement;
    if (el) html.setAttribute('tela-tela-cheia', ''); else html.removeAttribute('tela-tela-cheia');
    // 记录是哪个元素进了全屏，方便事后排查（测试模式）
    window.__telaTelaCheia = el ? (el.tagName.toLowerCase() + (el.id ? '#' + el.id : '')) : null;
    setTimeout(() => window.dispatchEvent(new Event('resize')), 50);
  }
  document.addEventListener('fullscreenchange', marcarTelaCheia);
  document.addEventListener('webkitfullscreenchange', marcarTelaCheia);

  function arrumar() {
    porEstilo();
    let n = 0;
    const tentar = () => { if (!teatro() && n++ < 20) setTimeout(tentar, 250); };
    tentar();
  }
  window.addEventListener('yt-navigate-finish', arrumar);
  document.addEventListener('DOMContentLoaded', arrumar);
})();
