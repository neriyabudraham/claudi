# Contributing

Thank you for helping. עברית או אנגלית, מה שנוח.

1. For anything bigger than a small fix, open an issue first and say what you want to change and why.
2. Build and run the checks before you send a pull request:

   ```bash
   cd mac
   ./build.sh
   out/Claudi.app/Contents/MacOS/Claudi --check
   ```

3. Keep it fast and light. The Mac app uses only what comes with macOS, with no outside libraries.
4. Texts that people see are in plain Hebrew.
5. Never put keys, addresses of private servers or details of real people in code, tests or pictures.

Security problems go [here](SECURITY.md), not in an issue.

What you contribute is published under the [MIT licence](LICENSE).

## Building often?

macOS ties permissions to the signature. Without a certificate every build counts as a new app and asks again. Make a self-signed "Code Signing" certificate in Keychain Access and pass its name:

```bash
CLAUDI_SIGN="My certificate" ./build.sh install
```
