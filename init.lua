--  _       _ _     _
-- (_)_ __ (_) |_  | |_   _  __ _
-- | | '_ \| | __| | | | | |/ _` |
-- | | | | | | |_ _| | |_| | (_| |
-- |_|_| |_|_|\__(_)_|\__,_|\__,_|

-- See https://youtu.be/s9MfRDBriVs?t=74 https://www.hammerspoon.org/Spoons/SpoonInstall.html
-- This is a very easy way to add new Spoons - you can just put the name of the
-- spoon and it downloads and starts it automatically
hs.loadSpoon("SpoonInstall")

-- Lets the `hs` command-line tool run Lua in this Hammerspoon instance
-- (e.g. `hs -c 'hs.reload()'`), which makes testing changes from the terminal possible.
require("hs.ipc")

-- ADD SPOONS HERE
--This Spoon allows you to reload your Hammerspoon configuration automatically
    --when you save changes to your init.lua file
spoon.SpoonInstall:andUse("ReloadConfiguration")
spoon.SpoonInstall:andUse("ModalMgr")

-- Watch for changes in the the Goku file called karabiner.edn and notify when
-- changes are detected this makes it such that, when you make changes to your
-- Goku file, it compiles the Goku into the JSON that Karabiner understands
gokuWatcher = hs.pathwatcher.new(os.getenv('HOME') .. '/.config/karabiner.edn', function ()
    output = hs.execute('/opt/homebrew/bin/goku')
    hs.notify.new({title = 'Karabiner Config', informativeText = output}):send()
end):start()

-- GOOGLE SHEETS: Ctrl+PageDown -> Alt(Option)+Down, Ctrl+PageUp -> Alt(Option)+Up,
-- but ONLY when the frontmost Chrome tab's URL starts with the Sheets prefix.
-- Karabiner can't see tab URLs, so this must live in Hammerspoon. It checks the URL only
-- when you actually press Ctrl+PageDown/Up while Chrome is frontmost, so it adds no typing lag.
local SHEETS_PREFIX = "https://docs.google.com/spreadsheets"

-- Tag for keystrokes this file synthesizes, so our own eventtaps can tell an
-- event we posted from one the user actually typed. Needed because two rules
-- below both involve option+down: sheetsCtrlPageNav *emits* it (it is Sheets'
-- native next-sheet key) and sheetsFilterMenu *consumes* it. Without the tag,
-- sheetsFilterMenu would swallow sheetsCtrlPageNav's output and ctrl+pagedown
-- would open the filter menu instead of moving to the next sheet.
local SYNTHETIC_TAG = 0x53485453                    -- "SHTS"
local USER_DATA = hs.eventtap.event.properties.eventSourceUserData

local function postTagged(mods, key)
    for _, isDown in ipairs({ true, false }) do
        local ev = hs.eventtap.event.newKeyEvent(mods, key, isDown)
        ev:setProperty(USER_DATA, SYNTHETIC_TAG)
        ev:post()
    end
end

local function isSynthetic(e)
    return e:getProperty(USER_DATA) == SYNTHETIC_TAG
end

sheetsCtrlPageNav = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function(e)
    local f = e:getFlags()
    -- Require Ctrl held, and none of Cmd/Alt/Shift (fn is allowed for keyboards that need it).
    if not (f.ctrl and not f.cmd and not f.alt and not f.shift) then return false end

    local code = e:getKeyCode()
    local map = hs.keycodes.map
    if code ~= map.pagedown and code ~= map.pageup then return false end

    -- Only proceed if Chrome is the frontmost app (this also avoids launching Chrome via AppleScript).
    local app = hs.application.frontmostApplication()
    if not app or app:bundleID() ~= "com.google.Chrome" then return false end

    local ok, url = hs.osascript.applescript(
        'tell application "Google Chrome" to get URL of active tab of front window')
    if ok and type(url) == "string" and url:sub(1, #SHEETS_PREFIX) == SHEETS_PREFIX then
        local dir = (code == map.pagedown) and "down" or "up"
        postTagged({ "alt" }, dir)                 -- Alt(Option)+Down / +Up, tagged as ours
        return true                                -- swallow the original Ctrl+PageDown/Up
    end
    return false                                   -- not Sheets: let the key pass through unchanged
end)
sheetsCtrlPageNav:start()

-- GOOGLE SHEETS ZOOM: hyper+n / hyper+m arrive here as F17 / F18 (emitted by Karabiner).
-- When the active Chrome tab is a Google Sheet, step the SHEET's own zoom by ±10%
-- (clamped 50–200) by writing the value into the toolbar Zoom box via injected JS.
-- Anywhere else — non-Sheets Chrome tab, or any other app — fall back to normal
-- browser zoom (cmd+- / cmd+=), preserving the old behavior.
-- Requires Chrome menu: View > Developer > "Allow JavaScript from Apple Events".
local SHEETS_ZOOM_MIN, SHEETS_ZOOM_MAX = 50, 200

-- Run one line of JS (SINGLE quotes only) in Chrome's active tab; returns ok, result.
local function chromeJsExec(js)
  return hs.osascript.applescript(
    'tell application "Google Chrome" to tell active tab of front window '
    .. 'to execute javascript "' .. js .. '"')
end

-- True only when Chrome is frontmost AND its active tab is a Google Sheet.
-- Uses the same URL check as sheetsCtrlPageNav (no JS needed, so no toggle dependency here).
local function chromeSheetActive()
  local app = hs.application.frontmostApplication()
  if not app or app:bundleID() ~= "com.google.Chrome" then return false end
  local ok, url = hs.osascript.applescript(
    'tell application "Google Chrome" to get URL of active tab of front window')
  return ok and type(url) == "string" and url:sub(1, #SHEETS_PREFIX) == SHEETS_PREFIX
end

-- Read current sheet zoom, compute current+delta (clamped), and write it back.
-- Returns true if handled (including a no-op at the clamp limits), false if it
-- couldn't read the zoom (e.g. the Apple Events toggle is off) so the caller falls back.
local function sheetsStepZoom(delta)
  local ok, val = chromeJsExec("document.querySelector('input[aria-label=Zoom]').value")
  local cur = (ok and type(val) == "string") and tonumber(val:match("%d+")) or nil
  if not cur then return false end
  local target = math.max(SHEETS_ZOOM_MIN, math.min(SHEETS_ZOOM_MAX, cur + delta))
  if target == cur then return true end  -- already at 50/200; stay clamped, don't browser-zoom
  chromeJsExec("(function(){"
    .. "var i=document.querySelector('input[aria-label=Zoom]');if(!i)return 'NO_INPUT';"
    .. "var b=i.closest('.goog-toolbar-combo-button')||i.parentElement;"
    .. "['mousedown','mouseup','click'].forEach(function(t){"
    .. "b.dispatchEvent(new MouseEvent(t,{bubbles:true,cancelable:true,view:window}))});"
    .. "i.removeAttribute('disabled');i.focus();i.value='" .. target .. "';"
    .. "i.dispatchEvent(new Event('input',{bubbles:true}));"
    .. "i.dispatchEvent(new Event('change',{bubbles:true}));"
    .. "['keydown','keypress','keyup'].forEach(function(t){"
    .. "i.dispatchEvent(new KeyboardEvent(t,{bubbles:true,key:'Enter',code:'Enter',keyCode:13,which:13}))});"
    .. "return 'OK'})();")
  -- The write leaves the Zoom combo focused/open, which steals arrow keys until you
  -- press Escape a few times. Mirror that automatically so you can resume editing.
  -- Spaced out because Closure's menu can drop back-to-back key events.
  for i = 1, 3 do
    hs.timer.doAfter(0.04 * i, function() hs.eventtap.keyStroke({}, "escape", 0) end)
  end
  return true
end

-- delta < 0 = zoom out (hyper+n / F17); delta > 0 = zoom in (hyper+m / F18).
local function handleZoomKey(delta)
  if chromeSheetActive() and sheetsStepZoom(delta) then return end
  hs.eventtap.keyStroke({ "cmd" }, (delta < 0) and "-" or "=", 0)
end

hs.hotkey.bind({}, "f17", function() handleZoomKey(-10) end)  -- hyper+n -> zoom out
hs.hotkey.bind({}, "f18", function() handleZoomKey(10) end)   -- hyper+m -> zoom in

-- LUCIDCHART: true when Chrome's active tab is Lucidchart. Used by the HYPER+' (F16)
-- binding below the Figma section.
local function chromeLucidActive()
  local app = hs.application.frontmostApplication()
  if not app or app:bundleID() ~= "com.google.Chrome" then return false end
  local ok, url = hs.osascript.applescript(
    'tell application "Google Chrome" to get URL of active tab of front window')
  return ok and type(url) == "string" and url:find("^https://lucid%.app/lucidchart/") ~= nil
end

-- GOOGLE SHEETS MACROS: ctrl+shift+i -> cmd+opt+shift+1, ctrl+shift+k -> cmd+opt+shift+2.
-- Google Sheets assigns imported macros the shortcuts cmd+opt+shift+1..9, which are awkward
-- to reach. These give the first two macros a home-row-friendly chord instead.
-- This lives in Hammerspoon (not karabiner.edn) because the requirement is "only in a Sheets
-- tab": Karabiner can see the frontmost app but not the active tab's URL, so a Karabiner rule
-- would fire on every Chrome tab. chromeSheetActive() (defined above) checks the URL, and only
-- runs when the chord is actually pressed, so it adds no typing lag.
-- Note: use the LEFT control key — Karabiner turns right_control into F2 (tap) / the
-- MEGA layer (hold), so it never sends ctrl.
local SHEETS_MACRO_KEYS = { i = "1", k = "2" }
sheetsMacroChords = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function(e)
    local f = e:getFlags()
    -- Require ctrl+shift exactly, with neither cmd nor alt (fn allowed).
    if not (f.ctrl and f.shift and not f.cmd and not f.alt) then return false end

    local map = hs.keycodes.map
    local target
    for key, number in pairs(SHEETS_MACRO_KEYS) do
        if e:getKeyCode() == map[key] then target = number end
    end
    if not target then return false end

    if chromeSheetActive() then
        hs.eventtap.keyStroke({ "cmd", "alt", "shift" }, target, 0)
        return true                                -- swallow the original ctrl+shift+i/k
    end
    return false                                   -- not Sheets: let the key pass through unchanged
end)
sheetsMacroChords:start()

-- FIGMA FONT SIZE: ctrl+shift+, -> cmd+shift+, (smaller), ctrl+shift+. -> cmd+shift+. (bigger).
-- Gives a universal ctrl+shift+,/. "font size" chord; Figma's own keys use cmd instead of ctrl.
-- Fires in the Figma desktop app, or in Chrome/Firefox when the active tab is Figma. This lives
-- in Hammerspoon (not karabiner.edn) because Karabiner can't see which browser tab is active.
-- Chrome is checked by URL (same AppleScript as chromeSheetActive). Firefox has no AppleScript
-- URL access, so it's checked by window title instead: Firefox's window title is the active
-- tab's title, and Figma tabs end in "Figma" (e.g. "My File – Figma").
-- Same left-control note as sheetsMacroChords above.
local FIGMA_FONT_KEYS = { ",", "." }

local function figmaActive()
  local app = hs.application.frontmostApplication()
  if not app then return false end
  local id = app:bundleID()
  if id == "com.figma.Desktop" then return true end
  if id == "com.google.Chrome" then
    local ok, url = hs.osascript.applescript(
      'tell application "Google Chrome" to get URL of active tab of front window')
    return ok and type(url) == "string" and url:find("^https://www%.figma%.com/") ~= nil
  end
  if id ~= "org.mozilla.firefox" then return false end
  local win = hs.window.focusedWindow()
  local title = win and win:title() or ""
  return title:find("Figma$") ~= nil or title:find("Figma — Mozilla Firefox$") ~= nil
end

figmaFontSize = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function(e)
    local f = e:getFlags()
    -- Require ctrl+shift exactly, with neither cmd nor alt (fn allowed).
    if not (f.ctrl and f.shift and not f.cmd and not f.alt) then return false end

    local map = hs.keycodes.map
    local target
    for _, key in ipairs(FIGMA_FONT_KEYS) do
        if e:getKeyCode() == map[key] then target = key end
    end
    if not target then return false end

    if figmaActive() then
        hs.eventtap.keyStroke({ "cmd", "shift" }, target, 0)
        return true                                -- swallow the original ctrl+shift+,/.
    end
    return false                                   -- not Figma: let the key pass through unchanged
end)
figmaFontSize:start()

-- HYPER+': arrives here as F16 (emitted by Karabiner).
--   Figma (desktop app, or a Figma tab in Chrome/Firefox) -> cmd+\ (show/hide UI)
--   Chrome Lucidchart tab                                 -> option+shift+f
--   anywhere else                                         -> nothing
-- Must come after figmaActive() is defined, since Lua locals are only visible below them.
hs.hotkey.bind({}, "f16", function()
  if figmaActive() then
    hs.eventtap.keyStroke({ "cmd" }, "\\", 0)
  elseif chromeLucidActive() then
    hs.eventtap.keyStroke({ "alt", "shift" }, "f", 0)
  end
end)

-- GOOGLE SHEETS SORT/FILTER MENU: option+down -> cmd+ctrl+r, only in a Sheets tab.
-- Ported out of karabiner.edn on 9/14/26. Karabiner could only scope this to "Chrome or
-- Firefox is frontmost", which killed option+down (end-of-paragraph) in every text field
-- in the browser — Gmail compose, Slack, comment boxes. chromeSheetActive() narrows it to
-- an actual spreadsheet URL, so option+down behaves normally everywhere else.
-- Two deliberate trade-offs:
--   1. Inside Sheets this overrides the native option+down (next sheet tab). That key is
--      already covered by ctrl+pagedown (see sheetsCtrlPageNav above), which is the Excel
--      chord being preserved, so option+down is free to reuse here.
--   2. The isSynthetic() check is load-bearing: sheetsCtrlPageNav posts option+down itself,
--      and without the tag this tap would eat it and break ctrl+pagedown.
-- Chrome only — Karabiner's version also covered Firefox, but the URL check is
-- Chrome-specific AppleScript, so Firefox loses this mapping.
sheetsFilterMenu = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function(e)
    if isSynthetic(e) then return false end        -- our own next-sheet keystroke: pass through

    local f = e:getFlags()
    -- Require option alone, with none of ctrl/cmd/shift (fn allowed).
    if not (f.alt and not f.ctrl and not f.cmd and not f.shift) then return false end

    if e:getKeyCode() ~= hs.keycodes.map.down then return false end

    if chromeSheetActive() then
        hs.eventtap.keyStroke({ "cmd", "ctrl" }, "r", 0)
        return true                                -- swallow the original option+down
    end
    return false                                   -- not Sheets: let the key pass through unchanged
end)
sheetsFilterMenu:start()

-- BROWSER TAB SEARCH FROM ANY APP: hyper+o arrives here as F19 (emitted by Karabiner),
-- but only when neither Chrome nor Firefox is frontmost -- inside either browser,
-- Karabiner sends cmd+shift+a directly (tab search in both; Firefox added it in v159).
-- Which browser (added 2026-12-24): the one you used most recently. A watcher below
-- remembers the last of Chrome/Firefox to become the active app. Right after a
-- Hammerspoon reload nothing is remembered yet, so it falls back to whichever
-- browser has the frontmost window. If the remembered browser has quit, the other is used.
-- Brings forward exactly ONE window of that browser, then opens tab search (cmd+shift+a).
-- Which window:
--   1. The topmost window of that browser that is at least partly showing on any
--      monitor, so whenever possible nothing you were looking at gets covered.
--   2. Otherwise, its most recently used window on the current Space.
--   3. Otherwise (not running, or only minimized windows): do nothing.
-- Chrome App windows (Slack, Calendar, Meet) report their own bundle IDs
-- (com.google.Chrome.app.*), so the exact bundle-ID checks skip them: using
-- Slack doesn't count as "using Chrome".
-- Uses window:focus() instead of activating the app, because activating the app (what
-- AppleScript's "activate" / "set frontmost" do) brings EVERY window of it forward.
local CHROME_ID = "com.google.Chrome"
local FIREFOX_ID = "org.mozilla.firefox"
local MIN_VISIBLE_AREA = 10000   -- px²: a sliver smaller than ~100x100 doesn't count as "showing"

-- Globals (not locals) so they aren't garbage-collected.
lastBrowserID = nil
browserWatcher = hs.application.watcher.new(function(_, event, app)
  if event ~= hs.application.watcher.activated or not app then return end
  local id = app:bundleID()
  if id == CHROME_ID or id == FIREFOX_ID then lastBrowserID = id end
end)
browserWatcher:start()

-- Pieces of rectangle r left over after cutting out rectangle c (0 to 4 rectangles).
local function subtractRect(r, c)
  local x1, y1 = math.max(r.x, c.x), math.max(r.y, c.y)
  local x2, y2 = math.min(r.x + r.w, c.x + c.w), math.min(r.y + r.h, c.y + c.h)
  if x1 >= x2 or y1 >= y2 then return { r } end   -- no overlap: r is untouched
  local pieces = {}
  if r.y < y1 then table.insert(pieces, { x = r.x, y = r.y, w = r.w, h = y1 - r.y }) end                -- strip above
  if y2 < r.y + r.h then table.insert(pieces, { x = r.x, y = y2, w = r.w, h = r.y + r.h - y2 }) end    -- strip below
  if r.x < x1 then table.insert(pieces, { x = r.x, y = y1, w = x1 - r.x, h = y2 - y1 }) end            -- strip left
  if x2 < r.x + r.w then table.insert(pieces, { x = x2, y = y1, w = r.x + r.w - x2, h = y2 - y1 }) end -- strip right
  return pieces
end

-- How many px² of `frame` are not covered by any of `coveringFrames`.
local function uncoveredArea(frame, coveringFrames)
  local pieces = { frame }
  for _, c in ipairs(coveringFrames) do
    local remaining = {}
    for _, p in ipairs(pieces) do
      for _, q in ipairs(subtractRect(p, c)) do table.insert(remaining, q) end
    end
    pieces = remaining
    if #pieces == 0 then return 0 end
  end
  local area = 0
  for _, p in ipairs(pieces) do area = area + p.w * p.h end
  return area
end

-- Walk on-screen windows front to back, remembering every frame above the current one.
local function pickBrowserWindow(bundleID)
  if not hs.application.get(bundleID) then return nil end   -- not running: do nothing
  local above, mostRecent = {}, nil
  for _, w in ipairs(hs.window.orderedWindows()) do
    local app = w:application()
    if app and app:bundleID() == bundleID and w:isStandard() then
      mostRecent = mostRecent or w
      if uncoveredArea(w:frame(), above) >= MIN_VISIBLE_AREA then return w end
    end
    table.insert(above, w:frame())
  end
  return mostRecent
end

-- Which browser hyper+o should use: the remembered one if it's still running,
-- otherwise whichever browser owns the frontmost window, otherwise Chrome.
local function chooseBrowser()
  if lastBrowserID and hs.application.get(lastBrowserID) then return lastBrowserID end
  for _, w in ipairs(hs.window.orderedWindows()) do
    local app = w:application()
    local id = app and app:bundleID()
    if id == CHROME_ID or id == FIREFOX_ID then return id end
  end
  return CHROME_ID
end

-- Global (not local) so the timer isn't garbage-collected mid-wait.
browserTabSearchTimer = nil

local function browserTabSearch()
  local browserID = chooseBrowser()
  local win = pickBrowserWindow(browserID)
  if not win then return end
  win:focus()
  -- Wait (up to ~1s) until that browser is actually frontmost, so cmd+shift+a
  -- can't land in the app we just left.
  if browserTabSearchTimer then browserTabSearchTimer:stop() end
  local tries = 0
  browserTabSearchTimer = hs.timer.doEvery(0.05, function()
    tries = tries + 1
    local front = hs.application.frontmostApplication()
    if front and front:bundleID() == browserID then
      browserTabSearchTimer:stop()
      hs.eventtap.keyStroke({ "cmd", "shift" }, "a", 0)
    elseif tries >= 20 then
      browserTabSearchTimer:stop()
    end
  end)
end

hs.hotkey.bind({}, "f19", browserTabSearch)   -- hyper+o outside Chrome/Firefox

-- CHROME VERTICAL TABS TOGGLE: hyper+; in Chrome arrives here as the URL
-- hammerspoon://toggle-vertical-tabs (opened by Karabiner). Clicks the View menu's
-- "Collapse Vertical Tabs" item instead of sending cmd+shift+l, because pages like
-- Google Docs swallow cmd+shift+l ("left align"). The item is a checkbox: its name
-- stays the same and a checkmark means collapsed, so one click toggles either way.
-- URL names must be lowercase -- macOS lowercases them before Hammerspoon sees them.
hs.urlevent.bind("toggle-vertical-tabs", function()
  local app = hs.application.get("com.google.Chrome")
  if not app then return end
  if not app:selectMenuItem({ "View", "Collapse Vertical Tabs" }) then
    hs.alert.show('Chrome\'s View menu has no "Collapse Vertical Tabs" item')
  end
end)

-- JUMP TO A NAMED CHROME TAB: MEGA (RCTRL) + a letter arrives here as a spare F-key
-- (emitted by Karabiner). Each binding at the bottom names one exact tab title.
-- Finds the Chrome tab with that title, makes it the active tab in its window, and
-- brings forward ONLY that window (same window:focus() approach as browserTabSearch
-- above, so other Chrome windows stay where they are).
-- If several tabs match, picks the most recently OPENED one: Chrome numbers tabs in
-- creation order, so the highest tab id wins. Chrome can't report "most recently viewed".
-- If none is open (or Chrome isn't running), shows an alert and does nothing else.
-- Titles must not contain a double quote (") -- it would break the AppleScript below.

-- Returns {left, top, right, bottom} of the window holding the newest matching tab,
-- after switching that window to the tab; returns "NONE" if no tab matches.
-- Reads all titles/ids of a window in one request each, which stays fast with many tabs.
local function chromeTabScript(title)
  return [[
tell application "Google Chrome"
  set bestTabId to -1
  set bestWinId to missing value
  set bestIdx to 0
  repeat with w in every window
    set titles to title of every tab of w
    set ids to id of every tab of w
    repeat with i from 1 to count of titles
      if item i of titles is "]] .. title .. [[" then
        set tid to (item i of ids) as number  -- ids exceed AppleScript's integer range
        if tid > bestTabId then
          set bestTabId to tid
          set bestWinId to id of w
          set bestIdx to i
        end if
      end if
    end repeat
  end repeat
  if bestWinId is missing value then return "NONE"
  set active tab index of window id bestWinId to bestIdx
  return bounds of window id bestWinId
end tell
]]
end

-- AppleScript and Hammerspoon describe windows differently, so match on position/size.
local function sameFrame(f, b)
  local tol = 2
  return math.abs(f.x - b[1]) <= tol and math.abs(f.y - b[2]) <= tol
     and math.abs(f.x + f.w - b[3]) <= tol and math.abs(f.y + f.h - b[4]) <= tol
end

-- Global (not local) so the timer isn't garbage-collected mid-wait.
-- Shared by all bindings: pressing a second one cancels a first that's still waiting.
namedTabTimer = nil

local function jumpToChromeTab(title)
  local notFound = 'No "' .. title .. '" tab open'
  -- Check first: AppleScript's "tell application" would otherwise LAUNCH Chrome.
  if not hs.application.get(CHROME_ID) then hs.alert.show(notFound) return end
  local ok, bounds = hs.osascript.applescript(chromeTabScript(title))
  if not ok or type(bounds) ~= "table" then hs.alert.show(notFound) return end

  -- Two maximized windows on one monitor share a frame, so also require the window
  -- title to show the target tab. Chrome updates the title a moment after the tab
  -- switch, so poll (up to ~1s); on timeout, settle for the frame match alone.
  if namedTabTimer then namedTabTimer:stop() end
  local tries = 0
  namedTabTimer = hs.timer.doEvery(0.05, function()
    tries = tries + 1
    local app = hs.application.get(CHROME_ID)
    local match, fallback
    for _, w in ipairs(app and app:allWindows() or {}) do
      if w:isStandard() and sameFrame(w:frame(), bounds) then
        fallback = fallback or w
        if (w:title() or ""):find(title, 1, true) then match = w break end
      end
    end
    local win = match or (tries >= 20 and fallback) or nil
    if win or tries >= 20 then
      namedTabTimer:stop()
      if win then
        if win:isMinimized() then win:unminimize() end
        win:focus()
      else
        hs.alert.show('Found "' .. title .. '" tab but couldn\'t raise its window')
      end
    end
  end)
end

-- Karabiner key -> F-key map lives in karabiner.edn ("MEGA (RCTRL) + ..." rules).
-- Hammerspoon can only see F13-F20; F16-F19 are taken (Lucidchart, zoom, tab search),
-- so after these, only F14-F15 are left (and MonitorControl treats those as brightness).
hs.hotkey.bind({}, "f20", function() jumpToChromeTab("ELEMENT - Google Docs") end)  -- MEGA + e
hs.hotkey.bind({}, "f13", function() jumpToChromeTab("CATCHALL: Lucidchart") end)   -- MEGA + c

-- Out of usable F-keys, so newer bindings arrive as hammerspoon:// links instead
-- (Karabiner runs `open -g 'hammerspoon://<name>'`). Names must be lowercase.
hs.urlevent.bind("jump-tab-dash", function()
  jumpToChromeTab("DASH - Service Workflowers: Lucidchart")
end)  -- MEGA + d

-- ACCESSIBILITY INSPECTOR: ctrl+option+cmd+p
-- Hover the mouse over any button/tab/control and press the hotkey. Hammerspoon
-- asks macOS "what is under the mouse?" via the Accessibility API and writes the
-- answer (role, label, owning app/window, parent chain, clickable actions) to
-- ~/.hammerspoon/ax_inspector.log. Used to learn the exact button names needed to
-- automate the Google Meet screen-share flow. Read-only: it never clicks anything.
local AX_LOG = os.getenv("HOME") .. "/.hammerspoon/ax_inspector.log"

-- Short, single-line description of one accessibility element.
local function axDescribe(el)
  local function attr(name)
    local ok, v = pcall(function() return el:attributeValue(name) end)
    if not ok or v == nil then return nil end
    v = tostring(v):gsub("%s+", " ")
    if #v > 80 then v = v:sub(1, 80) .. "…" end
    return v
  end
  local parts = {}
  for _, name in ipairs({"AXRole", "AXSubrole", "AXTitle", "AXDescription",
                         "AXValue", "AXIdentifier", "AXDOMIdentifier"}) do
    local v = attr(name)
    if v and v ~= "" then table.insert(parts, name:gsub("^AX", "") .. "=" .. v) end
  end
  return table.concat(parts, " | ")
end

hs.hotkey.bind({"ctrl", "alt", "cmd"}, "p", function()
  local pos = hs.mouse.absolutePosition()
  local el = hs.axuielement.systemElementAtPosition(pos)
  if not el then hs.alert.show("Inspector: nothing readable under mouse") return end

  -- Chrome hides its web-page buttons from Accessibility until asked. This flag
  -- asks it to expose them (same thing a screen reader does). Harmless elsewhere.
  local pid = el:pid()
  local appEl = pid and hs.axuielement.applicationElementForPID(pid)
  if appEl then pcall(function() appEl:setAttributeValue("AXManualAccessibility", true) end) end

  local app = pid and hs.application.applicationForPID(pid)
  local appName = app and (app:name() .. " [" .. tostring(app:bundleID()) .. "]") or "?"
  local win = el:attributeValue("AXWindow")
  local winTitle = win and win:attributeValue("AXTitle") or "?"
  local ok, actions = pcall(function() return el:actionNames() end)
  actions = (ok and actions) and table.concat(actions, ", ") or "none"

  local lines = {
    "=== " .. os.date("%Y-%m-%d %H:%M:%S") .. " ===",
    "App:     " .. appName,
    "Window:  " .. tostring(winTitle),
    "Element: " .. axDescribe(el),
    "Actions: " .. actions,
    "Parents (nearest first):",
  }
  local parent, depth = el:attributeValue("AXParent"), 0
  while parent and depth < 8 do
    table.insert(lines, "  " .. axDescribe(parent))
    parent, depth = parent:attributeValue("AXParent"), depth + 1
  end

  local f = io.open(AX_LOG, "a")
  if f then f:write(table.concat(lines, "\n") .. "\n\n") f:close() end
  hs.alert.show("Inspector: " .. (axDescribe(el) ~= "" and axDescribe(el) or "(unlabeled element)"), 3)
end)

-- GOOGLE MEET ONE-KEY SCREEN SHARE: hyper+r (Karabiner opens hammerspoon://meet-share)
-- Replaces Sean's manual 6-step share routine. Every button was identified with the
-- inspector above (ctrl+option+cmd+p). Rules agreed on 2026-12-03/04:
--   * Runs with 2 or 3 monitors; otherwise says so and does nothing.
--     (2-monitor support added 2026-12-06.)
--   * Shares the RIGHTMOST monitor (found by position, not name, because all three
--     are identical "HP V27i" and macOS can renumber them).
--   * First moves Meet, keeping its size, to the monitor just left of the shared one:
--     the CENTER monitor with 3 monitors, the LEFT monitor with 2.
--   * If several Meet windows are in a call, uses the most recently focused one.
--   * If already sharing, STOPS sharing (toggle). Changed from "do nothing" 2026-12-04.
-- Each step waits for its button to appear (up to STEP_TIMEOUT seconds); if one never
-- shows up, the script stops and says which step failed rather than guessing.
local MEET_ID = "com.google.Chrome.app.kjgfgldnnfoeklkmfkjfagphfepbbdan"
local STEP_TIMEOUT = 6
local meetShareRunning = false

-- Search an accessibility tree, breadth-first, for the first element where match(el)
-- is true. maxNodes caps the work so a huge web page can't freeze Hammerspoon.
local function axFind(root, match, maxNodes)
  if not root then return nil end
  -- head = next item to check, tail = last item added. (Don't use #queue here:
  -- Lua's length operator is unreliable once early entries are set to nil.)
  local queue, head, tail = {root}, 1, 1
  maxNodes = maxNodes or 6000
  while head <= tail and head <= maxNodes do
    local el = queue[head]; queue[head] = nil; head = head + 1
    local ok, hit = pcall(match, el)
    if ok and hit then return el end
    local okKids, kids = pcall(function() return el:attributeValue("AXChildren") end)
    if okKids and kids then
      for _, k in ipairs(kids) do tail = tail + 1; queue[tail] = k end
    end
  end
  return nil
end

local function axAttr(el, name)
  local ok, v = pcall(function() return el:attributeValue(name) end)
  return ok and v or nil
end

-- Match on role plus title OR description (Chrome fills one or both).
local function axIs(role, label)
  return function(el)
    if axAttr(el, "AXRole") ~= role then return false end
    return axAttr(el, "AXTitle") == label or axAttr(el, "AXDescription") == label
  end
end

-- Poll every 0.25s until finder() returns something, then call onFound(result).
-- After STEP_TIMEOUT seconds, give up: show which step failed and unlock the script.
local function waitFor(stepName, finder, onFound)
  local deadline = hs.timer.secondsSinceEpoch() + STEP_TIMEOUT
  local function attempt()
    local result = finder()
    if result then onFound(result) return end
    if hs.timer.secondsSinceEpoch() > deadline then
      hs.alert.show("Meet share stopped at: " .. stepName, 4)
      meetShareRunning = false
      return
    end
    hs.timer.doAfter(0.25, attempt)
  end
  attempt()
end

local function press(el) pcall(function() el:performAction("AXPress") end) end

-- Chrome's floating "meet.google.com is sharing your screen." bar is its own window.
local function chromeSharingBar()
  local chrome = hs.application.get("com.google.Chrome")
  if not chrome then return nil end
  local appEl = hs.axuielement.applicationElement(chrome)
  for _, w in ipairs(axAttr(appEl, "AXWindows") or {}) do
    local t = axAttr(w, "AXTitle") or ""
    if t:find("is sharing your screen", 1, true) then return w end
  end
  return nil
end

-- Hyper+R while already sharing = stop sharing (Sean's choice, 2026-12-04).
-- Main route: Chrome's floating bar has a "Stop sharing" button that accepts an
-- Accessibility press, and the bar still exists after "Hide" (it's just out of view).
-- Backup route: Meet's own "Stop presenting" button, which needs a real click.
local function stopMeetShare(meetEl)
  meetShareRunning = true
  local bar = chromeSharingBar()
  local stopBtn = bar and axFind(bar, axIs("AXButton", "Stop sharing"), 300)
  if stopBtn then
    press(stopBtn)
  else
    local meetBtn = axFind(meetEl, axIs("AXButton", "Stop presenting"))
    local pos, size = meetBtn and axAttr(meetBtn, "AXPosition"), meetBtn and axAttr(meetBtn, "AXSize")
    if not (pos and size) then
      hs.alert.show("Couldn't find a Stop sharing button - stop it in Meet", 4)
      meetShareRunning = false
      return
    end
    local originalMouse = hs.mouse.absolutePosition()
    hs.eventtap.leftClick({x = pos.x + size.w / 2, y = pos.y + size.h / 2})
    hs.mouse.absolutePosition(originalMouse)
  end
  -- Confirm it really stopped: Chrome removes its sharing bar when the share ends.
  waitFor("confirming the share ended (check Meet)", function()
    return (chromeSharingBar() == nil) or nil
  end, function()
    hs.alert.show("Stopped sharing")
    meetShareRunning = false
  end)
end

local function meetShare()
  if meetShareRunning then return end

  -- Rule: two or three monitors. Sort them left -> right by their x position.
  local screens = hs.screen.allScreens()
  if #screens ~= 2 and #screens ~= 3 then
    hs.alert.show("Meet share needs 2 or 3 monitors (found " .. #screens .. ") - share manually", 4)
    return
  end
  table.sort(screens, function(a, b) return a:frame().x < b:frame().x end)
  -- Share the rightmost; Meet goes on the one just left of it (center of 3, left of 2).
  local meetScreen, rightScreen = screens[#screens - 1], screens[#screens]

  local meet = hs.application.get(MEET_ID)
  if not meet then hs.alert.show("Not in a meeting (Google Meet isn't open)") return end
  local meetEl = hs.axuielement.applicationElement(meet)
  -- Ask Chrome to expose the page's buttons (what a screen reader would do).
  pcall(function() meetEl:setAttributeValue("AXManualAccessibility", true) end)

  if chromeSharingBar() then stopMeetShare(meetEl) return end

  meetShareRunning = true

  -- Find the in-call Meet window: most recently focused first (hs.window.orderedWindows
  -- is front-to-back). "In a call" = the window has Meet's "Call controls" bar.
  local function findCallWindow()
    for _, win in ipairs(hs.window.orderedWindows()) do
      local app = win:application()
      if app and app:bundleID() == MEET_ID then
        local winEl = hs.axuielement.windowElement(win)
        local controls = axFind(winEl, function(el)
          return axAttr(el, "AXSubrole") == "AXLandmarkRegion"
             and axAttr(el, "AXTitle") == "Call controls"
        end)
        if controls then return {win = win, controls = controls} end
      end
    end
    return nil
  end

  waitFor("finding a Meet call (are you in one?)", findCallWindow, function(call)
    -- Second already-sharing check (in case Chrome's bar is missing): Meet shows
    -- "You are presenting" / "Stop presenting" only when YOU share (seen 2026-12-04).
    -- Deliberately not just "presenting", which would also match "Alex is presenting".
    local presenting = axFind(hs.axuielement.windowElement(call.win), function(el)
      local t, d = axAttr(el, "AXTitle"), axAttr(el, "AXDescription")
      return t == "You are presenting" or d == "You are presenting" or t == "Stop presenting"
    end)
    if presenting then meetShareRunning = false stopMeetShare(meetEl) return end

    -- Step 0: move Meet to its monitor (center of 3, left of 2), keeping its size.
    if call.win:screen() ~= meetScreen then call.win:moveToScreen(meetScreen, true, true) end
    call.win:focus()

    -- Step 1: Share screen. This one needs a REAL mouse click: Chrome only opens the
    -- share dialog in response to a genuine user click (a security rule), and it
    -- silently ignores an Accessibility "press" here (confirmed 2026-12-04).
    local shareBtn = axFind(call.controls, axIs("AXButton", "Share screen"), 500)
    if not shareBtn then
      hs.alert.show("Meet share stopped at: Share screen button") meetShareRunning = false return
    end
    local originalMouse = hs.mouse.absolutePosition()
    hs.timer.doAfter(0.3, function()  -- let the window finish moving before reading positions
    local pos, size = axAttr(shareBtn, "AXPosition"), axAttr(shareBtn, "AXSize")
    if not (pos and size) then
      hs.alert.show("Meet share stopped at: Share screen button position") meetShareRunning = false return
    end
    local target = {x = pos.x + size.w / 2, y = pos.y + size.h / 2}
    hs.mouse.absolutePosition(target)          -- hovering wakes Meet's control bar if hidden
    hs.timer.doAfter(0.3, function() hs.eventtap.leftClick(target) end)

    -- Step 2: "Entire Screen" tab in Chrome's share dialog.
    waitFor("Entire Screen tab (did the share dialog open?)", function()
      return axFind(meetEl, axIs("AXRadioButton", "Entire Screen"))
    end, function(tab)
      press(tab)

      -- Step 3a: "Choose a screen" opens macOS's own picker.
      waitFor("Choose a screen button", function()
        return axFind(meetEl, axIs("AXButton", "Choose a screen"))
      end, function(chooseBtn)
        press(chooseBtn)

        -- Step 3b: macOS picker (owned by Control Center). Each monitor gets a
        -- "Share <monitor name>" button; press the rightmost monitor's.
        local wanted = "Share " .. rightScreen:name()
        local nudged = false
        waitFor("macOS picker button '" .. wanted .. "'", function()
          local cc = hs.application.get("com.apple.controlcenter")
          local found = cc and axFind(hs.axuielement.applicationElement(cc),
                                      axIs("AXButton", wanted), 800)
          -- The button may only exist while the mouse is over that monitor;
          -- if it hasn't appeared after ~1s, park the mouse there once.
          if not found and not nudged then
            nudged = true
            hs.timer.doAfter(1, function()
              local f = rightScreen:frame()
              hs.mouse.absolutePosition({x = f.x + f.w / 2, y = f.y + f.h / 2})
            end)
          end
          return found
        end, function(screenBtn)
          press(screenBtn)

          -- Step 4: "Back to tab" restores the Meet window with the share preview.
          waitFor("Back to tab button", function()
            return axFind(meetEl, axIs("AXButton", "Back to tab"))
          end, function(backBtn)
            press(backBtn)

            -- Step 5: "Hide" on Chrome's floating sharing bar.
            waitFor("Hide link on sharing bar", function()
              local bar = chromeSharingBar()
              return bar and axFind(bar, axIs("AXLink", "Hide"), 300)
            end, function(hideLink)
              press(hideLink)
              if call.win:isMinimized() then call.win:unminimize() end
              if call.win:screen() ~= meetScreen then call.win:moveToScreen(meetScreen, true, true) end
              hs.mouse.absolutePosition(originalMouse)  -- put the pointer back
              hs.alert.show("Sharing " .. rightScreen:name() .. " (right monitor)")
              meetShareRunning = false
            end)
          end)
        end)
      end)
    end)
    end)  -- closes the 0.3s pause before the real click
  end)
end

hs.urlevent.bind("meet-share", meetShare)  -- hyper+r (karabiner.edn)
