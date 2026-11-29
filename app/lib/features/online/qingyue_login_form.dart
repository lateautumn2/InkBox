import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import 'qingyue_engine.dart';
import 'source_login.dart';
import 'source_login_sheet.dart';
import 'source_session_store.dart';

Future<bool> showQingyueLogin(
  BuildContext context,
  OnlineSource source,
  QingyueEngine engine,
  SourceLogin spec, {
  SourceSessionStore? sessionStore,
}) => showSourceLoginSheet(
  context,
  source: source,
  engine: engine,
  spec: spec,
  sessionStore: sessionStore,
);
