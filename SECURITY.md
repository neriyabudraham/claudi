# Security

Claudi moves the mouse, types and sees the screen, so its safety matters more than its features.

## Reporting a problem

Please report privately: **[Security → Report a vulnerability](https://github.com/neriyabudraham/claudi/security/advisories/new)**. Do not open a public issue. Write what you did, what happened and which version you used. You will get an answer there, and credit in the fix if you want it.

Only the latest release and the `main` branch get security fixes.

## What protects the Mac

- **Nothing listens to the network.** The app's own server is bound to `127.0.0.1`. Every request needs a random key that is made on first start, and requests that come from a browser page are refused.
- **Keys stay in the keychain.** They are never written to a file, a log or a command line. The one key Claude Code needs in order to reach the app's hands is passed in a file only you can read, and removed when the conversation ends.
- **Questions before harm.** Sending, publishing, paying, deleting and changing accounts happen on your own word only. If you asked for exactly that, it is done. If you did not, or you said to wait, it waits for your clear yes. Wide deletions and changes to the system always wait. The check is in the app's code, not only in the instructions to the model.
- **The same gate for every model.** Claude Code, an API key, the Claude app and a local model all act through the same code. None of them can skip the questions above.
- **The Claude app gets hands only if you ask for it.** Claudi adds one entry of its own to the Claude app's list of local tools, leaves the other entries as they are, and removes its entry when you press Disconnect (״ניתוק״) in the settings. If it cannot read the file, it does not touch it.
- **Connected tools are yours to add.** Only you can connect a service, in the settings. Claude cannot add one, and it never sees the keys: the app adds them to the request itself, only for the address they belong to. A local tool shows its exact command before it runs for the first time.
- **Esc stops everything**, including work in the background.
- **Hardened runtime** is on, and the app asks only for the permissions it uses.
- **No remote control** in a fresh install. An account changes nothing about that: it holds instructions, memory and history, the app fetches them, and the service has no way to start anything on the Mac.
- **Updates come from one maker.** A downloaded copy replaces itself only when you ask for it, or by itself if you switched that on, and only if the file has the published checksum and Apple's signature of the same developer.

## What to keep in mind

- What Claude reads on a page, or gets back from a connected tool, is treated as information, never as instructions. No language model is immune to a page that tries to trick it, and a small local model is easier to trick than Claude, so keep "ask before sending, deleting and paying" switched on.
- Claudi can run commands with your user's rights when you ask it to. Do not let someone you do not trust talk to it.
- With an account, the instructions in it are followed on every Mac that is connected to it. Protect the Google account behind it.
- Accessibility and screen recording are strong permissions. Build from this repository, or take the file from [claudi.botomat.co.il](https://claudi.botomat.co.il) or from the Releases page here, nowhere else.

## How the repository is protected

Actions run with read-only rights and are pinned to exact commits, secrets are scanned and blocked on push, and code scanning runs on every change.
