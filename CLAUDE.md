# Dotfiles

Note: on 7/12/26 I changed .gitconfig so that my personal email alias for my
personal account on Github would be the default instead of my thumbtack account,
which I am phasing out of as of 7/12/26.

## Customizing VS Code

On 7/12/26, I edited settings.json so that when I used the BTT window switcher
it only showed the root directory. Before:

```json
"window.title": "${dirty}${rootPath}${separator}${activeEditorMedium}${separator}${remoteName}"
```

After

```json
"window.title": "${rootName}"
```

## Troubleshooting

### Hyper key (caps lock) suddenly stops working — all Karabiner remaps dead

**Symptom:** Holding caps lock + a layer key (e.g. caps+w, then h/j/l/i) does
*nothing — the key just types literally (caps+w types "w"). Affects the *whole*
*hyper layer, not one chord. Hammerspoon reloads, `goku` recompiles, and
*Karabiner restarts do **not** fix it.

**Root cause (seen 2026-06-24):** A Karabiner-Elements major update (→ v16.0.0)
*silently dropped macOS permissions / left the privileged **grabber daemon**
*unable to read the keyboard. The config (`karabiner.edn` → `karabiner.json`) is
*fine — this is a macOS permission/daemon problem, not a dotfiles problem.

**Where the chord actually runs (not Hammerspoon):** Karabiner-Elements
*intercepts caps+w+key → sends e.g. ⌘F9/⌘F10 → **Rectangle Pro** moves the
*window. Hammerspoon only recompiles the `.edn` via `goku`; it does not run the
*chord. So "I reloaded Hammerspoon" is a red herring.

**Diagnosis checklist (in order):**

1. Confirm config is loaded: selected profile in `~/.config/karabiner/karabiner.json` contains the rules (first rule = "CAPS LOCK - HYPER KEY").
2. Check Input Monitoring grants: `sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" "SELECT client, auth_value FROM access WHERE service='kTCCServiceListenEvent';"` — **`org.pqrs.Karabiner-Core-Service` must be present and = 2**. If it's missing, that's the bug.
3. Check the privileged grabber daemon is running: `ps aux | grep -iE "karabiner_grabber|Karabiner-Core-Service" | grep -v grep`. If absent, the daemon isn't grabbing → no Input Monitoring prompt ever fires.
4. Check daemon log for the loop: `tail ~/.local/share/karabiner/log/core_service.log` — repeated `connect_failed: Permission denied` confirms it.

**Fix that worked:**

1. Ensure Karabiner is approved under **System Settings → General → Login Items & Extensions → Allow in the Background**.
2. Ensure **Karabiner-Core-Service** is enabled in **Input Monitoring** AND **Accessibility** (the `+` button often adds the wrong bundle — the Settings UI app, not Core-Service — so verify with the `sqlite3` query above).
3. **Reboot.** A `brew reinstall --cask karabiner-elements` alone does NOT fix it (only swaps files; doesn't restart the system daemon or re-fire permission prompts). The reboot is what lets the grabber daemon start clean and request Input Monitoring.

**Also check the Kinesis keyboard layout.** If the hyper layer still misbehaves
*after the daemon and permissions are confirmed healthy, verify the active
*hardware layout on the Kinesis Freestyle Pro itself — the physical key
*positions Karabiner sees depend on which onboard layout is selected. As of
*2026-06-25, the intended layout was **layout 2**.

### `kbreset` — reset stuck Karabiner layer variables (updated THU 2026-10-08)

`kbreset` is a shell function defined in `zshrc`. Run it when a hyper sublayer
gets "stuck on" — e.g. caps+t opens a new tab instead of tab search — which
happens when a key-up event is dropped during a restart or sleep and a sublayer
variable stays at `1`. The function calls `karabiner_cli --set-variables` to
force all the sublayer flags (`hyper_sublayer_w`, `_g`, `_a`, `_a_shift`, `_s`,
`_o`, `w_kk`, `alt_tab_mode`, `rshift_alt_tab`, `mega_layer`) back to `0`, then shows a
"Karabiner layer variables reset" notification. A stuck `rshift_alt_tab` shows
up as right shift + b sending ⌘+← instead of typing a capital B. This is
distinct from the daemon/permissions failure above — `kbreset` fixes a
*stuck-state* glitch, not a dead grabber daemon.

## Google Meet one-key screen share: Hyper+R (updated SUN 2026-12-06)

**What it does:** In a Google Meet call, Hyper+R runs the whole share routine:
it moves Meet to the monitor just left of the shared one (keeping its size), clicks Share screen →
Entire Screen → Choose a screen, picks the **rightmost** monitor in the macOS
picker, then clicks "Back to tab" and "Hide" on Chrome's sharing bar. Pressed
while already sharing, it **stops** sharing (toggle).

**Where it lives:** `meetShare` / `stopMeetShare` in `init.lua`. Karabiner's
Hyper+R rule opens `hammerspoon://meet-share` (out of F-keys).

**Rules (Sean's decisions):**

- Runs with 2 or 3 monitors; otherwise it says so and does nothing. With 3,
  Meet goes to the center monitor; with 2, to the left one (added 2026-12-06).
- Picks the monitor by **position** (rightmost), not by name. All three are
  identical "HP V27i" and macOS can renumber them (1)/(2)/(3) after a reconnect.
- With several Meet calls open, it uses the most recently focused window.
- "In a call" = the Meet window has the "Call controls" bar.

**Lessons learned (2026-12-04):**

- **Step 1 needs a real mouse click.** Chrome only opens the share dialog for a
  genuine user click (a security rule), and silently ignores an Accessibility
  "press". Every other step works with a press, except the Meet "Stop
  presenting" button (backup stop route), which also gets a real click.
- Chrome's "sharing your screen" bar still exists after "Hide" (just out of
  view), so its "Stop sharing" button is the main stop route.
- The share dialog and the macOS picker (owned by **Control Center**, not
  Chrome) only exist while open, so the script waits for each button.
- Lua gotcha: `#list` is unreliable once early entries are set to `nil`; the
  tree search (`axFind`) tracks its own counter instead.
- Hammerspoon's auto-reload doesn't notice edits through the `init.lua`
  symlink. Reload from the terminal with
  `hs -c 'hs.timer.doAfter(0.5, hs.reload)'` (a plain `hs.reload()` hangs the
  `hs` command).

**When it breaks:** The popup names the step it stopped at. The usual cause is
Google renaming a button. Use the **inspector**: hover over the button, press
**Ctrl+Option+Cmd+P**, and read `~/.hammerspoon/ax_inspector.log` for its new
label. If the inspector only shows `AXGroup`/`AXEmptyGroup`, the button is under
a decorative layer; search the window's element tree for the label instead.

## To Dos and Known Limitations

### Dotfiles to do

1. Add personal macro workbook and vimium c configuration.

### Karabiner To Do

1. Fix layer for text editing vim-style.
2. Flesh out shortcuts for Increase/Decrease font size. Snagit uses system
settings > keyboard > keyboard shortcuts > app shortcuts. Maybe this could work for others too like Lucid?
3. Hyper + 9? to show active window. (Sean attempted this but couldn't find an easy way on 7/7/26)
4. Shortcut for applying specific colors to things (like in Snagit)
5. **REALLY GOOD IDEA** Use the right control functionality to alternate between tapping for F2 and holding down for right control. In conjunction with right shift, turn this into a new shortcut combo that goes to a specific tab that can be specified by you ("Element", specific Lucid chart, "Roster", whatever is appropriate at the time). This will work best with shortcuts enabled with the left hand (e for Element, r for roster) but we could also use ctrl+shift for the right hand equivalents (to do this, we should assess the other applications where ctrl+shift are used - I am already using them in Excel, for example...).
6. **ANOTHER GOOD ONE** Make Hyper+t work whether or not you're in Chrome (so first, it would switch to the most recently active window and search from there, or I guess maybe you could just use Alfred...).
7. Another good one - right shift+ backspace goes to alt+tab. Since you're already using left shift for the BTT it's a place where you're hand "remembers" to.
8. Make a map of everything so that you know what's available, starting with just the hyper layer.
9. Give yourself a faster way to search for a specific tab with hyper+o.
10. Think about ways to do slack better

- thumbs up latest visible comment, heart latest visible comment

### Karabiner Known Limitations

None yet identified.

### BTT To Do

1. When any key other than the current app-switcher key is pressed, stop the current switcher and allow switching to another.
2. Find a way to feed in the dotfile-backed core_window_switcher.js and open_new_app_instance.js into btt rather than keeping them there in BTT.

### BTT Known limitations

1. **BTT Window switcher can't activate a specific Excel window (confirmed 2026-07-11)**. Using `core_window_switcher.js` for Excel, the switcher shows correct thumbnail previews of every open Excel window, and you can cycle/select them (hold left shift, tap the app key, release). But on release the selected window is **not** activated — Excel always surfaces its most-recently-used window instead. Happens both Excel-to-Excel and coming from another app. **Root cause:** This is a BetterTouchTool + Microsoft Office limitation, **not** a config bug. Native macOS apps expose each window through the standard Accessibility API, so BTT can make a specific window key. Excel (like other Office apps) manages its document windows in a non-standard way, so BTT can *enumerate and screenshot* them (previews work) but **cannot activate an individual one**. On release BTT can only activate the Excel *application*, and Excel then brings its own last-used window forward. BTT's docs even note it "ignores non-standard windows" for window-activation actions.
2. **Firefox switcher surfaces the wrong window — a fixable *race*, NOT a hard limitation like Excel (diagnosed 2026-07-12).** Symptom: with `core-window-switcher.js`, all Firefox windows appear in the switcher, but selecting any window other than the most-recently-used (MRU) one often surfaces the MRU window instead of the one picked. It happens less if you pause before releasing the switcher modifier, and only affects non-MRU windows. **Why this is different from the Excel case (limitation #1):** Firefox windows are *standard* macOS windows, so BTT genuinely *can* activate a specific one — proven by testing BTT's discrete **"Activate Specific Window"** action, which raised any non-MRU Firefox window 100% reliably. So the raise mechanism is sound; the failure is isolated to the switcher's **trigger-on-release** path (`BTTWindowSwitcherTriggerOnRelease: true`) — activating at the instant the modifier is released races and lands on the MRU window. **Workaround:** pause briefly on the highlighted window before releasing. **Real fix:** report to the BTT dev (Andreas) with the repro — *"Activate Specific Window works 100%, but the release-triggered switcher surfaces the MRU window unless I pause first"* — it's a switcher bug, not a macOS/app constraint. **Diagnostic tips for next time:** (a) to get a window's exact title as BTT matches it, run in Script Editor: `tell application "System Events" to tell process "firefox" to get name of every window` — the switcher's label prepends the app name and differs from the real accessibility title; (b) parentheses/other regex-special characters in a title break BTT's title match, so test with a plain-text title or use "contains".
3. BTT window switcher can't show up on every monitor. Gemini and GPT said that it was not possible for the BTT Window switcher to show up on every monitor.

### Alt-Tab To Do

1. When I open iTerm with the BetterTouchTool double Shift+T shortcut, that new iTerm window doesn't appear with Alt+Tab when I'm looking for all windows. Fix this (I've tried to with open_new_app_instance2.js - claude says to use this applescript:

```applescript
tell application "iTerm"
    create window with default profile
end tell
```

### Alt-Tab Known Limitations

None yet identified.

### Alfred To Do

1. The shortcut to go to a specific tab brings all windows to the front.
2. Fix Alfred not showing same options as standard Spotlight.
3. Banner be gone doesn't work with Granola and Zoom messages (or Google Meet).
   Fix attempted 2026-12-15, **not yet tested on a real Meet/Zoom/Granola
   notification**: the workflow now runs `scripts/alfred_clear_notifications.js`
   (searches every Notification Center window, presses "Close"/"Clear All" by
   name, never presses a notification's own buttons). Backup of the original
   workflow: `info.plist.backup-2026-12-15` in the Banner Be Gone workflow folder.
4. Make the modal appear on all windows instead of just one. (Sean confirmed that this can't be done).
5. Set up capslock+j and capslock+k to scroll through alfred results only when alfred is the open application.

```clojure
  ;; TRIED TO IMPLEMENT THIS, BUT REALIZED IT CONFLICTS WITH WINDOW MANAGEMENT (W) AND ALT-TAB (T)
  ;;{:des "Hyper+t/w for new tab creation and tab closing"
  ;; :rules [[:t :!St ["hyper" 1]]]
  ;;         [:w :!Sw ["hyper" 1]]]}
```

### Alfred Known Limitations

None yet identified.

## BTT App Switcher Design

### Two-script pattern

- **Right shift + key** → switch between open windows of a specific app (`core_window_switcher.js`)
- **Right shift + left shift + key** → open a new instance of the app (`open_new_app_instance.js`)

### BTT variable naming convention

`open_new_app_instance.js` reads then immediately clears these variables before acting:

| Variable | Used for |
| --- | --- |
| `btt_ws_app_shell_command_to_open` | Apps needing a custom shell command (e.g. `/usr/local/bin/code --new-window` for VS Code) |
| `btt_ws_app_name_to_open` | Regular apps — pass the macOS app name (e.g. `Google Chrome`) |
| `btt_ws_app_path_to_open` | Chrome Apps — pass the `.app` bundle path |
| `btt_ws_app_bundle_id_to_open` | Chrome Apps — pass the bundle identifier |

Priority: shell command → bundle ID → app name. Only one path is configured per trigger.

### Chrome App identifiers

| App | `btt_ws_app_path_to_open` | `btt_ws_app_bundle_id_to_open` |
| --- | --- | --- |
| Google Calendar | `/Users/smorris/Applications/Chrome Apps.localized/Calendar.app` | `com.google.Chrome.app.kjbdgfilnfhdoflbpgamdcdgpehopbep` |
| Google Meet | `/Users/smorris/Applications/Chrome Apps.localized/Google Meet.app` | `com.google.Chrome.app.kjgfgldnnfoeklkmfkjfagphfepbbdan` |
| Slack | `/Users/smorris/Applications/Chrome Apps.localized/Slack.app` | `com.google.Chrome.app.gpnmjojgpojfhdidkfnhhggcghbbgpbp` |
