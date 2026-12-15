// Host-side driver for `flutter drive` runs of the integration test, used
// on Android where the debug-mode app is too large for the emulator's
// free storage (the reviewer's T13-1 rework acceptance runs the same
// test with `flutter drive --profile`):
//
// ```sh
// flutter drive --profile -d emulator-5554 \
//   --driver=test_driver/integration_test.dart \
//   --target=integration_test/app_test.dart
// ```
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver();
