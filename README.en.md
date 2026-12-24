<p align="center"><img src="art/claudi.png" width="190" alt="Claudi: an orange 3D star with two eyes"></p>

<h1 align="center">Claudi</h1>

<p align="center">Say "Hey Claudi", talk, and watch it happen on your screen.</p>

<p align="center"><a href="README.md">עברית</a> · <a href="#install">Install</a> · <a href="PRIVACY.md">Privacy</a> · <a href="SECURITY.md">Security</a></p>

Claudi is a voice assistant for the Mac that speaks Hebrew. It is a small 3D character that lives on your screen and can be dragged anywhere. Call it and it listens, sees what is open, and works with the mouse, the keyboard and the pages in Chrome while you talk. Stop talking to it and it lets go until you call again.

Behind it is Claude, through the Claude Code you already have installed or with your own API key. There is no sign-up, no payment to us and no server of ours in the middle.

## What it does

- Opens apps and sites, switches tabs, searches, fills forms, scrolls. Simple things happen at once, without waiting for an answer.
- Works inside the page itself in Chrome, including what is far down or behind a closed menu, without moving the mouse.
- Sends a helper to work on one task in the background while you go on with another.
- Runs commands and reads files when you ask.
- Shows a live transcript next to the pointer and answers in writing. A voice can be switched on.
- Remembers what you asked it to remember.

It asks before sending, deleting or paying. Esc stops it at once.

## Install

You need a Mac with Apple silicon, macOS 26 or later and Apple's developer tools (`xcode-select --install`). To think, Claudi needs one of two: [Claude Code](https://code.claude.com/docs) installed and signed in, or an Anthropic API key.

```bash
git clone https://github.com/neriyabudraham/claudi.git
cd claudi/mac
./build.sh install
```

On first start it asks for three permissions and explains each: microphone, accessibility (to move the mouse and type) and screen recording (to see). Then say "היי קלודי" (hey Claudi).

The interface and the speech recognition are in Hebrew. Other languages are a welcome contribution.

## What leaves your computer

Speech is transcribed on the Mac. The text of your request and what is needed from the screen go straight from your Mac to your own Anthropic account. OpenAI's voices are used only if you choose one and enter your own key. Nothing reaches us: no tracking, no statistics, no automatic crash reports. Details in [PRIVACY.md](PRIVACY.md).

## Claudi on the iPhone

The app's code is in `ios`. It answers aloud and in writing, sets events, reminders and timers, prepares messages and navigates. The app itself is not in the store yet.

The thinking does not happen on the phone but on a small server that holds the connection to Claude, the instructions and the memory. That server is not in this repository. The stand-in server in the tests folder shows everything that passes between the two, and you can build your own from it.

To see every screen in a simulator you need Xcode 26 and Node:

```sh
cd claudi/ios && Tests/run.sh
```

For your own phone, create `ios/Local.xcconfig` with your team, app identifier and server. Every line is explained in `ios/Config.xcconfig`.

## On the way

Claudi for Android and Windows. They are being built now and will land here when they are ready.

## Licence and names

[MIT](LICENSE). Claudi is an independent project. It is not a product of Anthropic and is not affiliated with, sponsored or endorsed by it. Claude and Claude Code are trademarks of Anthropic.

Built at [Botomat](https://botomat.co.il/?utm_source=github&utm_medium=claudi), where people build WhatsApp bots and automations.
