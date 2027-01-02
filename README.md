# BG Tutor

Learn Bulgarian by speaking with a tutor. Practise a citizenship interview,
review grammar, or take a mock exam. The tutor speaks Bulgarian unless you
request English. Follow the captions, ask for a hint or interrupt by speaking
in hands-free mode.

[Android release](https://github.com/snonux/bgtutor-mcp/releases/tag/android-v0.3.0) ·
[Add Paul's F-Droid repository](https://fdroid.link/#https://snonux.github.io/fdroid/repo?fingerprint=04B05FB0565543E058372B867B3D3A699D9D668388CE670478EDD4116D736DF7) ·
[Linux setup](bgtutor-linux/) · [Voice and privacy guide](bgtutor-flutter/)

<p>
  <img src="bgtutor-android/fastlane/metadata/android/en-US/images/phoneScreenshots/1.png" width="30%" alt="Bulgarian lesson and live captions">
  <img src="bgtutor-android/fastlane/metadata/android/en-US/images/phoneScreenshots/6.png" width="30%" alt="Everyday Bulgarian scenarios, correction styles and walking mode">
  <img src="bgtutor-android/fastlane/metadata/android/en-US/images/phoneScreenshots/3.png" width="30%" alt="Starting hands-free conversation">
</p>

## Get started

The voice apps require a personal token for the private f3s citizenship server
and an OpenAI API key with credits or billing enabled. Voice, typed answers
and lesson context go to OpenAI. The monthly API estimate combines synced BG Tutor usage across devices.
Select **Study** for daily, weekly and monthly study time across devices.
The apps save time and your latest lesson prompt to f3s every minute and
after turns. Choose **Always approve** for individual tutor actions or keep
reviewing each request. Manage these choices under **MCP permissions**.

1. Install **BG Tutor** from the [F-Droid repository](https://github.com/snonux/fdroid#add-it-to-your-phone)
   or build the Linux client.
2. Enter both credentials or use foostore on Linux. Pick **Browse lessons**.
3. Choose a lesson. Type, use the microphone, or enable **Hands-free conversation**
   after the opening reply. Headphones help prevent echo.

## Everyday Bulgarian

Select **Everyday Bulgarian** in the library or press `c`. Choose **Just talk**,
**Surprise me**, **Weak points**, or one of 30 real-life scenarios. Turn on
**Walking mode** to set up hands-free listening after the greeting. Try
„Да сменим ситуацията. Сега съм в такси.“ to switch scenes by voice.
Ask „Как се справих? Да приключим разговора.“ to finish with feedback.

Each mode has its own tools. Conversation practice has a separate bookmark
and contributes to the overall study timer. See the [practice guide](bgtutor-flutter/#everyday-bulgarian)
for correction styles, adaptive difficulty and what gets saved.

## Try a voice

New installations use Marin with Realtime 2.1. You can choose 2.1 mini for
lower costs. Updates preserve a saved voice and model.

Select **Change voice** or press `v` at sign-in, in the library or during a lesson.
On Linux the button shows the current voice in the top bar. Press **BG** or **EN** next to
any voice to compare offline phrases. **Test chat** starts a live, billable
conversation with the selected model, separate from your learner record.
Press **Use** to save your choice. During a lesson the new voice takes over
on the next turn.

On Linux or Android with a keyboard, **hold Space** to interrupt and talk.
Release it to send. Press **?** for shortcuts and **/** to search them.

<p>
  <img src="bgtutor-android/fastlane/metadata/android/en-US/images/phoneScreenshots/4.png" width="30%" alt="Voice and model selector">
  <img src="bgtutor-android/fastlane/metadata/android/en-US/images/phoneScreenshots/5.png" width="30%" alt="Sample chat with Cedar">
</p>

[Linux keyboard guide](bgtutor-linux/README.md#keyboard)

<p>
  <img src="bgtutor-linux/screenshots/chat.png" width="48%" alt="BG Tutor on Linux">
  <img src="bgtutor-linux/screenshots/help.png" width="48%" alt="Linux keyboard help filtered to voice commands">
</p>

## Source

| Directory | Contents |
| --- | --- |
| [bgtutor-mcp](bgtutor-mcp/) | Go MCP server, [podcast preparation](bgtutor-mcp/PREPARE.md), [citizenship guide](bgtutor-mcp/CITIZENSHIP.md) and server build instructions |
| [bgtutor-linux](bgtutor-linux/) | Native Linux Flutter runner and desktop build |
| [bgtutor-android](bgtutor-android/) | Android Flutter runner, background voice service, signing and store listing |
| [bgtutor-flutter](bgtutor-flutter/) | Shared interface, Realtime audio, MCP tools and integration tests |

Run Go commands inside `bgtutor-mcp/` and Flutter commands in the relevant
Flutter directory. Build the server container from the repository root.
Server releases use `vX.Y.Z` and Android releases use `android-vX.Y.Z`.

[Quality audit and end-to-end results, 2 January 2027](docs/quality-audit-2027-01-02.md)

[MIT license](LICENSE)
