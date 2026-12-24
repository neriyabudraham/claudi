# Privacy

Claudi has no server of its own. Botomat, who builds it, receives nothing from it: no account, no tracking, no statistics, no crash reports.

| What | Where it goes | When |
| --- | --- | --- |
| Your voice | Nowhere. It is transcribed on the Mac by Apple's speech recognition. | – |
| The text of what you asked, and the parts of the screen needed to do it (names of buttons, text of a page, sometimes a picture of the window) | To Anthropic, through your own Claude Code or your own API key | While you talk to Claudi |
| The text of an answer | To OpenAI, with your own key | Only if you chose one of its voices. Off by default. |
| What you asked it to remember | A file on the Mac: `~/Library/Application Support/Claudi` | When you ask |
| A log for finding faults | The same folder, up to 2 MB | Always. Delete it whenever you like. |
| Chrome's history, to learn which sites you work with | Stays on the Mac. A short list of your sites is part of what Claude is told. | Only if you switch it on. Off by default. |

Anthropic and OpenAI handle what they receive under their own terms and your settings with them.

To remove everything: quit Claudi, move it to the Trash, delete the folder above, and remove the keys you entered by searching for `claudi` in Keychain Access.

## The iPhone app

Everything above is about the Mac app. The iPhone app works with a server: the text of a request goes there and from there to Anthropic, together with your instructions and what you asked Claudi to remember, and, only when the request needs them, your location, matching contacts or calendar entries. Speech is turned into text on the phone; on a phone without speech recognition of its own, Apple's service does it. The server keeps the instructions, the memory, the last 500 requests and the list of connected devices, and all of them can be deleted in the app's settings. The copy we distribute talks to our server: https://claudi.botomat.co.il/privacy. A copy you build talks to the one you name in `ios/Local.xcconfig`.
