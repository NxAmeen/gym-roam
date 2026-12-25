# Android release: signing key and Play Store build

The owner does every step here. The signing key and its passwords never go
into the repository, a chat, or a shared folder.

## What is already set

- App name: Gym Roam. Package name: `com.gymroam.app`. The package name can
  never change once the app is on the Play Store.
- `apps/mobile/android/app/build.gradle.kts` signs release builds with the key
  described in `apps/mobile/android/key.properties`. Without that file, release
  builds use the debug key, which is fine for testing and refused by the Play
  Store.
- `.gitignore` already blocks `key.properties`, `*.jks` and `*.keystore`.

## 1. Create the upload key (once)

Run this in a terminal, outside the repository folder. It asks for a password;
type it yourself.

```
keytool -genkeypair -v -keystore C:\keys\gymroam-upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
```

`keytool` comes with Android Studio, in `C:\Program Files\Android\Android Studio\jbr\bin`.

Keep two copies of the `.jks` file and its password in safe places, such as a
password manager and an offline backup.

## 2. Tell the build where the key is

Create `apps/mobile/android/key.properties` with these four lines:

```
storePassword=<the password>
keyPassword=<the password>
keyAlias=upload
storeFile=C:/keys/gymroam-upload.jks
```

Before any commit, check that `git status` does not list it.

## 3. Turn on Play App Signing

When creating the app in the Play Console, keep Play App Signing on. Google then
holds the key that signs what members install. Your key above is only the
upload key, so if it is ever lost, Google can reset it.

## 4. Build the release bundle

```
cd apps/mobile
flutter build appbundle --release --dart-define=SUPABASE_URL=<project URL> --dart-define=SUPABASE_PUBLISHABLE_KEY=<publishable key>
```

The bundle is `build/app/outputs/bundle/release/app-release.aab`. Upload it in
the Play Console.

On the owner's current Windows PC, Smart App Control blocks a Flutter compiler
tool that release builds need (`gen_snapshot`), so this step fails there. Build
on another computer, or in a CI job added for releases.

## Still to do before publishing

- iOS: there is no iOS project yet. It needs a Mac with Xcode.
- Store listing, privacy policy and data-safety form: these wait for the legal
  review (`docs/counsel-questions.md`).
