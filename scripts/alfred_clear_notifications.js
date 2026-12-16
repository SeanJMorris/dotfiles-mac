#!/usr/bin/osascript -l JavaScript
// Clear all macOS notification banners and alerts (Alfred keyword: "clear").
// Run from Alfred's "Banner Be Gone" workflow with:
//   /usr/bin/osascript -l JavaScript ~/.dotfiles/scripts/alfred_clear_notifications.js
//
// Based on Vítor Galvão's "Banner Be Gone" (Alfred Gallery). Changes, 2026-12-15:
//   1. Searches EVERY Notification Center window, not just the first. Desktop
//      widgets (clock, calendar, weather) also live in Notification Center, so the
//      first window was often a widget and the real notifications were never seen.
//   2. Presses the action named "Close" / "Clear All" instead of blindly pressing
//      the LAST action. Notifications with their own buttons (Google Meet, Zoom,
//      Granola) can put those buttons last, so the original pressed e.g. "Join"
//      or "Options" instead of closing. Falls back to the last action only if it
//      isn't one of the notification's own buttons.
//   3. Never presses a notification's own buttons (anything that isn't Close/Clear).
//   4. A notification that won't close after 3 tries is skipped, and the whole run
//      stops after 20 seconds, so it can't loop forever.
//
// Needs: Alfred allowed under System Settings > Privacy & Security > Accessibility.

ObjC.import("Foundation")

const MAX_SECONDS = 20     // hard stop for the whole run
const EMPTY_RETRIES = 5    // "nothing found" passes before we believe it's all clear
const STUCK_LIMIT = 3      // attempts on one notification before skipping it

// Words macOS uses for the close actions (English; add other languages here if needed)
const CLOSE_WORDS = ["clear all", "close", "clear"]

function safe(fn, fallback) {
  try { return fn() } catch (e) { return fallback }
}

// Custom actions have names like "Name:Close\nTarget:0x0\nSelector:(null)";
// built-in ones are like "AXPress". Pull out the readable label.
function actionLabel(action) {
  const name = safe(() => action.name(), "") || ""
  const m = name.match(/^Name:([^\n]*)/)
  if (m) return m[1].trim()
  return (safe(() => action.description(), "") || name).trim()
}

// Pick the action that dismisses the notification, or null if there isn't one.
function closeAction(item) {
  const actions = safe(() => item.actions(), []) || []
  // Prefer an explicitly named close action, in CLOSE_WORDS order ("Clear All" first,
  // so a grouped stack clears in one go).
  for (const word of CLOSE_WORDS) {
    const hit = actions.find(a => actionLabel(a).toLowerCase() === word)
    if (hit) return hit
  }
  // Original behaviour as a fallback: the last action -- but only if it's a built-in
  // one (AX...). A custom last action is the notification's own button (Join, Admit,
  // Reply...), which we must never press.
  const last = actions[actions.length - 1]
  if (last && /^AX/.test(safe(() => last.name(), "")) && safe(() => last.name(), "") !== "AXPress") {
    return last
  }
  return null
}

// A short ID for a notification so we can tell if the same one refuses to close.
function keyOf(item) {
  return (safe(() => item.subrole(), "") || "") + "|" + (safe(() => item.description(), "") || "")
}

// First not-yet-skipped notification across ALL Notification Center windows.
function firstNotification(nc, skipped) {
  const windows = safe(() => nc.windows(), []) || []
  for (const w of windows) {
    const items = safe(() => w.entireContents(), []) || []
    for (const item of items) {
      const sr = safe(() => item.subrole(), null)
      if (sr && sr.startsWith("AXNotificationCenter") && !skipped.has(keyOf(item))) return item
    }
  }
  return null
}

function run() {
  const se = Application("System Events")
  const nc = se.applicationProcesses.byName("NotificationCenter")
  const deadline = Date.now() + MAX_SECONDS * 1000
  const attempts = {}          // key -> number of tries
  const skipped = new Set()    // keys we gave up on
  let emptyLeft = EMPTY_RETRIES
  let cleared = 0

  while (Date.now() < deadline) {
    const item = firstNotification(nc, skipped)
    if (!item) {
      // Notification Center sometimes reports "nothing" a beat too early; re-check.
      emptyLeft--
      if (emptyLeft < 1) break
      delay(0.2)
      continue
    }
    emptyLeft = EMPTY_RETRIES

    const key = keyOf(item)
    attempts[key] = (attempts[key] || 0) + 1
    if (attempts[key] > STUCK_LIMIT) { skipped.add(key); continue }

    const action = closeAction(item)
    if (!action) { skipped.add(key); continue }
    if (safe(() => { action.perform(); return true }, false)) cleared++
    delay(0.1)
  }

  // Shown when run from a terminal; Alfred ignores it.
  let msg = "Close actions pressed: " + cleared
  if (skipped.size) msg += "\nCould not clear:\n  " + [...skipped].join("\n  ")
  return msg
}
