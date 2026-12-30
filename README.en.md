<p align="center"><img src="art/claudi.png" width="190" alt="Claudi: an orange 3D star with two eyes"></p>

<h1 align="center">Claudi</h1>

<p align="center">Say "Hey Claudi", talk, and watch it happen on your screen.</p>

<p align="center"><a href="README.md">עברית</a> · <a href="#install">Install</a> · <a href="PRIVACY.md">Privacy</a> · <a href="SECURITY.md">Security</a></p>

Claudi is a voice assistant for the Mac that speaks Hebrew. It is a small 3D character that lives on your screen and can be dragged anywhere. Call it and it listens, sees what is open, and works with the mouse, the keyboard and the pages in Chrome while you talk. Stop talking to it and it lets go until you call again.

The thinking is done by Claude, with your own account, or by a model that runs on your computer. You can start without paying: see the [four ways to connect](#who-thinks). There is no payment to us, and no server of ours in between. An account with us is optional. Its only use is to have the same instructions, memory and history on several computers.

## What it does

- Opens apps and sites, switches tabs, searches, fills forms, scrolls. Simple things happen at once, without waiting for an answer.
- Works inside the page itself in Chrome, including what is far down or behind a closed menu, without moving the mouse.
- Sends a helper to work on one task in the background while you go on with another.
- Works directly with the services you connected to it, without opening a window. You connect them on the tools page of the settings: by signing in, by the address of an MCP server, or by an API with a key.
- Reads your calendar and adds to it, manages reminders and finds a contact, if you switched that on.
- Runs commands and reads files when you ask.
- Shows a live transcript next to the pointer and answers in writing. A voice can be switched on.
- Remembers what you asked it to remember.

Ask it to send or delete something and it does so, to the end. Tell it to wait and it prepares everything and waits. It asks first about sending, deleting or paying that you did not clearly ask for, and about any wide deletion. Esc stops it at once.

## Who thinks

You choose at the first start, and can change it at any time in the settings.

| Connection | What you need | What it costs | How it works |
| --- | --- | --- | --- |
| Claude Code | A Claude account with a subscription | The subscription | The full connection, and the fastest. If Claude Code is not installed, Claudi installs it by itself from Anthropic's site |
| API key | An Anthropic key | By use, paid to Anthropic | The same abilities, without a subscription |
| The Claude app | Anthropic's own desktop app and an account, also a free one | Nothing with a free account, within its usage limits | Claude thinks and answers in its own app, and Claudi gives it hands on the computer (a local MCP server). Tell Claudi what you want, the request opens in the app, and you press send there. The app asks you to approve tools |
| A local model | [Ollama](https://ollama.com/download) or [LM Studio](https://lmstudio.ai/download), 16 GB of memory recommended | Nothing | Everything stays on the computer and works offline. Slower, and best for simple tasks |

Claudi finds Ollama and LM Studio by itself and offers a model that fits the computer. You can also give it the address of another server on your network. The questions before sending, deleting and paying are in Claudi's own code, so they are the same with every connection.

## Install

You need a Mac with Apple silicon and macOS 26 or later, and one of the [four connections](#who-thinks).

**Talking works from macOS 27.** On macOS 26 the Mac has no speech recognition for Hebrew, so there you write to Claudi and it does the same things.

1. **[Download Claudi for the Mac](https://claudi.botomat.co.il/mac/Claudi.dmg)** and open the file. It is signed, and it passed Apple's scan for malicious software.
2. Double-click Claudi. It offers to move itself to the Applications folder, or drag it there yourself.
3. The first start has three steps: who thinks, the permissions (microphone, accessibility to move the mouse and type, screen recording to see), and an account for those who want one. Then say "היי קלודי" (hey Claudi). Full Disk Access is optional and is turned on from Claudi's settings, in the files card.

The same file and its checksum are on the [releases page](https://github.com/neriyabudraham/claudi/releases/latest). A downloaded copy looks once a day whether there is a newer version. You can switch that off in the settings.

### Building from the source

This also needs Apple's developer tools (`xcode-select --install`). A copy you build yourself does not look for new versions.

```bash
git clone https://github.com/neriyabudraham/claudi.git
cd claudi/mac
./build.sh install
```

The interface and the speech recognition are in Hebrew. Other languages are a welcome contribution.

## What leaves your computer

Speech is transcribed on the Mac. The text of your request and what is needed from the screen go straight from your Mac to your own Anthropic account. With a local model none of it leaves the computer. OpenAI's voices are used only if you choose one and enter your own key. As long as you have no account, nothing reaches us: no tracking, no statistics, no automatic crash reports. With an account, your instructions, memory, last 500 requests and the names of your computers are kept with us, encrypted, and deleting the account deletes all of it. Details in [PRIVACY.md](PRIVACY.md).

## Claudi on the iPhone

The app's code is in `ios`. It answers aloud and in writing, sets events, reminders and timers, prepares messages and navigates. The app itself is not in the store yet.

The thinking does not happen on the phone but on a small server that holds the connection to Claude, the instructions and the memory. That server is not in this repository. The stand-in server in the tests folder shows everything that passes between the two, and you can build your own from it.

To see every screen in a simulator you need Xcode 26 and Node:

```sh
cd claudi/ios && Tests/run.sh
```

For your own phone, create `ios/Local.xcconfig` with your team, app identifier and server. Every line is explained in `ios/Config.xcconfig`.

## Windows

For Windows 10 and 11: [download Claudi.exe](https://claudi.botomat.co.il/windows/Claudi.exe) and open it. The file is not signed yet, so Windows warns about it: press "More info", then "Run anyway". It installs itself for your user only, and is removed from "Installed apps". The source is in `windows`, and GitHub builds and checks it on every change. To build it yourself you need the .NET SDK: `dotnet build windows/Claudi.csproj -c Release`. A copy you build yourself does not look for new versions.

## Android

For Android 10 and later: [download Claudi.apk](https://claudi.botomat.co.il/android/Claudi.apk?v=9) on the phone and open it. It does not come from the store, so Android asks you to let the browser install apps. Then connect a key of your own: Gemini (it has free use), Claude, or another address compatible with OpenAI. The key is kept encrypted on the phone and requests go straight from it to the service you chose. Claudi can also work on top of any app: read the screen, tap, scroll and type for you. You turn this on once, in Claudi under Settings, and the text on the screen is then sent to the service you chose, only while it works on a request. A touch on the screen stops it, and it always asks before a payment. The source is not here yet.

## Licence and names

[MIT](LICENSE). Claudi is an independent project. It is not a product of Anthropic and is not affiliated with, sponsored or endorsed by it. Claude and Claude Code are trademarks of Anthropic.

Built at [Botomat](https://botomat.co.il/?utm_source=github&utm_medium=claudi), where people build WhatsApp bots and automations.
