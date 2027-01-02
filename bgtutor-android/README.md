# BG Tutor for Android

[Install via F-Droid](https://github.com/snonux/fdroid#add-it-to-your-phone) ·
[Signed APKs](https://github.com/snonux/bgtutor-mcp/releases/tag/android-v0.3.0) ·
[Usage, privacy and credentials](../bgtutor-flutter/)

For a recent ARM phone choose the arm64-v8a APK. A prototype signed with
a debug key must be uninstalled once before installing a signed release.
That clears local settings and keys. Progress saved to f3s stays there.

Use Flutter 3.47.5, Android SDK 36 and JDK 17. To run a debug build on a
development device, run `flutter pub get` and `flutter run` here. Release
builds require the existing private `android/key.properties` with storeFile,
storePassword, keyAlias and keyPassword. Never commit signing material.

Open **Study** to see your time and sync status. To revoke an **Always approve**
choice, tap **MCP permissions** in the library and select the action.

## Input

Tap **Interrupt & talk** to cut the tutor short and start recording. Tap
**Send recording** when finished or use the cross to discard. The stop
icon ends playback without opening the microphone. No keyboard is required.

An attached keyboard supports the [same shortcuts as Linux](../bgtutor-linux/README.md#keyboard),
including push-to-talk. Hold Space to interrupt and stream audio, then
release to send. Tap **Change voice** or press `v` to change the tutor's
voice during a lesson. On the connection screen, `f`
connects with your entered or saved keys and `r` toggles remembering them.
Press `?` for help or tap the keyboard icon in the library.

## Everyday Bulgarian

Tap **Everyday Bulgarian** in the library, then choose **Just talk** or a
scenario. Enable **Walking mode** first to set up hands-free listening after
the greeting. Tap the flag after a turn for a review. Go back to pause and
resume later. See the [conversation guide](../bgtutor-flutter/#everyday-bulgarian).

## Hands-free audio

After the tutor's first reply, tap **Hands-free conversation** and **Start
listening**. Allow microphone and notification access. Pause for about a
second after speaking. The tutor can hear interruptions during playback
when **Speak to interrupt** is checked. Stop from the app or notification.

The recorder owns audio focus across replies. It can resume after a brief
interruption and follow the system's new input if a headset disconnects.
If audio stops arriving for eight seconds, restart hands-free in the same
lesson. Five minutes of ordinary silence still ends hands-free mode.

For a device regression check, speak twice with a full tutor reply in
between. Confirm each question gets its own transcript. Lock the screen,
ask a third question, interrupt the answer and check the notification's
stop action. Check that manual recording and replay still work afterward.

## Releases

Update the version and build number in all three Flutter pubspecs and
`Tutor.clientVersion` in [tutor.dart](../bgtutor-flutter/lib/tutor.dart). The
handshake test checks the reported release against all three manifests. Write
[the changelog](fastlane/metadata/android/en-US/changelogs/default.txt) and
refresh [screenshots](fastlane/metadata/android/en-US/images/phoneScreenshots/)
using public lesson examples. Run the shared tests and both app analyzers,
then merge to main. Dispatch the [Android workflow](../.github/workflows/android-release.yml)
with the matching tag. For example, from this repo in fish

```fish
gh workflow run android-release.yml --ref main -f tag=android-v0.3.0
```

The workflow creates the tag, builds signed APKs for three ABIs and attaches
them to the release. GitHub Actions uses ANDROID_KEYSTORE (base64),
ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS and ANDROID_KEY_PASSWORD.
FDROID_DISPATCH_TOKEN is optional. Follow the
[F-Droid release guide](https://github.com/snonux/fdroid/blob/main/docs/releasing-apps.md)
to refresh and verify the index.
