# Release checks

CI uses Flutter 3.44.6 and runs formatting, analysis, tests, and an Android debug build. When Android signing secrets are configured, it also builds a signed app bundle.

## Android signing

Keep signing material outside Git. `scripts/build_android_release.sh` requires:

- `ANDROID_KEYSTORE_BASE64`: base64-encoded JKS/keystore bytes
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`
- `ANDROID_STORE_PASSWORD`

Run from `app/` after `flutter pub get`:

```sh
export ANDROID_KEYSTORE_BASE64="$(base64 < /path/to/release.jks | tr -d '\n')"
export ANDROID_KEY_ALIAS='waymark'
export ANDROID_KEY_PASSWORD='...'
export ANDROID_STORE_PASSWORD='...'
./scripts/build_android_release.sh
```

The script creates temporary signing files, builds `build/app/outputs/bundle/release/app-release.aab`, and restores or removes `android/key.properties` on exit. Configure the four variables as repository secrets with the same names to enable the signed CI step.

## Device smoke checklist

Run on a supported physical Android device and iPhone before release. Use release/profile builds where possible.

### Install and data

- [ ] Install cleanly and launch without an account or network access.
- [ ] Create entries with moods, journal text, activities, sliders, prompts, and multiple photos.
- [ ] Export a full ZIP backup, move it off-device, reset/delete local data, and import it.
- [ ] Confirm restored photo bytes open full-screen and all entry relationships remain intact.
- [ ] Import a legacy data-only JSON backup and confirm the UI does not claim it contains photos.

### Notifications

- [ ] Enable notifications, select a local reminder time, and confirm one notification appears.
- [ ] Advance/test the next day and confirm the reminder recurs at the same local wall-clock time.
- [ ] Change time/title/body and confirm only the replacement schedule remains.
- [ ] Disable reminders and confirm the pending notification is removed.

### Camera and library

- [ ] Attach one camera photo and multiple library photos.
- [ ] Confirm thumbnails scroll smoothly, full-screen zoom retains detail, and removal deletes managed copies.
- [ ] Deny camera/library permission and confirm the entry remains editable without data loss.

### Health

- [ ] Enable Health Connect/HealthKit and grant the requested read permissions.
- [ ] Log/edit an entry and confirm available steps, active calories, distance, and workouts persist on its card.
- [ ] Deny or revoke access and confirm mood/journal saving still succeeds with clear non-destructive copy.

### Weather

- [ ] Enable weather with approximate/coarse location and confirm current conditions persist on today's entry.
- [ ] Verify Android does not request precise location.
- [ ] Disable location services, deny permission, and test offline; mood/journal saving must still succeed.

### PIN and accessibility

- [ ] Set, confirm, unlock, and remove a 4–6 digit PIN; confirm digits remain obscured.
- [ ] Verify invalid PIN lengths and mismatches show clear feedback.
- [ ] With TalkBack and VoiceOver, verify mood controls and compact entry-step/footer actions announce labels, selection state, and focus in logical order.
- [ ] At large system text sizes, complete the entry flow without clipped or scaled-down labels.
