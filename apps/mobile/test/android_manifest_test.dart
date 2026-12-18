import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // Debug and profile builds add this permission in their own manifests.
  // Release builds only use the main manifest, so it must be declared there.
  test('main Android manifest declares the internet permission', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    expect(
      manifest,
      contains('<uses-permission android:name="android.permission.INTERNET"'),
    );
  });

  test('the app is named Gym Roam on the phone', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    expect(manifest, contains('android:label="Gym Roam"'));
  });

  // The sign-in session and saved check-in codes live in the app's own storage.
  // Android's automatic backup would copy them off the phone.
  test('the app turns Android backup off', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    expect(manifest, contains('android:allowBackup="false"'));
  });
}
