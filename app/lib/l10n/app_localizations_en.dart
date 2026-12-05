// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get onlinePlaybackTitle => 'Player';

  @override
  String get onlinePlaybackPreparing => 'Preparing this episode…';

  @override
  String get onlinePlaybackAndroidOnly =>
      'Android is required for online audio and video playback.';

  @override
  String get onlinePlaybackFailed => 'This episode could not be played.';

  @override
  String get onlinePlaybackPlay => 'Play';

  @override
  String get onlinePlaybackPause => 'Pause';

  @override
  String get onlinePlaybackChapters => 'Episodes';

  @override
  String get onlinePlaybackAudio => 'Audiobook';

  @override
  String get onlinePlaybackVideo => 'Video';

  @override
  String get syncAndBackupTitle => 'Sync & Backup';

  @override
  String get sourceFilterCategory => 'Category';

  @override
  String get sourceFilterStatus => 'Status';

  @override
  String get sourceDisabledOnly => 'Disabled';

  @override
  String sourceDeleteConfirm(Object name) {
    return 'Delete source \"$name\"? Its login data and cache will be cleared. Books without another source will be removed from the online shelf along with their reading progress.';
  }

  @override
  String get sourcePickerHint => 'Search names, groups or sites';

  @override
  String get sourceOrderImported => 'Import order';

  @override
  String get sourceOrderName => 'Source name';

  @override
  String get sourceOrderLatency => 'Fastest response';

  @override
  String get siteAddressUnsupported =>
      'This page requires a public HTTPS address.';

  @override
  String get siteAlreadyOpen =>
      'A source website is already open. Close it first.';

  @override
  String get siteBack => 'Back';

  @override
  String get siteForward => 'Forward';

  @override
  String get sourceBrowserUnsupported =>
      'The built-in browser could not start. Check that Android System WebView is enabled and up to date.';

  @override
  String get shelfDetailSelect => 'Select multiple';

  @override
  String get shelfDetailCache => 'Cache book';

  @override
  String get shelfDetailLatest => 'Latest chapter';

  @override
  String get shelfDetailIntro => 'About the book';

  @override
  String get onlineCacheTitle => 'Cache management';

  @override
  String get onlineCacheSourceSettings => 'Source settings';

  @override
  String get onlineCacheTotal => 'Total cache';

  @override
  String get onlineCacheImages => 'Image cache';

  @override
  String get onlineCacheBooks => 'Book cache';

  @override
  String get onlineCacheCleanup => 'Clear cache';

  @override
  String onlineCacheCovers(int count) {
    return '$count covers';
  }

  @override
  String onlineCacheCatalogs(int count) {
    return '$count catalogs';
  }

  @override
  String get onlineCachePrefetch => 'Chapters to preload';

  @override
  String get onlineCacheSearchThreads => 'Concurrent searches';

  @override
  String get onlineCacheDownloadThreads => 'Concurrent downloads';

  @override
  String onlineCachePartial(int completed, int total, int failed) {
    return 'Saved $completed of $total chapters. Could not cache $failed.';
  }

  @override
  String get onlineCacheRetryMissing => 'Retry missing chapters';

  @override
  String get onlineCacheDownload => 'Download available chapters';

  @override
  String get onlineCacheRemove => 'Clear downloaded chapters and catalog';

  @override
  String get onlineCacheClearPrompt => 'Clear this cache?';

  @override
  String get onlineCacheClearHint =>
      'Downloaded content can be fetched again. Your reading position and notes are kept.';

  @override
  String onlineCacheCount(int count) {
    return '$count cached chapters';
  }

  @override
  String get onlineCacheBookList => 'Cached books';

  @override
  String onlineCacheRange(int min, int max) {
    return 'Enter a whole number from $min to $max';
  }

  @override
  String get onlineCacheFinished => 'All available chapters are cached.';

  @override
  String get onlineCacheStopped =>
      'Download stopped. Saved chapters are available offline.';

  @override
  String get qyLoginFormTitle => 'Source login';

  @override
  String get qyLoginSubmit => 'Submit login';

  @override
  String qyLoginSendTo(String origin) {
    return 'When you submit, this source can send the entered details to $origin.';
  }

  @override
  String qyLoginButtonConfirm(String action, String origin) {
    return 'Allow this source to use the entered details for “$action” at $origin?';
  }

  @override
  String get qyLoginFailed =>
      'The source could not complete this login action.';

  @override
  String get qyLoginUnconfirmed => 'The source did not confirm the sign-in.';

  @override
  String get qyLoginActionDone => 'Action completed';

  @override
  String get qyLoginOriginMissing =>
      'This source has no declared HTTPS website for submitting a login form.';

  @override
  String get sourceOpenVerification => 'Verify on site';

  @override
  String get sourceWebsiteLogin => 'Source login';

  @override
  String get sourceForgetSession => 'Clear login';

  @override
  String get sourceLoginCleared => 'Website session cleared for this source';

  @override
  String get sourceLoginScriptOnly =>
      'This source requires a custom login form or script. Website login is unavailable.';

  @override
  String get sourceReadDisplayed => 'Use this page';

  @override
  String get sourceUseAccount => 'Use this session';

  @override
  String get sourceReturnRetry => 'Return and retry';

  @override
  String get sourcePageNotReady =>
      'Return to the source website before saving the sign-in.';

  @override
  String get sourceVerificationPageNotReady =>
      'The requested page is still unavailable. Complete verification before saving.';

  @override
  String get sourceLoginSaved => 'Website session saved for this source';

  @override
  String get settingsLibraryManagement => 'Library management';

  @override
  String get settingsImportManagement => 'Manage imports';

  @override
  String get settingsSourceManagement => 'Manage sources';

  @override
  String get shelfResume => 'Resume';

  @override
  String get shelfResumeComic => 'Resume';

  @override
  String get readerGestureLabel => 'Gestures';

  @override
  String get readerTurnCurl => 'Curl';

  @override
  String get sourceEnabledOnly => 'Enabled';

  @override
  String get sourceFailed => 'Failed';

  @override
  String get sourceAutoDetect => 'Auto-detect engine';

  @override
  String get sourceLink => 'Link';

  @override
  String get sourceScan => 'Scan';

  @override
  String get onlineCheckUpdates => 'Check updates';

  @override
  String get onlineNewChapters => 'With new chapters';

  @override
  String get onlineNoNewChapters => 'No new chapters';

  @override
  String get onlineLastChecked => 'Last checked';

  @override
  String get onlineSearchActive => 'Searching';

  @override
  String get searchScopeAll => 'All sources';

  @override
  String searchScopeSelected(int count) {
    return '$count sources selected';
  }

  @override
  String get searchScopeUnavailable =>
      'The selected sources are disabled or do not support search';

  @override
  String get readerFormLabel => 'Reading form';

  @override
  String get readerPaperLabel => 'Paper';

  @override
  String get readerMarginLabel => 'Margins';

  @override
  String get onlineBooksStat => 'Online';

  @override
  String get onlineSortAscending => 'Ascending';

  @override
  String get onlineSortDescending => 'Descending';

  @override
  String get onlineRetest => 'Retest';

  @override
  String get navOnline => 'Online';

  @override
  String get navDiscover => 'Discover';

  @override
  String get shelfBooksSegment => 'Books';

  @override
  String get settingsGeneral => 'General';

  @override
  String get settingsSources => 'Sources';

  @override
  String get sourceImport => 'Import sources';

  @override
  String get sourceCheck => 'Check';

  @override
  String get sourceCheckAll => 'Check all';

  @override
  String get sourcePreview => 'Preview';

  @override
  String get sourceClipboard => 'Clipboard';

  @override
  String get sourceFile => 'Local file';

  @override
  String get sourceInput => 'Source URL, JSON or HTML';

  @override
  String get sourceImportHelp =>
      'Paste an HTTPS source file URL or a Legado or Qingyue import link. You can also import raw JSON or HTML.';

  @override
  String get sourceWebPageHint =>
      'This link opens a web page. Copy the source file’s download URL or its one-click import link.';

  @override
  String get sourceImportAddressHint =>
      'Enter a full public HTTP(S) source URL or a one-click import link.';

  @override
  String get sourceImportNonPublicAddress =>
      'This host resolves to a non-public address. Check your DNS or proxy settings, then retry the source link.';

  @override
  String get sourceEmpty => 'No sources yet';

  @override
  String get sourceNoSearch => 'No enabled sources support search';

  @override
  String get sourceImportNew => 'New';

  @override
  String get sourceImportUpdate => 'Update';

  @override
  String get sourceImportUnchanged => 'Unchanged';

  @override
  String get sourceImportConflict =>
      'The existing sources changed. Preview again before importing.';

  @override
  String get sourceGroupActions => 'Actions for shown sources';

  @override
  String sourceEnableShown(int count) {
    return 'Enable shown sources ($count)';
  }

  @override
  String sourceDisableShown(int count) {
    return 'Disable shown sources ($count)';
  }

  @override
  String get sourceToggleFailed => 'Could not change the selected sources';

  @override
  String get sourceReplace => 'Replace';

  @override
  String get sourceUnavailable =>
      'This operation is unavailable for this source or platform';

  @override
  String get sourceCheckEmpty => 'Check returned no books';

  @override
  String get sourceCheckCancel => 'Cancel checks';

  @override
  String get sourceCheckError => 'Could not finish checking sources';

  @override
  String get sourceHealthy => 'Available';

  @override
  String get sourceTimeout => 'Timed out';

  @override
  String get sourceNetwork => 'Network error';

  @override
  String get sourceVerification => 'Site verification required';

  @override
  String get sourceInvalid => 'Parsing error';

  @override
  String get sourceUnchecked => 'Unchecked';

  @override
  String get sourceEnableDiscover => 'Enable discovery';

  @override
  String get sourceNoDiscover => 'No enabled source supports discovery';

  @override
  String get sourceNoLogin => 'This source does not offer sign-in.';

  @override
  String get sourceSelect => 'Select source';

  @override
  String get onlineTitle => 'Online reading';

  @override
  String get onlineShelfTitle => 'Online bookshelf';

  @override
  String get onlineSearchHint => 'Search title or author';

  @override
  String get onlineEmpty => 'Your online shelf is empty';

  @override
  String get onlineNoResults => 'No results';

  @override
  String get onlineAdd => 'Add to shelf';

  @override
  String get onlineRemove => 'Remove from shelf';

  @override
  String get onlineAdded => 'Added to the online bookshelf';

  @override
  String get onlineRead => 'Start reading';

  @override
  String get onlineSwitch => 'Change source';

  @override
  String get onlineSelectChapter => 'Select a chapter on the new source';

  @override
  String get onlineCached => 'Cached';

  @override
  String get onlineUncached => 'Requires a connection';

  @override
  String get onlineLocked => 'Purchase required';

  @override
  String get onlineStop => 'Stop';

  @override
  String get onlineMore => 'Load more';

  @override
  String get onlineVolume => 'Volume';

  @override
  String get onlineCatalog => 'Contents';

  @override
  String get onlineOffline =>
      'Could not load this chapter. Connect and try again.';

  @override
  String get themeXuanWhite => 'Xuan white';

  @override
  String get themeXuanInk => 'Xuan ink';

  @override
  String get appName => 'InkBox';

  @override
  String get navBooks => 'Books';

  @override
  String get navManga => 'Manga';

  @override
  String get navImport => 'Import';

  @override
  String get navMe => 'Settings';

  @override
  String get cancel => 'Cancel';

  @override
  String get confirm => 'Confirm';

  @override
  String get save => 'Save';

  @override
  String get create => 'Create';

  @override
  String get delete => 'Delete';

  @override
  String get confirmDelete => 'Delete';

  @override
  String get edit => 'Edit';

  @override
  String get rename => 'Rename';

  @override
  String get close => 'Close';

  @override
  String get reset => 'Reset';

  @override
  String get search => 'Search';

  @override
  String get refresh => 'Refresh';

  @override
  String get copy => 'Copy';

  @override
  String get restore => 'Restore';

  @override
  String get open => 'Open';

  @override
  String get retry => 'Retry';

  @override
  String get clear => 'Clear';

  @override
  String get details => 'Details';

  @override
  String get none => 'Off';

  @override
  String get loading => 'Loading...';

  @override
  String get shelfGroupAll => 'All';

  @override
  String get shelfGroupReading => 'Reading';

  @override
  String get shelfGroupFinished => 'Finished';

  @override
  String get defaultBookshelf => 'Default Shelf';

  @override
  String get defaultMangaShelf => 'Default Manga';

  @override
  String get unknownAuthor => 'Unknown Author';

  @override
  String get readyToRead => 'Ready to read';

  @override
  String shelvesCountBadge(int count) {
    return '$count';
  }

  @override
  String selectedCountBooks(int count) {
    return '$count selected';
  }

  @override
  String selectedCountManga(int count) {
    return '$count selected';
  }

  @override
  String get sortBy => 'Sort by';

  @override
  String get sortLastRead => 'Last Read';

  @override
  String get sortAddedAt => 'Date Added';

  @override
  String get sortTitle => 'Title';

  @override
  String get sortProgress => 'Progress';

  @override
  String get gridView => 'Grid view';

  @override
  String get listView => 'List view';

  @override
  String get searchBooks => 'Search books';

  @override
  String get searchBooksHint => 'Search title or author...';

  @override
  String get searchManga => 'Search manga';

  @override
  String get searchMangaHint => 'Search title or author...';

  @override
  String get continueReading => 'Continue';

  @override
  String get emptyLibraryBooks =>
      'Your bookshelf is empty. Import your first book.';

  @override
  String emptyShelfBooks(String shelfName) {
    return 'No books in \"$shelfName\"';
  }

  @override
  String get emptyGroupBooks => 'No books in this group';

  @override
  String get importLocalBooks => 'Import Books';

  @override
  String get switchOtherShelf => 'Switch Shelf';

  @override
  String get emptyLibraryManga => 'No manga yet. Go to Import to add some.';

  @override
  String emptyShelfManga(String shelfName) {
    return 'No manga in \"$shelfName\"';
  }

  @override
  String get emptyGroupManga => 'No manga in this group';

  @override
  String get importLocalManga => 'Import Manga';

  @override
  String get shelfCouldNotLoad => 'Could not load the shelf';

  @override
  String bookshelfLoadError(String error) {
    return 'Failed to load bookshelf: $error';
  }

  @override
  String mangaShelfLoadError(String error) {
    return 'Failed to load manga shelf: $error';
  }

  @override
  String get moveShelf => 'Move';

  @override
  String get markFinished => 'Mark Finished';

  @override
  String get markReading => 'Mark Reading';

  @override
  String get removeBooks => 'Remove';

  @override
  String get markAllRead => 'Mark Read';

  @override
  String get resetUnread => 'Mark Unread';

  @override
  String get removeManga => 'Remove';

  @override
  String moveBookSuccess(int count, String target) {
    return 'Moved $count books to \"$target\"';
  }

  @override
  String moveMangaSuccess(int count, String target) {
    return 'Moved $count manga to \"$target\"';
  }

  @override
  String removeBooksTitle(int count) {
    return 'Remove $count Books';
  }

  @override
  String removeMangaTitle(int count) {
    return 'Remove $count Manga';
  }

  @override
  String removeBookTitleSingle(String title) {
    return 'Remove \"$title\"';
  }

  @override
  String get removeArchiveOption => 'Remove from shelf (keep history)';

  @override
  String get removeArchiveMangaOption =>
      'Remove from manga shelf (keep history)';

  @override
  String get removePermanentOption => 'Delete permanently';

  @override
  String archivedBooksToast(int count) {
    return 'Removed $count books from shelf';
  }

  @override
  String deletedBooksToast(int count) {
    return 'Deleted $count books permanently';
  }

  @override
  String get bookDetailsTitle => 'Book Details';

  @override
  String get mangaDetailsTitle => 'Manga Details';

  @override
  String get notFoundBook => 'Book not found';

  @override
  String get notFoundManga => 'Manga not found';

  @override
  String get movedShelfSuccess => 'Shelf updated';

  @override
  String get pinToShelf => 'Pin';

  @override
  String get unpinFromShelf => 'Unpin';

  @override
  String get editMetadata => 'Edit Info';

  @override
  String get bookTitleLabel => 'Title';

  @override
  String get authorLabel => 'Author';

  @override
  String get shelfBelongsTo => 'Shelf';

  @override
  String get orCreateShelf => 'Or create new shelf';

  @override
  String get readingStatusLabel => 'Reading Status';

  @override
  String readingMinutesShort(int mins) {
    return '$mins min';
  }

  @override
  String readProgressShort(String pct) {
    return '$pct% read';
  }

  @override
  String tocChaptersCount(int count) {
    return 'Chapters ($count)';
  }

  @override
  String get ascendingOrder => 'Asc';

  @override
  String get descendingOrder => 'Desc';

  @override
  String get fullToc => 'All';

  @override
  String expandFullToc(int count) {
    return 'View all $count chapters';
  }

  @override
  String get noTocFound => 'No chapters detected';

  @override
  String get currentReadingTag => 'Current';

  @override
  String txtRuleEncodingMeta(String rule, String encoding) {
    return 'Rule: $rule · Encoding: $encoding';
  }

  @override
  String get smartAutoDetect => 'Auto';

  @override
  String get switchTocRule => 'TOC Rule';

  @override
  String get switchEncoding => 'Encoding';

  @override
  String get manageRuleLibrary => 'Rule Library';

  @override
  String get selectTocRuleTitle => 'Select TOC Rule';

  @override
  String get autoDetectRecommended => 'Smart Auto-Detect';

  @override
  String ruleUnmatchedTag(String name) {
    return '$name (Unmatched)';
  }

  @override
  String tocReloadedCount(int count) {
    return 'Reloaded $count chapters';
  }

  @override
  String tocNoMatchFallback(int count) {
    return 'No match; split into $count sections';
  }

  @override
  String get selectEncodingTitle => 'Select Text Encoding';

  @override
  String get encodingAuto => 'Auto-Detect';

  @override
  String get encodingGb18030 => 'GB18030 / GBK';

  @override
  String get encodingBig5 => 'Big5';

  @override
  String encodingSwitched(String encoding) {
    return 'Encoding switched: $encoding';
  }

  @override
  String get annotationsTitle => 'Bookmarks & Highlights';

  @override
  String get noAnnotationsHint => 'No bookmarks or highlights yet';

  @override
  String get noSavedBookmarks => 'No bookmarks in this book yet';

  @override
  String get noSavedHighlights => 'No highlights or notes in this book yet';

  @override
  String get bookmarkTag => 'Bookmark';

  @override
  String get highlightNoteTag => 'Note';

  @override
  String get highlightTag => 'Highlight';

  @override
  String chapterLabelShort(int index) {
    return 'Ch. $index';
  }

  @override
  String get localFileInfo => 'Local File';

  @override
  String pathLabel(String path) {
    return 'Path: $path';
  }

  @override
  String fingerprintLabel(String hash) {
    return 'Hash: $hash';
  }

  @override
  String get readerEpubExtras => 'Illustrations and footnotes';

  @override
  String get readerEpubIllustrations => 'Illustrations';

  @override
  String readerEpubIllustration(int number) {
    return 'Illustration $number';
  }

  @override
  String get readerEpubIllustrationUnavailable =>
      'This illustration could not be opened';

  @override
  String get readerEpubFootnotes => 'Footnotes';

  @override
  String get readerSearchBody => 'Search in book';

  @override
  String get readerSearchBodyHint => 'Search book text';

  @override
  String get readerSearchBodyEmpty => 'No matches in the book';

  @override
  String get readerSearchBodyPartial => 'Some chapters could not be searched';

  @override
  String get readerSearchBodyLimit =>
      'Showing the first 100 matches. Try a more specific search.';

  @override
  String get readerSearchBodyUnavailable => 'The book text could not be loaded';

  @override
  String get searchChapterHint => 'Search chapters...';

  @override
  String get noMatchingChapters => 'No matching chapters';

  @override
  String get mangaDefaultModeLabel => 'Reading Mode';

  @override
  String get smartCropLabel => 'Smart Margin Crop';

  @override
  String get splitWidePagesLabel => 'Split Wide Spreads';

  @override
  String chaptersVolumeList(int count) {
    return 'Chapters ($count)';
  }

  @override
  String get unreadOnly => 'Unread';

  @override
  String get unreadOnlyActive => 'Unread ✓';

  @override
  String get noChaptersMatchHint => 'No matching chapters';

  @override
  String get startReading => 'Start Reading';

  @override
  String get readLabel => 'Read';

  @override
  String pageOfTotalUnknown(int current, String total) {
    return 'Page $current/$total';
  }

  @override
  String get markAllReadMenu => 'Mark all as read';

  @override
  String get resetUnreadMenu => 'Reset all as unread';

  @override
  String get moveMangaShelfMenu => 'Move to another shelf';

  @override
  String get shelfNameExists => 'Name already exists';

  @override
  String get shelfRenameConflict => 'Unchanged or duplicate name';

  @override
  String deleteShelfTitle(String name) {
    return 'Delete \"$name\"';
  }

  @override
  String deleteShelfConfirm(String fallback) {
    return 'Items will move to \"$fallback\". Local files are preserved.';
  }

  @override
  String get createShelfTitle => 'New Shelf';

  @override
  String get createMangaShelfTitle => 'New Manga Shelf';

  @override
  String get renameShelfTitle => 'Rename Shelf';

  @override
  String get renameMangaShelfTitle => 'Rename Manga Shelf';

  @override
  String get shelfNameLabel => 'Name';

  @override
  String get newNameLabel => 'New name';

  @override
  String get switchBookshelfTitle => 'Switch Shelf';

  @override
  String get switchMangaShelfTitle => 'Switch Manga Shelf';

  @override
  String get multiShelfManagerTitle => 'Shelves';

  @override
  String get bookshelfTab => 'Books';

  @override
  String get mangaShelfTab => 'Manga';

  @override
  String get defaultShelfBadge => 'Default';

  @override
  String shelfItemCountBook(int count) {
    return '$count books';
  }

  @override
  String shelfItemCountManga(int count) {
    return '$count manga';
  }

  @override
  String get inUseLabel => 'Active';

  @override
  String get moveToShelfTitleBook => 'Move to Shelf';

  @override
  String get moveToShelfTitleManga => 'Move to Manga Shelf';

  @override
  String get orCreateAndMoveBook => 'Or create shelf & move';

  @override
  String get orCreateAndMoveManga => 'Or create manga shelf & move';

  @override
  String get shelfExampleBook => 'e.g. Fiction, History';

  @override
  String get shelfExampleManga => 'e.g. Ongoing, Completed';

  @override
  String get mineTitle => 'Settings';

  @override
  String get appearanceSettings => 'Appearance';

  @override
  String get themePresets => 'Theme';

  @override
  String get colorThemeLabel => 'Color Mode';

  @override
  String get themeCrispLight => 'Crisp Light';

  @override
  String get themeDarkTheater => 'Dark Theater';

  @override
  String get themeOledBlack => 'OLED Black';

  @override
  String get themeFollowSystem => 'System';

  @override
  String get dynamicColorTitle => 'Material You';

  @override
  String get dynamicColorSubtitle => 'Dynamic wallpaper accent';

  @override
  String get appLanguageTitle => 'Language';

  @override
  String get languageSystem => 'Follow System';

  @override
  String get languageZh => '简体中文';

  @override
  String get languageEn => 'English';

  @override
  String get languageJa => '日本語';

  @override
  String get statBooks => 'Books';

  @override
  String get statReading => 'Reading';

  @override
  String get statFinished => 'Done';

  @override
  String get statMinutes => 'Minutes';

  @override
  String get sectionAppearanceLanguage => 'Appearance & Language';

  @override
  String get sectionReadingSync => 'Reading & Sync';

  @override
  String get multiShelfManagerMenu => 'Manage Shelves';

  @override
  String multiShelfSummary(int books, int manga) {
    return '$books book · $manga manga';
  }

  @override
  String get ttsMenuTitle => 'TTS Voice';

  @override
  String ttsMenuSummaryLocal(String rate) {
    return 'System · ${rate}x';
  }

  @override
  String ttsMenuSummaryOnline(String name, String rate) {
    return 'Online · $name · ${rate}x';
  }

  @override
  String get tocRulesMenuTitle => 'TXT TOC Rules';

  @override
  String tocRulesMenuSummary(int enabled, int total) {
    return '$enabled / $total enabled';
  }

  @override
  String get webdavMenuTitle => 'WebDAV Sync';

  @override
  String get webdavUnconfigured => 'Not configured';

  @override
  String get importHubTitle => 'Import';

  @override
  String get rescanFolders => 'Rescan';

  @override
  String get supportedFormats => 'Supported Formats';

  @override
  String supportedFormatsBooks(String formats) {
    return 'Books: $formats';
  }

  @override
  String supportedFormatsManga(String formats) {
    return 'Manga: $formats';
  }

  @override
  String get supportedFormatsImageFolder => 'Image Folder';

  @override
  String get pickLocalFiles => 'Pick Files';

  @override
  String get addAndScanFolder => 'Scan Working Folder';

  @override
  String get importOptions => 'Options';

  @override
  String get smartAutoClassify => 'Auto-classify books & manga';

  @override
  String get overwriteDuplicates => 'Overwrite existing items';

  @override
  String watchedFoldersTitle(int count) {
    return 'Watched Folders ($count)';
  }

  @override
  String get formatAll => 'All';

  @override
  String get formatComicArchive => 'Manga';

  @override
  String importHistoryTitle(int count) {
    return 'History ($count)';
  }

  @override
  String get historyAll => 'All';

  @override
  String get historyArchived => 'Archived';

  @override
  String get historyOnShelf => 'On Shelf';

  @override
  String get noImportHistory => 'No imports yet';

  @override
  String get noMatchingHistory => 'No matching records';

  @override
  String get fileMissingBadge => 'Missing';

  @override
  String get archivedBadge => 'Archived';

  @override
  String get onShelfBadge => 'On Shelf';

  @override
  String get restoreToShelf => 'Restore';

  @override
  String get readNow => 'Read';

  @override
  String get permanentDeleteTitle => 'Delete Permanently';

  @override
  String permanentDeleteConfirm(String title) {
    return 'Permanently delete \"$title\"? History and local cache will be erased.';
  }

  @override
  String deletedForeverToast(String title) {
    return 'Deleted \"$title\"';
  }

  @override
  String fileMissingReimportToast(String title) {
    return '\"$title\" file is missing. Please re-import.';
  }

  @override
  String restoredToShelfToast(String title) {
    return 'Restored \"$title\" to shelf';
  }

  @override
  String folderScanDoneToast(int count) {
    return 'Scan finished: $count files found';
  }

  @override
  String importResultSummary(int books, int manga) {
    return 'Imported: +$books books, +$manga manga';
  }

  @override
  String importResultSkipped(int count) {
    return ', $count duplicates';
  }

  @override
  String importResultFailed(int count) {
    return ', $count failed';
  }

  @override
  String get viewBookshelf => 'Books';

  @override
  String get viewMangaShelf => 'Manga';

  @override
  String get lastImportResultTitle => 'Import Summary';

  @override
  String get collapseLabel => 'Hide';

  @override
  String importedStatus(String title) {
    return 'Added: $title';
  }

  @override
  String repairedStatus(String title) {
    return 'Updated: $title';
  }

  @override
  String duplicateStatus(String title) {
    return 'Exists: $title';
  }

  @override
  String get overwriteReimport => 'Overwrite';

  @override
  String overwriteSuccessToast(String title) {
    return 'Overwrote \"$title\"';
  }

  @override
  String overwriteFailedToast(String error) {
    return 'Overwrite failed: $error';
  }

  @override
  String selectedCandidatesCount(int count) {
    return '$count selected';
  }

  @override
  String importToShelfCount(int count) {
    return 'Import ($count)';
  }

  @override
  String get switchToBook => 'Book';

  @override
  String get switchToComic => 'Manga';

  @override
  String get classifiedAsBook => 'Bookshelf';

  @override
  String get classifiedAsComic => 'Manga';

  @override
  String historyBookSubtitle(String author, int pct) {
    return '$author · $pct%';
  }

  @override
  String historyMangaSubtitle(String author, int chapters) {
    return '$author · $chapters ch.';
  }

  @override
  String get emptyChapterPlaceholder => '(This chapter has no text content)';

  @override
  String get firstPageToast => 'Already on first page';

  @override
  String get lastPageToast => 'Already on last page';

  @override
  String get chapterFinishedToast => 'Chapter finished';

  @override
  String get bookmarkAddedToast => 'Bookmark added';

  @override
  String get bookmarkRemovedToast => 'Bookmark removed';

  @override
  String get addBookmarkTooltip => 'Add bookmark';

  @override
  String get removeBookmarkTooltip => 'Remove bookmark';

  @override
  String get highlightNotesTooltip => 'Highlight';

  @override
  String get ttsListenTooltip => 'Listen';

  @override
  String get originalPdf => 'PDF View';

  @override
  String get textReflow => 'Reflow';

  @override
  String get prevChapter => 'Prev';

  @override
  String get nextChapter => 'Next';

  @override
  String get readerTabToc => 'Contents';

  @override
  String get readerFormEbook => 'E-book';

  @override
  String get readerFormBound => 'Bound';

  @override
  String get readerBoundPinchHint => 'Pinch inward to return to e-book view';

  @override
  String get readerTabDark => 'Dark';

  @override
  String get readerTabLight => 'Light';

  @override
  String get readerTabStyle => 'Layout';

  @override
  String get readerTabTurn => 'Turn';

  @override
  String get readerTabMore => 'More';

  @override
  String get paperWhite => 'White';

  @override
  String get paperIvory => 'Ivory';

  @override
  String get paperSage => 'Celadon';

  @override
  String get paperDark => 'Slate';

  @override
  String get paperOled => 'OLED';

  @override
  String get turnSimulation => 'Curl';

  @override
  String get turnCover => 'Cover';

  @override
  String get turnSlide => 'Slide';

  @override
  String get turnScroll => 'Scroll';

  @override
  String get layoutModeLabel => 'Spread';

  @override
  String get layoutAuto => 'Auto';

  @override
  String get layoutSingle => 'Single';

  @override
  String get layoutDual => 'Dual';

  @override
  String get fontSizeLabel => 'Size';

  @override
  String get lineHeightLabel => 'Spacing';

  @override
  String get paragraphSpacingLabel => 'Para Gap';

  @override
  String get firstLineIndentLabel => 'First-line Indent';

  @override
  String get chineseOriginal => 'Original';

  @override
  String get chineseTrad => 'Trad.';

  @override
  String get chineseSimp => 'Simp.';

  @override
  String get tapZoneLabel => 'Tap Zones';

  @override
  String get tapZoneStandard => 'Standard';

  @override
  String get tapZoneLeftHand => 'Left Hand';

  @override
  String get tapZoneRightHand => 'Right Hand';

  @override
  String get tapZoneCustom => 'Custom';

  @override
  String get autoScrollLabel => 'Auto-Scroll';

  @override
  String get startAutoScroll => 'Start';

  @override
  String get stopAutoScroll => 'Stop';

  @override
  String get autoScrollReachedEnd => 'Reached end of book';

  @override
  String get volumeKeyPaging => 'Volume Keys Turn Page';

  @override
  String get keepScreenOn => 'Keep Screen On';

  @override
  String get edgeBrightnessGesture => 'Edge Brightness Swipe';

  @override
  String brightnessIndicator(int pct) {
    return 'Brightness $pct%';
  }

  @override
  String get ttsSettingsBtn => 'TTS';

  @override
  String get purificationBtn => 'Clean Rules';

  @override
  String get exportNotesBtn => 'Export Notes';

  @override
  String exportNotesSuccess(int count) {
    return 'Copied $count notes to clipboard';
  }

  @override
  String get purificationDialogTitle => 'Add Text Cleanup Rule';

  @override
  String get purificationPatternLabel => 'Text or Regex';

  @override
  String get purificationPatternHint => 'e.g. Advertisement.*';

  @override
  String get purificationReplacementLabel => 'Replace with (empty deletes)';

  @override
  String get purificationReplacementHint => 'Leave blank to remove';

  @override
  String get addAndApply => 'Apply';

  @override
  String get highlightAction => 'Highlight';

  @override
  String get writeNoteAction => 'Note';

  @override
  String get editNoteAction => 'Edit Note';

  @override
  String get deleteHighlightAction => 'Delete';

  @override
  String get highlightSavedToast => 'Highlight saved';

  @override
  String get noteSavedToast => 'Note saved';

  @override
  String get highlightDeletedToast => 'Highlight deleted';

  @override
  String get copiedToast => 'Copied';

  @override
  String get addNoteTitle => 'Add Note';

  @override
  String get editNoteTitle => 'Edit Note';

  @override
  String get yourNoteLabel => 'Note';

  @override
  String get yourNoteHint => 'Write your thought...';

  @override
  String get saveHighlightNote => 'Save';

  @override
  String get pdfBitmapNoHighlightToast =>
      'Switch to Reflow mode to highlight PDF text';

  @override
  String get noHighlightableTextToast => 'No text available on this page';

  @override
  String get pdfUnsupportedPlatform =>
      'Switch to Reflow mode to read PDF on this platform';

  @override
  String scrollModeLabel(int cur, int total) {
    return 'Ch. $cur/$total · Scroll';
  }

  @override
  String tocTabTitle(int count) {
    return 'Contents ($count)';
  }

  @override
  String annotationsTabTitle(int count) {
    return 'Notes ($count)';
  }

  @override
  String get noAnnotationsReaderHint => 'No bookmarks or highlights';

  @override
  String get endOfChapterHint => 'End of Chapter';

  @override
  String nextChapterHint(String title) {
    return 'Next: $title';
  }

  @override
  String notePrefix(String note) {
    return 'Note: $note';
  }

  @override
  String get mangaReadingModeRtl => 'Right to Left';

  @override
  String get mangaReadingModeLtr => 'Left to Right';

  @override
  String get mangaReadingModeWebtoon => 'Webtoon';

  @override
  String get mangaReadingModeDual => 'Dual Page';

  @override
  String get mangaScaleFitScreen => 'Fit Screen';

  @override
  String get mangaScaleFitWidth => 'Fit Width';

  @override
  String get mangaScaleFitHeight => 'Fit Height';

  @override
  String get mangaScaleOriginal => 'Original';

  @override
  String get mangaTapLShaped => 'L-Shaped';

  @override
  String get mangaTapEdge => 'Edges';

  @override
  String get mangaTapKindle => 'Kindle';

  @override
  String get mangaTapDisabled => 'Swipe Only';

  @override
  String get mangaBgBlack => 'Black';

  @override
  String get mangaBgDarkGrey => 'Charcoal';

  @override
  String get mangaBgCoolGrey => 'Cool Grey';

  @override
  String get mangaBgWhite => 'White';

  @override
  String get mangaTabMode => 'Mode';

  @override
  String get mangaTabFilter => 'Filter';

  @override
  String get mangaTabGeneral => 'General';

  @override
  String get mangaAutoDualLandscape => 'Auto Dual-Page in Landscape';

  @override
  String get mangaCoverAlone => 'Single Cover Page';

  @override
  String get mangaAutoCrop => 'Smart Margin Crop';

  @override
  String get mangaWarmFilter => 'Warm Eye-Care Filter';

  @override
  String get mangaGrayscaleFilter => 'High-Contrast Grayscale';

  @override
  String get mangaDimmerLabel => 'Dimmer';

  @override
  String get mangaCanvasBgLabel => 'Background';

  @override
  String get mangaTapLayoutLabel => 'Tap Layout';

  @override
  String get mangaShowPageBadge => 'Show Page Badge';

  @override
  String get mangaNoImagesInChapter => 'No images in this chapter';

  @override
  String get mangaDecodeFailed => 'Failed to decode page';

  @override
  String get mangaToggleCropTooltip => 'Smart Crop';

  @override
  String get mangaToggleSettingsTooltip => 'Reader Settings';

  @override
  String get ttsSettingsTitle => 'TTS Settings';

  @override
  String get ttsResetToast => 'Reset to default TTS settings';

  @override
  String get ttsModeLocal => 'System TTS';

  @override
  String get ttsModeOnline => 'Online TTS';

  @override
  String get ttsSpeechRate => 'Rate';

  @override
  String get ttsSpeechPitch => 'Pitch';

  @override
  String get ttsPitchLow => 'Low 0.8';

  @override
  String get ttsPitchNormal => 'Normal 1.0';

  @override
  String get ttsPitchHigh => 'Bright 1.2';

  @override
  String get ttsAutoTurnPage => 'Auto-Turn Page';

  @override
  String get ttsSleepTimer => 'Sleep Timer';

  @override
  String get ttsTimerOff => 'Off';

  @override
  String ttsTimerMinutes(int mins) {
    return '${mins}m';
  }

  @override
  String get ttsTimerChapterEnd => 'Chapter End';

  @override
  String get ttsEngineLabel => 'Engine';

  @override
  String get ttsSystemDefaultEngine => 'System Default';

  @override
  String get ttsLanguageLabel => 'Language';

  @override
  String get ttsLangSystem => 'Follow System';

  @override
  String get ttsLangZhCn => 'Chinese (Mandarin)';

  @override
  String get ttsLangZhTw => 'Chinese (Taiwan)';

  @override
  String get ttsLangZhHk => 'Chinese (Cantonese)';

  @override
  String get ttsLangEnUs => 'English (US)';

  @override
  String get ttsLangJaJp => 'Japanese';

  @override
  String get ttsVoiceLabel => 'Voice';

  @override
  String get ttsVoiceDefault => 'Engine Default';

  @override
  String get ttsVoiceOffline => 'Offline';

  @override
  String get ttsVoiceNetwork => 'Network';

  @override
  String get ttsRefreshEngines => 'Refresh Engines';

  @override
  String get ttsPreviewBtn => 'Preview';

  @override
  String get ttsStopPreviewBtn => 'Stop Preview';

  @override
  String get ttsOpenSystemSettings => 'System TTS Settings';

  @override
  String get ttsNewProfile => 'New Profile';

  @override
  String get ttsEditProfile => 'Edit Profile';

  @override
  String get ttsDeleteProfile => 'Delete';

  @override
  String get ttsImportLegado => 'Import Legado JSON';

  @override
  String get ttsProviderEdge => 'Microsoft Read Aloud (Edge)';

  @override
  String get ttsProviderAzure => 'Azure Speech TTS';

  @override
  String get ttsProviderOpenAi => 'OpenAI Compatible';

  @override
  String get ttsProviderCustomHttp => 'Custom HTTP';

  @override
  String get ttsEdgeGatewayProtocolLabel => 'Gateway protocol';

  @override
  String get ttsEdgeGatewayGet => 'GET Query (tts-server)';

  @override
  String get ttsEdgeGatewayRaSsml => 'SSML POST (ms-ra-forwarder)';

  @override
  String get ttsAzureRegionLabel => 'Region (e.g. eastus)';

  @override
  String get ttsCacheSettingsTitle => 'Cache & Prefetch';

  @override
  String get ttsCacheEnableLabel => 'Enable audio cache';

  @override
  String get ttsCacheMaxMbLabel => 'Cache limit';

  @override
  String get ttsPrefetchCountLabel => 'Prefetch sentences';

  @override
  String get ttsPrefetchOff => 'Off';

  @override
  String ttsPrefetchUnit(int count) {
    return '$count';
  }

  @override
  String get readAloudLabel => 'Read aloud';

  @override
  String get webdavDeviceNameLabel => 'Device name';

  @override
  String get readerLocalFileUnavailable => 'Local file is unavailable';

  @override
  String get readerBodyTitle => 'Main text';

  @override
  String get readerPrefaceTitle => 'Preface';

  @override
  String readerLocalFileMissing(String path) {
    return 'The local book file $path could not be found. Import it again.';
  }

  @override
  String readerCoreUnavailable(String format) {
    return 'The local parser is unavailable and cannot read $format files.';
  }

  @override
  String tocRulesImported(int count) {
    return 'Imported $count table of contents rules';
  }

  @override
  String get tocRulesNotFound => 'No table of contents rules to import';

  @override
  String get tocRuleInvalidRegex => 'Invalid regular expression';

  @override
  String get tocRuleEmptyRegex => 'Enter a regular expression';

  @override
  String get tocRuleMissingName => 'Enter a rule name';

  @override
  String get tocRuleExampleLabel => 'Example';

  @override
  String get tocRuleSampleText =>
      'Prologue The Snow\nIt snowed all night.\nChapter 1 Awakening\nA quiet valley.\nChapter 2 The Crossing\nThe trail led west.';

  @override
  String tocRuleTestMatches(int count) {
    return 'Matching chapter titles ($count)';
  }

  @override
  String get tapZoneSectionLabel => 'Tap zones (tap cells to customize)';

  @override
  String get tapActionPrev => 'Prev';

  @override
  String get tapActionNext => 'Next';

  @override
  String get tapActionMenu => 'Menu';

  @override
  String get tapActionBookmark => 'Bookmark';

  @override
  String get tapActionTts => 'Listen';

  @override
  String get autoScrollSpeedLabel => 'Scroll speed';

  @override
  String get ttsProfileNameLabel => 'Profile Name';

  @override
  String get ttsEdgeModeLabel => 'Connection';

  @override
  String get ttsEdgeDirect => 'Direct (Beta)';

  @override
  String get ttsEdgeGateway => 'Custom Gateway';

  @override
  String get ttsEndpointLabel => 'Endpoint URL';

  @override
  String get ttsApiKeyLabel => 'API Key (Encrypted)';

  @override
  String get ttsApiKeyHint => 'Optional for local endpoints';

  @override
  String get ttsModelLabel => 'Model';

  @override
  String get ttsVoiceIdLabel => 'Voice ID';

  @override
  String get ttsFormatLabel => 'Audio Format';

  @override
  String get ttsHttpMethodLabel => 'Method';

  @override
  String get ttsHeadersJsonLabel => 'Headers (JSON)';

  @override
  String get ttsBodyTemplateLabel => 'Body Template';

  @override
  String get ttsTemplateHint =>
      'Tokens: {{text}} {{textEncoded}} {{voice}} {{rate}} {{ratePct}} {{pitch}} {{speakSpeed}}';

  @override
  String get ttsTestAndPreview => 'Test & Preview';

  @override
  String get ttsTestingConnection => 'Testing...';

  @override
  String ttsTestConnected(int ms) {
    return 'Connected · $ms ms';
  }

  @override
  String ttsTestFailed(String detail) {
    return 'Failed: $detail';
  }

  @override
  String get ttsFallbackLocalLabel => 'Fallback to System TTS on failure';

  @override
  String ttsClearCacheLabel(String size) {
    return 'Clear Audio Cache ($size)';
  }

  @override
  String get ttsCacheClearedToast => 'Cleared online TTS cache';

  @override
  String ttsPlayingStatus(String label, String rate) {
    return '$label · ${rate}x';
  }

  @override
  String get ttsOnlineFallbackNotice =>
      'Online TTS unavailable; switched to System TTS';

  @override
  String get ttsPrevSentence => 'Prev';

  @override
  String get ttsNextSentence => 'Next';

  @override
  String get ttsPause => 'Pause';

  @override
  String get ttsResume => 'Resume';

  @override
  String get ttsStop => 'Stop';

  @override
  String get ttsStoppedToast => 'TTS stopped';

  @override
  String get ttsStartedToast => 'TTS started';

  @override
  String get ttsUnavailableToast => 'No readable text or TTS unavailable';

  @override
  String get ttsTimerExpiredToast => 'Sleep timer expired';

  @override
  String get ttsSleepChapterDoneToast => 'Chapter ended; sleep timer stopped';

  @override
  String get tocRulesTitle => 'TXT TOC Rules';

  @override
  String get newRuleTooltip => 'New Rule';

  @override
  String get moreActionsTooltip => 'More';

  @override
  String get importRuleFile => 'Import File';

  @override
  String get pasteJsonImport => 'Paste JSON';

  @override
  String get noTocRules => 'No TOC rules';

  @override
  String get restoreDefaultRules => 'Restore Defaults';

  @override
  String get customBadge => 'Custom';

  @override
  String examplePrefix(String example) {
    return 'Example: $example';
  }

  @override
  String get editTestBtn => 'Edit / Test';

  @override
  String get ruleNameLabel => 'Rule Name';

  @override
  String get regexLabel => 'Regex';

  @override
  String get sampleTextLabel => 'Sample Text';

  @override
  String get liveTestBtn => 'Test Match';

  @override
  String get deleteRuleTitle => 'Delete Rule';

  @override
  String deleteRuleConfirm(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get tocActionsTitle => 'Rule Actions';

  @override
  String get exportToClipboard => 'Export JSON';

  @override
  String get restoreBuiltinRules => 'Restore Built-in Rules';

  @override
  String get pasteImportTitle => 'Paste Rules';

  @override
  String get ruleJsonOrRegexLabel => 'Legado JSON or Name::Regex';

  @override
  String get pasteFromClipboard => 'Paste Clipboard';

  @override
  String get importRulesBtn => 'Import';

  @override
  String get newRuleTitle => 'New Rule';

  @override
  String get editRuleTitle => 'Edit Rule';

  @override
  String get webdavTitle => 'WebDAV Sync';

  @override
  String get webdavConfigureTooltip => 'Configure';

  @override
  String get webdavCenterTitle => 'WebDAV Sync';

  @override
  String get webdavOnline => 'Online';

  @override
  String get webdavOffline => 'Offline';

  @override
  String get webdavSyncNow => 'Sync Now';

  @override
  String get webdavSyncing => 'Syncing...';

  @override
  String get webdavCreateBackup => 'Backup';

  @override
  String get webdavSyncScope => 'Sync Scope';

  @override
  String get webdavScopeProgress => 'Progress & Bookmarks';

  @override
  String get webdavScopeProgressDesc => 'Sync reading progress across devices';

  @override
  String get webdavScopeMeta => 'Shelves & Highlights';

  @override
  String get webdavScopeMetaDesc => 'Sync shelf groups and annotations';

  @override
  String get webdavScopePrefs => 'Layout & Theme';

  @override
  String get webdavScopePrefsDesc => 'Reader typography and appearance';

  @override
  String get webdavScopeSourceFiles => 'Source Files';

  @override
  String get webdavScopeSourceFilesDesc => 'Upload book and manga files';

  @override
  String get webdavPresetsTitle => 'Server Presets';

  @override
  String get webdavBackupsTitle => 'Backups';

  @override
  String get webdavNoBackups => 'No backups yet';

  @override
  String get webdavRestoreBtn => 'Restore';

  @override
  String webdavConfigTitle(String preset) {
    return 'Configure $preset';
  }

  @override
  String get webdavServerUrlLabel => 'Server URL';

  @override
  String get webdavUserLabel => 'Username';

  @override
  String get webdavPassLabel => 'App Password';

  @override
  String get webdavRootLabel => 'Remote Folder';

  @override
  String get webdavSaveAndTest => 'Save & Test';

  @override
  String get webdavConflictTitle => 'Sync Conflict';

  @override
  String webdavConflictSubtitle(String title) {
    return 'Choose progress to keep for \"$title\":';
  }

  @override
  String webdavRemoteLabel(String device) {
    return 'Cloud ($device)';
  }

  @override
  String webdavLocalLabel(String device) {
    return 'Local ($device)';
  }

  @override
  String get webdavKeepLocal => 'Keep Local';

  @override
  String get webdavAdoptRemote => 'Use Cloud';

  @override
  String get webdavSyncDone => 'Sync complete';

  @override
  String webdavSnapSummary(String preset, int count) {
    return '$preset · Connected ($count backups)';
  }

  @override
  String get webdavTestPassed => 'Connected';

  @override
  String webdavTestFailed(String error) {
    return 'Connection failed: $error';
  }

  @override
  String get errFileNotFound => 'File not found';

  @override
  String get errFileEmpty => 'File is empty (0 bytes)';

  @override
  String get errStreamOpen =>
      'Unable to read file stream. Check storage permissions.';

  @override
  String get errUnsupportedType => 'Unsupported file type';

  @override
  String get errTtsUnavailable =>
      'System TTS unavailable. Check installed voice packs.';

  @override
  String get errTtsTimeout => 'TTS engine initialization timed out';

  @override
  String get errTtsSpeakFailed => 'TTS speech playback failed';

  @override
  String get errEdge403 =>
      'Edge direct auth rejected (403). Switch to a gateway or System TTS.';

  @override
  String get errNetworkTimeout => 'Network request timed out';

  @override
  String get errHttp401 => 'Unauthorized (401). Check your API key.';

  @override
  String get errHttp403 => 'Access forbidden (403)';

  @override
  String get errHttpStatus => 'Server returned an error status';

  @override
  String get errInvalidAudio => 'Server did not return valid audio';

  @override
  String get errInvalidJson => 'Invalid JSON format';

  @override
  String get errUnknown => 'Operation failed';

  @override
  String get androidImportStorageHint =>
      'Books and comics are copied into the working folder. You can scan any folder you authorize.';

  @override
  String folderScanFailed(String error) {
    return 'Folder scan failed: $error';
  }

  @override
  String get historyBooks => 'Books';

  @override
  String get historyComics => 'Comics';

  @override
  String get themeInkWash => 'Xuan Paper';

  @override
  String get localBackupTitle => 'Local Backup';

  @override
  String get localBackupSummary => 'Export or import a library ZIP';

  @override
  String get localBackupDescription =>
      'Backups include available book and comic files, shelves, import history, reading progress, bookmarks, notes, and chapter rules. Import merges libraries and skips books and comics already present.';

  @override
  String get localBackupExport => 'Export Backup';

  @override
  String get localBackupImport => 'Import Backup';

  @override
  String get localBackupExported => 'Local backup exported';

  @override
  String localBackupImported(int books, int comics, int skipped) {
    return 'Restored $books books and $comics comics. Skipped $skipped duplicates.';
  }

  @override
  String localBackupFailed(String error) {
    return 'Backup failed: $error';
  }

  @override
  String get workingDirectoryTitle => 'Working Folder';

  @override
  String get workingDirectoryChoose => 'Choose where to store books and comics';

  @override
  String get chooseDirectoryBeforeImport =>
      'First choose a working folder for the books and comics you import.';

  @override
  String get chooseDirectoryAction => 'Choose folder';

  @override
  String get errWorkDirectory =>
      'Choose a working folder with read and write access';

  @override
  String get readerPanelNotes => 'Notes';

  @override
  String get readerPanelLocate => 'Locate current chapter';

  @override
  String get readerPanelHighlight => 'Add note / highlight';

  @override
  String get readerPanelNoteHint => 'Leave blank for a highlight only';

  @override
  String readerPanelColor(String color) {
    return 'Highlight color $color';
  }

  @override
  String get readerPanelExcerpt => 'Selected text';

  @override
  String get readerPanelPalette => 'Highlight color';

  @override
  String get readerPanelNoteLabel => 'Note (optional)';

  @override
  String readerPanelChapterCount(int count) {
    return '$count chapters';
  }

  @override
  String get sourceLoginMenu => 'More options';

  @override
  String get sourceLoginViewHeader => 'View login headers';

  @override
  String get sourceLoginClearHeader => 'Clear login headers';

  @override
  String get sourceLoginHeaderEmpty => 'No saved login headers';

  @override
  String get sourceLoginHeaderCopied => 'Login headers copied';

  @override
  String get sourceOpenLoginWeb => 'Open login web page';

  @override
  String get sourceLoginFormFailed => 'Login script failed';

  @override
  String get readerRefreshChapter => 'Refresh chapter';

  @override
  String get readerRefreshCatalog => 'Refresh catalog';

  @override
  String get readerReloadToc => 'Reload TOC';
}
