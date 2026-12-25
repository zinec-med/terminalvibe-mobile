# TerminalVibe for the phone

Your [TerminalVibe](https://github.com/zinec-med/terminalvibe-rs) desktop in your pocket, on Android and iOS: follow what the agents do, answer their questions, review their changes, start new work and use your terminals. The app is Flutter; what talks to the desktop is Rust.

<p>
<img src="docs/threads.png" width="24%" alt="The list: questions that can be answered right there, live work, recent threads">
<img src="docs/chat.png" width="24%" alt="A thread">
<img src="docs/review.png" width="24%" alt="Reviewing changes, with a remark on a line">
<img src="docs/light.png" width="24%" alt="By day">
</p>

## Pair it

1. On the computer: TerminalVibe, **Settings, Phone app**, and turn it on. It shows a code.
2. On the phone: **Scan the code**. The phone's own camera works as well, and so does typing the address and the key.

Both have to be in the same network, or in the same VPN such as Tailscale. There is no account and no server in between. Several desktops can be paired.

## What it does

| | |
| --- | --- |
| **Threads** | Grouped by what they need: questions first (answer them in the list), then work in progress, live, then the rest. Filter by project, search, pin, settle, rename, delete, several at once |
| **Chat** | Streams as it is written: Markdown, tables, highlighted code, steps, subagents, live blocks. Photos, `@` files, `/` commands, `$` skills, dictation, reading aloud |
| **While it works** | Steer, queue, send later, stop, continue. Approve or deny; answer with choices or in your own words |
| **Settings of a thread** | Agent, model, effort and access |
| **Review** | All changes of a thread by file. Tap a line to remark on it; the remarks go into your next message |
| **Git** | Commit, push, open a pull request, run the tests: one tap that asks the agent |
| **Terminals** | The desktop's own, in phone size: a key bar, sticky Ctrl and Alt, pinch to zoom, history with search. New shells and SSH hosts |
| **Files and previews** | Read the project's files, and open what runs on the desktop's `localhost` |
| **Notifications** | Questions and finished work |
| **Look** | The desktop's theme or one of nine, dark and light. On tablets the list and the thread stand side by side |
| **Without a connection** | What was read before stays readable |

## Good to know

- **The link is plain HTTP**, because the desktop serves it that way. The key keeps others out, but does not encrypt. Use it in networks you trust, or through a VPN.
- **Notifications come from the phone, not from a server.** On Android *Keep watching* goes on listening while an agent works. iOS suspends apps in the background: there you hear of it when you open the app again.
- The key is kept in the Keychain or the Android Keystore, and the app can be locked with face, finger or code.

## Build it

You need [Flutter 3.50](https://docs.flutter.dev/get-started/install) and [Rust](https://rustup.rs), and for Android Java 21; the right Rust version and its targets install themselves.

```bash
flutter run
```

```bash
flutter build apk --release
```

```bash
flutter build ipa
```

For releases, put your Android key into `android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`); without it the APK is signed with the debug key. For iOS choose your team in Xcode.

## How it is laid out

| Path | What |
| --- | --- |
| `rust/src` | Pairing, the link and its reconnecting, sync, chats, diffs, terminals |
| `rust/src/api` | What Dart sees. After a change run `flutter_rust_bridge_codegen generate` |
| `lib/screens`, `lib/widgets` | The app |
| `lib/theme.dart` | Colours, corners, what floats |
| `tool/e2e` | The real desktop in a virtual screen with a stand-in agent, and the app driven over HTTP |

## Test it

```bash
cd rust && cargo test
```

```bash
flutter test
```

Against a real desktop (Linux, with Xvfb), which prints what the tests need:

```bash
tool/e2e/desktop.sh path/to/terminalvibe-native
```

With those variables set, `cargo test` also runs `tests/desktop.rs`, and `flutter run -d linux -t tool/e2e/app.dart` starts the app linked to it.
