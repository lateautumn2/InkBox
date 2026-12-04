# 墨匣 InkBox 在线阅读开发规格

设计以[画板 02、08–13](../design/ink_wash/boards.html)和[交互原型](../design/ink_wash/prototype.html)为准。Flutter 实现从导航与现有功能迁移开始，再接入两套书源引擎。原型里的书源、延迟、正文和操作结果都是演示数据。

## 导航与页面

| 入口 | 路由 | 页面结构及验收 |
|---|---|---|
| 书架 | `/bookshelf`，`?kind=manga` 直达漫画 | 标题「书架」，下方为「书籍 / 漫画」和当前书架选择器。当前书架中的作品共用列表，保留排序、阅读位置和批量标记。快捷导入直接选文件，首次提示选择工作目录。 |
| 在线 | `/online` | 在线书架展示全部已加入的书籍、来源、进度和更新状态。右上角按钮打开聚合搜索。默认搜索全部已启用且支持搜索的书源，也可按名称勾选一个或多个来源。 |
| 发现 | `/discover` | 选择已启用且支持发现的书源，上下两行横向标签分别展示主分类和当前组的子分类，书单紧随其后。书源定义的筛选控件与动作继续可用。 |
| 设置 | `/settings` | 首页依次显示「书架管理」「阅读与同步」「外观与语言」。书架管理下的「导入管理」和「书源管理」分别打开 `/settings/import` 和 `/settings/sources`。原有文件扫描、导入历史、书源检测、同步及外观设置均可从这些入口触达。 |

- 手机的墨条坞和宽屏侧栏使用同一顺序与选中逻辑。四个菜单首页只显示标题和必要的操作，标题下移除描述文案与其占位。详情、空状态、失败原因和导入说明按需保留。
- 精确路径 `/manga`、`/import`、`/mine` 分别重定向到 `/bookshelf?kind=manga`、`/settings/import`、`/settings`。旧链接 `/settings?tab=import` 和 `/settings?tab=sources` 分别转入对应管理页。现有媒体详情和阅读器深链继续工作，返回时恢复原入口和列表位置。[应用路由](../../app/lib/core/navigation/app_router.dart)
- [BookshelfPage](../../app/lib/features/bookshelf/bookshelf_page.dart) 与 [MangaShelfPage](../../app/lib/features/mangashelf/manga_shelf_page.dart) 共用书架外壳，保留原有 provider 和本地媒体逻辑。[MinePage](../../app/lib/features/mine/mine_page.dart) 与 [ImportHubPage](../../app/lib/features/importer/import_hub_page.dart) 抽出可嵌入的内容，设置页统一提供页头与安全区。导入历史或成功结果跳转时，书籍打开书籍分段，漫画打开漫画分段。更新 `app_zh.arb`、`app_en.arb`、`app_ja.arb` 及生成文件。
- 按[主题规格](../design/ink_wash/README.md)复用现有主题令牌和浮层组件。宣白、玄墨下保持正文和封面为实面，墨条坞、来源卡和面板按琉璃开关及系统减少透明度设置切换。用实际设备核对玻璃叠层、对比度和滚动表现。

## 兼容依据

| 体系 | 资料 | 用途 |
|---|---|---|
| 阅读 3.0 | [Legado 规则教程](https://mgz0227.github.io/The-tutorial-of-Legado/Rule/source.html) | 规则组合、请求模板、解析及分页约定 |
| 阅读 3.0 | [书源生成 skill 与示例](https://github.com/Narylr350/book-source-creator-skill/tree/2be0299af2dd943bf3b7dfea4c79389424e14d3f/legado-book-source-generator)、[CSS 分页样本](https://github.com/Narylr350/book-source-creator-skill/blob/2be0299af2dd943bf3b7dfea4c79389424e14d3f/legado-book-source-generator/examples/pattern-css-pagination/book-source.json)、[合集实样](https://www.yckceo.com/yuedu/shuyuan/content/id/8175.html) | JSON 字段、组合规则和导入链接样例 |
| 轻悦时光 | [官方 README](https://github.com/autobcb/qysg/blob/9275f48458f2e58a433481b5c6b15242752ac27f/README.md)、[官方书源技能包与 HTML 示例](https://github.com/autobcb/source-skills/tree/70d5ef06e7c8f79b931089e30718060edbca9c76) | 书源函数、宿主桥接与 HTML 产物 |
| 轻悦时光 | [社区规则提取](https://github.com/oevery/qysg/blob/b77001fd0c7b79484b6b66db2e1c00cb880a8f68/docs/reference/app/%E4%B9%A6%E6%BA%90%E8%A7%84%E5%88%99%E8%AF%B4%E6%98%8E.md)、[App 协议](https://github.com/oevery/qysg/blob/b77001fd0c7b79484b6b66db2e1c00cb880a8f68/src/app/protocol.ts)、[索引生成](https://github.com/oevery/qysg/blob/b77001fd0c7b79484b6b66db2e1c00cb880a8f68/src/node/build.ts)、[合集实样](https://www.yckceo.com/qysg/shuyuan/content/id/244.html) | 发现扩展控件、调用签名、`all.json` 和内嵌 HTML 样例 |

上游书源以原始载荷保存。墨匣只归一化界面所需的元数据、能力与执行结果。未知字段需原样保留，遇到未实现的规则或桥接调用时按能力返回具体错误。兼容范围以通过的样例和对应上游版本为准。

## 导入、覆盖与书源管理

1. 网络链接、用户主动读取的剪贴板和本地文件走同一个预览流程。粘贴入口接受 HTTP(S) 原始地址以及合集站已验证的 `legado://import/bookSource?src=…`（阅读 R）、`yuedu://booksource/importonline?src=…` 和 `qread://import/auto?src=…`，提取一次 `src` 后再验证目标。原生深链注册与粘贴解析各自验收，避免影响已安装的其他阅读器。
2. Legado 识别 `bookSourceUrl`、`bookSourceName` 与原生规则字段，保留搜索和发现之外的字段。轻悦 JSON 识别带 `html` 的记录，其值可以是内嵌页面源码，也可以指向书源 HTML。轻悦社区索引生成数组，合集中也可见单源记录。导入可兼容有效单对象与数组，按条报告无效项，协议提示与实际文件冲突时提示用户。索引里的 HTML 链接以索引地址为相对路径基准。直接提供 HTML 时，有受验证的来源身份才合并到现有条目。
3. 轻悦索引已核实字段为 `bookSourceUrl`、`bookSourceName`、`bookSourceGroup`、`enabled`、`enabledExplore`、`help`、`login`、`author`、`html`。直接 HTML 可能只有页面标题和脚本，预览可用文档标题及导入来源标识展示。来源身份与网站地址分开记录，书源地址需保留路径与查询参数。
4. 导入预览只解析文档，不执行书源脚本。预览列出引擎、有效项、不可用项和覆盖提示。确认后对选中有效项做事务写入。同引擎同身份覆盖原定义并保留稳定 ID、关联书籍与本机启停状态，跨引擎允许相同 `bookSourceUrl`。覆盖后刷新能力和检测状态，清理或标记旧版本缓存。取消、重复提交及部分解析失败均不得破坏已有记录。
5. 书源页以徽标区分「阅」「轻」。检测使用该源已支持的操作，并显示成功、超时、网络失败、解析失败或不支持及最近检测时间。未启用的源不参与自动搜索或发现，已有书和缓存仍能打开。根据上游样本保存登录与帮助能力，界面只启用已实现的操作。

## 引擎接口与执行约定

业务层按书源调用 `search`、`detail`、`toc`、`content`、`discoverEntries`、`discoverBooks`。共享结果携带书源 ID、引擎、原生书籍或章节标识和展示字段。请求取消、超时、分页、解码失败、能力缺失通过统一错误模型传给 UI。解析器、HTTP 传输和 WebView 宿主按引擎适配，可注入测试替身。

### Legado

- `searchUrl` + `ruleSearch` 取搜索列表，`exploreUrl` + `ruleExplore` 取发现分类和结果，`ruleBookInfo`、`ruleToc`、`ruleContent` 依次取详情、目录、正文。发现先支持样例中的 `名称::地址`，复合分类配置以教程及 fixture 为准。
- 按规则位点实现 CSS / 默认规则、XPath、JSONPath、正则替换及 JS 片段等实证语法，保留组合规则的执行顺序和上下文。处理 `{{key}}`、`{{page}}`、请求选项、相对地址、重定向后的基址、字符编码、`nextTocUrl`、`nextContentUrl`。分页去重、检测循环、设置预算，并防止读到下一章时继续拼成当前章。
- 先用「搜索 → 详情 → 目录 → 正文」完整样例确定支持矩阵。样例中同时出现规则组合和 JS，执行不支持的分支要显式返回诊断。保留 `loginUrl`、`loginUi`、`customButton`、`eventListener` 等原生字段，扩展能力按真实样例单列验收。

### 轻悦时光

| App 调用 | 输入 | 上游返回 |
|---|---|---|
| `search` / `find` | 关键词或分类 URL，页码从 1 开始 | `Book[]` 的 JSON 字符串，无下一页时用 `[]` |
| `info` | `bookUrl` | `Book` 的 JSON 字符串 |
| `chapter` | `tocUrl`，兼容可选 `bookurl` | `Chapter[]` 的 JSON 字符串 |
| `content` | 目录项的 `chapterId`，兼容可选 `bookurl`、`index` | 正文字符串 |
| `getfinds` | 无 | `Find[]` 的 JSON 字符串 |

- `Book.bookUrl` 标识源内书籍，`Chapter.chapterId` 是调用参数，保留其原值。卷名是分隔行。`isVip && !isPay` 标出购买状态，购买流程接通前保持可辨识状态。简介的 `@html:` 与正文的图片语法由独立清洗与解析层处理，阅读界面只消费安全的展示数据。
- 发现 `type=0` 调用 `find`，`type=1` 带链接时以独立浏览视图打开。分组标题进入主分类栏，当前组的分类项、下拉框、输入框与动作按钮进入子分类栏。按文档保留 `chars`、`default`、`action` 与按标题写入源内缓存的语义。
- 运行源码后，按[官方桥接](https://github.com/autobcb/qysg/blob/9275f48458f2e58a433481b5c6b15242752ac27f/README.md)处理初始化信号 `CookieJar`，并按[社区桥接实现](https://github.com/oevery/qysg/blob/b77001fd0c7b79484b6b66db2e1c00cb880a8f68/src/app/bridge.ts)核验 `http(method, url, body, headersJson, followRedirects, contentType)`、`cache.*`、`cookie.*` 的参数、大小写及返回约定。HTTP 响应包含 base64 `body`、文本 `data`、`headers`、`statusCode`、`statusMessage` 和 `method`。区分无人实现的 handler、运行失败和正常空结果。
- JS 书源和 Legado 脚本都以第三方代码处理。阅读 UI、书源运行环境和普通网页使用独立上下文。宿主桥接只开放书源所需的能力，按源隔离 Cookie、缓存与脚本状态。请求、重定向和子资源统一受限，阻止文件、本地服务及非允许协议访问，限制耗时和返回大小。所需外部脚本若不符合运行边界，明确显示源的兼容问题。回归验证导入预览无脚本执行、源间不可读取凭据、禁用源不继续发起后台任务。

## 搜索、阅读与换源

### 书源验证与登录

- 阅读会在前台打开书源指定的网站等待用户操作，轻悦的 `startBrowser` 也有手工操作后返回页面的约定。墨匣在搜索、发现、目录和在线正文识别到网站验证时，提供「前往验证」与「重试」。Android 的验证窗口显示实际域名。用户可在站内继续浏览，或对原 GET 页面选择「使用当前页重试」。这一操作将清理过的 HTML 交给这一次书源解析。返回键先后退网页历史，关闭网页后回到原处。验证、登录和发现外链均在同一书源的内置网页中打开。网站设置的验证 Cookie 留在该浏览会话内，其有效期和重新验证条件由网站决定。[阅读的前台验证实现](https://github.com/gedoor/legado/blob/5324dfcec337da96dac866c40efe4c442b30f9f0/app/src/main/java/io/legado/app/help/source/SourceVerificationHelp.kt#L68-L88) · [轻悦桥接契约](https://github.com/autobcb/qysg/blob/9275f48458f2e58a433481b5c6b15242752ac27f/README.md#L246-L257) · [Cloudflare 浏览器支持说明](https://developers.cloudflare.com/cloudflare-challenges/reference/supported-browsers/)
- 「设置 → 书源管理 → 书源登录」从原定义读取入口。Legado 普通 `loginUrl` 支持相对地址。轻悦在用户打开登录时调用 `getloginurl()`，按结果打开网站或自定义表单。网页会话按书源与定义版本保存。Android 优先使用 WebView 的多配置能力。设备缺少此能力时，独立浏览进程通过数据目录后缀分隔书源。窗口在加载完成、暂停及关闭时将 Cookie 写回。用户点「使用此登录会话」后，后续符合来源和路径条件的 HTTPS 请求可使用网站的账户 Cookie。「清除登录」可从同一菜单执行，并为下次访问创建新的浏览会话。仅用 Web Storage 表示账号的站点可能还需独立适配。[阅读的登录分流](https://github.com/gedoor/legado/blob/5324dfcec337da96dac866c40efe4c442b30f9f0/app/src/main/java/io/legado/app/ui/login/SourceLoginActivity.kt#L24-L31) · [轻悦登录定义](https://github.com/autobcb/qysg/blob/9275f48458f2e58a433481b5c6b15242752ac27f/README.md#L625-L634)
- 轻悦表单显示接收信息的 HTTPS 站点。当用户提交时，源内 `LoginInfo` 提供本次输入。可用的服务端会话值限于当前进程、书源和版本。任意 Legado `loginUi` 动作、注册和涉及跨站提交的自定义登录脚本仍需逐源适配。[轻悦表单字段](https://github.com/oevery/qysg/blob/b77001fd0c7b79484b6b66db2e1c00cb880a8f68/src/app/protocol.ts#L14-L25)
- 轻小说文库声明的 jQuery 3.x 静态库由安装包中的 3.7.1 提供。发布文件已核对发布方的 SHA-256，MIT 许可随资源分发。其他远端脚本和模块单独判定兼容性。[jQuery 官方发布清单](https://releases.jquery.com/jquery/)

### 搜索与书籍

- 搜索只向当前范围内可用的书源并发发出请求，按源展示进度、延迟和错误。用户可在输入关键词前选择书源，也可在搜索中更改范围。更改后使用上次提交的关键词重新搜索，丢弃旧请求迟到的结果。「加载更多」仅请求有下一页的成功书源，单源重试沿用失败的页码。搜索按规范化标题和作者合并同一作品，保留各源条目。作者缺失或版本无法确认时保留独立结果。
- 详情显示当前来源、候选源、目录和缓存状态。「加入书架」幂等地加入在线列表。「开始阅读」及选章可直接阅读，返回详情后再回到原入口。在线书使用与本地相同的排版、翻页、目录和主题能力，阅读菜单补来源和缓存状态。
- 换源先取目标目录并对齐原进度，优先按可核实的章节标题和章节序号匹配。歧义或目标缺章时让用户选章或保留原源。匹配后按正文是否一致决定重用、验证或重置字符偏移，保留原书身份和书签，未能对齐的定位不得指向错误章节。尝试失败前不提交源或进度变更。
- 完整章节缓存按书源、定义版本及原生章节标识隔离，写入成功后才显示「已缓存」。离线打开命中的缓存，未缓存章节提示联网重试。更新检查、角标与在线书架分类独立，上线时按目录快照比较新增章节，已读后更新计数。

- 在线书架、搜索、发现、详情和阅读目录共用封面缓存。按书源 ID、定义版本及封面地址保存原图字节。封面不可用时显示题签。Legado 封面沿用书源请求头和 URL 选项。
- 书架长按菜单与详情可下载该来源的全部可读章节。下载跳过已保存和未解锁章节。关闭面板后下载在应用内继续，再次打开可查看进度、取消或重试。设置中的缓存管理按图片字节数和目录、正文的 UTF-8 字节数统计，可分别清理，也可只清理一本书的当前来源。阅读位置和批注独立保存。
- 书源设置的默认值为预缓存 2 章、搜索并发 4、缓存并发 2。预缓存接受 0～100 章，设为 0 后仅按需读取。搜索并发为 1～16，封面和章节下载共用 1～12 个后台请求名额。需要运行 JavaScript 的请求在进入 Android 宿主前共用五个 WebView 名额，超出的请求按到达顺序等待。用户取消时可移除排队任务。

## Flutter 数据接入

- 数据库版本 7 在已有在线书源、作品、来源、目录和正文之上新增封面字节表与书源设置表。迁移保留既有离线内容。书源内部 ID 与作品内部 ID 保持稳定，源内作品按来源 ID 和上游书籍标识去重。本地书仍通过 `Books.filePath` 与 `contentHash` 定位。[AppDatabase](../../app/lib/data/db/app_database.dart)
- [BookContentLoader](../../app/lib/features/book_reader/book_paginator.dart) 负责本地目录和正文；在阅读入口提取可替换的数据接入，在线实现接入 `LoadedTocResult`、`LoadedBookChapter` 或其共用等价类型。梳理 [BookReaderPage](../../app/lib/features/book_reader/book_reader_page.dart) 的初始化、正反向预取、章节跳转、进度保存、批注查询和原生 PDF 分支，避免单改正文加载后其余入口仍依赖本地路径。可用应用内文件或数据库存储缓存，Flutter 分页器继续使用可复现的字符偏移。
- 在线书签、进度和暂未对齐的定位保存在其独立命名空间。当前 [WebDAV 服务](../../app/lib/features/webdav_sync/webdav_sync_service.dart) 和[本地备份](../../app/lib/features/settings/local_backup_service.dart)依赖本地媒体哈希及文件。首阶段的在线持久化范围为本机；后续单独版本化扩展同步与备份元数据，验证旧备份恢复、冲突和删除语义。凭据、会话与正文缓存不进入共享备份。

## 实现顺序与验收

| 阶段 | 交付 | 检查 |
|---|---|---|
| 1. 导航与主题 | 四入口、书架分段、设置分组与管理页、紧凑页头、主要屏幕宣白 / 玄墨 | 手机 / 宽屏、旧路由、本地书籍与漫画继续阅读、两类导入后的跳转、三语言、玻璃关闭 |
| 2. 书源与在线主链路 | 两种真实格式的导入、管理、独立引擎、聚合搜索、基础发现、详情、换源、文本阅读与缓存 | 每种引擎用有依据的原始格式覆盖导入、搜索、目录和正文。验证覆盖与幂等、分页终止、部分失败 / 取消、换源回滚、跨源缓存隔离、离线续读 |
| 3. 扩展能力 | 轻悦发现控件、更新检查、登录与付费、在线数据备份 / 同步、额外媒体和原型中的扫码入口 | 按具体上游样例和目标平台分别验收，每项标明已经验证的兼容边界 |

首批书源范围是文字阅读。漫画归入书架指现有本地漫画能力，在线漫画、听书和轻悦短剧按后续适配推进。设计未固定引擎依赖与宿主插件，实施先在目标平台验证隔离与兼容能力，再定选型。自动化用保存的响应或本地 fixture，合集用于格式验真与按需冒烟，应用不预置合集书源。

验证从 `app/` 执行项目的 `flutter analyze --no-fatal-infos` 和 `flutter test -r expanded`，Drift 更新后再生成代码并覆盖旧库迁移。使用有 WebView 支持的真实目标平台走一遍两个引擎的主链路，记录版本、实际样例、已覆盖语法和未支持能力。
