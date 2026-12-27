# Privacy

Without an account, nothing about you reaches Botomat, who builds Claudi: no tracking, no statistics, no crash reports. An account is optional, and the table says what it keeps.

| What | Where it goes | When |
| --- | --- | --- |
| Your voice | Nowhere. It is transcribed on the Mac by Apple's speech recognition. | Never |
| The text of what you asked, and the parts of the screen needed to do it (names of buttons, text of a page, sometimes a picture of the window) | To whoever you chose to do the thinking: Anthropic, through your own Claude Code, your own API key or the Claude app; or a model on your computer, and then it stays there. If you gave the address of a model on another computer, it goes to that computer. | While you talk to Claudi |
| Requests you make through the Claude app, and its answers | They are kept in your Claude account, like any other chat there | Only if you chose the Claude app |
| The text of an answer | To OpenAI, with your own key | Only if you chose one of its voices. Off by default. |
| Your instructions, what you asked it to remember, and the last 500 requests with their answers | A folder on the Mac: `~/Library/Application Support/Claudi` | Always. Every line can be deleted in the settings. |
| The same three, and the names of your computers | To our service, my-claudi.botomat.co.il, where they are kept encrypted | Only if you connect an account, with Google. The history can stay on the Mac. |
| Requests to the services you connected, and their answers | From the Mac straight to that service. The answer is given to Claude, so that it can tell you. | Only for services you connected in the settings, when a request needs them |
| Calendar, reminders and contacts | Read on the Mac. What a request needs from them is given to Claude. | Only if you switched each of them on. Off by default. |
| Keys and sign-ins of those services | The Mac's keychain | Until you remove the service |
| A log for finding faults | The same folder, up to 2 MB | Always. Delete it whenever you like. |
| Chrome's history, to learn which sites you work with | Stays on the Mac. A short list of your sites is part of what Claude is told. | Only if you switch it on. Off by default. |

A copy that was downloaded and not built from the source also asks claudi.botomat.co.il once a day whether there is a newer version. The question carries nothing about you or the Mac. Like any web request, it shows the server the address it came from. It can be switched off in the settings.

What the account keeps, for how long, and how to get a copy or delete it: https://my-claudi.botomat.co.il/privacy.

Anthropic and OpenAI handle what they receive under their own terms and your settings with them.

To remove everything: if you connected the Claude app, disconnect it first in Claudi's settings. Then quit Claudi, move it to the Trash, delete the folder above, and remove the keys you entered by searching for `claudi` in Keychain Access. An account is deleted on its own page, https://my-claudi.botomat.co.il.
