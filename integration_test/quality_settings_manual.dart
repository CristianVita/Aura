import 'dart:async';

import 'package:aura/main.dart' as aura;
import 'package:aura/app_language.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Timer(const Duration(seconds: 75), () => SystemNavigator.pop());
  final store = SavedMusicStore(DeviceSavedMusicStorage());
  await store.load();
  await store.setNativeLanguage(AppLanguage.ro);
  store.dispose();
  await aura.main();
}
