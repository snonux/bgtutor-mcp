# BG Tutor

A personal Flutter client for the f3s citizenship server. Android and Linux share
the same Dart code. The app fetches the real study plan, lessons and exams over
MCP and opens one OpenAI Realtime session per conversation.

The tutor speaks Bulgarian by default, including hints and vocabulary drills.
Ask “Explain this in English” for one explanation or “Speak English from now
on” to switch for the rest of the lesson. Say “Продължи на български” to
switch back. The BG/EN control only sets speech recognition.

## Try it

1. Start f3s. Launch the Linux bundle's `bg_tutor` or install the APK.
2. On Linux choose **Connect with foostore**. It reads the Password fields
   of `Infra/bgtutor-mcp` and `Infra/bgtutor-openai-api-key.txt` at runtime.
   Alternatively, on either platform, enter those two values in that order.
   Paste the raw token without a Bearer prefix. **Browse lessons** checks f3s.
   The first voice session checks the OpenAI key.
3. Pick **Resume voice lesson**, a study section, an interview, an exam,
   vocabulary practice or mistake review. The featured review is the first
   section marked for review in the plan. Search matches titles and material IDs.
4. Type a reply or tap the mic, speak and tap **Send recording**. Input audio
   streams to OpenAI while recording. The cross discards the buffered turn
   before submission. The app submits automatically after 45 seconds. Switch
   **BG** to **EN** before speaking English. The model hears the audio directly,
   so the separate speech recognition caption can differ from what it heard.
5. The conversation shows your words, the tutor's words and MCP activity.
   Playback begins after the response is assembled. Captions follow the
   player clock on first play and replay. Word timings are estimates based on
   sentence pauses and speech duration. Late transcript chunks have limited
   influence on word timing. Stop shows the remaining
   text in manual mode. Back closes the session.
6. Ask the tutor to save a word or bookmark the lesson for review. Review the
   proposed change and choose **Allow once**, **Always approve** or **Skip**.
   Always approve applies to that exact MCP tool with any future arguments
   for this f3s login on this device. Saving a word and deleting a word are
   separate permissions. Select **MCP permissions** in the library to revoke
   one action or all of them. A different bearer token starts with no grants.

## Study time and automatic saves

Tap **Study** in the library or lesson to see today, the week since Monday,
the calendar month, active days and the last seven days. The timer counts
playback, recording, detected hands-free speech and up to one minute to
think between turns. Typing extends that minute. Browsing, sample chats
and waiting for the model are excluded. Hands-free practice can still count
with the phone locked.

The apps automatically send cumulative study seconds per local date and
installation to f3s through `sync_study_progress`. The server stores the
history and sums both devices. Simultaneous practice on two devices counts
twice. The app syncs every minute, after turns, on backgrounding and when
leaving. Local preferences hold counters and an unsent checkpoint for retry.
Open **Study** to check sync status or refresh totals.

**Resume voice lesson** opens the latest saved activity. The checkpoint
contains the section, status, reply count and up to 360 characters of visible
tutor text. A tutor can quote your words. The app does not upload learner
answer rows or audio as checkpoints. Resuming can repeat a question.
Autosave never grades a test or marks a section mastered. It cannot restore
an answer sheet. For a full mock, use your own 60-minute timer.

## Everyday Bulgarian

Open **Everyday Bulgarian** from the library. **Just talk** starts an open
conversation in Bulgarian. Tell the tutor a topic, change it or ask for English.
For a situation, search by Bulgarian title, category or goal. **Surprise me**
favours less familiar scenes and areas needing support. **Weak points** uses
guided practice with relevant saved vocabulary and corrected phrases. The
**Podcasts** button in the main library opens prepared episodes.

- **Role-play** puts the tutor in character. An unexpected development can
  arise after a few exchanges. **Guided** adds hints. **Free chat** treats
  a scene as a starting topic.
- **Auto** starts at A2 and follows recent approved reviews. You can pick
  A1 through C2 yourself. These suggestions are estimates for practice.
- **Natural** briefly rephrases important mistakes, **Immersion** leaves
  feedback for the end, **Intensive** encourages a retry after corrections,
  and **Silent** asks the tutor to log mistakes without interrupting aloud.
  The normal write permissions still apply.
- Enable **Walking mode** before choosing a conversation. Confirm microphone
  streaming after the greeting. Use headphones. Ask „Говори по-бавно“,
  „Смени темата“, „Запази тази дума“ or „Да отидем в ресторант“.
  A write can require unlocking the phone unless you previously selected
  **Always approve** for that action.
- Leave to pause. **Resume** uses the latest unfinished scene, its saved
  settings, reply count, last tutor excerpt and complication number. Starting
  a new scene replaces that bookmark once the new scene saves. Citizenship
  progress is separate. Use the flag after a reply or ask to finish for an
  approved review. Open **Conversation stats** for time and recent feedback.
  The app remembers style, level and corrections locally.

The app syncs conversation time and progress with f3s automatically.
Conversation time also counts towards total study time. The server stores
approved feedback and observed confidence and comprehension ratings. Topic
labels, feedback and tutor excerpts may reflect details you discussed. Use
invented details in role-plays. The model may miss a spoken request or make
a mistake. Review proposed changes before allowing them.

## Voices and models

Select **Change voice** at sign-in or in the library. Each voice has **BG** and
**EN** buttons. These play short AI-generated WAV clips bundled with the app.
They were recorded using Realtime 2.1 mini and require no network or credit.
Select **Test chat** to try the highlighted voice with the chosen model.
This opens a billable OpenAI session with no f3s tools, token or lesson data.
Go back to compare another voice. **Use** remembers the choice on this device
for new conversations.

During a lesson or test chat, choose **Change voice** or press `v`. Opening
the picker stops playback and hands-free listening. After a change, the app
opens a new Realtime connection with the lesson and up to 24 recent visible
messages. Your transcript stays on screen. The new voice answers when you
next speak or type. Restart hands-free listening if you want to use it.

[OpenAI recommends Marin and Cedar](https://developers.openai.com/api/docs/guides/realtime-conversations).
New profiles use Marin with [Realtime 2.1](https://developers.openai.com/api/docs/models/gpt-realtime-2.1).
Your saved voice and model survive updates. To reduce costs, select
[Realtime 2.1 mini](https://developers.openai.com/api/docs/models/gpt-realtime-2.1-mini).
Full 2.1 costs 3.2 times as much per uncached audio input or output token.
**Check API models** lists the Realtime aliases visible to your
key, including specialized models. A listing alone does not establish Bulgarian
pronunciation quality or compatibility with this app.

## Interrupt and talk

In manual mode, **hold Space** to interrupt the tutor and stream your
microphone audio to OpenAI. Release Space to finish the turn and request
a response. Pauses while holding Space are fine. The app ends a turn after
45 seconds. Press `x` to discard the current recording. Losing focus or
opening a dialog while holding Space cancels that turn. The app discards
turns with no signal above the digital noise floor (16 signed PCM units)
before requesting a reply. Louder background noise can still register.

On touchscreens, tap **Interrupt & talk**, then **Send recording** when done.
The `m` key also toggles recording. Use the stop icon or `s` to stop playback.
Text fields keep normal spaces. Press Esc to leave a text field.

## Hands-free conversation

After the first reply choose **Hands-free conversation** and **Start listening**.
Wear headphones so speaker echo does not trigger a turn. Speak any time during
playback to cut the answer short. The app tells Realtime where you interrupted,
keeps the start of your question and sends it after about a second of silence.
The microphone stays active, including during playback, and audio streams to
OpenAI while listening or speaking. The app pauses forwarding while waiting for
a reply. A spoken turn has a 45-second limit. After five quiet minutes the
app stops listening. Tap **Stop hands-free** to return to typing or manual voice.

A local echo filter checks for delayed copies of the tutor audio before
sending microphone samples to voice detection. Speaker volume and room
acoustics can affect it. If you still hear feedback, uncheck **Speak to
interrupt** when starting hands-free mode. The app will withhold microphone
audio during playback and for 450 ms afterwards, then listen automatically.
Tap skip or press Space to interrupt manually in this mode.

On Android allow microphone and notification access. You can lock the screen
and stop hands-free mode from the notification. Unlock to approve any changes
to f3s. If you disconnect a headset, Android can switch to the phone mic.
Short interruptions resume automatically when audio focus returns. If the
recorder disconnects or delivers no data for eight seconds, restart
hands-free in the same lesson. Leaving the lesson ends the session.

## API usage

After upgrading each device, connect to f3s once to include its existing
daily totals. **Monthly API** shows **f3s** for a shared estimate and
**local** before the first successful sync. Opening the panel refreshes the
estimate. The app also syncs on connection, after usage events and once per
minute while connected. An asterisk flags incomplete or stale results.

BG Tutor sends a random installation ID, dates, estimated USD costs, token
counts and completeness flags to the authenticated `/usage` endpoint. Each
installation contributes its own daily totals across API keys. The server
keeps recent totals when a device is offline or uninstalled. No OpenAI key,
transcript or audio is included in these requests.

Enter an optional USD budget and reset day on each device. Use the same day
and time zone to compare periods. Reset happens at local midnight on that
day, or the last day of a shorter month.

The estimate uses [Realtime token prices](https://developers.openai.com/api/docs/models/gpt-realtime-2.1-mini)
including cached input and intermediate tool rounds, plus
[transcription duration](https://developers.openai.com/api/docs/models/gpt-realtime-whisper).
Pricing changes, missing events and usage outside the synced clients can affect the
difference from your bill. The budget does not cap spending. Check
[OpenAI billing](https://platform.openai.com/settings/organization/billing/overview)
for the account balance and actual grant expiration.

## Data and scope

This prototype targets the stateless Streamable HTTP endpoint
`https://bgtutor-mcp.f3s.buetow.org/mcp` in citizenship mode. It initializes,
discovers paginated tools and reserves both timer tools for the app.
The model sees only the selected activity's tools and the shared vocabulary
and mistake tools. Voice samples use no MCP tools.
The app executes calls locally against f3s. Read-only calls run automatically.
Tutor writes, including grading a full exam, prompt unless already approved.
The model sees tool results, including selected study and learner data.
The model may make mistakes. Check any proposed save carefully.

The app contacts OpenAI directly for AI speech, transcription and reasoning.
This uses billable API credits. It never bundles the keys. Use it only on a
trusted personal device with your own API key. Android can remember both
values using Flutter Secure Storage. To forget them, uncheck the box and
connect successfully again or clear app storage. Linux reads foostore on
demand and temporarily stores the latest tutor WAV in a private directory
until the lesson closes. An abrupt exit may leave that audio in temporary storage.
See the [Android](../bgtutor-android/) and [Linux](../bgtutor-linux/) build guides.

## Build and verify

Use Flutter 3.47.5 with Dart 3.13.4, Android SDK 36 and JDK 17. Linux needs
Flutter's GTK build dependencies, libsecret, GStreamer with app/audio development
files and WAV playback, and PulseAudio or PipeWire with parecord and pactl.
Run these commands from this directory.

```sh
flutter pub get
flutter analyze
flutter test
```

The following checks need the Go toolchain and the adjacent bgtutor-assets
checkout for the disposable server, or foostore and live f3s for remote checks.
Only the optional voice check uses OpenAI credits. Its argument must be a short
raw mono 24 kHz signed 16-bit little-endian PCM file.

```sh
dart tool/all_tools.dart
dart tool/all_tools.dart --live
dart tool/check.dart
dart tool/check.dart /path/to/short-sample.pcm
dart tool/check_conversation.dart /path/to/bulgarian-24khz-mono-s16le.pcm
```

The disposable test uses a new data directory and symlinks only the prepared
citizenship-test folder. The live check exercises the read tools across modes and reads the study summary.
The voice check refuses write calls.
