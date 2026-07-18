# Waymark Flutter

Android/iOS rebuild of Waymark Mood. The app is private, local-first, and requires no account.

## Setup

```sh
flutter pub get
flutter run
```

The Expo implementation at `../waymark2/` is the read-only behavior reference. See [`docs/feature_parity.md`](docs/feature_parity.md) for the migration contract and [`docs/release.md`](docs/release.md) for signing and device smoke checks.

## Checks

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
```

Signed Android bundles use environment-injected credentials:

```sh
./scripts/build_android_release.sh
```

See [`docs/release.md`](docs/release.md) for the required variables.
