// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get onlinePlaybackTitle => '播放器';

  @override
  String get onlinePlaybackPreparing => '正在准备本集…';

  @override
  String get onlinePlaybackAndroidOnly => '在线听书和视频播放目前仅支持 Android。';

  @override
  String get onlinePlaybackFailed => '无法播放本集。';

  @override
  String get onlinePlaybackPlay => '播放';

  @override
  String get onlinePlaybackPause => '暂停';

  @override
  String get onlinePlaybackChapters => '剧集目录';

  @override
  String get onlinePlaybackAudio => '听书';

  @override
  String get onlinePlaybackVideo => '视频';

  @override
  String get syncAndBackupTitle => '同步与备份';

  @override
  String get sourceFilterCategory => '书源类别';

  @override
  String get sourceFilterStatus => '书源状态';

  @override
  String get sourceDisabledOnly => '已停用';

  @override
  String sourceDeleteConfirm(Object name) {
    return '确定删除书源「$name」？此书源的登录状态和缓存将清除。没有其他书源的书籍会从在线书架移除，并失去阅读进度。';
  }

  @override
  String get sourcePickerHint => '搜索书源、分组或网址';

  @override
  String get sourceOrderImported => '导入顺序';

  @override
  String get sourceOrderName => '书源名称';

  @override
  String get sourceOrderLatency => '响应最快';

  @override
  String get siteAddressUnsupported => '此网页需要有效的公开 HTTPS 地址。';

  @override
  String get siteAlreadyOpen => '已有书源网页打开，请先返回。';

  @override
  String get siteBack => '后退';

  @override
  String get siteForward => '前进';

  @override
  String get sourceBrowserUnsupported =>
      '无法启动内置网页。请检查 Android 系统 WebView 是否已启用并更新。';

  @override
  String get shelfDetailSelect => '多选';

  @override
  String get shelfDetailCache => '缓存书籍';

  @override
  String get shelfDetailLatest => '最新章节';

  @override
  String get shelfDetailIntro => '简介';

  @override
  String get onlineCacheTitle => '缓存管理';

  @override
  String get onlineCacheSourceSettings => '书源设置';

  @override
  String get onlineCacheTotal => '缓存总量';

  @override
  String get onlineCacheImages => '图片缓存';

  @override
  String get onlineCacheBooks => '书本缓存';

  @override
  String get onlineCacheCleanup => '缓存清理';

  @override
  String onlineCacheCovers(int count) {
    return '$count 张封面';
  }

  @override
  String onlineCacheCatalogs(int count) {
    return '$count 个目录';
  }

  @override
  String get onlineCachePrefetch => '预缓存章数';

  @override
  String get onlineCacheSearchThreads => '搜索线程';

  @override
  String get onlineCacheDownloadThreads => '缓存线程';

  @override
  String onlineCachePartial(int completed, int total, int failed) {
    return '已缓存 $completed/$total 章，$failed 章未能缓存。';
  }

  @override
  String get onlineCacheRetryMissing => '重试未缓存章节';

  @override
  String get onlineCacheDownload => '缓存全部可读章节';

  @override
  String get onlineCacheRemove => '清除已缓存的章节与目录';

  @override
  String get onlineCacheClearPrompt => '清除这部分缓存？';

  @override
  String get onlineCacheClearHint => '已下载的内容可重新获取。阅读进度和批注会保留。';

  @override
  String onlineCacheCount(int count) {
    return '已缓存 $count 章';
  }

  @override
  String get onlineCacheBookList => '已缓存书籍';

  @override
  String onlineCacheRange(int min, int max) {
    return '请输入 $min 到 $max 的整数';
  }

  @override
  String get onlineCacheFinished => '可读章节已缓存完成';

  @override
  String get onlineCacheStopped => '缓存已停止，已下载章节可离线阅读。';

  @override
  String get qyLoginFormTitle => '书源登录';

  @override
  String get qyLoginSubmit => '提交登录';

  @override
  String qyLoginSendTo(String origin) {
    return '提交后，此书源可将填写的信息发送到 $origin。';
  }

  @override
  String qyLoginButtonConfirm(String action, String origin) {
    return '允许此书源使用已填写的信息，在 $origin 执行「$action」？';
  }

  @override
  String get qyLoginFailed => '书源未能完成此次登录操作。';

  @override
  String get qyLoginUnconfirmed => '书源未返回登录结果。';

  @override
  String get qyLoginActionDone => '操作已完成';

  @override
  String get qyLoginOriginMissing => '此书源未声明可接收登录表单的 HTTPS 网站。';

  @override
  String get sourceOpenVerification => '前往验证';

  @override
  String get sourceWebsiteLogin => '书源登录';

  @override
  String get sourceForgetSession => '清除登录';

  @override
  String get sourceLoginCleared => '已清除此书源的网页登录状态';

  @override
  String get sourceLoginScriptOnly => '此书源要求专用登录脚本或表单，当前无法使用网页登录。';

  @override
  String get sourceReadDisplayed => '使用当前页重试';

  @override
  String get sourceUseAccount => '使用此登录会话';

  @override
  String get sourceReturnRetry => '返回重试';

  @override
  String get sourcePageNotReady => '请返回书源网站后再保存登录。';

  @override
  String get sourceVerificationPageNotReady => '原页面尚未加载成功。完成验证后再保存。';

  @override
  String get sourceLoginSaved => '已保存此书源的网页登录会话';

  @override
  String get settingsLibraryManagement => '书架管理';

  @override
  String get settingsImportManagement => '导入管理';

  @override
  String get settingsSourceManagement => '书源管理';

  @override
  String get shelfResume => '续读';

  @override
  String get shelfResumeComic => '续看';

  @override
  String get readerGestureLabel => '手势';

  @override
  String get readerTurnCurl => '卷曲';

  @override
  String get sourceEnabledOnly => '已启用';

  @override
  String get sourceFailed => '失效';

  @override
  String get sourceAutoDetect => '自动识别引擎';

  @override
  String get sourceLink => '网络链接';

  @override
  String get sourceScan => '扫码';

  @override
  String get onlineCheckUpdates => '检查更新';

  @override
  String get onlineNewChapters => '有新章';

  @override
  String get onlineNoNewChapters => '暂无新章';

  @override
  String get onlineLastChecked => '上次检查';

  @override
  String get onlineSearchActive => '搜索中';

  @override
  String get searchScopeAll => '全部书源';

  @override
  String searchScopeSelected(int count) {
    return '已选 $count 个书源';
  }

  @override
  String get searchScopeUnavailable => '所选书源已停用或不支持搜索';

  @override
  String get readerFormLabel => '阅读形态';

  @override
  String get readerPaperLabel => '纸墨';

  @override
  String get readerMarginLabel => '页边距';

  @override
  String get onlineBooksStat => '在线书';

  @override
  String get onlineSortAscending => '正序';

  @override
  String get onlineSortDescending => '倒序';

  @override
  String get onlineRetest => '重新测速';

  @override
  String get navOnline => '在线';

  @override
  String get navDiscover => '发现';

  @override
  String get shelfBooksSegment => '书籍';

  @override
  String get settingsGeneral => '通用';

  @override
  String get settingsSources => '书源';

  @override
  String get sourceImport => '导入书源';

  @override
  String get sourceCheck => '检测';

  @override
  String get sourceCheckAll => '检测全部';

  @override
  String get sourcePreview => '预览';

  @override
  String get sourceClipboard => '剪贴板';

  @override
  String get sourceFile => '本地文件';

  @override
  String get sourceInput => '书源链接、JSON 或 HTML';

  @override
  String get sourceImportHelp =>
      '可直接粘贴 HTTPS 书源文件地址、阅读或轻悦时光的一键导入链接，也可导入原始 JSON / HTML。';

  @override
  String get sourceWebPageHint => '链接打开的是普通网页。请复制书源文件的下载地址或一键导入链接。';

  @override
  String get sourceImportAddressHint => '请输入完整的公开 HTTP(S) 书源地址或一键导入链接。';

  @override
  String get sourceImportNonPublicAddress =>
      '此域名解析到非公网地址。请检查 DNS 或代理设置，再重试书源链接。';

  @override
  String get sourceEmpty => '尚未导入书源';

  @override
  String get sourceNoSearch => '没有已启用且支持搜索的书源';

  @override
  String get sourceImportNew => '新增';

  @override
  String get sourceImportUpdate => '更新';

  @override
  String get sourceImportUnchanged => '无需改动';

  @override
  String get sourceImportConflict => '已有书源已变化，请重新预览再导入。';

  @override
  String get sourceGroupActions => '当前可见书源操作';

  @override
  String sourceEnableShown(int count) {
    return '启用当前可见书源（$count）';
  }

  @override
  String sourceDisableShown(int count) {
    return '停用当前可见书源（$count）';
  }

  @override
  String get sourceToggleFailed => '无法更改所选书源的状态';

  @override
  String get sourceReplace => '覆盖';

  @override
  String get sourceUnavailable => '当前平台或书源不支持此能力';

  @override
  String get sourceCheckEmpty => '检测无结果';

  @override
  String get sourceCheckCancel => '停止检测';

  @override
  String get sourceCheckError => '未能完成书源检测';

  @override
  String get sourceHealthy => '可用';

  @override
  String get sourceTimeout => '超时';

  @override
  String get sourceNetwork => '网络失败';

  @override
  String get sourceVerification => '网站需要人工验证';

  @override
  String get sourceInvalid => '解析失败';

  @override
  String get sourceUnchecked => '未检测';

  @override
  String get sourceEnableDiscover => '启用发现';

  @override
  String get sourceNoDiscover => '没有已启用且支持发现的书源';

  @override
  String get sourceNoLogin => '当前书源未提供登录入口。';

  @override
  String get sourceSelect => '选择书源';

  @override
  String get onlineTitle => '在线阅读';

  @override
  String get onlineShelfTitle => '在线书架';

  @override
  String get onlineSearchHint => '搜书名或作者';

  @override
  String get onlineEmpty => '在线书架暂无书籍';

  @override
  String get onlineNoResults => '没有搜索结果';

  @override
  String get onlineAdd => '加入书架';

  @override
  String get onlineRemove => '移出书架';

  @override
  String get onlineAdded => '已加入在线书架';

  @override
  String get onlineRead => '开始阅读';

  @override
  String get onlineSwitch => '换源';

  @override
  String get onlineSelectChapter => '请选择目标章节';

  @override
  String get onlineCached => '已缓存';

  @override
  String get onlineUncached => '需联网读取';

  @override
  String get onlineLocked => '购买';

  @override
  String get onlineStop => '停止';

  @override
  String get onlineMore => '加载更多';

  @override
  String get onlineVolume => '卷';

  @override
  String get onlineCatalog => '目录';

  @override
  String get onlineOffline => '无法读取此章，请联网重试';

  @override
  String get themeXuanWhite => '宣白';

  @override
  String get themeXuanInk => '玄墨';

  @override
  String get appName => '墨匣 InkBox';

  @override
  String get navBooks => '书架';

  @override
  String get navManga => '漫画';

  @override
  String get navImport => '导入';

  @override
  String get navMe => '设置';

  @override
  String get cancel => '取消';

  @override
  String get confirm => '确定';

  @override
  String get save => '保存';

  @override
  String get create => '创建';

  @override
  String get delete => '删除';

  @override
  String get confirmDelete => '确认删除';

  @override
  String get edit => '编辑';

  @override
  String get rename => '重命名';

  @override
  String get close => '关闭';

  @override
  String get reset => '重置';

  @override
  String get search => '搜索';

  @override
  String get refresh => '刷新';

  @override
  String get copy => '复制';

  @override
  String get restore => '恢复';

  @override
  String get open => '打开';

  @override
  String get retry => '重试';

  @override
  String get clear => '清空';

  @override
  String get details => '详情';

  @override
  String get none => '无';

  @override
  String get loading => '加载中...';

  @override
  String get shelfGroupAll => '全部';

  @override
  String get shelfGroupReading => '在读';

  @override
  String get shelfGroupFinished => '已读完';

  @override
  String get defaultBookshelf => '默认书架';

  @override
  String get defaultMangaShelf => '默认漫画架';

  @override
  String get unknownAuthor => '未知作者';

  @override
  String get readyToRead => '准备阅读';

  @override
  String shelvesCountBadge(int count) {
    return '$count架';
  }

  @override
  String selectedCountBooks(int count) {
    return '已选 $count 本';
  }

  @override
  String selectedCountManga(int count) {
    return '已选 $count 部';
  }

  @override
  String get sortBy => '排序方式';

  @override
  String get sortLastRead => '按最近阅读';

  @override
  String get sortAddedAt => '按添加时间';

  @override
  String get sortTitle => '按书名';

  @override
  String get sortProgress => '按阅读进度';

  @override
  String get gridView => '网格视图';

  @override
  String get listView => '列表视图';

  @override
  String get searchBooks => '搜索书籍';

  @override
  String get searchBooksHint => '搜索书名或作者...';

  @override
  String get searchManga => '搜索漫画';

  @override
  String get searchMangaHint => '搜索漫画名或作者...';

  @override
  String get continueReading => '继续阅读';

  @override
  String get emptyLibraryBooks => '书架还是空的，导入你的第一本书吧';

  @override
  String emptyShelfBooks(String shelfName) {
    return '「$shelfName」暂无书籍';
  }

  @override
  String get emptyGroupBooks => '当前分组暂无书籍';

  @override
  String get importLocalBooks => '导入本地书籍';

  @override
  String get switchOtherShelf => '切换书架';

  @override
  String get emptyLibraryManga => '漫画架还是空的，前往导入添加吧';

  @override
  String emptyShelfManga(String shelfName) {
    return '「$shelfName」暂无漫画';
  }

  @override
  String get emptyGroupManga => '当前分组暂无漫画';

  @override
  String get importLocalManga => '导入本地漫画';

  @override
  String get shelfCouldNotLoad => '无法加载书架';

  @override
  String bookshelfLoadError(String error) {
    return '书架加载失败：$error';
  }

  @override
  String mangaShelfLoadError(String error) {
    return '漫画架加载失败：$error';
  }

  @override
  String get moveShelf => '移架';

  @override
  String get markFinished => '标为读完';

  @override
  String get markReading => '标为在读';

  @override
  String get removeBooks => '移除';

  @override
  String get markAllRead => '标为已读';

  @override
  String get resetUnread => '标为未读';

  @override
  String get removeManga => '移除';

  @override
  String moveBookSuccess(int count, String target) {
    return '已将 $count 本书移至「$target」';
  }

  @override
  String moveMangaSuccess(int count, String target) {
    return '已将 $count 部漫画移至「$target」';
  }

  @override
  String removeBooksTitle(int count) {
    return '移除选中的 $count 本书籍';
  }

  @override
  String removeMangaTitle(int count) {
    return '移除选中的 $count 部漫画';
  }

  @override
  String removeBookTitleSingle(String title) {
    return '移除《$title》';
  }

  @override
  String get removeArchiveOption => '移出书架（保留导入历史）';

  @override
  String get removeArchiveMangaOption => '移出漫画架（保留导入历史）';

  @override
  String get removePermanentOption => '彻底删除';

  @override
  String archivedBooksToast(int count) {
    return '已移出 $count 本书';
  }

  @override
  String deletedBooksToast(int count) {
    return '已彻底删除 $count 本书';
  }

  @override
  String get bookDetailsTitle => '书籍详情';

  @override
  String get mangaDetailsTitle => '漫画详情';

  @override
  String get notFoundBook => '未找到该书籍';

  @override
  String get notFoundManga => '未找到该漫画';

  @override
  String get movedShelfSuccess => '已修改所属书架';

  @override
  String get pinToShelf => '置顶';

  @override
  String get unpinFromShelf => '取消置顶';

  @override
  String get editMetadata => '编辑信息';

  @override
  String get bookTitleLabel => '书名';

  @override
  String get authorLabel => '作者';

  @override
  String get shelfBelongsTo => '所属书架';

  @override
  String get orCreateShelf => '或新建书架';

  @override
  String get readingStatusLabel => '阅读状态';

  @override
  String readingMinutesShort(int mins) {
    return '$mins 分钟';
  }

  @override
  String readProgressShort(String pct) {
    return '已读 $pct%';
  }

  @override
  String tocChaptersCount(int count) {
    return '章节目录 ($count)';
  }

  @override
  String get ascendingOrder => '正序';

  @override
  String get descendingOrder => '倒序';

  @override
  String get fullToc => '全部目录';

  @override
  String expandFullToc(int count) {
    return '查看全部 $count 章';
  }

  @override
  String get noTocFound => '未解析到目录章节';

  @override
  String get currentReadingTag => '当前';

  @override
  String txtRuleEncodingMeta(String rule, String encoding) {
    return '规则：$rule · 编码：$encoding';
  }

  @override
  String get smartAutoDetect => '自动识别';

  @override
  String get switchTocRule => '目录规则';

  @override
  String get switchEncoding => '文本编码';

  @override
  String get manageRuleLibrary => '规则库';

  @override
  String get selectTocRuleTitle => '选择目录识别规则';

  @override
  String get autoDetectRecommended => '智能自动识别';

  @override
  String ruleUnmatchedTag(String name) {
    return '$name（未匹配）';
  }

  @override
  String tocReloadedCount(int count) {
    return '已更新目录（$count 章）';
  }

  @override
  String tocNoMatchFallback(int count) {
    return '未匹配到章节，已按默认分段（$count 节）';
  }

  @override
  String get selectEncodingTitle => '选择文本编码';

  @override
  String get encodingAuto => '自动检测';

  @override
  String get encodingGb18030 => 'GB18030 / GBK';

  @override
  String get encodingBig5 => 'Big5';

  @override
  String encodingSwitched(String encoding) {
    return '已切换编码：$encoding';
  }

  @override
  String get annotationsTitle => '书签与划线';

  @override
  String get noAnnotationsHint => '暂无书签或划线笔记';

  @override
  String get noSavedBookmarks => '这本书还没有书签';

  @override
  String get noSavedHighlights => '这本书还没有划线或笔记';

  @override
  String get bookmarkTag => '书签';

  @override
  String get highlightNoteTag => '想法';

  @override
  String get highlightTag => '划线';

  @override
  String chapterLabelShort(int index) {
    return '第 $index 章';
  }

  @override
  String get localFileInfo => '本地文件';

  @override
  String pathLabel(String path) {
    return '路径：$path';
  }

  @override
  String fingerprintLabel(String hash) {
    return '指纹：$hash';
  }

  @override
  String get readerEpubExtras => '插图与脚注';

  @override
  String get readerEpubIllustrations => '插图';

  @override
  String readerEpubIllustration(int number) {
    return '插图 $number';
  }

  @override
  String get readerEpubIllustrationUnavailable => '无法打开这张插图';

  @override
  String get readerEpubFootnotes => '脚注';

  @override
  String get readerSearchBody => '搜索正文';

  @override
  String get readerSearchBodyHint => '输入正文关键词';

  @override
  String get readerSearchBodyEmpty => '没有找到匹配的正文';

  @override
  String get readerSearchBodyPartial => '部分章节无法读取，已显示可搜索的结果';

  @override
  String get readerSearchBodyLimit => '最多显示前 100 条结果，请缩小搜索范围';

  @override
  String get readerSearchBodyUnavailable => '暂时无法读取本书正文';

  @override
  String get searchChapterHint => '搜索章节...';

  @override
  String get noMatchingChapters => '未找到匹配章节';

  @override
  String get mangaDefaultModeLabel => '阅读方向';

  @override
  String get smartCropLabel => '智能白边裁切';

  @override
  String get splitWidePagesLabel => '跨页自动切分';

  @override
  String chaptersVolumeList(int count) {
    return '章节列表 ($count)';
  }

  @override
  String get unreadOnly => '仅未读';

  @override
  String get unreadOnlyActive => '仅未读 ✓';

  @override
  String get noChaptersMatchHint => '当前筛选下无章节';

  @override
  String get startReading => '开始阅读';

  @override
  String get readLabel => '已读';

  @override
  String pageOfTotalUnknown(int current, String total) {
    return '第 $current/$total 页';
  }

  @override
  String get markAllReadMenu => '全部标记已读';

  @override
  String get resetUnreadMenu => '全部重置未读';

  @override
  String get moveMangaShelfMenu => '修改所属漫画架';

  @override
  String get shelfNameExists => '名称已存在';

  @override
  String get shelfRenameConflict => '名称未变更或已存在';

  @override
  String deleteShelfTitle(String name) {
    return '删除「$name」';
  }

  @override
  String deleteShelfConfirm(String fallback) {
    return '作品将移入「$fallback」，本地文件保留。';
  }

  @override
  String get createShelfTitle => '新建书架';

  @override
  String get createMangaShelfTitle => '新建漫画架';

  @override
  String get renameShelfTitle => '重命名书架';

  @override
  String get renameMangaShelfTitle => '重命名漫画架';

  @override
  String get shelfNameLabel => '名称';

  @override
  String get newNameLabel => '新名称';

  @override
  String get switchBookshelfTitle => '切换书架';

  @override
  String get switchMangaShelfTitle => '切换漫画架';

  @override
  String get multiShelfManagerTitle => '书架与漫画架';

  @override
  String get bookshelfTab => '书架';

  @override
  String get mangaShelfTab => '漫画架';

  @override
  String get defaultShelfBadge => '默认';

  @override
  String shelfItemCountBook(int count) {
    return '$count 本';
  }

  @override
  String shelfItemCountManga(int count) {
    return '$count 部';
  }

  @override
  String get inUseLabel => '当前';

  @override
  String get moveToShelfTitleBook => '移至书架';

  @override
  String get moveToShelfTitleManga => '移至漫画架';

  @override
  String get orCreateAndMoveBook => '或新建书架并移入';

  @override
  String get orCreateAndMoveManga => '或新建漫画架并移入';

  @override
  String get shelfExampleBook => '例如：历史、随笔';

  @override
  String get shelfExampleManga => '例如：连载、完结';

  @override
  String get mineTitle => '设置';

  @override
  String get appearanceSettings => '外观与主题';

  @override
  String get themePresets => '主题预设';

  @override
  String get colorThemeLabel => '色彩模式';

  @override
  String get themeCrispLight => '澄白日间';

  @override
  String get themeDarkTheater => '暗夜剧场';

  @override
  String get themeOledBlack => 'OLED 纯黑';

  @override
  String get themeFollowSystem => '跟随系统';

  @override
  String get dynamicColorTitle => 'Material You 取色';

  @override
  String get dynamicColorSubtitle => '跟随系统壁纸强调色';

  @override
  String get appLanguageTitle => '语言 / Language';

  @override
  String get languageSystem => '跟随系统';

  @override
  String get languageZh => '简体中文';

  @override
  String get languageEn => 'English';

  @override
  String get languageJa => '日本語';

  @override
  String get statBooks => '藏书';

  @override
  String get statReading => '在读';

  @override
  String get statFinished => '读完';

  @override
  String get statMinutes => '分钟';

  @override
  String get sectionAppearanceLanguage => '外观与语言';

  @override
  String get sectionReadingSync => '阅读与同步';

  @override
  String get multiShelfManagerMenu => '多书架管理';

  @override
  String multiShelfSummary(int books, int manga) {
    return '书架 $books · 漫画架 $manga';
  }

  @override
  String get ttsMenuTitle => 'TTS 语音朗读';

  @override
  String ttsMenuSummaryLocal(String rate) {
    return '系统引擎 · ${rate}x';
  }

  @override
  String ttsMenuSummaryOnline(String name, String rate) {
    return '在线语音 · $name · ${rate}x';
  }

  @override
  String get tocRulesMenuTitle => 'TXT 目录规则';

  @override
  String tocRulesMenuSummary(int enabled, int total) {
    return '$enabled / $total 启用';
  }

  @override
  String get webdavMenuTitle => 'WebDAV 同步';

  @override
  String get webdavUnconfigured => '未配置';

  @override
  String get importHubTitle => '导入中心';

  @override
  String get rescanFolders => '重新扫描';

  @override
  String get supportedFormats => '支持格式';

  @override
  String supportedFormatsBooks(String formats) {
    return '书籍：$formats';
  }

  @override
  String supportedFormatsManga(String formats) {
    return '漫画：$formats';
  }

  @override
  String get supportedFormatsImageFolder => '图片文件夹';

  @override
  String get pickLocalFiles => '选择本地文件';

  @override
  String get addAndScanFolder => '扫描工作目录';

  @override
  String get importOptions => '导入选项';

  @override
  String get smartAutoClassify => '智能分拣书漫';

  @override
  String get overwriteDuplicates => '覆盖已存在文件';

  @override
  String watchedFoldersTitle(int count) {
    return '监听目录 ($count)';
  }

  @override
  String get formatAll => '全部';

  @override
  String get formatComicArchive => '漫画';

  @override
  String importHistoryTitle(int count) {
    return '导入历史 ($count)';
  }

  @override
  String get historyAll => '全部';

  @override
  String get historyArchived => '已移出';

  @override
  String get historyOnShelf => '在架';

  @override
  String get noImportHistory => '暂无导入记录';

  @override
  String get noMatchingHistory => '当前筛选下无记录';

  @override
  String get fileMissingBadge => '缺失';

  @override
  String get archivedBadge => '已移出';

  @override
  String get onShelfBadge => '在架';

  @override
  String get restoreToShelf => '入架';

  @override
  String get readNow => '阅读';

  @override
  String get permanentDeleteTitle => '彻底删除';

  @override
  String permanentDeleteConfirm(String title) {
    return '确定彻底删除《$title》？将清除记录与本地缓存，无法恢复。';
  }

  @override
  String deletedForeverToast(String title) {
    return '已彻底删除《$title》';
  }

  @override
  String fileMissingReimportToast(String title) {
    return '《$title》文件不存在，请重新导入';
  }

  @override
  String restoredToShelfToast(String title) {
    return '已恢复《$title》到书架';
  }

  @override
  String folderScanDoneToast(int count) {
    return '扫描完成：发现 $count 个文件';
  }

  @override
  String importResultSummary(int books, int manga) {
    return '导入完成：书籍 +$books，漫画 +$manga';
  }

  @override
  String importResultSkipped(int count) {
    return '，重复 $count';
  }

  @override
  String importResultFailed(int count) {
    return '，失败 $count';
  }

  @override
  String get viewBookshelf => '查看书架';

  @override
  String get viewMangaShelf => '查看漫画';

  @override
  String get lastImportResultTitle => '导入结果';

  @override
  String get collapseLabel => '收起';

  @override
  String importedStatus(String title) {
    return '已入架：《$title》';
  }

  @override
  String repairedStatus(String title) {
    return '已更新：《$title》';
  }

  @override
  String duplicateStatus(String title) {
    return '已在架：《$title》';
  }

  @override
  String get overwriteReimport => '覆盖';

  @override
  String overwriteSuccessToast(String title) {
    return '已覆盖更新《$title》';
  }

  @override
  String overwriteFailedToast(String error) {
    return '覆盖失败：$error';
  }

  @override
  String selectedCandidatesCount(int count) {
    return '已选 $count 项';
  }

  @override
  String importToShelfCount(int count) {
    return '导入 ($count)';
  }

  @override
  String get switchToBook => '改书';

  @override
  String get switchToComic => '改漫';

  @override
  String get classifiedAsBook => '书籍';

  @override
  String get classifiedAsComic => '漫画';

  @override
  String historyBookSubtitle(String author, int pct) {
    return '$author · $pct%';
  }

  @override
  String historyMangaSubtitle(String author, int chapters) {
    return '$author · $chapters 话';
  }

  @override
  String get emptyChapterPlaceholder => '（本章节暂无正文内容）';

  @override
  String get firstPageToast => '已是第一页';

  @override
  String get lastPageToast => '已是最后一页';

  @override
  String get chapterFinishedToast => '本话已读完';

  @override
  String get bookmarkAddedToast => '已添加书签';

  @override
  String get bookmarkRemovedToast => '已取消书签';

  @override
  String get addBookmarkTooltip => '添加书签';

  @override
  String get removeBookmarkTooltip => '取消书签';

  @override
  String get highlightNotesTooltip => '划线笔记';

  @override
  String get ttsListenTooltip => '听书';

  @override
  String get originalPdf => '原版 PDF';

  @override
  String get textReflow => '文本重排';

  @override
  String get prevChapter => '上一章';

  @override
  String get nextChapter => '下一章';

  @override
  String get readerTabToc => '目录';

  @override
  String get readerFormEbook => '电子书';

  @override
  String get readerFormBound => '仿真';

  @override
  String get readerBoundPinchHint => '双指捏合 · 回到电子书';

  @override
  String get readerTabDark => '夜间';

  @override
  String get readerTabLight => '日间';

  @override
  String get readerTabStyle => '排版';

  @override
  String get readerTabTurn => '翻页';

  @override
  String get readerTabMore => '更多';

  @override
  String get paperWhite => '素白';

  @override
  String get paperIvory => '轻象牙';

  @override
  String get paperSage => '青瓷';

  @override
  String get paperDark => '墨灰夜';

  @override
  String get paperOled => '纯黑夜';

  @override
  String get turnSimulation => '仿真';

  @override
  String get turnCover => '覆盖';

  @override
  String get turnSlide => '滑动';

  @override
  String get turnScroll => '滚动';

  @override
  String get layoutModeLabel => '版面';

  @override
  String get layoutAuto => '自适应';

  @override
  String get layoutSingle => '单页';

  @override
  String get layoutDual => '双页';

  @override
  String get fontSizeLabel => '字号';

  @override
  String get lineHeightLabel => '行距';

  @override
  String get paragraphSpacingLabel => '段距';

  @override
  String get firstLineIndentLabel => '首行缩进';

  @override
  String get chineseOriginal => '原字';

  @override
  String get chineseTrad => '繁體';

  @override
  String get chineseSimp => '简体';

  @override
  String get tapZoneLabel => '点击区';

  @override
  String get tapZoneStandard => '常规左右';

  @override
  String get tapZoneLeftHand => '左手单手';

  @override
  String get tapZoneRightHand => '右手单手';

  @override
  String get tapZoneCustom => '自定义';

  @override
  String get autoScrollLabel => '自动滚屏';

  @override
  String get startAutoScroll => '开启';

  @override
  String get stopAutoScroll => '停止';

  @override
  String get autoScrollReachedEnd => '已滚屏至末尾';

  @override
  String get volumeKeyPaging => '音量键翻页';

  @override
  String get keepScreenOn => '保持常亮';

  @override
  String get edgeBrightnessGesture => '边缘滑动调亮度';

  @override
  String brightnessIndicator(int pct) {
    return '亮度 $pct%';
  }

  @override
  String get ttsSettingsBtn => 'TTS 设置';

  @override
  String get purificationBtn => '正文净化';

  @override
  String get exportNotesBtn => '导出笔记';

  @override
  String exportNotesSuccess(int count) {
    return '已复制 $count 条笔记到剪贴板';
  }

  @override
  String get purificationDialogTitle => '添加正文净化规则';

  @override
  String get purificationPatternLabel => '过滤文本或正则';

  @override
  String get purificationPatternHint => '例如：请收藏本站.*';

  @override
  String get purificationReplacementLabel => '替换为（留空删除）';

  @override
  String get purificationReplacementHint => '留空即删除';

  @override
  String get addAndApply => '添加';

  @override
  String get highlightAction => '划线';

  @override
  String get writeNoteAction => '写想法';

  @override
  String get editNoteAction => '改想法';

  @override
  String get deleteHighlightAction => '删除划线';

  @override
  String get highlightSavedToast => '已添加划线';

  @override
  String get noteSavedToast => '已保存想法';

  @override
  String get highlightDeletedToast => '已删除划线';

  @override
  String get copiedToast => '已复制';

  @override
  String get addNoteTitle => '添加想法';

  @override
  String get editNoteTitle => '编辑想法';

  @override
  String get yourNoteLabel => '想法内容';

  @override
  String get yourNoteHint => '写下此刻批注...';

  @override
  String get saveHighlightNote => '保存';

  @override
  String get pdfBitmapNoHighlightToast => '原版 PDF 暂不支持划线，请先切换文本重排';

  @override
  String get noHighlightableTextToast => '当前页面无可划线文本';

  @override
  String get pdfUnsupportedPlatform => '当前平台不支持 PDF 位图渲染，请切换文本重排';

  @override
  String scrollModeLabel(int cur, int total) {
    return '第 $cur/$total 章 · 滚动';
  }

  @override
  String tocTabTitle(int count) {
    return '目录 ($count)';
  }

  @override
  String annotationsTabTitle(int count) {
    return '书签/划线 ($count)';
  }

  @override
  String get noAnnotationsReaderHint => '暂无书签与划线';

  @override
  String get endOfChapterHint => '本章完';

  @override
  String nextChapterHint(String title) {
    return '下一章：$title';
  }

  @override
  String notePrefix(String note) {
    return '想法：$note';
  }

  @override
  String get mangaReadingModeRtl => '从右到左';

  @override
  String get mangaReadingModeLtr => '从左到右';

  @override
  String get mangaReadingModeWebtoon => '条漫滚动';

  @override
  String get mangaReadingModeDual => '双页拼接';

  @override
  String get mangaScaleFitScreen => '适应屏幕';

  @override
  String get mangaScaleFitWidth => '适应宽度';

  @override
  String get mangaScaleFitHeight => '适应高度';

  @override
  String get mangaScaleOriginal => '原始尺寸';

  @override
  String get mangaTapLShaped => 'L型单手';

  @override
  String get mangaTapEdge => '左右边缘';

  @override
  String get mangaTapKindle => 'Kindle';

  @override
  String get mangaTapDisabled => '仅滑动';

  @override
  String get mangaBgBlack => '纯黑';

  @override
  String get mangaBgDarkGrey => '深灰';

  @override
  String get mangaBgCoolGrey => '冷灰';

  @override
  String get mangaBgWhite => '纯白';

  @override
  String get mangaTabMode => '阅读模式';

  @override
  String get mangaTabFilter => '图像滤镜';

  @override
  String get mangaTabGeneral => '常规';

  @override
  String get mangaAutoDualLandscape => '横屏自动双页';

  @override
  String get mangaCoverAlone => '封面首页独立单页';

  @override
  String get mangaAutoCrop => '智能白边裁切';

  @override
  String get mangaWarmFilter => '夜间暖色护眼';

  @override
  String get mangaGrayscaleFilter => '黑白对比增强';

  @override
  String get mangaDimmerLabel => '暗室调光';

  @override
  String get mangaCanvasBgLabel => '画布底色';

  @override
  String get mangaTapLayoutLabel => '点击翻页布局';

  @override
  String get mangaShowPageBadge => '显示底角页码';

  @override
  String get mangaNoImagesInChapter => '该章节暂无图片';

  @override
  String get mangaDecodeFailed => '页面解码失败';

  @override
  String get mangaToggleCropTooltip => '智能裁边';

  @override
  String get mangaToggleSettingsTooltip => '阅读设置';

  @override
  String get ttsSettingsTitle => 'TTS 语音设置';

  @override
  String get ttsResetToast => '已恢复默认配置';

  @override
  String get ttsModeLocal => '系统 TTS';

  @override
  String get ttsModeOnline => '在线 TTS';

  @override
  String get ttsSpeechRate => '语速';

  @override
  String get ttsSpeechPitch => '音调';

  @override
  String get ttsPitchLow => '低沉 0.8';

  @override
  String get ttsPitchNormal => '标准 1.0';

  @override
  String get ttsPitchHigh => '清亮 1.2';

  @override
  String get ttsAutoTurnPage => '自动翻页续读';

  @override
  String get ttsSleepTimer => '定时关闭';

  @override
  String get ttsTimerOff => '不限';

  @override
  String ttsTimerMinutes(int mins) {
    return '$mins 分钟';
  }

  @override
  String get ttsTimerChapterEnd => '播完本章';

  @override
  String get ttsEngineLabel => '系统引擎';

  @override
  String get ttsSystemDefaultEngine => '系统默认引擎';

  @override
  String get ttsLanguageLabel => '朗读语种';

  @override
  String get ttsLangSystem => '跟随系统';

  @override
  String get ttsLangZhCn => '中文（普通话）';

  @override
  String get ttsLangZhTw => '中文（台湾）';

  @override
  String get ttsLangZhHk => '中文（粤语）';

  @override
  String get ttsLangEnUs => 'English (US)';

  @override
  String get ttsLangJaJp => '日本語';

  @override
  String get ttsVoiceLabel => '发音人';

  @override
  String get ttsVoiceDefault => '跟随引擎默认';

  @override
  String get ttsVoiceOffline => '离线';

  @override
  String get ttsVoiceNetwork => '联网';

  @override
  String get ttsRefreshEngines => '刷新引擎列表';

  @override
  String get ttsPreviewBtn => '试听效果';

  @override
  String get ttsStopPreviewBtn => '停止试听';

  @override
  String get ttsOpenSystemSettings => '打开系统 TTS 设置';

  @override
  String get ttsNewProfile => '新建方案';

  @override
  String get ttsEditProfile => '编辑方案';

  @override
  String get ttsDeleteProfile => '删除方案';

  @override
  String get ttsImportLegado => '导入 Legado JSON';

  @override
  String get ttsProviderEdge => '微软大声朗读 (Edge)';

  @override
  String get ttsProviderAzure => '微软 Azure 官方语音';

  @override
  String get ttsProviderOpenAi => 'OpenAI 兼容';

  @override
  String get ttsProviderCustomHttp => '自定义 HTTP';

  @override
  String get ttsEdgeGatewayProtocolLabel => '网关协议';

  @override
  String get ttsEdgeGatewayGet => 'GET 参数 (tts-server)';

  @override
  String get ttsEdgeGatewayRaSsml => 'SSML POST (ms-ra-forwarder)';

  @override
  String get ttsAzureRegionLabel => '服务区域 (如 eastus / eastasia)';

  @override
  String get ttsCacheSettingsTitle => '缓存与预加载';

  @override
  String get ttsCacheEnableLabel => '开启在线音频缓存';

  @override
  String get ttsCacheMaxMbLabel => '缓存空间上限';

  @override
  String get ttsPrefetchCountLabel => '预加载句数';

  @override
  String get ttsPrefetchOff => '关闭';

  @override
  String ttsPrefetchUnit(int count) {
    return '$count 句';
  }

  @override
  String get readAloudLabel => '朗读';

  @override
  String get webdavDeviceNameLabel => '设备名称';

  @override
  String get readerLocalFileUnavailable => '本地文件不可用';

  @override
  String get readerBodyTitle => '正文';

  @override
  String get readerPrefaceTitle => '前言';

  @override
  String readerLocalFileMissing(String path) {
    return '找不到本地书籍文件 $path。请重新导入。';
  }

  @override
  String readerCoreUnavailable(String format) {
    return '本地解析引擎不可用，无法读取 $format 格式。';
  }

  @override
  String tocRulesImported(int count) {
    return '已导入 $count 条目录规则';
  }

  @override
  String get tocRulesNotFound => '未找到可导入的目录规则';

  @override
  String get tocRuleInvalidRegex => '正则表达式无效';

  @override
  String get tocRuleEmptyRegex => '请输入正则表达式';

  @override
  String get tocRuleMissingName => '请输入规则名称';

  @override
  String get tocRuleExampleLabel => '示例';

  @override
  String get tocRuleSampleText =>
      '楔子 雪夜\n漫天风雪。\n第一章 黑暗森林\n罗辑抬头望向星空。\n第 2 章 面壁者\n计划正式开始。\nChapter 1 Awakening\nA quiet valley.';

  @override
  String tocRuleTestMatches(int count) {
    return '匹配到 $count 个章节标题';
  }

  @override
  String get tapZoneSectionLabel => '翻页点击区域（点击格子可自定义）';

  @override
  String get tapActionPrev => '上一页';

  @override
  String get tapActionNext => '下一页';

  @override
  String get tapActionMenu => '菜单';

  @override
  String get tapActionBookmark => '书签';

  @override
  String get tapActionTts => '听书';

  @override
  String get autoScrollSpeedLabel => '滚屏速度';

  @override
  String get ttsProfileNameLabel => '方案名称';

  @override
  String get ttsEdgeModeLabel => '连接方式';

  @override
  String get ttsEdgeDirect => '内置直连 (Beta)';

  @override
  String get ttsEdgeGateway => '自部署网关';

  @override
  String get ttsEndpointLabel => '接口地址 (URL)';

  @override
  String get ttsApiKeyLabel => 'API 密钥（安全加密存储）';

  @override
  String get ttsApiKeyHint => '选填，部分自建服务无需密钥';

  @override
  String get ttsModelLabel => '模型';

  @override
  String get ttsVoiceIdLabel => '音色 / Voice ID';

  @override
  String get ttsFormatLabel => '音频格式';

  @override
  String get ttsHttpMethodLabel => '请求方法';

  @override
  String get ttsHeadersJsonLabel => 'Headers (JSON)';

  @override
  String get ttsBodyTemplateLabel => 'Body 模板';

  @override
  String get ttsTemplateHint =>
      '支持变量：{{text}} {{textEncoded}} {{voice}} {{rate}} {{ratePct}} {{pitch}} {{speakSpeed}}';

  @override
  String get ttsTestAndPreview => '测试连通并试听';

  @override
  String get ttsTestingConnection => '测试中...';

  @override
  String ttsTestConnected(int ms) {
    return '已连通 · $ms ms';
  }

  @override
  String ttsTestFailed(String detail) {
    return '连接失败：$detail';
  }

  @override
  String get ttsFallbackLocalLabel => '失败自动回退系统 TTS';

  @override
  String ttsClearCacheLabel(String size) {
    return '清理音频缓存 ($size)';
  }

  @override
  String get ttsCacheClearedToast => '已清理在线语音缓存';

  @override
  String ttsPlayingStatus(String label, String rate) {
    return '$label · ${rate}x';
  }

  @override
  String get ttsOnlineFallbackNotice => '在线语音不可用，已切换系统朗读';

  @override
  String get ttsPrevSentence => '上一句';

  @override
  String get ttsNextSentence => '下一句';

  @override
  String get ttsPause => '暂停';

  @override
  String get ttsResume => '继续';

  @override
  String get ttsStop => '停止';

  @override
  String get ttsStoppedToast => '已停止听书';

  @override
  String get ttsStartedToast => '开始语音朗读';

  @override
  String get ttsUnavailableToast => '当前无可朗读内容或语音服务不可用';

  @override
  String get ttsTimerExpiredToast => '定时关闭已到';

  @override
  String get ttsSleepChapterDoneToast => '本章朗读完毕，已定时停止';

  @override
  String get tocRulesTitle => 'TXT 目录规则';

  @override
  String get newRuleTooltip => '新建规则';

  @override
  String get moreActionsTooltip => '更多操作';

  @override
  String get importRuleFile => '导入文件';

  @override
  String get pasteJsonImport => '粘贴 JSON';

  @override
  String get noTocRules => '暂无目录规则';

  @override
  String get restoreDefaultRules => '恢复默认规则';

  @override
  String get customBadge => '自定义';

  @override
  String examplePrefix(String example) {
    return '示例：$example';
  }

  @override
  String get editTestBtn => '编辑 / 测试';

  @override
  String get ruleNameLabel => '规则名称';

  @override
  String get regexLabel => '正则表达式';

  @override
  String get sampleTextLabel => '测试文本';

  @override
  String get liveTestBtn => '测试匹配';

  @override
  String get deleteRuleTitle => '删除规则';

  @override
  String deleteRuleConfirm(String name) {
    return '确定删除「$name」吗？';
  }

  @override
  String get tocActionsTitle => '规则库操作';

  @override
  String get exportToClipboard => '导出规则 JSON';

  @override
  String get restoreBuiltinRules => '恢复内置规则';

  @override
  String get pasteImportTitle => '粘贴导入规则';

  @override
  String get ruleJsonOrRegexLabel => 'Legado JSON 或 名称::正则';

  @override
  String get pasteFromClipboard => '粘贴剪贴板';

  @override
  String get importRulesBtn => '导入';

  @override
  String get newRuleTitle => '新建规则';

  @override
  String get editRuleTitle => '编辑规则';

  @override
  String get webdavTitle => 'WebDAV 同步';

  @override
  String get webdavConfigureTooltip => '配置服务器';

  @override
  String get webdavCenterTitle => 'WebDAV 同步中心';

  @override
  String get webdavOnline => '在线';

  @override
  String get webdavOffline => '待连接';

  @override
  String get webdavSyncNow => '立即同步';

  @override
  String get webdavSyncing => '同步中...';

  @override
  String get webdavCreateBackup => '创建快照';

  @override
  String get webdavSyncScope => '同步范围';

  @override
  String get webdavScopeProgress => '进度与书签';

  @override
  String get webdavScopeProgressDesc => '跨端增量合并阅读位置';

  @override
  String get webdavScopeMeta => '书架与笔记';

  @override
  String get webdavScopeMetaDesc => '书架分组、划线与批注';

  @override
  String get webdavScopePrefs => '排版与主题';

  @override
  String get webdavScopePrefsDesc => '阅读字号、配色与外观';

  @override
  String get webdavScopeSourceFiles => '书籍与漫画源文件';

  @override
  String get webdavScopeSourceFilesDesc => '仅上传非敏感本地文件';

  @override
  String get webdavPresetsTitle => '常用服务器预设';

  @override
  String get webdavBackupsTitle => '云端快照';

  @override
  String get webdavNoBackups => '暂无云端快照';

  @override
  String get webdavRestoreBtn => '恢复';

  @override
  String webdavConfigTitle(String preset) {
    return '配置 $preset';
  }

  @override
  String get webdavServerUrlLabel => '服务器地址';

  @override
  String get webdavUserLabel => '账号';

  @override
  String get webdavPassLabel => '应用密码';

  @override
  String get webdavRootLabel => '同步目录';

  @override
  String get webdavSaveAndTest => '保存并测试';

  @override
  String get webdavConflictTitle => '进度冲突';

  @override
  String webdavConflictSubtitle(String title) {
    return '《$title》两端均有新进度：';
  }

  @override
  String webdavRemoteLabel(String device) {
    return '云端 ($device)';
  }

  @override
  String webdavLocalLabel(String device) {
    return '本机 ($device)';
  }

  @override
  String get webdavKeepLocal => '保留本机';

  @override
  String get webdavAdoptRemote => '采用云端';

  @override
  String get webdavSyncDone => '同步完成';

  @override
  String webdavSnapSummary(String preset, int count) {
    return '$preset · 连接正常 ($count 份快照)';
  }

  @override
  String get webdavTestPassed => '连接成功';

  @override
  String webdavTestFailed(String error) {
    return '连接失败：$error';
  }

  @override
  String get errFileNotFound => '未找到文件';

  @override
  String get errFileEmpty => '文件为空 (0 字节)';

  @override
  String get errStreamOpen => '无法读取文件流，请检查存储权限';

  @override
  String get errUnsupportedType => '不支持的文件格式';

  @override
  String get errTtsUnavailable => '系统 TTS 引擎不可用，请检查语音包';

  @override
  String get errTtsTimeout => '语音引擎初始化超时';

  @override
  String get errTtsSpeakFailed => '语音合成播放失败';

  @override
  String get errEdge403 => 'Edge 直连校验已失效 (403)，请切换自部署网关或使用系统 TTS';

  @override
  String get errNetworkTimeout => '网络请求超时';

  @override
  String get errHttp401 => '接口鉴权失败 (401)，请检查 API Key';

  @override
  String get errHttp403 => '访问被拒绝 (403)';

  @override
  String get errHttpStatus => '服务端返回错误状态';

  @override
  String get errInvalidAudio => '服务返回的不是有效音频';

  @override
  String get errInvalidJson => 'JSON 格式无效';

  @override
  String get errUnknown => '操作失败';

  @override
  String get androidImportStorageHint => '书籍和漫画会复制到工作目录。可以选择任意有权访问的目录扫描文件。';

  @override
  String folderScanFailed(String error) {
    return '扫描失败：$error';
  }

  @override
  String get historyBooks => '书籍';

  @override
  String get historyComics => '漫画';

  @override
  String get themeInkWash => '宣纸';

  @override
  String get localBackupTitle => '本地备份';

  @override
  String get localBackupSummary => '导出或导入书库 ZIP';

  @override
  String get localBackupDescription =>
      '备份包含可用的书籍和漫画文件、书架、导入历史、阅读进度、书签、笔记和目录规则。导入时会合并书库并跳过已有作品。';

  @override
  String get localBackupExport => '导出备份';

  @override
  String get localBackupImport => '导入备份';

  @override
  String get localBackupExported => '本地备份已导出';

  @override
  String localBackupImported(int books, int comics, int skipped) {
    return '已恢复 $books 本书籍、$comics 部漫画，跳过 $skipped 个重复项';
  }

  @override
  String localBackupFailed(String error) {
    return '备份操作失败：$error';
  }

  @override
  String get workingDirectoryTitle => '工作目录';

  @override
  String get workingDirectoryChoose => '选择存放书籍和漫画的目录';

  @override
  String get chooseDirectoryBeforeImport => '请先选择工作目录，用来存放导入的书籍和漫画。';

  @override
  String get chooseDirectoryAction => '选择目录';

  @override
  String get errWorkDirectory => '请重新选择一个可读写的工作目录';

  @override
  String get readerPanelNotes => '笔记';

  @override
  String get readerPanelLocate => '定位当前章';

  @override
  String get readerPanelHighlight => '添加笔记 / 高亮';

  @override
  String get readerPanelNoteHint => '不填则仅保存高亮';

  @override
  String readerPanelColor(String color) {
    return '标记颜色 $color';
  }

  @override
  String get readerPanelExcerpt => '引用文本';

  @override
  String get readerPanelPalette => '高亮颜色';

  @override
  String get readerPanelNoteLabel => '笔记内容（可选）';

  @override
  String readerPanelChapterCount(int count) {
    return '共 $count 章';
  }

  @override
  String get sourceLoginMenu => '更多选项';

  @override
  String get sourceLoginViewHeader => '查看登录请求头';

  @override
  String get sourceLoginClearHeader => '清除登录请求头';

  @override
  String get sourceLoginHeaderEmpty => '当前未保存登录请求头';

  @override
  String get sourceLoginHeaderCopied => '已复制登录请求头';

  @override
  String get sourceOpenLoginWeb => '打开网页登录';

  @override
  String get sourceLoginFormFailed => '登录脚本执行失败';

  @override
  String get readerRefreshChapter => '刷新本章';

  @override
  String get readerRefreshCatalog => '刷新目录';

  @override
  String get readerReloadToc => '重新加载目录';
}
