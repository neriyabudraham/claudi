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
