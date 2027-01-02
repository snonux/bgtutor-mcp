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

## Sample chat

![Voice trial with live Bulgarian replies](screenshots/chat.png)

## Keyboard

Press **?** or use the keyboard button for help. Type **/** and a few letters
in order, such as `hndfr` for hands-free. Enter keeps the filter and returns
to navigation. Esc clears the filter, then closes help. In text fields,
letters are ordinary input. Press Esc to return to shortcuts.

![Fuzzy help filtered to voice shortcuts](screenshots/help.png)

| Screen | Keys |
| --- | --- |
| Connect | `f` foostore, `i` token, `a` API key, Enter connect, `q` quit |
| Library and lists | `j` / `k` next or previous, `gg` / `G` first or last, Enter or `l` open, `h` / `q` back |
| Library | `/` search, `x` clear, `r` resume, `w` words, `m` mistakes, `e` exams, `i` interview |
| Library | `c` Everyday Bulgarian, `o` podcasts |
| Everyday Bulgarian | `f` just talk, `s` surprise me, `w` weak points, `r` resume, `/` filter, `x` reset, `j` / `k` select, Enter start |
| Everyday settings | `m` style, `d` difficulty, `a` corrections, `b` walking mode, `i` stats, `u` refresh, `p` permissions |
| During a conversation | `z` request a review after a reply in manual mode |
| Connect, library or lesson | `v` or **Change voice** to choose a voice and model |
| Voices | `b` / `e` Bulgarian or English clip, Space stop, `c` test chat, `m` switch model, `a` check API, Enter save |
| Lesson | `i` type, Enter send, hold Space to interrupt and stream, release to send, `m` toggle recording, `s` stop playback, `x` discard, `f` hands-free, `b` recognition language, `r` replay |
| Lesson and help | `j` / `k` scroll, `gg` / `G` top or bottom |
| Hands-free | `t` toggle automatic interruptions in setup, Space skip during playback |
| Confirmation | `y` allow once, `a` always approve this MCP action, `n` decline |
| Library or lesson | `u` monthly API usage, `t` study time |
| Library | `p` MCP permissions |
| MCP permissions | `j` / `k` select, Enter revoke selected, `x` revoke all |
| Usage | `i` amount, `d` day, `o` OpenAI billing, `s` save |
