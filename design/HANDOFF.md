# Kista UI redesign: handoff for implementation

This is the handoff for the redesign described in `design/ui-brief.md`. It is written for whoever implements it
(you, or Claude Code). Read it together with the existing code: the redesign changes the window, sheets and menu,
not the vault, crypto, socket or fish hook.

- **Canvas (source of truth for the look):** a private Claude Design canvas, not published. It held one clickable
  prototype, every screen in light | dark side by side, and a spec board; its source is the prototype below.
- **Prototype source:** `design/prototype/kista-prototype.dc.html`. Open it as text, not in a browser (it needs the
  canvas runtime). The `<script>` at the bottom is an executable spec of the behaviour: state per screen, import
  preview (new / changed / unchanged + warnings), reveal rules, what each menu item does. The markup above it has
  every string, size and colour.

> The prototype's copy is in **Brazilian Portuguese** and uses **homolog** where the English brief says **staging**.
> The app today is in English. See "Decisions" below and the string table at the end.

---

## 1. Decisions to make before coding

1. **Language.** Ship English (current) with the pt-BR copy as a String Catalog localization, or pt-BR only.
   Recommendation: English base + `pt-BR` in `Localizable.xcstrings`; the table in §9 has both.
2. **"Create new vault…" on the key-not-found screen** is new. It must keep the README promise ("never overwrites a
   vault it cannot open"): move the old file to `…/Kista/Old vaults/vault-<date>` and start empty. Drop the button if
   you prefer the current behaviour (only Import Backup).
3. **Reveal = one at a time, auto-hides after 30 s.** Today `revealed` is a `Set` and revealing turns the value into
   an editable field. The design separates **reveal** (read-only, eye) from **edit** (pencil, inline field +
   Save/Cancel).
4. **Features in the code that the design has no slot for.** Keep them; suggested places:
   - Copy as .env / Copy Base as .env → toolbar "…" menu (above Export Backup).
   - Rename / delete project → sidebar row context menu + "…" menu.
   - Rename / delete environment → context menu on the layer segment.
   - Remove a linked folder → context menu (or ×) on the folder chip.
5. **Menu highlight colour.** In the prototype, menu rows highlight in petrol blue. A real `MenuBarExtra(.menu)`
   uses the system accent and you cannot change it. That is fine: implement the menu as native, ignore the teal there.

---

## 2. Design → existing code

| Design | Today | Change |
|---|---|---|
| Menu bar icon, 3 states | `MenuIcon.swift` (dimmed outline / outline / solid) | None. Already matches. |
| Menu: locked = Unlock, Open, Quit | `MenuContent` | Add a disabled status line at the top ("Vault locked"). |
| Menu: unlocked = projects → environments | `MenuContent`, `Picker` per project | Keep `Picker` (gives checkmarks). Title `"\(name)"`, put the active env (or "off" / "no folder") as the trailing text if you use `Menu` + `Picker(.inline)`. Status line "Vault unlocked · 1 environment on". Disable env items for a project with no folder. |
| Locked screen | `ContentUnavailableView` | Custom view (§4.1): app icon, title, text, large capsule button. |
| Key not found | `ContentUnavailableView` | Custom view (§4.2): vault path box, Import Backup… (prominent), Create New Vault… (see Decision 2). |
| Sidebar | `List` with `circle`/`circle.fill` labels | `ProjectRow` (§5): name + status line with gold dot. Footer: New Project, Lock. Export/Import Backup move to the "…" menu. |
| Project detail | `Form(.grouped)` with sections | Replace with the custom layout in §4.3 (folders row, active banner, layer picker, `Table`). |
| Import sheet | `ImportSheet` | Add source picker (Paste / File), destination segmented, preview list, warnings box, "delete original" checkbox. `DotEnv.parse` already gives `vars` + `warnings`. |
| Backup export/import | `NSAlert` + password prompts | Two sheets (§4.6, §4.7) using `fileExporter` / `fileImporter`. Keep the crypto as is. |
| Empty state | `ContentUnavailableView("Choose or create a project")` | When `vault.projects.isEmpty`: §4.4. When projects exist but none is selected: keep the simple one. |
| Window | `Window("Kista", id: "main")`, min 760×520 | Default 960×640, min 820×520. Keep `sharingType = .none`. |

---

## 3. Behaviour rules (all screens)

- **No value in clear text without an action.** Masked value = always 12 `•` (never the real length).
- **Reveal one at a time.** Revealing another key hides the previous one. Hide after 30 s, on layer/project change,
  on lock, and when the window closes.
- **Edit** shows the value in a field only while editing. Save writes to the current layer. Esc cancels.
- **Inherited rows** (environment layer, key only in Base): dimmed text, tag "from Base", actions = reveal, copy,
  **override** (copies the Base value into this env and opens edit). No edit/delete on inherited rows.
- **Override rows** (key in env and in Base): gold row tint + tag "overrides Base". Deleting one makes Base apply again;
  the confirm text says so.
- **Rows are the merged view, sorted by key** (env rows + inherited rows), so overrides sit where you expect them.
  "Show inherited from Base (N)" toggles the inherited rows.
- **Search** filters by key, case-insensitive, substring, across the visible rows. "No key contains "X"." when empty.
- **Activation** needs at least one linked folder and one environment. Otherwise the switch and picker are disabled
  and the banner text says why. Switching on from the banner uses the selected layer if it is an env, else the first.
- **Copy** uses the existing `store.copy` (concealed, cleared after 60 s); show a short confirmation (toast or
  `.help`-style transient label): "SMTP_PASS copied · clipboard clears in 60 s".
- **Choosing an environment in the menu bar** closes the menu (native) and nothing else is needed.
- **Locked:** window shows §4.1, menu shows locked items, icon dimmed, the hook gets nothing (already true).

---

## 4. Screens

Sizes in pt. Canvas artboards to compare against are named in brackets.

### 4.1 Vault locked [Cofre travado]
Centred VStack: app icon 104 · 10 · title "Vault locked" (.title semibold, 22/28) · 8 · body (13/19, secondary,
max width 400) · 22 · `Button("Unlock with Touch ID", systemImage: "touchid")` `.controlSize(.large)`
`.buttonBorderShape(.capsule)` `.buttonStyle(.borderedProminent)` · 10 · link button "Use Mac password…" (same
`store.unlock()`: `.deviceOwnerAuthentication` already falls back) · 30 · footnote with `lock.fill` 11pt:
"Locked when the screen locked, at 12:58" (store the lock reason + time in `Store.lock()`).

### 4.2 Key not found [Chave não encontrada]
Badge 72 circle (warning tint 12%) with `lock.trianglebadge.exclamationmark` · title · body (the `why` from
`Phase.missingKey` + fixed sentence) · mono path box (`fill` background, radius 7, 11.5 mono) · buttons:
"Import Backup…" (prominent, large capsule) + "Create New Vault…" (large capsule) · footnote about Old vaults.

### 4.3 Main window [Janela principal, Ambiente homolog]
`NavigationSplitView`, sidebar 220 (min 180, max 280).

**Toolbar** (52): title = project name (`.navigationTitle`), subtitle = "3 layers · 1 folder"
(`.navigationSubtitle`). Trailing: `.searchable(text:, placement: .toolbar, prompt: "Search key")` (≈200 wide);
group [Import .env (`square.and.arrow.down`, ⇧⌘I), Add Variable (`plus`, ⌘N)]; "…" menu (`ellipsis`):
Copy as .env, Export Backup…, Import Backup…, Open Folder in Terminal, Delete Project….

**Content** (horizontal padding 20, VStack spacing 12):
1. **Folders row** (h 24): "Folders" secondary 12 · chips (`folder` icon tinted accent + path mono 11.5, padding 0/8,
   h 22, radius 6, fill background) · "Link Folder…" borderless accent 12/500. No folders → "no folder linked".
2. **Active banner** (h 58, radius 12, padding 14, HStack spacing 12):
   - RuneBadge 30: on = gold fill, chevron in `onGold`; off = 1.5 outline, chevron secondary.
   - VStack: title 13 semibold ("Active environment: local" / "No active environment") + detail 11.5 secondary
     ("Base + local reach fish inside ~/dev/atlas-api." / "The terminal gets no variables from this project." /
     "Link a folder to the project to turn an environment on.").
   - `Picker` `.pickerStyle(.menu)` with Off + env names (mono 12).
   - `Toggle` `.toggleStyle(.switch)`, label hidden.
   - Background: on = gold 22% (dark 13%) + 0.5 border gold line; off = `fill` + separator border.
3. **Layer row** (h 26): `Picker(.segmented)`: `Label("Base", systemImage: "square.3.layers.3d")` + env names
   (mono), gold 6pt dot after the active one · `Button(+)` New Environment · Spacer · env layer:
   `Toggle("Show inherited from Base (5)", .checkbox)`; Base layer: "Inherited by local and staging" (12 secondary).
4. **Table**, fills the rest, bottom margin 12, radius 10, 0.5 separator border.
   Header 26 (11 semibold secondary). Rows 30. Columns: **Key** 220 · **Value** flexible (min 160) ·
   **Source** 132 · **Actions** 100 (right aligned). Key and value: `.system(size: 12, design: .monospaced)`,
   truncation tail. Actions are 24×24 borderless icon buttons: `eye`/`eye.slash`, `doc.on.doc`, `pencil`, `trash`
   (own rows) or `plus.square.on.square` (inherited). Eye is accent-tinted with a 10% accent fill while revealed.
   Also a `.contextMenu` per row with the same actions. Alternating rows: `.alternatingRowBackgrounds()` if you use
   `Table`; override rows add the gold tint on top.
   Empty layer: "No variables in Base" + "Add Variable" / "Import .env…".

**Status bar** (h 30, top separator, 11 secondary): left = counts ("9 variables in local · 4 own · 5 from Base ·
0 overridden" / "5 variables in Base"); right = `lock.open` + "Unlocked · locks when the screen locks".

### 4.4 Empty state [Estado vazio]
Sidebar shows "No projects yet". Detail: rune tile 72 (radius 20, #13606F, gold chevron) · title "Your chest is
empty" · body · buttons "Create First Project" (prominent large capsule) + "Import a .env…" (opens New Project with
the import option on) · 36 · three step cards (grid 3×, gap 12, padding 12, radius 10, fill): numbered 20pt circle
(accent 10%) + text 12/16.

### 4.5 Import .env sheet [Importar .env]
Width 560, padding 20, spacing 12. Header "Import .env" + "into Atlas API".
Form grid (labels right-aligned, 62 wide):
- **Source**: segmented Paste text | File. Paste → `TextEditor` mono 11.5, h 104. File → card (file name, "9 lines ·
  312 bytes · modified 3 days ago", "Change…") or drop zone (dashed 1.5, "Drop a .env file here" + "Choose File…").
  `.dropDestination(for: URL.self)` works in both modes.
- **Destination**: segmented Base | envs (default = current layer).
- **Preview**: chips "2 new" (accent 11%), "1 changed" (gold), "3 unchanged" (neutral outline) + "values hidden".
  List h 118, rows 24: key mono 12 + optional "value differs" + optional "overrides Base" + status tag. Order: new,
  changed, unchanged; then by key.
- **Warnings** (warning 12% box): `DotEnv.warnings` + one computed warning per key whose value equals Base when the
  destination is an env ("SMTP_HOST already comes from Base with the same value; it won't be copied to local").
  Such keys count as unchanged and are not written.
- Checkbox "Delete the original .env after importing" (+ "moves it to the Trash"); disabled in Paste mode.
  Keep the current rule: trash only after `saveError == nil`.
- Buttons: Cancel · "Import 3 variables" (default action; disabled with "Nothing to import").

### 4.6 Export backup sheet [Backup exportar]
Width 460. Icon tile 36 (`square.and.arrow.up`, accent 10%) + title + explanation. Summary row
("3 projects · 5 environments · 16 variables"). `SecureField` Password + Confirm (labels 120 right-aligned).
Strength meter: 4 bars h 4 radius 2 (≤7 chars weak = red, 8–11 fair = warning, ≥12 accent) + label; match label
("Passwords match" accent / "Passwords don't match" red). "Export…" enabled when ≥ 8 chars and equal → `fileExporter`.

### 4.7 Import backup sheet [Backup importar]
Width 460. File card (`.kistabak` name, size, date, "Change…") or drop zone. `SecureField` "Backup password".
From the main window: radio "Merge with the current vault" / "Replace the current vault". From key-not-found: no
radio, warning box ("This Mac's vault can't be opened. It moves to Old vaults and the backup becomes the current
vault, with a new key in the Keychain.").

### 4.8 Small sheets
- **New Variable** (460): Key (mono, uppercased as you type, spaces/dashes → `_`), Value (`SecureField` + eye to
  show), Layer segmented. Inline message: invalid key (red, use `DotEnv.keyProblem`), "already exists in local; the
  value will be replaced" (warning), "will override the Base value in local" (gold).
- **New Project** (480): Name, Folder ("Choose Folder…" → `NSOpenPanel`), Environments checkboxes (local, staging,
  production). If the folder has a `.env`, show an accent box with a checkbox "Import it into Base after creating"
  (on by default) → opens §4.5 in File mode, destination Base.
- **New Environment** (380): Name (mono, lowercased), "Starts empty and inherits everything from Base."
- **Delete confirmation**: native `.confirmationDialog` / alert. Text depends on layer (Base: "Environments that
  don't override this variable stop getting it."; override: "The Base value applies again to KEY in local.").

### 4.9 Menu bar [Menu travado / ativo / sem ambiente]
Native `MenuBarExtra(.menu)`; the canvas shows the intended content and order:
- Locked: status "Vault locked" (disabled) · Unlock with Touch ID… · — · Open Kista… ⌘O · — · Quit Kista ⌘Q.
- Unlocked: status "Vault unlocked · 1 environment on" · — · section "Projects" · per project a submenu:
  Off ✓ / — / local ✓ / staging / — / Open in Kista… ("Link a folder to turn on" disabled at the top when the project
  has no folder) · — · Lock Vault ⌘L · Open Kista… ⌘O · — · Quit Kista ⌘Q.

---

## 5. Tokens

Use system semantic colours for everything else (`.primary`, `.secondary`, separators, window/sidebar materials).
SwiftPM target, no asset catalog: define these in code with a dynamic `NSColor(name:dynamicProvider:)` and expose
them as `Color`. Apply the accent with `.tint(.kistaAccent)` on the window root.

| Token | Light | Dark | Use |
|---|---|---|---|
| `kistaAccent` | #13606F | #1B7A8C | selection, prominent buttons, switch on |
| `kistaAccentText` | #13606F | #6CC3D1 | links, active eye, focus ring, folder icon |
| `kistaGold` | #E9C46A | #E9C46A | active dot, banner badge |
| `kistaGoldText` | #7A5A10 | #E9C46A | "local on" in sidebar, override tag text |
| `kistaGoldFill` | gold 22% | gold 13% | banner when on, override tag background |
| `kistaGoldRow` | gold 13% | gold 7% | override row tint |
| `kistaGoldLine` | rgba(176,132,30,.40) | gold 32% | banner/tag border |
| `kistaInherited` | #737378 | #8E8E93 | inherited key/value (≥ 4.5:1) |
| `kistaWarning` | #8F5200 | #FFB340 | warnings, key-not-found badge (fill 12%) |
| `kistaDeep` | #072A33 | — | app icon only |

**Type** (SF Pro / SF Mono): screen title 22/28 semibold (`.title`) · toolbar title 15/19 semibold (`.title3`) ·
body, menus, buttons 13 (`.body`) · keys, values, env names 12 mono · banner detail 11.5 · subtitles, status bar,
tags 11 (tags weight 500) · section label 11 semibold secondary.

**Metrics:** 4-pt grid. Window 960×640 (min 820×520). Sidebar row 42, inset 8, radius 12. Toolbar 52. Content
padding 20, spacing 12. Banner 58 / radius 12 / badge 30 / switch regular. Segmented 26. Table header 26, row 30.
Row buttons 24. Buttons: regular 24 (radius 7), large 32 capsule. Sheets: radius 16 (system), padding 20, spacing 12.
Tags: capsule, h 18, padding 0/7.

**SF Symbols:** lock.fill, lock.open, touchid, lock.trianglebadge.exclamationmark, eye, eye.slash, doc.on.doc,
pencil, trash, plus.square.on.square, plus, magnifyingglass, square.and.arrow.down, square.and.arrow.up, ellipsis,
folder, shippingbox, square.3.layers.3d, checkmark, exclamationmark.triangle.fill, terminal,
chevron.up.chevron.down.

---

## 6. View tree (suggested)

```
KistaMain
├─ MenuBarExtra → MenuContent            (exists; §4.9)
└─ Window "main" → MainView
   ├─ .locked      → LockedView          (§4.1)
   ├─ .missingKey  → MissingKeyView      (§4.2)
   └─ .unlocked    → NavigationSplitView
       ├─ sidebar  → ProjectSidebar (List + ProjectRow, footer)
       └─ detail   → projects.isEmpty ? EmptyStateView (§4.4)
                     : ProjectDetail
                        ├─ FolderChips
                        ├─ ActiveEnvBanner (RuneBadge, Picker, Toggle)
                        ├─ LayerBar (segmented + inherited toggle)
                        ├─ VariablesTable (Table, VariableRow model: key, value, kind own/override/inherited)
                        └─ StatusBar
   sheets: ImportEnvSheet, ExportBackupSheet, ImportBackupSheet, NewVariableSheet, NewProjectSheet, NewEnvSheet
```

Put the row-building and import-preview logic in **KistaCore** (pure functions, unit-testable), e.g.
`Project.rows(layer:showInherited:query:) -> [VariableRow]` and
`ImportPreview(parsed: DotEnv, project:, destination:) -> (items, warnings, writes)`. Mirror the cases in the
prototype's `parse` / import section as tests.

---

## 7. Suggested phases (one PR each, build + test between)

1. **Core logic + tests:** `VariableRow` merge/sort/filter, `ImportPreview`, colour tokens.
2. **Gate screens + menu:** LockedView, MissingKeyView, menu status lines/ordering, lock reason + time.
3. **Main window:** sidebar, toolbar + search, banner, layer bar, table with reveal/edit/override/delete, status bar.
4. **Sheets:** import (with preview), new variable/project/environment, delete confirmations.
5. **Backup sheets** replacing the `NSAlert` flows; "Create New Vault" only if Decision 2 says yes.
6. **Strings:** String Catalog with English + pt-BR (§9). Then compare each screen with the canvas, light and dark.

Acceptance check per phase: `swift test` passes; `./build.sh`; open the app and walk the canvas artboard for that
screen in light and dark.

---

## 8. Not covered by the design

- fish hook, socket, CLI, crypto: unchanged.
- Rename/delete for projects and environments, remove folder: see Decision 4.
- Accessibility: every icon-only button needs `.help` and an accessibility label (the prototype's `aria-label`s
  give the text). Keep keyboard: ⌘F search, ⌘N add variable, ⇧⌘I import, ⌘L lock, Delete on a selected row.

---

## 9. Strings (English ↔ pt-BR from the prototype)

| English | pt-BR |
|---|---|
| Vault locked | O cofre está travado |
| Unlock with Touch ID to see and edit your variables. While the vault is locked, no variable reaches the terminal. | Destrave com Touch ID para ver e editar suas variáveis. Enquanto o cofre estiver travado, nenhuma variável chega ao terminal. |
| Unlock with Touch ID | Destravar com Touch ID |
| Use Mac password… | Usar a senha do Mac… |
| Locked when the screen locked, at %@ | Travado ao bloquear a tela, às %@ |
| Vault key not found | Chave do cofre não encontrada |
| The vault file is on this Mac, but the key that decrypts it isn't in the Keychain. This happens after moving to another Mac, restoring the system, or deleting the Keychain item. | O arquivo do cofre está neste Mac, mas a chave que o decifra não está no Keychain. Isso acontece depois de trocar de Mac, restaurar o sistema ou apagar o item do Keychain. |
| Import Backup… | Importar backup… |
| Create New Vault… | Criar cofre novo… |
| Creating a new vault doesn't delete the current one: it moves to Old vaults, in case the key turns up later. | Criar um cofre novo não apaga o atual: ele vai para a pasta Cofres antigos, caso a chave apareça depois. |
| Projects | Projetos |
| %@ on | %@ ativo |
| off | desativado |
| no folder | sem pasta |
| New Project | Novo projeto |
| Lock Vault | Travar cofre |
| Search key | Buscar chave |
| Folders | Pastas |
| no folder linked | nenhuma pasta ligada |
| Link Folder… | Ligar pasta… |
| Active environment: %@ | Ambiente ativo: %@ |
| No active environment | Nenhum ambiente ativo |
| Base + %1$@ reach the terminal inside %2$@. | Base + %1$@ chegam ao terminal dentro de %2$@. |
| The terminal gets no variables from this project. | O terminal não recebe variáveis deste projeto. |
| Link a folder to the project to turn an environment on. | Ligue uma pasta ao projeto para poder ativar um ambiente. |
| Create an environment to be able to turn it on. | Crie um ambiente para poder ativá-lo. |
| Off | Desativado |
| Show inherited from Base (%d) | Mostrar herdadas da Base (%d) |
| Inherited by %@ | Herdada por %@ |
| Key · Value · Source · Actions | Chave · Valor · Origem · Ações |
| from Base | da Base |
| overrides Base | sobrescreve a Base |
| Reveal %@ / Hide %@ | Revelar %@ / Ocultar %@ |
| Copy %@ | Copiar %@ |
| Edit · Delete · Save | Editar · Apagar · Salvar |
| Override in this environment | Sobrescrever neste ambiente |
| No key contains "%@". | Nenhuma chave contém “%@”. |
| No variables in %@ | Nenhuma variável em %@ |
| Add a variable or import a .env. | Adicione uma variável ou importe um .env. |
| %d variables in %@ · %d own · %d from Base · %d overridden | %d variáveis em %@ · %d próprias · %d da Base · %d sobrescritas |
| Unlocked · locks when the screen locks | Destravado · trava ao bloquear a tela |
| %@ copied · clipboard clears in 60 s | %@ copiada · a área de transferência é limpa em 60 s |
| Your chest is empty | Seu baú está vazio |
| Each project keeps the variables of one repository, split by environment. They reach the terminal only inside the project's folder — no .env scattered across the disk. | Cada projeto guarda as variáveis de um repositório, separadas por ambiente. Elas aparecem no terminal só dentro da pasta do projeto — sem .env espalhado pelo disco. |
| Create First Project | Criar primeiro projeto |
| Import a .env… | Importar um .env… |
| Create the project and link the repository folder. | Crie o projeto e ligue a pasta do repositório. |
| Import the .env or add variables to Base and each environment. | Importe o .env ou adicione variáveis na Base e em cada ambiente. |
| Turn an environment on. Inside the folder, the terminal gets the variables. | Ative um ambiente. Ao entrar na pasta, o terminal recebe as variáveis. |
| Import .env · into %@ | Importar .env · para %@ |
| Source · Paste text · File | Origem · Colar texto · Arquivo |
| Destination | Destino |
| Drop a .env file here · Choose File… · Change… | Arraste um arquivo .env para cá · Escolher arquivo… · Trocar… |
| Preview · %d new · %d changed · %d unchanged · values hidden | Prévia · %d novas · %d alteradas · %d iguais · valores ocultos |
| value differs | valor diferente do atual |
| Line %d: "%@" has no "=" and will be skipped. | Linha %d: “%@” não tem “=” e será ignorada. |
| Line %d: %@ appears again (line %d) — the last value wins. | Linha %d: %@ aparece de novo (linha %d) — vale o último valor. |
| %@ already comes from Base with the same value; it won't be copied to %@. | %@ já vem da Base com o mesmo valor; não será copiada para %@. |
| Delete the original .env after importing · moves it to the Trash · only when importing from a file | Apagar o .env original depois de importar · vai para a Lixeira · só ao importar de um arquivo |
| Import %d variables · Nothing to import | Importar %d variáveis · Nada para importar |
| Export Vault Backup | Exportar backup do cofre |
| Creates a .kistabak file encrypted with a password of your choice. Without that password nobody can open the backup — not even you. | Gera um arquivo .kistabak cifrado com uma senha sua. Sem essa senha, ninguém abre o backup — nem você. |
| Password · Confirm password | Senha · Confirmar senha |
| Weak · use at least 8 characters / Fair / Good / Strong | Fraca · use pelo menos 8 caracteres / Razoável / Boa / Forte |
| Passwords match / Passwords don't match | As senhas conferem / As senhas não conferem |
| Export… | Exportar… |
| Import Backup · Choose a .kistabak file and type the password used to export it. | Importar backup · Escolha um arquivo .kistabak e digite a senha usada na exportação. |
| Backup password | Senha do backup |
| Merge with the current vault / Replace the current vault | Mesclar com o cofre atual / Substituir o cofre atual |
| New Variable · Key · Value · Layer · Add | Nova variável · Chave · Valor · Camada · Adicionar |
| New Environment in %@ · Starts empty and inherits everything from Base. | Novo ambiente em %@ · Começa vazio e herda tudo da Base. |
| Delete %@ from %@? | Apagar %@ de %@? |
| Vault unlocked · %d environment(s) on · no environment on | Cofre destravado · %d ambiente(s) ativo(s) · nenhum ambiente ativo |
| Unlock with Touch ID… · Open Kista… · Quit Kista · Open in Kista… | Destravar com Touch ID… · Abrir Kista… · Sair do Kista · Abrir no Kista… |
