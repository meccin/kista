# UI brief (sent to Claude Design)

The brief used to redesign Kista's window and menus. The original was sent in Portuguese; this is the English version.
Attachments: `art/icon.png` (app icon) and `design/menubar-icon.png` (menu bar icon in its 3 states).

---

I want the design of a native macOS app called **Kista** (Old Norse for "chest"). It is a local vault of environment variables for developers and replaces the `.env` files in their projects. Attached: the app icon (the ᚲ rune in gold on petrol blue) and the menu bar icon (a runestone, in its 3 states).

## How it works
- Projects → environments (local, staging…) → variables (KEY=value).
- Each project has a **Base** layer that every environment inherits. An environment overrides any key it repeats.
- Each project is linked to one or more repository folders.
- At most one active environment per project, and everything starts off. With an environment on, its variables appear in the terminal only inside the project's folders.
- The vault is encrypted, unlocks with Touch ID, and locks itself when the screen locks.
- The app lives in the menu bar. The window opens from the menu and is used for editing.

## Screens
1. **Main window** (≈ 960×640)
   - Sidebar with the projects, showing which environment is on in each.
   - Project detail: name, linked folders, layer picker (Base / local / staging / +) and the variables table.
   - Values masked by default: reveal one at a time, copy, edit, delete.
   - In an environment, also show the variables inherited from Base, dimmed and marked "from Base", and highlight the ones that override Base.
   - Search by key (some projects have 50+ variables).
   - Add a variable.
   - A clearly visible picker for the active environment, with an obvious state (off / on).
2. **Import .env** (sheet)
   - Paste text or drop a file.
   - Choose the destination: Base or an environment.
   - Preview of new / changed / unchanged variables, plus warnings.
   - Option to delete the original .env.
3. **Vault locked** (before Touch ID) and **key not found** (with an "import backup" button).
4. **Empty state** (no projects): invitation to create the first project and import a .env.
5. **Menu bar menu**, in the 3 states:
   - locked: only Unlock, Open, Quit;
   - unlocked and with an environment on: project list with an environments submenu, Lock, Open Kista…, Quit.
6. **Backup**: export (password + confirmation) and import.

## Visual direction
- It has to feel like a native macOS 27 app: translucent sidebar, toolbar, standard controls, SF Pro, SF Symbols, light and dark.
- The identity is subtle and comes from the icon: petrol blue #13606F / #072A33, gold #E9C46A, the ᚲ rune. Use it as an accent, not to paint the whole window.
- The tone of a developer tool: sober, dense enough for dozens of variables, monospaced font for keys and values.

## Constraints
- Everything must be implementable in plain SwiftUI, with no web-only effects.
- No value appears in plain text without a user action.
- Interface in English.

## Sample data (fake)
- **Atlas API**: folder ~/dev/atlas-api; environments local and staging; local is on.
  - Base: SMTP_HOST=smtp.example.dev, SMTP_USER=atlas, SMTP_PASS=(secret), OPENAI_API_KEY=sk-fake-123, S3_BUCKET=atlas-files
  - local: DATABASE_URL=postgres://localhost:5432/atlas, REDIS_URL=redis://localhost:6379, PORT=3000, NODE_ENV=development
  - staging: DATABASE_URL=postgres://stg-db.internal:5432/atlas, SMTP_HOST=smtp-stg.example.dev (overrides Base), NODE_ENV=staging
- **Portal Web**: folder ~/dev/portal-web; environments local and staging; off.
- **Billing**: no folder yet, no variables.

## Deliverable
A clickable prototype with all the screens above, light and dark, plus a short list of components and measurements (spacing, font sizes, colors) to implement in SwiftUI.
