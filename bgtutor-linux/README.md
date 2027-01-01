# BG Tutor for Linux

A native Flutter desktop client for [BG Tutor](../). See the
[shared guide](../bgtutor-flutter/) for credentials, voice controls and costs.

Build from this directory with Flutter 3.47.5, the GTK desktop toolchain,
libsecret, GStreamer (including app, audio and WAV support), and PulseAudio
or PipeWire with pactl and parecord.

```fish
flutter pub get
flutter analyze
flutter build linux --release --no-tree-shake-icons
./build/linux/x64/release/bundle/bg_tutor
```

Keep the entire bundle together. **Connect with foostore** reads your two
credentials when you connect. Manually entered keys last for this session.
