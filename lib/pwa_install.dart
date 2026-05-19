@JS()
library;

import 'dart:js_interop';

@JS('installApp')
external JSPromise<JSAny?> installAppJs();

Future<void> triggerPwaInstall() async {
  await installAppJs().toDart;
}