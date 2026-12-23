import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import '../test/home_styles_test.dart' show checkHomeStyles;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Home settings and navigation on device', (tester) async {
    if (Platform.isAndroid &&
        !(await getApplicationSupportDirectory()).path.endsWith(
          '/com.example.symphonium_clone.integration/files',
        )) {
      throw StateError('Requires isolated package');
    }
    await checkHomeStyles(tester);
    debugPrint('AURA_HOME_STYLES_OK');
  });
}
