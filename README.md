# Kista

A local vault for environment variables on macOS. ("Kista" is Old Norse for chest.)

> **Status:** a personal project, version 0.1. It has tests but no security audit, and no prebuilt release: you build
> it from source. Keep a backup of your values somewhere else.

![Kista's window: a project with its Base layer, the local environment turned on, and masked variables](docs/screenshots/main.png)

## Why

`.env` files sit in plain text inside every repository, and AI coding agents now read whole workspaces. Kista keeps
those values in an encrypted vault outside the repo and hands them to your shell only where and while you need them:
inside the project's folder, with an environment explicitly turned on, and only while the vault is unlocked.

## How it works

It replaces the `.env` files in your projects. Variables live in one encrypted file, organized as
projects → environments (local, staging…) → `KEY=value`. Everything starts off. Turn an environment on and its
variables appear in fish **only inside that project's folders**. Turn it off, lock the vault, leave the folder or quit
the app, and they are gone at the next prompt. No `.env` in the repo.

```
fish prompt ──► kista hook fish ──(Unix socket, 0600)──► Kista.app (menu bar)
kista run -- cmd ──(same socket)──► gets vars ──► exec(cmd)      memory: open vault + active envs
                                                                 disk: encrypted vault + key in Keychain
```

## Requirements

- macOS 27, Xcode (the SwiftUI macros ship with it)
- [fish](https://fishshell.com) as the shell where you run your projects

## Install

1. **Signing certificate (optional, once).** Keychain Access → Certificate Assistant → Create a Certificate…
   Name it `Kista Dev`, identity type *Self-Signed Root*, certificate type *Code Signing*. See [Signing](#signing-and-keychain-prompts).
2. **Build:** `SIGN="Kista Dev" ./build.sh` (or `./build.sh` for ad hoc signing). It installs
   `~/Applications/Kista.app` and `~/.local/bin/kista`. When `codesign` asks to use the certificate's private key,
   click **Allow**, not "Always Allow" (see below).
3. **fish hook:** check that `~/.local/bin` is on your PATH (`type kista`). If it is not, run once:
   ```fish
   fish_add_path ~/.local/bin
   ```
   Then add to `~/.config/fish/config.fish`:
   ```fish
   kista init fish | source
   ```
4. Open Kista (runestone in the menu bar) → **Unlock with Touch ID…** (or your Mac password).

## Use

- **Project:** **New Project** in the sidebar: a name, the repo folder and the environments. If the folder has a
  `.env`, Kista offers to import it into Base and can delete the original afterwards. More folders: **Link Folder…**.
- **Layers:** the **Base** layer applies to every environment; an environment overrides any key it repeats. In an
  environment, inherited keys show dimmed ("from Base") and overrides show in gold ("overrides Base").
- **Values** stay masked. Reveal one at a time (it hides again after 30 s), copy, edit, or override a Base value in
  the current environment. Search filters by key.
- **Turn on:** the switch in the project's banner, or menu bar → project → environment. It needs a linked folder.
  In a terminal inside the folder, press Enter: `echo $DATABASE_URL`. `$KISTA_ACTIVE` holds `project/environment`
  if you want it in your prompt.
- **Without touching the shell:** `kista run -- npm run dev` injects into that one process.
- **Docker Compose:** replace `env_file: .env` with `environment: [DATABASE_URL, …]` (passes values through from the shell).
- **Export:** **… → Copy as .env** puts it on the clipboard, marked concealed and cleared after 60 s. To keep a copy or
  move to another Mac, use **… → Export Backup…** (a password-encrypted `.kistabak`). **Import Backup…** merges it
  into the vault or replaces it.

The menu bar icon shows the state: dimmed outline = locked, outline = unlocked with nothing on, solid = an environment is on.
Its panel lists the projects with the environment that is on, and turns them on or off without opening the window.

| Overrides and inherited keys (dark) | Importing a `.env` | Menu bar panel |
|---|---|---|
| ![A staging environment: inherited keys dimmed, an override in gold](docs/screenshots/staging-dark.png) | ![Import sheet with a preview of new, changed and unchanged keys, and warnings](docs/screenshots/import.png) | ![Menu bar panel listing projects and their active environment](docs/screenshots/menu.png) |

The screenshots come from the debug demo mode, with fake data.

**Open Kista…** opens the window; while it is open, Kista is in the Dock. ⌘W (or the red button) closes the window and
Kista goes back to the menu bar only. ⌘Q quits Kista, which turns every environment off.

## Security model

- On disk there is only ciphertext: `~/Library/Application Support/Kista/vault`, AES-256-GCM. The key is a generic
  password in the login Keychain, released to Kista only, after Touch ID or your password.
- Locks itself when the screen locks, when the Mac sleeps, and after 8 h without input.
- Hardened runtime, so another process cannot inject code into Kista to read the key.
- The window is excluded from screenshots and screen sharing.
- **Not protected:** an environment that is **on**. While the vault is unlocked, any process running as your user can get
  those variables (`cd folder && kista run -- env`), AI agents included. Off or locked = out of reach.
- Turning off does not reach processes that are already running: a dev server, container or agent session keeps the
  values until restarted.
- Leaving the folder unsets the project's keys. A value you had exported before under the same name does not come back.
- If the Keychain key is lost, the vault file cannot be read: keep a backup. Kista never overwrites a vault it cannot
  open. On that screen, **Import Backup…** or **Create New Vault…** first move the old file to
  `~/Library/Application Support/Kista/Old vaults/` and keep the old key in the Keychain under another name.

## Signing and Keychain prompts

The Keychain ties the vault key to the exact app binary unless the app is signed with an Apple-issued certificate
that has a Team ID. With ad hoc or a self-signed certificate, the first unlock after a rebuild that changed the code
asks for Keychain access once. **Always Allow** is fine for that prompt: it authorizes that exact build only.
To never see it, sign with an *Apple Development* certificate (free with an Apple ID in Xcode → Settings → Accounts).

Do not answer "Always Allow" when `codesign` asks for the certificate's private key: anything running as you could
then sign a fake binary that the Keychain trusts.

## Uninstall

Export a backup first if you want to keep the values (**… → Export Backup…**). Then:

1. Quit Kista (⌘Q) and remove the `kista init fish | source` line from `~/.config/fish/config.fish`.
2. Delete `~/Applications/Kista.app`, `~/.local/bin/kista` and `~/Library/Application Support/Kista/` (the vault,
   the socket and any old vaults).
3. In Keychain Access, delete the items named `sh.celo.kista` (the vault key, plus any old keys), or run
   `security delete-generic-password -s sh.celo.kista` until it says the item could not be found.
4. If you created the `Kista Dev` certificate, delete it in Keychain Access too.

## CLI

```
kista init fish                  print the fish hook
kista hook fish <state> [keys…]  used by the hook on every prompt
kista run -- <cmd> [args…]       run cmd with the active environment of the current folder
```

## Development

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

- `Sources/KistaCore`: model, crypto, `.env` parser, fish script, socket. Covered by `Tests/KistaCoreTests`
  (the fish test runs a real fish).
- `Sources/kista`: the CLI, Foundation only so the hook starts fast (~7 ms).
- `Sources/KistaApp`: the SwiftUI menu bar app.
- **Demo mode** (debug builds only), for UI work without Touch ID, the Keychain, the socket or the disk:
  `KISTA_DEMO=main swift run KistaApp`. Screens: `main`, `staging`, `noSelection`, `empty`, `importEnv`, `newVariable`,
  `newProject`, `newEnv`, `exportBackup`, `importBackup`, `locked`, `missingKey`, `menu`, `menuLocked` (the menu bar
  panel shown in a window). Add `KISTA_DEMO_DARK=1` for dark mode. For a faithful picture, capture the demo window with
  `screencapture -l <window id>`; `KISTA_DEMO_SHOT=/tmp/shot` saves PNGs without Screen Recording permission, but the
  sidebar comes out empty.
- `art/icon.swift` renders `art/icon.png`; the commands in its header turn it into `AppIcon.icns`.
- `design/`: the icon exploration page (`icons.html`), the brief for the UI redesign and the designer's handoff
  (`HANDOFF.md`, with the prototype in `prototype/`).

## License

MIT. See [LICENSE](LICENSE).
