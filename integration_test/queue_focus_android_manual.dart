import 'package:integration_test/integration_test.dart';

import '../test/queue_focus_test.dart' as queue;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  queue.main();
}
