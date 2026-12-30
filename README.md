# Who Asked

**Find out which app is behind a macOS permission dialog.**

Have you ever seen a macOS dialog like this and wondered where it came from?

<img src="images/dialog.png" width="320" alt="A macOS dialog that says: “node” would like to access files on a removable volume. The buttons are Don't Allow and Allow.">

It doesn't say which app started `node`, what it was running, or why. Who Asked opens a small window beside the dialog that tells you:

<img src="images/side-by-side.png" width="798" alt="The same dialog with the Who Asked window beside it. The window shows that Terminal started a tool called photo-backup, the command it ran, what it wants, when it asked, and the likely reason.">

*An example with made-up details.*

It works with macOS privacy dialogs in general, such as requests for:

- files on removable or network volumes, or in your Desktop, Documents or Downloads folder
- the camera, microphone or screen recording
- contacts, calendars, reminders or photos
- control of another app

Password, keychain and firewall prompts work differently and aren't covered.

## Install

You need macOS 14.4 or later, an admin account, and Apple's command line tools (`xcode-select --install`).

```bash
git clone https://github.com/rutvik106/who-asked.git
cd who-asked
./scripts/install.sh
```

This builds the app on your Mac, puts it in `~/Applications`, and starts it now and each time you log in. There's no ready-made download yet, because macOS blocks downloaded apps that Apple hasn't notarized.

## Use

There's nothing to do until a dialog appears. The window closes about 15 seconds after you answer the dialog. Click the speech bubble in the menu bar to see recent requests, clear them, or quit.

**Who, what and when** come from macOS. **Likely why** is a guess based on the program's command and folder. When there's no good clue, it says *Unknown*, because macOS doesn't record a reason.

## Privacy

- It makes no network connections.
- It never clicks Allow or Don't Allow, and needs no special permissions itself.
- It hides passwords, tokens and keys it recognizes in commands. It can't recognize every secret, so check copied details before you share them.
- It keeps the last 50 requests in `~/Library/Application Support/WhoAsked`, readable only by your account.

## How it works

1. macOS's privacy service (`tccd`) logs which process is asking just before it shows a dialog. Who Asked follows that log with `log stream`, and ignores look-alike messages from other programs.
2. It immediately looks up the process and its parents, because short-lived tools are often gone before you've read the dialog.
3. It finds the dialog's position from the list of on-screen windows and opens beside it.

The log messages and dialog windows aren't a public Apple interface, so a macOS update could break this.

## Known limits

- It has only been tested on macOS 27.2, on one Mac. Reports from other versions are very welcome.
- If the program that started a tool has already closed, *Started by* says *Unknown*.
- The window is in English only.

## Uninstall

This also deletes the history.

```bash
"$HOME/Applications/Who Asked.app/Contents/Resources/uninstall.sh"
```

## Contributing

Issues and pull requests are welcome. Before you paste copied details into an issue, check them for anything private.

```bash
swift test              # needs Xcode
./scripts/build.sh      # builds "build/Who Asked.app"
```

The logic is in `Sources/WhoAskedCore` and has tests. The window, menu and log reader are in `Sources/WhoAsked`.

## License

[MIT](LICENSE)
