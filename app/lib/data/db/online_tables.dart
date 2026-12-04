import 'package:drift/drift.dart';

@DataClassName('OnlineSource')
class OnlineSources extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get engine => text()();
  TextColumn get identity => text()();
  TextColumn get name => text()();
  TextColumn get sourceUrl => text()();
  TextColumn get sourceGroup => text()();
  TextColumn get original => text()();
  TextColumn get sourceHtml => text().nullable()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  BoolColumn get enabled => boolean()();
  BoolColumn get discoverEnabled => boolean()();
  BoolColumn get searchable => boolean()();
  BoolColumn get discoverable => boolean()();
  TextColumn get health => text().nullable()();
  IntColumn get checkedAt => integer().nullable()();
  IntColumn get latency => integer().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {engine, identity},
  ];
}

@DataClassName('OnlineWork')
class OnlineWorks extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  TextColumn get author => text()();
  IntColumn get currentEdition => integer().nullable()();
  BoolColumn get onShelf => boolean().withDefault(const Constant(false))();
  IntColumn get chapterIndex => integer().withDefault(const Constant(0))();
  TextColumn get chapterId => text().nullable()();
  IntColumn get locationRevision => integer().nullable()();
  IntColumn get charOffset => integer().withDefault(const Constant(0))();
  RealColumn get progress => real().withDefault(const Constant(0))();
}

@DataClassName('OnlineEdition')
class OnlineEditions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get workId =>
      integer().customConstraint('NOT NULL REFERENCES online_works(id)')();
  IntColumn get sourceId =>
      integer().customConstraint('NOT NULL REFERENCES online_sources(id)')();
  TextColumn get nativeId => text()();
  TextColumn get metadata => text()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {sourceId, nativeId},
  ];
}

@DataClassName('OnlineCatalog')
class OnlineCatalogs extends Table {
  IntColumn get editionId =>
      integer().customConstraint('NOT NULL REFERENCES online_editions(id)')();
  IntColumn get revision => integer()();
  TextColumn get chapters => text()();

  @override
  Set<Column> get primaryKey => {editionId, revision};
}

@DataClassName('OnlineCachedChapter')
class OnlineCachedChapters extends Table {
  IntColumn get editionId =>
      integer().customConstraint('NOT NULL REFERENCES online_editions(id)')();
  IntColumn get revision => integer()();
  TextColumn get nativeId => text()();
  TextColumn get content => text()();

  @override
  Set<Column> get primaryKey => {editionId, revision, nativeId};
}

@DataClassName('OnlineCachedImage')
class OnlineCachedImages extends Table {
  IntColumn get sourceId => integer().customConstraint(
    'NOT NULL REFERENCES online_sources(id) ON DELETE CASCADE',
  )();
  IntColumn get revision => integer()();
  TextColumn get url => text()();
  BlobColumn get bytes => blob()();

  @override
  Set<Column> get primaryKey => {sourceId, revision, url};
}

@DataClassName('OnlineSourceOptions')
class OnlineSourceSettings extends Table {
  IntColumn get id => integer()();
  IntColumn get prefetch => integer()();
  IntColumn get searchThreads => integer()();
  IntColumn get cacheThreads => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('OnlineSourceStateEntry')
class OnlineSourceStates extends Table {
  TextColumn get sourceKey => text()();
  IntColumn get sourceId => integer().customConstraint(
    'NOT NULL REFERENCES online_sources(id) ON DELETE CASCADE',
  )();
  TextColumn get kind => text()();
  TextColumn get itemKey => text()();
  TextColumn get value => text()();
  IntColumn get expiresAtMs => integer().nullable()();

  @override
  Set<Column> get primaryKey => {sourceKey, kind, itemKey};
}

@DataClassName('OnlineMediaPosition')
class OnlineMediaPositions extends Table {
  IntColumn get editionId => integer().customConstraint(
    'NOT NULL REFERENCES online_editions(id) ON DELETE CASCADE',
  )();
  TextColumn get kind => text()();
  TextColumn get chapterId => text()();
  // Page index for comics, milliseconds for audio/video.
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {editionId, kind};
}
