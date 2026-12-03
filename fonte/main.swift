// Brisa：在 Mac 上安安静静看 YouTube。原生窗口（macOS 26 上是 Liquid Glass 工具栏），
// 底下装的是真正的 youtube.com，视觉由 web/estilo.css 重做，行为规则在 web/tela.js。
// 启动即订阅页，没有 Shorts，推荐视频放在评论旁边。用 ./montar.sh 编译。
// 与 YouTube、Google 均无关联。
import AppKit
import WebKit

let SITE = "https://www.youtube.com"
let ABA_INICIAL = "/feed/subscriptions"
let INICIO = URL(string: SITE + ABA_INICIAL)!
// 音乐标签页是另一个站点（YouTube Music）：它的「路径」本身就是完整地址
let ABA_MUSICA = "https://music.youtube.com/"
func enderecoDaAba(_ caminho: String) -> URL {
  URL(string: caminho.hasPrefix("https://") ? caminho : SITE + caminho)!
}
// 冒充 Safari 的 UA：Google 会拒绝在不认识的浏览器里登录
let AGENTE = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

struct Secao { let nome: String; let simbolo: String; let caminho: String }
let SECOES: [Secao] = [
  Secao(nome: "订阅", simbolo: "play.square.stack", caminho: "/feed/subscriptions"),
  Secao(nome: "稍后观看", simbolo: "clock", caminho: "/playlist?list=WL"),
  Secao(nome: "推荐", simbolo: "sparkles", caminho: "/"),
  Secao(nome: "历史记录", simbolo: "clock.arrow.circlepath", caminho: "/feed/history"),
  Secao(nome: "播放列表", simbolo: "list.bullet.rectangle", caminho: "/feed/playlists"),
  Secao(nome: "频道", simbolo: "person.2", caminho: "/feed/channels"),
  Secao(nome: "音乐", simbolo: "music.note", caminho: ABA_MUSICA),
]

// 在 App 内打开的域名；其余交给系统默认浏览器
func hostDeDentro(_ host: String?) -> Bool {
  guard let h = host?.lowercased() else { return false }
  let dentro = ["youtube.com", "google.com", "google.com.br", "gstatic.com", "googleusercontent.com",
                "youtube-nocookie.com", "ytimg.com", "googlevideo.com", "gg.google.com"]
  return dentro.contains { h == $0 || h.hasSuffix("." + $0) }
}

// 页面里的链接（简介、评论、新窗口）只有 http/https/mailto 才会离开 App。
// 少了这道过滤，youtube.com/redirect?q=file:///...app 这样的链接就能静默拉起本机任意 App
// 或文件。该缺陷由 vinicius1209 报告（PR #1），1.0.1 修掉。
func abrirForaDoApp(_ u: URL) {
  guard let esquema = u.scheme?.lowercased(), ["http", "https", "mailto"].contains(esquema) else { return }
  NSWorkspace.shared.open(u)
}

func recurso(_ nome: String, _ ext: String) -> String {
  guard let u = Bundle.main.url(forResource: nome, withExtension: ext),
        let s = try? String(contentsOf: u, encoding: .utf8) else { return "" }
  return s
}

func textoJS(_ s: String) -> String {
  guard let d = try? JSONSerialization.data(withJSONObject: [s], options: []),
        let a = String(data: d, encoding: .utf8), a.count >= 2 else { return "\"\"" }
  return String(a.dropFirst().dropLast())
}

// 顶端一条透明带：工具栏消失（影院模式）时靠它拖动窗口，
// 双击等同标题栏双击缩放
final class Alca: NSView {
  var aoMexer: (() -> Void)?
  override var mouseDownCanMoveWindow: Bool { true }
  override func mouseDown(with e: NSEvent) {
    if e.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: e) }
  }
  override func updateTrackingAreas() {
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }
  override func mouseMoved(with e: NSEvent) { aoMexer?() }
  override func mouseEntered(with e: NSEvent) { aoMexer?() }
}

final class Ponte: NSObject, WKScriptMessageHandler {
  weak var dono: Janela?
  func userContentController(_ uc: WKUserContentController, didReceive m: WKScriptMessage) { dono?.recebeu(m.body, de: m.webView) }
}

extension NSToolbarItem.Identifier {
  static let navegar = NSToolbarItem.Identifier("navegar")
  static let secoes = NSToolbarItem.Identifier("secoes")
  static let busca = NSToolbarItem.Identifier("busca")
  static let conta = NSToolbarItem.Identifier("conta")
  static let tema = NSToolbarItem.Identifier("tema")
  static let cinema = NSToolbarItem.Identifier("cinema")
}

final class Janela: NSWindowController, NSMenuDelegate, NSToolbarDelegate, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate, NSSearchFieldDelegate {
  // 每个标签页一个 YouTube 页面：切标签只换「哪一页在最前面」
  // web 永远指向当前可见的那一页
  var web: WKWebView
  var paginas: [String: WKWebView] = [:]
  var abaAtual = ABA_INICIAL
  let conteudo = WKUserContentController()
  let fundo = NSView()
  var olhos: [ObjectIdentifier: [NSKeyValueObservation]] = [:]
  var filaPre: [String] = []
  weak var carregandoPre: WKWebView?
  var comecouPre = false
  var relogioAtualizar: Timer?
  let navegar = NSSegmentedControl()
  let secoes = NSSegmentedControl()
  var busca: NSSearchToolbarItem?
  var botaoTema: NSToolbarItem?
  var botaoCinema: NSToolbarItem?
  var botaoConta: NSMenuToolbarItem?
  let menuConta = NSMenu()
  var fotoContaURL = ""
  var cinema = false
  let ponte = Ponte()
  let alca = Alca()

  static func porScript(_ uc: WKUserContentController, claro: Bool) {
    uc.removeAllUserScripts()
    let semRec = UserDefaults.standard.bool(forKey: "semRecomendacoes")
    let fonte = "if (/(^|\\.)youtube\\.com$/.test(location.hostname) && location.hostname !== 'music.youtube.com') {\nconst TELA_CLARO = \(claro);\nconst TELA_SEM_REC = \(semRec);\nconst TELA_CSS = \(textoJS(recurso("estilo", "css")));\n\(recurso("tela", "js"))\n}"
    uc.addUserScript(WKUserScript(source: fonte, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    // YouTube Music 不套 Brisa 的样式（会把它页面弄坏）：只隐藏滚动条
    // 和 App 其他地方一致。滚动照旧用触控板或鼠标。
    let musica = """
      if (location.hostname === 'music.youtube.com') {
        const s = document.createElement('style');
        s.textContent = 'html, body, * { scrollbar-width: none !important; } ::-webkit-scrollbar { display: none !important; width: 0 !important; height: 0 !important; }';
        (document.head || document.documentElement).appendChild(s);
      }
      """
    uc.addUserScript(WKUserScript(source: musica, injectionTime: .atDocumentStart, forMainFrameOnly: true))
  }

  var claro: Bool { UserDefaults.standard.bool(forKey: "temaClaro") }

  // 所有页面共享同一套脚本（样式 + tela.js）和同一份数据（登录态、cookie）
  static func novaPagina(_ uc: WKUserContentController) -> WKWebView {
    let cfg = WKWebViewConfiguration()
    cfg.userContentController = uc
    cfg.websiteDataStore = .default()
    cfg.preferences.isElementFullscreenEnabled = true
    cfg.mediaTypesRequiringUserActionForPlayback = []
    cfg.allowsAirPlayForMediaPlayback = true
    let v = WKWebView(frame: .zero, configuration: cfg)
    v.customUserAgent = AGENTE
    v.allowsBackForwardNavigationGestures = true
    v.allowsMagnification = true
    // 只有调试模式（YT_DEPURAR）才开放 Web Inspector：否则谁都能翻看登录会话
    if #available(macOS 13.3, *), ProcessInfo.processInfo.environment["YT_DEPURAR"] != nil { v.isInspectable = true }
    // 界面缩放（⌘+ ⌘− ⌘0），跨启动保存
    let zoomSalvo = UserDefaults.standard.double(forKey: "zoom")
    v.pageZoom = zoomSalvo > 0 ? zoomSalvo : 1
    // WKWebView 没有公开的透明背景开关，drawsBackground 是私有 KVC 键。
    // 先探测 getter 是否存在：哪天系统删掉它，也只是退回不透明，不会抛 NSUnknownKeyException。
    if v.responds(to: Selector(("drawsBackground"))) { v.setValue(false, forKey: "drawsBackground") }
    return v
  }

  init() {
    Janela.porScript(conteudo, claro: UserDefaults.standard.bool(forKey: "temaClaro"))
    conteudo.add(ponte, name: "tela")
    web = Janela.novaPagina(conteudo)

    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
                     styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                     backing: .buffered, defer: false)
    w.title = "Brisa"
    w.titleVisibility = .hidden
    w.titlebarAppearsTransparent = true
    w.titlebarSeparatorStyle = .none
    w.toolbarStyle = .unified

    w.minSize = NSSize(width: 820, height: 560)
    // 页面占满整窗，透明带盖在最上层：玻璃工具栏的空白会让点击穿透到页面
    // 没有它就拖不动窗口（工具栏在场时也一样，影院模式下更是）
    w.tabbingMode = .disallowed
    super.init(window: w)
    fundo.addSubview(alca)
    w.contentView = fundo
    w.delegate = self
    if !w.setFrameUsingName("JanelaBrisa") { w.center() }
    w.setFrameAutosaveName("JanelaBrisa")

    let barra = NSToolbar(identifier: "barra")
    barra.delegate = self
    barra.displayMode = .iconOnly
    barra.allowsUserCustomization = false
    barra.centeredItemIdentifiers = [.secoes]
    w.toolbar = barra

    ponte.dono = self
    // 顶端鼠标事件只在影院模式有用（唤出控制条），且最多每 0.15 秒一次
    var ultimoMexer = Date.distantPast
    alca.aoMexer = { [weak self] in
      guard let self = self, self.cinema, Date().timeIntervalSince(ultimoMexer) > 0.15 else { return }
      ultimoMexer = Date()
      self.web.evaluateJavaScript("window.telaMostrarControles && window.telaMostrarControles()")
    }
    posicionarAlca()
    prepararPagina(web)
    paginas[ABA_INICIAL] = web
    mostrar(web)
    aplicarTemaNaJanela()
    web.load(URLRequest(url: INICIO))
    ligarRelogio()
    ligarDepuracao()
  }

  // ---------- 每标签一页 与 预加载 ----------
  func prepararPagina(_ v: WKWebView) {
    v.frame = fundo.bounds
    v.autoresizingMask = [.width, .height]
    if paginaDaMusica(v) { ajustarMolduraDaMusica() }
    v.navigationDelegate = self
    v.uiDelegate = self
    v.underPageBackgroundColor = corDeFundo
    v.appearance = aparenciaDaPagina(v)
    // 后台页设成透明而不是隐藏：WebKit 会继续绘制它们
    // 切标签时画面已经准备好了
    v.alphaValue = 0
    // 新页插到最底层：透明也一样会拦截点击和滚动，所以必须压在后面
    fundo.addSubview(v, positioned: .below, relativeTo: nil)
    olhos[ObjectIdentifier(v)] = [
      v.observe(\.url, options: [.new]) { [weak self, weak v] _, _ in
        guard let self = self, let v = v, v === self.web else { return }
        self.marcarSecao()
      },
      v.observe(\.canGoBack) { [weak self, weak v] _, _ in if let self = self, v === self.web { self.atualizarSetas() } },
      v.observe(\.canGoForward) { [weak self, weak v] _, _ in if let self = self, v === self.web { self.atualizarSetas() } },
    ]
  }
  // YouTube Music 的页面排在玻璃工具栏下面，而不是被它盖住
  var paginaMusica: WKWebView? { paginas[ABA_MUSICA] }
  func paginaDaMusica(_ v: WKWebView) -> Bool { v === paginaMusica }
  func ajustarMolduraDaMusica() {
    guard let v = paginaMusica, let w = window else { return }
    let barra = max(0, w.frame.height - w.contentLayoutRect.height)
    v.frame = NSRect(x: 0, y: 0, width: fundo.bounds.width, height: max(0, fundo.bounds.height - barra))
    v.autoresizingMask = [.width, .height]
  }
  func mostrar(_ v: WKWebView) {
    fundo.addSubview(v, positioned: .below, relativeTo: alca)   // 移到其它页面之前
    for p in paginas.values where p !== v { p.alphaValue = 0 }
    v.alphaValue = 1
  }
  @discardableResult func criarPagina(_ caminho: String) -> WKWebView {
    if let v = paginas[caminho] { return v }
    let v = Janela.novaPagina(conteudo)
    paginas[caminho] = v
    prepararPagina(v)
    if web !== v { fundo.addSubview(web, positioned: .below, relativeTo: alca) }
    v.load(URLRequest(url: enderecoDaAba(caminho)))
    return v
  }
  // 关：点了才加载。主要：前 4 个标签页。全部：所有可见标签页。
  var modoPre: String { UserDefaults.standard.string(forKey: "preCarregar") ?? "desligado" }
  var abasParaPreCarregar: [String] {
    let visiveis = abasVisiveis.map { $0.caminho }
    switch modoPre {
    case "todas": return visiveis
    case "desligado": return [ABA_INICIAL]
    default: return visiveis.filter { Array(SECOES.prefix(4)).map { $0.caminho }.contains($0) }
    }
  }
  func comecarPreCarregamento() {
    filaPre = abasParaPreCarregar.filter { paginas[$0] == nil }
    if carregandoPre == nil { proximaPre() }
  }
  // 串行：上一页加载完（或 15 秒超时）才开始下一页
  func proximaPre() {
    while let c = filaPre.first {
      filaPre.removeFirst()
      if paginas[c] == nil {
        let v = criarPagina(c)
        carregandoPre = v
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self, weak v] in
          if let self = self, let v = v, self.carregandoPre === v { self.carregandoPre = nil; self.proximaPre() }
        }
        return
      }
    }
    carregandoPre = nil
  }
  @objc func escolherPre(_ m: NSMenuItem) {
    guard let modo = m.representedObject as? String else { return }
    UserDefaults.standard.set(modo, forKey: "preCarregar")
    // 释放被移出列表的标签页（当前可见的那页除外）
    let manter = Set(abasParaPreCarregar + [abaAtual, ABA_INICIAL])
    for (c, _) in paginas where !manter.contains(c) { descartar(c) }
    comecarPreCarregamento()
  }
  // 丢一页：连同挂在它身上的 KVO 一起断掉。只把 paginas[c] 置空的话，
  // 观察者还攥着 WKWebView 不放，页面虽然离开视图树，进程里的内容也不会释放。
  func descartar(_ caminho: String) {
    guard let v = paginas[caminho], v !== web else { return }
    if carregandoPre === v { carregandoPre = nil }
    olhos.removeValue(forKey: ObjectIdentifier(v))?.forEach { $0.invalidate() }
    v.navigationDelegate = nil
    v.uiDelegate = nil
    v.stopLoading()
    v.removeFromSuperview()
    paginas[caminho] = nil
  }
  func atualizarAbasPorTras() {
    for (c, v) in paginas where v !== web && c != ABA_MUSICA && caminhoDe(v) == c && !v.isLoading {
      // Music 页排除在外：它一 reload，正在放的音乐就断了
      v.reload()
    }
  }
  func caminhoDe(_ v: WKWebView) -> String? {
    guard let u = v.url else { return nil }
    return u.path + (u.query.map { "?" + $0 } ?? "")
  }
  func pausarVideos(_ v: WKWebView) {
    v.evaluateJavaScript("(function(){var p=document.getElementById('movie_player');if(p&&p.pauseVideo)p.pauseVideo();document.querySelectorAll('video').forEach(function(x){if(!x.paused)x.pause();});})()")
  }
  required init?(coder: NSCoder) { fatalError() }

  // ---------- 工具栏（macOS 26 会把每组控件画成玻璃） ----------
  func toolbarDefaultItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.navegar, .flexibleSpace, .secoes, .flexibleSpace, .cinema, .busca, .tema, .conta]
  }
  func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(t) }

  func toolbar(_ t: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool) -> NSToolbarItem? {
    switch id {
    case .navegar:
      navegar.segmentCount = 2
      navegar.trackingMode = .momentary
      navegar.segmentStyle = .separated
      navegar.setImage(NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "后退"), forSegment: 0)
      navegar.setImage(NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "前进"), forSegment: 1)
      navegar.setToolTip("后退", forSegment: 0)
      navegar.setToolTip("前进", forSegment: 1)
      navegar.target = self
      navegar.action = #selector(clicouNavegar(_:))
      let item = NSToolbarItem(itemIdentifier: id)
      item.view = navegar
      item.label = "导航"
      atualizarSetas()
      return item
    case .secoes:
      secoes.trackingMode = .selectOne
      secoes.segmentStyle = .automatic
      secoes.target = self
      secoes.action = #selector(clicouSecao(_:))
      montarAbas()
      let item = NSToolbarItem(itemIdentifier: id)
      item.view = secoes
      item.label = "分区"
      return item
    case .busca:
      let item = NSSearchToolbarItem(itemIdentifier: id)
      item.searchField.placeholderString = "在 YouTube 中搜索"
      item.searchField.sendsWholeSearchString = true
      item.searchField.target = self
      item.searchField.action = #selector(buscou(_:))
      item.preferredWidthForSearchField = 260
      busca = item
      return item
    case .cinema:
      let item = NSToolbarItem(itemIdentifier: id)
      item.label = "影院模式"
      item.toolTip = "影院模式：窗口里只留视频（⌘⇧C）"
      item.image = NSImage(systemSymbolName: "tv", accessibilityDescription: "影院模式")
      item.target = self
      item.action = #selector(alternarCinema)
      item.isBordered = true
      item.autovalidates = false
      botaoCinema = item
      item.isEnabled = web.url?.path == "/watch"
      return item
    case .tema:
      let item = NSToolbarItem(itemIdentifier: id)
      item.label = "主题"
      item.toolTip = "在浅色与深色之间切换"
      item.target = self
      item.action = #selector(alternarTema)
      item.isBordered = true
      botaoTema = item
      atualizarIconeTema()
      return item
    case .conta:
      let item = NSMenuToolbarItem(itemIdentifier: id)
      item.label = "账号"
      item.showsIndicator = false
      menuConta.delegate = self
      item.menu = menuConta
      botaoConta = item
      // 先用上次缓存下来的头像，页面加载后再校正
      if let d = UserDefaults.standard.data(forKey: "fotoConta"), let img = NSImage(data: d) {
        item.image = Janela.redonda(img)
      } else {
        item.image = NSImage(systemSymbolName: "person.crop.circle", accessibilityDescription: "账号")
      }
      return item
    default:
      return nil
    }
  }

  // ---------- 界面缩放 ----------
  @objc func aumentarZoom() { mudarZoom(web.pageZoom + 0.1) }
  @objc func diminuirZoom() { mudarZoom(web.pageZoom - 0.1) }
  @objc func zoomNormal() { mudarZoom(1) }
  func mudarZoom(_ z: CGFloat) {
    let novo = (min(2.0, max(0.5, z)) * 10).rounded() / 10
    for v in paginas.values { v.pageZoom = novo }
    UserDefaults.standard.set(Double(novo), forKey: "zoom")
    avisarAlturaDaBarra()
  }

  // ---------- 动态菜单：账号（含 App 设置）与标签页 ----------
  func menuNeedsUpdate(_ menu: NSMenu) {
    if menu === menuConta { montarMenuConta() }
    else if menu.identifier?.rawValue == "abas" { menu.removeAllItems(); itensDeAbas().forEach(menu.addItem) }
  }
  func montarMenuConta() {
    let m = menuConta
    m.removeAllItems()
    func add(_ t: String, _ a: Selector, _ simbolo: String? = nil) {
      let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self
      if let s = simbolo { i.image = NSImage(systemSymbolName: s, accessibilityDescription: nil) }
      m.addItem(i)
    }
    func sub(_ t: String, _ simbolo: String, _ itens: [NSMenuItem]) {
      let raiz = NSMenuItem(title: t, action: nil, keyEquivalent: "")
      raiz.image = NSImage(systemSymbolName: simbolo, accessibilityDescription: nil)
      let sm = NSMenu(title: t); itens.forEach(sm.addItem); raiz.submenu = sm
      m.addItem(raiz)
    }
    // YouTube 账号
    let titulo = NSMenuItem(title: "YouTube 账号", action: nil, keyEquivalent: ""); titulo.isEnabled = false
    m.addItem(titulo)
    add("登录 Google 账号", #selector(entrar), "person.badge.plus")
    add("切换账号", #selector(trocarConta), "person.2")
    add("通知", #selector(notificacoes), "bell")
    add("YouTube 设置", #selector(configuracoes), "gearshape")
    add("退出登录", #selector(sairDaConta), "rectangle.portrait.and.arrow.right")
    m.addItem(.separator())
    // App 设置
    let ajustes = NSMenuItem(title: "App 设置", action: nil, keyEquivalent: ""); ajustes.isEnabled = false
    m.addItem(ajustes)
    sub("工具栏标签页", "rectangle.split.3x1", itensDeAbas())
    let escuro = NSMenuItem(title: "深色", action: #selector(escolherTema(_:)), keyEquivalent: ""); escuro.tag = 0
    let clarinho = NSMenuItem(title: "浅色", action: #selector(escolherTema(_:)), keyEquivalent: ""); clarinho.tag = 1
    for i in [escuro, clarinho] { i.target = self; i.state = (i.tag == 1) == claro ? .on : .off }
    sub("主题", "circle.lefthalf.filled", [escuro, clarinho])
    let rec = NSMenuItem(title: "评论旁的推荐视频", action: #selector(alternarRecomendacoes), keyEquivalent: "")
    rec.target = self; rec.state = semRecomendacoes ? .off : .on
    rec.image = NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: nil)
    m.addItem(rec)
    let zoom = NSMenuItem(title: "大小：\(Int((web.pageZoom * 100).rounded()))%", action: nil, keyEquivalent: ""); zoom.isEnabled = false
    let mais = NSMenuItem(title: "放大", action: #selector(aumentarZoom), keyEquivalent: "")
    let menos = NSMenuItem(title: "缩小", action: #selector(diminuirZoom), keyEquivalent: "")
    let normal = NSMenuItem(title: "默认大小", action: #selector(zoomNormal), keyEquivalent: "")
    for i in [mais, menos, normal] { i.target = self }
    sub("界面大小", "textformat.size", [zoom, .separator(), mais, menos, normal])
    let pre: [(String, String)] = [("desligado", "关闭（点击时才加载）"),
                                   ("principais", "主要（订阅、稍后观看、推荐、历史记录）"),
                                   ("todas", "全部标签页")]
    let itensPre = pre.map { (modo, nome) -> NSMenuItem in
      let i = NSMenuItem(title: nome, action: #selector(escolherPre(_:)), keyEquivalent: "")
      i.target = self; i.representedObject = modo; i.state = modoPre == modo ? .on : .off
      return i
    }
    let nota = NSMenuItem(title: "每个已加载的标签页会占用数百 MB 内存", action: nil, keyEquivalent: "")
    nota.isEnabled = false
    sub("预加载标签页（重启后生效）", "bolt.horizontal", itensPre + [.separator(), nota])
  }
  // 视频页右侧的「接下来播放」：可以关掉，只留播放器和评论
  var semRecomendacoes: Bool { UserDefaults.standard.bool(forKey: "semRecomendacoes") }
  @objc func alternarRecomendacoes() {
    let sem = !semRecomendacoes
    UserDefaults.standard.set(sem, forKey: "semRecomendacoes")
    Janela.porScript(conteudo, claro: claro)
    for v in paginas.values { v.evaluateJavaScript("window.telaRecomendacoes && window.telaRecomendacoes(\(!sem))") }
  }
  @objc func escolherTema(_ m: NSMenuItem) { if (m.tag == 1) != claro { alternarTema() } }

  // ---------- 角上的账号头像 ----------
  static func redonda(_ img: NSImage, lado: CGFloat = 22) -> NSImage {
    let r = NSImage(size: NSSize(width: lado, height: lado), flipped: false) { ret in
      NSBezierPath(ovalIn: ret).addClip()
      img.draw(in: ret, from: .zero, operation: .sourceOver, fraction: 1)
      return true
    }
    r.isTemplate = false
    return r
  }
  // 头像取页面自己渲染的数据：YouTube 顶栏那个（在 App 里被隐藏的）账号按钮
  func atualizarFotoConta() {
    let js = """
      (function(){var r=document.querySelector('ytd-topbar-menu-button-renderer');var t=r&&r.data&&r.data.avatar&&r.data.avatar.thumbnails;
      if(t&&t.length)return t[t.length-1].url;var i=document.querySelector('#avatar-btn img');if(i&&i.src)return i.src;
      return document.querySelector('ytd-masthead a[href*="ServiceLogin"], #buttons a[href*="ServiceLogin"]')?'SAIU':'';})()
      """
    web.evaluateJavaScript(js) { [weak self] r, _ in
      guard let self = self, var url = r as? String, !url.isEmpty else { return }
      if url == "SAIU" {   // 没登录：换回默认图标
        self.fotoContaURL = ""
        UserDefaults.standard.removeObject(forKey: "fotoConta")
        self.botaoConta?.image = NSImage(systemSymbolName: "person.crop.circle", accessibilityDescription: "账号")
        return
      }
      if url.hasPrefix("//") { url = "https:" + url }
      guard url != self.fotoContaURL, let u = URL(string: url) else { return }
      self.fotoContaURL = url
      URLSession.shared.dataTask(with: u) { d, _, _ in
        guard let d = d, let img = NSImage(data: d) else { return }
        DispatchQueue.main.async {
          self.botaoConta?.image = Janela.redonda(img)
          UserDefaults.standard.set(d, forKey: "fotoConta")
        }
      }.resume()
    }
  }

  // ---------- 影院模式：窗口里只剩视频 ----------
  @objc func alternarCinema() { cinema ? sairCinema() : entrarCinema() }
  func entrarCinema() {
    guard web.url?.path == "/watch", let w = window else { return }
    web.evaluateJavaScript("window.telaCinema ? window.telaCinema(true) : false") { [weak self] r, _ in
      guard let self = self, (r as? Bool) == true else { return }
      self.cinema = true
      w.toolbar?.isVisible = false
      self.posicionarAlca()
      self.avisarAlturaDaBarra()
      w.makeFirstResponder(self.web)
    }
  }
  func sairCinema() {
    cinema = false
    window?.toolbar?.isVisible = true
    posicionarAlca()
    botoesDaJanela(ver: true)
    web.evaluateJavaScript("window.telaCinema && window.telaCinema(false)")
    avisarAlturaDaBarra()
  }
  func posicionarAlca() {
    guard let w = window, let v = w.contentView else { return }
    let barra = max(0, w.frame.height - w.contentLayoutRect.height)
    let altura = cinema ? 38 : max(38, barra)
    alca.frame = NSRect(x: 0, y: v.bounds.height - altura, width: v.bounds.width, height: altura)
    alca.autoresizingMask = [.width, .minYMargin]
    ajustarMolduraDaMusica()
  }
  func botoesDaJanela(ver: Bool) {
    for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      guard let v = window?.standardWindowButton(b) else { continue }
      NSAnimationContext.runAnimationGroup { c in c.duration = 0.3; v.animator().alphaValue = ver ? 1 : 0 }
    }
  }
  // 页面发来的通知（tela.js）：退出影院、全屏、显示/隐藏控制条
  func recebeu(_ corpo: Any, de origem: WKWebView?) {
    guard origem == nil || origem === web else { return }
    guard let d = corpo as? [String: Any], let acao = d["acao"] as? String else { return }
    switch acao {
    case "sairCinema": if cinema { sairCinema() }
    case "telaCheia": window?.toggleFullScreen(nil)
    case "controles": if cinema { botoesDaJanela(ver: (d["ver"] as? Bool) ?? true) }
    default: break
    }
  }

  // ---------- 浅色 / 深色主题 ----------
  @objc func alternarTema() {
    let novo = !claro
    UserDefaults.standard.set(novo, forKey: "temaClaro")
    Janela.porScript(conteudo, claro: novo)
    for v in paginas.values { v.evaluateJavaScript("window.telaTema && window.telaTema(\(novo))") }
    aplicarTemaNaJanela()
    atualizarIconeTema()
  }
  var corDeFundo: NSColor { claro ? NSColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1) : NSColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1) }
  func aplicarTemaNaJanela() {
    let escura = !claro || abaAtual == ABA_MUSICA
    window?.appearance = NSAppearance(named: escura ? .darkAqua : .aqua)
    window?.backgroundColor = abaAtual == ABA_MUSICA ? .black : corDeFundo
    for v in paginas.values {
      v.underPageBackgroundColor = corDeFundo
      v.appearance = aparenciaDaPagina(v)
    }
  }
  // 每页的主题是钉死的：Music 永远深色，YouTube 页跟随所选主题。
  // 否则音乐标签在前台时，其它页面会跟着窗口变深，视频页里一些文字
  // （频道名、「已订阅」按钮）在浅色主题下会拿到深色主题的浅色字。
  func aparenciaDaPagina(_ v: WKWebView) -> NSAppearance? {
    NSAppearance(named: (paginaDaMusica(v) || !claro) ? .darkAqua : .aqua)
  }
  func atualizarIconeTema() {
    // 图标预示点击结果：浅色下是月亮（转深色），深色下是太阳（转浅色）
    botaoTema?.image = NSImage(systemSymbolName: claro ? "moon.fill" : "sun.max.fill", accessibilityDescription: "主题")
  }

  func atualizarSetas() {
    navegar.setEnabled(web.canGoBack, forSegment: 0)
    navegar.setEnabled(web.canGoForward, forSegment: 1)
  }

  func marcarSecao() {
    guard let u = web.url else { return }
    botaoCinema?.isEnabled = u.path == "/watch"
    if cinema && u.path != "/watch" { sairCinema() }
    secoes.selectedSegment = abasVisiveis.firstIndex(where: { $0.caminho == abaAtual }) ?? -1
  }

  // ---------- 动作 ----------
  @objc func clicouNavegar(_ s: NSSegmentedControl) { s.selectedSegment == 0 ? voltar() : avancar() }
  @objc func voltar() { web.goBack() }
  @objc func avancar() { web.goForward() }
  @objc func recarregar() { web.reload() }
  @objc func clicouSecao(_ s: NSSegmentedControl) {
    let abas = abasVisiveis
    guard abas.indices.contains(s.selectedSegment) else { return }
    navegarAba(abas[s.selectedSegment].caminho)
  }
  // 显示菜单：编号跟随完整列表（⌘1 订阅、⌘2 稍后观看…），不随隐藏变化
  @objc func irParaSecao(_ m: NSMenuItem) {
    guard SECOES.indices.contains(m.tag) else { return }
    navegarAba(SECOES[m.tag].caminho)
  }
  // 每个标签有自己的页面：切标签只是把它显示出来（预加载过就已经加载好了）。
  // 点当前标签则回到该标签的首页，走站内路由（tela.js 里的 telaNavegar）。
  func navegarAba(_ caminho: String) {
    if cinema { sairCinema() }
    if caminho == abaAtual { voltarAoInicioDaAba(web, caminho); return }
    if abaAtual != ABA_MUSICA { pausarVideos(web) }
    let v = paginas[caminho] ?? criarPagina(caminho)
    abaAtual = caminho
    web = v
    mostrar(v)
    aplicarTemaNaJanela()
    atualizarSetas()
    marcarSecao()
    avisarAlturaDaBarra(forcar: true, em: v)
    window?.makeFirstResponder(v)
  }
  func voltarAoInicioDaAba(_ v: WKWebView, _ caminho: String) {
    guard let host = v.url?.host, host.hasSuffix("youtube.com") else {
      v.load(URLRequest(url: enderecoDaAba(caminho))); return
    }
    v.callAsyncJavaScript("return window.telaNavegar ? await window.telaNavegar(c) : false",
                          arguments: ["c": caminho], in: nil, in: .page) { [weak v] r in
      if case .success(let ok) = r, (ok as? Bool) == true { return }
      v?.load(URLRequest(url: enderecoDaAba(caminho)))
    }
  }

  // ---------- 工具栏标签：订阅常驻，其它可以隐藏（写入 UserDefaults） ----------
  var abasOcultas: [String] { UserDefaults.standard.stringArray(forKey: "abasOcultas") ?? [] }
  var abasVisiveis: [Secao] { SECOES.filter { $0.caminho == "/feed/subscriptions" || !abasOcultas.contains($0.caminho) } }
  func montarAbas() {
    let abas = abasVisiveis
    secoes.segmentCount = abas.count
    for (i, s) in abas.enumerated() {
      secoes.setLabel(s.nome, forSegment: i)
      secoes.setToolTip(s.nome, forSegment: i)
      secoes.setWidth(0, forSegment: i)
    }
    secoes.invalidateIntrinsicContentSize()
    secoes.sizeToFit()
    marcarSecao()
  }
  @objc func alternarAba(_ m: NSMenuItem) {
    guard let caminho = m.representedObject as? String else { return }
    var ocultas = abasOcultas
    if let i = ocultas.firstIndex(of: caminho) { ocultas.remove(at: i) } else { ocultas.append(caminho) }
    UserDefaults.standard.set(ocultas, forKey: "abasOcultas")
    montarAbas()
    if comecouPre { comecarPreCarregamento() }
  }
  func itensDeAbas() -> [NSMenuItem] {
    SECOES.map { s in
      let i = NSMenuItem(title: s.nome, action: #selector(alternarAba(_:)), keyEquivalent: "")
      i.target = self
      i.representedObject = s.caminho
      i.image = NSImage(systemSymbolName: s.simbolo, accessibilityDescription: nil)
      let fixa = s.caminho == "/feed/subscriptions"
      i.state = fixa || !abasOcultas.contains(s.caminho) ? .on : .off
      if fixa { i.action = nil; i.toolTip = "订阅固定在工具栏上" }
      return i
    }
  }
  // 显示 >「工具栏标签页」菜单每次打开时重建，以显示当前状态
  func menuDeAbas() -> NSMenu {
    let m = NSMenu(title: "工具栏标签页")
    m.identifier = NSUserInterfaceItemIdentifier("abas")
    m.delegate = self
    return m
  }
  func abrir(_ endereco: String) {
    if let u = URL(string: endereco) { web.load(URLRequest(url: u)) }
  }
  @objc func buscou(_ campo: NSSearchField) {
    let t = campo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    // 用 URLComponents 拼查询串：手写百分号编码漏掉 = # & + 这些字符，搜索词一带上就串味
    let naMusica = abaAtual == ABA_MUSICA
    guard var c = URLComponents(string: naMusica ? ABA_MUSICA + "search" : SITE + "/results") else { return }
    c.queryItems = [URLQueryItem(name: naMusica ? "q" : "search_query", value: t)]
    guard let u = c.url else { return }
    abrir(u.absoluteString)
    window?.makeFirstResponder(web)
  }
  @objc func focarBusca() {
    guard let b = busca else { return }
    b.beginSearchInteraction()
  }
  @objc func entrar() { abrir("https://accounts.google.com/ServiceLogin?service=youtube&continue=" + "https://www.youtube.com/signin?action_handle_signin=true&next=%2Ffeed%2Fsubscriptions".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!) }
  @objc func trocarConta() { abrir(SITE + "/channel_switcher") }
  @objc func notificacoes() { web.evaluateJavaScript("document.querySelector('ytd-notification-topbar-button-renderer button, #notification-button button')?.click()") }
  @objc func configuracoes() { abrir(SITE + "/account") }
  @objc func sairDaConta() { abrir(SITE + "/logout") }

  // ---------- 把工具栏高度告诉 CSS ----------
  var ultimoAviso = ""
  // forcar：新页面还没有这份样式。不强制时只在值变化时下发：
  // 拖窗口会逐像素触发，而每次调用都要跨进程到页面里
  func avisarAlturaDaBarra(forcar: Bool = false, em so: WKWebView? = nil) {
    guard let w = window else { return }
    let altura = max(0, w.frame.height - w.contentLayoutRect.height) / max(0.3, web.pageZoom)
    // 按宽度算列数：卡片至少 380 px，间距 40 px，左右各留 56 px
    // 1 到 6 列。带缩放时按页面内 px 计算。
    let largura = web.bounds.width / max(0.3, web.pageZoom)
    let colunas = min(6, max(1, Int((largura - 112 + 40) / (380 + 40))))
    let aviso = "\(Int(altura.rounded()))/\(colunas)"
    if !forcar && aviso == ultimoAviso { return }
    if so == nil { ultimoAviso = aviso }
    let js = """
      (function(){var s=document.getElementById('tela-topo');if(!s){s=document.createElement('style');s.id='tela-topo';(document.head||document.documentElement).appendChild(s);}
      s.textContent=':root{--tela-topo:\(Int(altura.rounded()))px !important;--tela-colunas:\(colunas) !important}';})()
      """
    if let v = so { v.evaluateJavaScript(js) } else { for v in paginas.values { v.evaluateJavaScript(js) } }
  }
  func windowDidResize(_ n: Notification) { avisarAlturaDaBarra(); posicionarAlca() }
  func windowDidEnterFullScreen(_ n: Notification) { avisarAlturaDaBarra(); posicionarAlca() }
  func windowDidExitFullScreen(_ n: Notification) { avisarAlturaDaBarra(); posicionarAlca() }
  // 每 10 分钟把停在自己首页的后台标签页刷新一次
  func ligarRelogio() {
    relogioAtualizar?.invalidate()
    relogioAtualizar = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in self?.atualizarAbasPorTras() }
  }
  // 关窗停表之后，窗口再出现要重新上表，否则后台标签页再也不刷新
  func windowDidBecomeKey(_ n: Notification) { if relogioAtualizar == nil { ligarRelogio() } }
  // 关窗不等于退出（applicationShouldTerminateAfterLastWindowClosed = false）：
  // 这里停掉定时器并暂停播放，不然窗口没了声音还在响、后台还在刷新
  func windowWillClose(_ n: Notification) {
    relogioAtualizar?.invalidate(); relogioAtualizar = nil
    relogio?.invalidate(); relogio = nil
    for v in paginas.values { pausarVideos(v) }
  }

  // ---------- 导航 ----------
  func webView(_ w: WKWebView, didCommit n: WKNavigation!) { avisarAlturaDaBarra(forcar: true, em: w) }
  func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
    avisarAlturaDaBarra(forcar: true, em: w)
    if w === web {
      marcarSecao()
      for t in [1.5, 5.0] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in self?.atualizarFotoConta() } }
    }
    // 订阅页加载完：开始在后台加载其它标签
    if !comecouPre && w === paginas[ABA_INICIAL] { comecouPre = true; comecarPreCarregamento() }
    else if w === carregandoPre { proximaPre() }
  }

  func webView(_ w: WKWebView, decidePolicyFor acao: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    guard let u = acao.request.url, acao.targetFrame?.isMainFrame ?? true else { decisionHandler(.allow); return }
    if u.scheme == "about" || u.scheme == "blob" || u.scheme == "data" { decisionHandler(.allow); return }
    // 经 YouTube /redirect 跳出去的外部链接：直接在系统浏览器打开目标
    if hostDeDentro(u.host), u.path == "/redirect",
       let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "q" })?.value,
       let fora = URL(string: q) {
      abrirForaDoApp(fora); decisionHandler(.cancel); return
    }
    // Shorts 按普通视频打开
    if hostDeDentro(u.host), u.path.hasPrefix("/shorts/") {
      let id = u.path.dropFirst("/shorts/".count).split(separator: "/").first.map(String.init) ?? ""
      decisionHandler(.cancel)
      w.load(URLRequest(url: URL(string: SITE + (id.isEmpty ? ABA_INICIAL : "/watch?v=" + id))!))
      return
    }
    if !hostDeDentro(u.host), u.scheme == "http" || u.scheme == "https" {
      abrirForaDoApp(u); decisionHandler(.cancel); return
    }
    decisionHandler(.allow)
  }

  // 新窗口（target=_blank）：YouTube / Google 留在 App 内，其余交给浏览器
  func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for acao: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    if let u = acao.request.url {
      if hostDeDentro(u.host) { w.load(URLRequest(url: u)) } else { abrirForaDoApp(u) }
    }
    return nil
  }

  func webViewWebContentProcessDidTerminate(_ w: WKWebView) { w.reload() }

  // ---------- 测试模式：只有设置了环境变量 YT_DEPURAR=<目录> 才启用 ----------
  // <目录>/comando.js 会在页面里执行，结果写到 resultado.txt；
  // 空文件 <目录>/foto 会生成页面截图 foto.png；<目录>/ir.txt 里的地址会在页面内打开。
  var relogio: Timer?
  func ligarDepuracao() {
    guard let p = ProcessInfo.processInfo.environment["YT_DEPURAR"] else { return }
    let pasta = URL(fileURLWithPath: p)
    let fm = FileManager.default
    relogio = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      guard let self = self else { return }
      let ir = pasta.appendingPathComponent("ir.txt")
      if let s = try? String(contentsOf: ir, encoding: .utf8) {
        try? fm.removeItem(at: ir); self.abrir(s.trimmingCharacters(in: .whitespacesAndNewlines))
      }
      // aba.txt：切标签，等同点击工具栏；estado：把各页状态导出到 estado.txt
      let aba = pasta.appendingPathComponent("aba.txt")
      if let c = try? String(contentsOf: aba, encoding: .utf8) {
        try? fm.removeItem(at: aba); self.navegarAba(c.trimmingCharacters(in: .whitespacesAndNewlines))
      }
      let est = pasta.appendingPathComponent("estado")
      if fm.fileExists(atPath: est.path) {
        try? fm.removeItem(at: est)
        let linhas = self.paginas.map { c, v in "\(c) | carregando=\(v.isLoading) | url=\(v.url?.absoluteString ?? "-") | vista=\(v === self.web) | tema=\(v.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? "escuro" : "claro")" }
        let frente = self.fundo.subviews.last(where: { $0 is WKWebView }) as? WKWebView
        let nomeFrente = self.paginas.first(where: { $0.value === frente })?.key ?? "?"
        let texto = "abaAtual=\(self.abaAtual) frente=\(nomeFrente) modo=\(self.modoPre) fila=\(self.filaPre)\n" + linhas.sorted().joined(separator: "\n")
        try? texto.write(to: pasta.appendingPathComponent("estado.txt"), atomically: true, encoding: .utf8)
      }
      let cmd = pasta.appendingPathComponent("comando.js")
      if let js = try? String(contentsOf: cmd, encoding: .utf8) {
        try? fm.removeItem(at: cmd)
        self.web.evaluateJavaScript(js) { r, e in
          let texto = e.map { "ERRO: \($0)" } ?? "\(r ?? "nil")"
          try? texto.write(to: pasta.appendingPathComponent("resultado.txt"), atomically: true, encoding: .utf8)
        }
      }
      let pedido = pasta.appendingPathComponent("foto")
      if fm.fileExists(atPath: pedido.path) {
        try? fm.removeItem(at: pedido)
        self.web.takeSnapshot(with: nil) { img, _ in
          guard let img = img, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                let png = rep.representation(using: .png, properties: [:]) else { return }
          try? png.write(to: pasta.appendingPathComponent("foto.png"))
        }
      }
    }
  }
}

final class Delegado: NSObject, NSApplicationDelegate {
  var janela: Janela!

  func applicationDidFinishLaunching(_ n: Notification) {
    janela = Janela()
    montarMenu()
    janela.showWindow(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
  func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
  func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if !hasVisibleWindows { janela.showWindow(nil) }
    return true
  }

  func montarMenu() {
    let barra = NSMenu()
    func menu(_ titulo: String, _ itens: [NSMenuItem]) {
      let raiz = NSMenuItem(); let m = NSMenu(title: titulo)
      itens.forEach { m.addItem($0) }
      raiz.submenu = m; barra.addItem(raiz)
    }
    func item(_ t: String, _ a: Selector?, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command, alvo: AnyObject? = nil, tag: Int = 0) -> NSMenuItem {
      let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
      i.keyEquivalentModifierMask = mods; i.target = alvo; i.tag = tag
      return i
    }
    menu("Brisa", [
      item("关于 Brisa", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
      .separator(),
      item("隐藏 Brisa", #selector(NSApplication.hide(_:)), "h"),
      item("隐藏其他", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
      .separator(),
      item("退出 Brisa", #selector(NSApplication.terminate(_:)), "q"),
    ])
    menu("编辑", [
      item("撤销", Selector(("undo:")), "z"),
      item("重做", Selector(("redo:")), "z", [.command, .shift]),
      .separator(),
      item("剪切", #selector(NSText.cut(_:)), "x"),
      item("拷贝", #selector(NSText.copy(_:)), "c"),
      item("粘贴", #selector(NSText.paste(_:)), "v"),
      item("全选", #selector(NSText.selectAll(_:)), "a"),
      .separator(),
      item("在 YouTube 中搜索", #selector(Janela.focarBusca), "f"),
      { let i = item("在 YouTube 中搜索", #selector(Janela.focarBusca), "l"); i.isHidden = true; i.allowsKeyEquivalentWhenHidden = true; return i }(),
    ])
    var ver: [NSMenuItem] = SECOES.enumerated().map { i, s in
      item(s.nome, #selector(Janela.irParaSecao(_:)), "\(i + 1)", tag: i)
    }
    let abas = NSMenuItem(title: "工具栏标签页", action: nil, keyEquivalent: "")
    abas.submenu = janela.menuDeAbas()
    ver += [abas]
    ver += [.separator(), item("影院模式", #selector(Janela.alternarCinema), "c", [.command, .shift]),
            item("放大", #selector(Janela.aumentarZoom), "+"),
            { let i = item("放大 ", #selector(Janela.aumentarZoom), "="); i.isHidden = true; i.allowsKeyEquivalentWhenHidden = true; return i }(),
            item("缩小", #selector(Janela.diminuirZoom), "-"),
            item("实际大小", #selector(Janela.zoomNormal), "0"),
            .separator(),
            item("重新载入", #selector(Janela.recarregar), "r"),
            .separator(),
            item("全屏", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])]
    menu("显示", ver)
    menu("导航", [
      item("后退", #selector(Janela.voltar), "["),
      item("前进", #selector(Janela.avancar), "]"),
    ])
    let janelaMenu = NSMenu(title: "窗口")
    janelaMenu.addItem(item("最小化", #selector(NSWindow.performMiniaturize(_:)), "m"))
    janelaMenu.addItem(item("缩放", #selector(NSWindow.performZoom(_:))))
    let raizJanela = NSMenuItem(); raizJanela.submenu = janelaMenu; barra.addItem(raizJanela)
    NSApp.windowsMenu = janelaMenu
    NSApp.mainMenu = barra
  }
}

let app = NSApplication.shared
let delegado = Delegado()
app.delegate = delegado
app.setActivationPolicy(.regular)
app.run()
