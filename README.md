# Brisa

**真正属于你的信息流：只看你订阅的频道。**

在 Mac 上安安静静地看 YouTube。

![Brisa 打开在订阅页：网格里是已订阅频道的最新视频](docs/inscricoes.png)

Brisa 是一个原生 macOS 应用，把 YouTube 装进一个干净的窗口，风格向 Apple 自家 App 看齐：启动就是订阅信息流，Shorts 不出现，视频拿到应有的空间。在 macOS 26 上，顶部工具栏使用系统的 Liquid Glass。

> Brisa 与 YouTube、Google 均无关联。YouTube 是 Google LLC 的商标。本应用只是在自己的窗口里显示带你自己账号的 YouTube 网站。

## 功能

- **信息流优先。** 打开即是订阅频道的视频，按发布时间从新到旧排列，中间不再插入「最相关」推荐栏。
- **没有 Shorts。** 列表、搜索、频道页里的 Shorts 全部移除；Shorts 链接会以普通视频打开。
- **顶部工具栏标签页：** 订阅、稍后观看、推荐（YouTube 首页）、历史记录、播放列表、频道、音乐。用不到的可以隐藏。
- **YouTube Music 独立标签页。** 音乐标签用同一个账号打开 YouTube Music，自动带上登录态。切到其它标签时音乐继续播放；音乐标签在前台时，工具栏搜索会在 Music 里搜。
- **视频页更透气：** 播放器按视频比例铺满宽度，下面是简介和评论，右侧是推荐。推荐可以关掉，只留播放器和评论。
- **影院模式**（⌘⇧C）：窗口里只剩视频，玻璃质感控制条会自动淡出。
- **网格随窗口自适应：** 1 到 6 列。
- **浅色/深色主题**，以及 ⌘+ / ⌘− 调整界面缩放。
- **标签页预加载**（可选）：后台先把标签加载好，切换瞬间完成。每个已加载的标签页会占用数百 MB 内存，所以默认关闭。
- **账号只留在你的 Mac 上。** 登录用的是你自己的 Google 账号，在 App 内完成，只保存在本机。Brisa 不收集、不上传任何数据。

## 安装

需要 macOS 13（Ventura）或更新版本，Apple 芯片与 Intel 均支持。

### 下载现成的 App

1. 在 [Releases](../../releases) 页面下载 `Brisa-<版本>.zip`（也可以在 Actions 里下载最新构建产物）。
2. 解压，把 **Brisa** 拖进「应用程序」。
3. 首次打开时 macOS 会提示「无法验证开发者」（本 App 没有付费的 Apple 签名）。放行方法：先试着打开一次，然后到 **系统设置 > 隐私与安全性**，点「仍要打开」。

或者用终端去掉隔离标记：

```bash
xattr -dr com.apple.quarantine /Applications/Brisa.app
```

### 从源码编译

需要 Xcode 命令行工具（`xcode-select --install`）。

```bash
git clone https://github.com/zjlovezxy/Brisa.git
cd Brisa
./montar.sh
```

编译完成后会安装到 `/Applications` 并打开。自己在本机编译的 App 不会触发上面的安全提示。

其它用法：

```bash
./montar.sh --sem-abrir   # 编译并安装，但不自动打开
./montar.sh --pacote      # 编译并打包成 dist/Brisa-<版本>.zip，不安装
```

推送到 `main` 或在 Actions 页面手动触发时，GitHub Actions 会在 macOS 上跑一遍完整编译，并把 zip 作为构建产物上传；打 `v*` 标签还会自动建 Release。

## 快捷键

| 快捷键 | 作用 |
|---|---|
| ⌘1 到 ⌘7 | 按工具栏顺序打开对应标签页 |
| ⌘F 或 ⌘L | 搜索 |
| ⌘[、⌘] | 后退 / 前进 |
| ⌘R | 重新载入 |
| ⌘⇧C | 影院模式 |
| ⌘+、⌘−、⌘0 | 增大 / 减小 / 还原界面大小 |
| ⌃⌘F | 全屏 |

影院模式下：空格暂停/播放，← 和 → 前后跳 10 秒，Esc 退出，双击进入全屏。

## 设置

工具栏右侧头像按钮里是 **App 设置**：工具栏标签页、主题、评论旁的推荐视频、界面大小、标签页预加载（重启后生效）。

## 实现方式（给要改代码的人）

- `fonte/main.swift`：窗口、顶部工具栏、菜单、每个标签一个页面、预加载。
- `web/estilo.css`：叠在 YouTube 之上的视觉样式。
- `web/tela.js`：页面内的行为规则（去 Shorts、剧院模式、影院模式、切换主题）。
- `montar.sh`：分别编译 Intel 与 Apple Silicon 再合成通用包并安装；加 `--pacote` 则在 `dist/` 下生成 `.zip`。

YouTube 会时不时改版。东西坏了，通常改 `estilo.css` 或 `tela.js` 就能修好。

想在不看界面的情况下调试，用 `open --env YT_DEPURAR=<目录> /Applications/Brisa.app` 启动：

- `<目录>/comando.js` 会在页面里执行，结果写到 `resultado.txt`；
- 建一个空文件 `<目录>/foto`，会得到截图 `foto.png`；
- `<目录>/ir.txt` 里写地址，会在页面内打开；
- `<目录>/aba.txt` 里写标签路径，等同点击工具栏；
- 建一个空文件 `<目录>/estado`，各页状态会导出到 `estado.txt`。

## 已知限制

- **完全依赖 YouTube 的页面结构。** 样式和规则都写在 `ytd-*` 这些内部组件上，YouTube 大改版时可能需要跟着修。
- **登录态和普通浏览器一样落盘。** Cookie 存在 `~/Library/WebKit/app.brisa.mac`，没有额外加密（App 未沙盒化）。公用电脑上建议用完就退出登录。
- **未公证、未签名。** 只有本机临时签名，所以首次打开要走一次「隐私与安全性」放行。
- **服务条款边界。** 以自定义 UA 打开网页版 YouTube 属于灰色地带，账号若被限制与本项目无关。

## 1.2.0 变更

- 修复：发布版本里不再无条件打开 Web 检查器（`isInspectable`），只有设置了 `YT_DEPURAR` 时才开。
- 修复：私有 KVC `drawsBackground` 调用前先检查 `responds(to:)`，避免系统版本变化时抛 `NSUnknownKeyException`。
- 修复：⌘L 不再靠一个带尾随空格的「隐藏」菜单项注册。
- 修复：`textoJS` 不再用 `try!`，注入失败时退化为空字符串。
- 修复：丢弃标签页时一并注销 KVO 观察者、断开 delegate、停止加载，避免泄漏。
- 修复：后台刷新明确跳过音乐标签，不再依赖路径判断「碰巧」避开它。
- 修复：搜索改用 `URLComponents`/`URLQueryItem` 构造，不再手工替换 `&` 和 `+`。
- 修复：窗口关闭时停掉定时器并暂停播放；窗口重新出现时恢复后台刷新定时器。
- 修复：补上 `applicationSupportsSecureRestorableState`。
- 修复：预加载菜单里内存占用的说法前后不一致，统一为「数百 MB」。
- 本地化：界面、菜单、注释、文档全部改为简体中文（`CFBundleDevelopmentRegion` = `zh-Hans`）。
- 工程：新增 GitHub Actions 编译流水线（含 `plutil -lint`、`node --check`、双架构产物与 Release 发布）。

## 许可

[MIT](LICENSE)。随意使用、复制、修改。

本项目是 [pinhoco/Brisa](https://github.com/pinhoco/Brisa) 的派生版本（fork），在原作者代码基础上修缺陷并做简体中文本地化。原项目版权归原作者所有。
