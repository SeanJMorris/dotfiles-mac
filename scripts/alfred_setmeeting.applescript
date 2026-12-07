#!/usr/bin/osascript
-- ;setmeeting for Alfred
-- Run from Alfred with:  osascript ~/.dotfiles/setmeeting.applescript
-- Assumes your Mac is set to Eastern Time.
-- Output example: 1:30 PM ET / 12:30 CT / 11:30 MT (SLC) / 10:30 PT / 1:30 AM TPH
-- Unchecked zones in the dialog are left out of the output.

use AppleScript version "2.4"
use framework "Foundation"
use framework "AppKit"
use scripting additions

-- Dialog pieces shared with the Return-key handler below
property okBtn : missing value
property cancelBtn : missing value
property alertWin : missing value

on run argv
	-- Remember the app you were typing in (e.g. Chrome)
	set frontApp to current application's NSWorkspace's sharedWorkspace()'s frontmostApplication()

	-- Round up to the next :00 or :30 (1:20 -> 1:30, 1:30 -> 2:00)
	set nowDate to current date
	set nowMins to (hours of nowDate) * 60 + (minutes of nowDate)
	set startMins to ((nowMins div 30) + 1) * 30

	-- Pre-fill the text boxes with that rounded-up time
	set defMins to startMins mod 1440
	set defH12 to (defMins div 60) mod 12
	if defH12 = 0 then set defH12 to 12
	set defMinText to text -2 thru -1 of ("0" & (defMins mod 60))
	if defMins < 720 then
		set defAmPm to "AM"
	else
		set defAmPm to "PM"
	end if
	-- {hour text, minute text, AM/PM text, checkbox states, error message}
	-- Only Mountain (SLC) is checked by default (as of 11/10/26)
	set prefill to {defH12 as text, defMinText, defAmPm, {0, 1, 0, 0}, ""}

	-- Show the dialog until a valid time is entered or it's cancelled.
	-- An invalid time re-opens the dialog with your entries kept and an error shown.
	repeat
		-- Returns {hour text, minute text, AM/PM text, {CT, MT, PT, TPH states}}, or false if cancelled
		set dlg to my showDialog(prefill)
		if dlg is false then exit repeat
		set {hourText, minText, ampmText, boxStates} to dlg
		-- Returns {hour 1-12, minute 0-59, PM?} if valid, or an error message (text) if not
		set checked to my validateTime(hourText, minText, ampmText)
		if class of checked is list then exit repeat
		set prefill to {hourText, minText, ampmText, boxStates, checked}
	end repeat

	-- Return focus to the original app, raising ONLY its active window
	frontApp's activateWithOptions:2
	delay 0.1

	if dlg is false then return ""
	set {pickHour, pickMin, isPM} to checked
	set {wantCT, wantMT, wantPT, wantTPH} to {(item 1 of boxStates) = 1, (item 2 of boxStates) = 1, (item 3 of boxStates) = 1, (item 4 of boxStates) = 1}

	-- Convert 12-hour pick to minutes since midnight (12 AM = 0, 12 PM = 720)
	set etMins to (pickHour mod 12) * 60 + pickMin
	if isPM then set etMins to etMins + 720
	-- A time earlier than right now is assumed to mean tomorrow
	if etMins < nowMins then set etMins to etMins + 1440

	-- CT, MT (Salt Lake City), and PT shift for DST on the same dates as ET,
	-- so fixed 1/2/3-hour offsets are correct year-round.
	set parts to {my fmtTime(etMins, true) & " ET"}
	if wantCT then set end of parts to my fmtTime(etMins - 60, false) & " CT"
	if wantMT then set end of parts to my fmtTime(etMins - 120, false) & " MT (SLC)"
	if wantPT then set end of parts to my fmtTime(etMins - 180, false) & " PT"

	-- Manila has no DST, so it's 12 or 13 hours ahead of ET depending on the
	-- date; compute it from the actual meeting date via macOS's timezone data.
	if wantTPH then
		set meetingDate to (nowDate - (time of nowDate)) + etMins * 60
		set fmt to current application's NSDateFormatter's new()
		fmt's setLocale:(current application's NSLocale's localeWithLocaleIdentifier:"en_US_POSIX")
		fmt's setTimeZone:(current application's NSTimeZone's timeZoneWithName:"Asia/Manila")
		fmt's setDateFormat:"h:mm a"
		set end of parts to ((fmt's stringFromDate:meetingDate) as text) & " TPH"
	end if

	set AppleScript's text item delimiters to " / "
	set output to parts as text
	set AppleScript's text item delimiters to ""
	return output
end run

-- Native dialog: hour / minute / AM-PM text boxes + four checkboxes
-- prefill = {hour text, minute text, AM/PM text, {CT, MT, PT, TPH states (1 = checked)}, error message ("" = none)}
on showDialog(prefill)
	set {hourText, minText, ampmText, boxStates, errMsg} to prefill
	set NSApp to current application's NSApplication's sharedApplication()
	NSApp's setActivationPolicy:1 -- accessory: can take focus, no Dock icon

	-- Accessory view holding the text boxes and checkboxes
	set acc to current application's NSView's alloc()'s initWithFrame:{{0, 0}, {300, 134}}

	-- Three text boxes: hour [ : ] minute, then AM/PM. Tab moves between them.
	set hourField to current application's NSTextField's alloc()'s initWithFrame:{{0, 106}, {44, 22}}
	hourField's setStringValue:hourText
	hourField's setPlaceholderString:"h"
	set colonLbl to current application's NSTextField's labelWithString:":"
	colonLbl's setFrameOrigin:{48, 108}
	set minField to current application's NSTextField's alloc()'s initWithFrame:{{58, 106}, {44, 22}}
	minField's setStringValue:minText
	minField's setPlaceholderString:"mm"
	set ampmField to current application's NSTextField's alloc()'s initWithFrame:{{112, 106}, {50, 22}}
	ampmField's setStringValue:ampmText
	ampmField's setPlaceholderString:"AM/PM"

	acc's addSubview:hourField
	acc's addSubview:colonLbl
	acc's addSubview:minField
	acc's addSubview:ampmField

	-- Checkboxes, one per row, top to bottom (y is measured up from the bottom of the view)
	set cbCT to current application's NSButton's checkboxWithTitle:"Central" target:(missing value) action:(missing value)
	set cbMT to current application's NSButton's checkboxWithTitle:"Mountain (SLC)" target:(missing value) action:(missing value)
	set cbPT to current application's NSButton's checkboxWithTitle:"Pacific" target:(missing value) action:(missing value)
	set cbTPH to current application's NSButton's checkboxWithTitle:"Philippines" target:(missing value) action:(missing value)
	set ys to {72, 50, 28, 6}
	set boxes to {cbCT, cbMT, cbPT, cbTPH}
	repeat with i from 1 to 4
		set cb to item i of boxes
		(cb's setState:(item i of boxStates))
		(cb's setFrameOrigin:{0, item i of ys})
		(acc's addSubview:cb)
	end repeat

	-- The alert window itself
	set alert to current application's NSAlert's new()
	-- Clock icon (built-in SF Symbol, macOS 11+), replacing the generic
	-- folder icon macOS shows for scripts. Falls back to blank if unavailable.
	set clockIcon to missing value
	try
		set clockIcon to current application's NSImage's imageWithSystemSymbolName:"clock" accessibilityDescription:"Clock"
		set symConfig to current application's NSImageSymbolConfiguration's configurationWithPointSize:40 weight:0
		set clockIcon to clockIcon's imageWithSymbolConfiguration:symConfig
	end try
	if clockIcon is missing value then set clockIcon to current application's NSImage's alloc()'s initWithSize:{1, 1}
	alert's setIcon:clockIcon
	alert's setMessageText:"Set Meeting"
	if errMsg is "" then
		alert's setInformativeText:"Meeting time (ET):"
	else
		alert's setInformativeText:("⚠️ " & errMsg & return & return & "Meeting time (ET):")
	end if
	set my okBtn to alert's addButtonWithTitle:"OK" -- Return
	set my cancelBtn to alert's addButtonWithTitle:"Cancel" -- Escape
	alert's setAccessoryView:acc
	alert's layout()
	set my alertWin to alert's |window|()

	-- Tab order: hour -> minute -> AM/PM -> checkboxes -> buttons.
	-- Start with keyboard focus on the hour box (its text is selected,
	-- so typing replaces the pre-filled value).
	alertWin's setAutorecalculatesKeyViewLoop:true
	alertWin's setInitialFirstResponder:hourField
	alertWin's makeFirstResponder:hourField

	-- macOS normally sends Return to the default (OK) button no matter which
	-- button is focused. This timer checks focus while the dialog is open and,
	-- when you Tab to Cancel, moves the Return key to Cancel instead.
	set returnTimer to current application's NSTimer's timerWithTimeInterval:0.05 target:me selector:"syncReturnKey:" userInfo:(missing value) repeats:true
	current application's NSRunLoop's currentRunLoop()'s addTimer:returnTimer forMode:(current application's NSModalPanelRunLoopMode)

	NSApp's activateIgnoringOtherApps:true
	set response to (alert's runModal()) as integer
	returnTimer's invalidate()
	if response is not 1000 then return false -- 1000 = first button (OK)

	-- Hand back exactly what was typed (spaces trimmed); validateTime checks it
	set ws to current application's NSCharacterSet's whitespaceAndNewlineCharacterSet()
	set outHour to ((hourField's stringValue())'s stringByTrimmingCharactersInSet:ws) as text
	set outMin to ((minField's stringValue())'s stringByTrimmingCharactersInSet:ws) as text
	set outAmPm to ((ampmField's stringValue())'s stringByTrimmingCharactersInSet:ws) as text
	set outStates to {}
	repeat with cb in boxes
		set end of outStates to ((cb's state()) as integer)
	end repeat
	return {outHour, outMin, outAmPm, outStates}
end showDialog

-- Check the typed time is real. Returns {hour 1-12, minute 0-59, PM?} if valid,
-- or an error message (text) explaining what's wrong.
on validateTime(hourText, minText, ampmText)
	if not my isDigits(hourText, 2) then return "Hour must be a number from 1 to 12."
	set h to hourText as integer
	if h < 1 or h > 12 then return "Hour must be a number from 1 to 12."
	if not my isDigits(minText, 2) then return "Minute must be a number from 00 to 59."
	set m to minText as integer
	if m > 59 then return "Minute must be a number from 00 to 59."
	-- AppleScript text comparison ignores case, so "pm", "Pm", "PM" all match
	if ampmText is in {"AM", "A"} then
		set isPM to false
	else if ampmText is in {"PM", "P"} then
		set isPM to true
	else
		return "Type AM or PM."
	end if
	return {h, m, isPM}
end validateTime

-- True if s is 1 to maxLen characters, all of them 0-9
-- (guards against things like "1.5" or "3a", which AppleScript would otherwise round or reject)
on isDigits(s, maxLen)
	set n to length of s
	if n < 1 or n > maxLen then return false
	repeat with c in characters of s
		if (c as text) is not in {"0", "1", "2", "3", "4", "5", "6", "7", "8", "9"} then return false
	end repeat
	return true
end isDigits

-- Called by the timer: Return goes to Cancel when Cancel has focus, else to OK
on syncReturnKey:theTimer
	try
		set fr to alertWin's firstResponder()
		if (fr is not missing value) and ((fr's isEqual:cancelBtn) as boolean) then
			okBtn's setKeyEquivalent:""
			cancelBtn's setKeyEquivalent:(character id 13) -- Return
		else
			okBtn's setKeyEquivalent:(character id 13) -- Return
			cancelBtn's setKeyEquivalent:(character id 27) -- Escape
		end if
	end try
end syncReturnKey:

-- Format minutes-since-midnight as "1:30" or "1:30 PM" (wraps past midnight)
on fmtTime(m, withAmPm)
	set m to m mod 1440
	if m < 0 then set m to m + 1440
	set h24 to m div 60
	set mm to m mod 60
	set h12 to h24 mod 12
	if h12 = 0 then set h12 to 12
	set mmStr to text -2 thru -1 of ("0" & mm)
	set s to (h12 as text) & ":" & mmStr
	if withAmPm then
		if h24 < 12 then
			set s to s & " AM"
		else
			set s to s & " PM"
		end if
	end if
	return s
end fmtTime
