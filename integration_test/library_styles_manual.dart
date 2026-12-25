import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import '../test/library_styles_test.dart' show checkLibraryStyles;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Library settings and navigation on device', (tester) async {
    if (Platform.isAndroid &&
        !(await getApplicationSupportDirectory()).path.endsWith(
          '/com.example.symphonium_clone.integration/files',
        )) {
      throw StateError('Requires isolated package');
    }
    await checkLibraryStyles(tester);
    debugPrint('AURA_LIBRARY_STYLES_OK');
  });
}
