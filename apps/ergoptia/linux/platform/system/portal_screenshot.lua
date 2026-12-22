--- platform/system/portal_screenshot.lua

--- ==============================================================================
--- MODULE: xdg-desktop-portal Screenshot Step (Linux)
--- DESCRIPTION:
--- The last step of the region and screen capture cascades: ask the desktop's
--- own screenshot portal (org.freedesktop.portal.Screenshot) for the picture.
--- GNOME 42 and later and KDE Plasma 6 ship no gnome-screenshot or spectacle by
--- default and offer neither grim nor slurp (they need wlr-screencopy), so on
--- those Wayland sessions every tool of the cascade was absent and a region
--- capture ended « no tool ».
---
--- FEATURES & RATIONALE:
--- 1. A shell step, like every other candidate of the cascade: it takes the
---    destination as its second argument and fails (non-zero, no file) when the
---    portal or its client is absent, refused or cancelled, so the cascade and
---    its callers read it as they read any tool. The interactive request lets
---    the desktop draw the region selector itself (the only way a Wayland
---    client may ask for a region); a whole-screen request is not interactive.
--- 2. Wayland sessions only: under X11 the portal is a detour past maim.
--- 3. The request handle is a token this step chooses, and the Response signal
---    is read from a monitor started before the call, because the portal
---    answers at once when the permission was already granted. `gdbus` and
---    `gio` come from the same package (GLib's command-line tools).
--- 4. The portal writes its picture where the desktop wants it (the user's
---    Pictures folder); this step copies it to the destination with `gio copy`
---    (which decodes the file URI) and removes the portal's copy, so the
---    private destination is the only place the capture stays. Never the
---    clipboard.
--- 5. The wait is bounded (WAIT_STEPS ticks of POLL_SECONDS): a portal that
---    never answers ends the step instead of the shell running forever.
--- ==============================================================================

local TextUtils = require("core.text.engine.utils_core")
local Timings = require("core.timing.engine.timings")

local M = {}

-- How long the step waits for the portal's Response signal: the user may take
-- as long to draw a region as the cascade's other interactive tools allow.
M.POLL_SECONDS = string.format("%g", Timings.sec("adapters", "portal_screenshot_poll_ms"))
M.WAIT_STEPS = math.floor(
	Timings.ms("adapters", "portal_screenshot_wait_ms") / Timings.ms("adapters", "portal_screenshot_poll_ms"))

--- The portal's Response codes.
M.RESPONSE_OK = 0
M.RESPONSE_CANCELLED = 1

-- The script. $1 is "true" (interactive, a region) or "false" (whole screen),
-- $2 the destination PNG. It contains no single quote: command() wraps it in
-- one. Exit 0 with a non-empty file on success; 3 when the user cancelled
-- (the cascade's cancelled code); 1 otherwise.
M.SCRIPT = table.concat({
	'interactive=$1; out=$2',
	'[ -n "$WAYLAND_DISPLAY" ] || exit 1',
	'command -v @{gdbus} >/dev/null 2>&1 && command -v @{gio} >/dev/null 2>&1 || exit 1',
	'log=$(@{mktemp} "${TMPDIR:-/tmp}/ergopti-portal.XXXXXXXX") || exit 1',
	'token="ergopti_$$"; monitor=',
	'trap \'[ -z "$monitor" ] || kill "$monitor" 2>/dev/null; @{rm} -f -- "$log"\' 0',
	'trap \'exit 1\' HUP INT TERM',
	'@{gdbus} monitor --session --dest org.freedesktop.portal.Desktop >"$log" 2>/dev/null & monitor=$!',
	'@{sleep} ' .. M.POLL_SECONDS,
	'@{gdbus} call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop'
		.. ' --method org.freedesktop.portal.Screenshot.Screenshot ""'
		.. ' "{\\"handle_token\\": <\\"$token\\">, \\"interactive\\": <$interactive>}" >/dev/null 2>&1 || exit 1',
	'line=; steps=0',
	'while [ "$steps" -lt ' .. M.WAIT_STEPS .. ' ]; do',
	'	line=$(@{grep} -m 1 "/$token: org.freedesktop.portal.Request.Response" "$log") && [ -n "$line" ] && break',
	'	line=; steps=$((steps + 1)); @{sleep} ' .. M.POLL_SECONDS,
	'done',
	'[ -n "$line" ] || exit 1',
	'case "$line" in *"(uint32 ' .. M.RESPONSE_OK .. ',"*) ;; *"(uint32 ' .. M.RESPONSE_CANCELLED .. ',"*) exit 3;; *) exit 1;; esac',
	'uri=$(printf \'%s\\n\' "$line" | @{sed} -n "s/.*\'uri\': <\'\\([^\']*\\)\'>.*/\\1/p")',
	'case "$uri" in file://*) ;; *) exit 1;; esac',
	-- The cascade reserved an empty destination; gio refuses to copy over a file.
	'@{rm} -f -- "$out"',
	'@{gio} copy -- "$uri" "$out" >/dev/null 2>&1; copied=$?',
	'@{gio} remove -- "$uri" >/dev/null 2>&1',
	'[ "$copied" -eq 0 ] && [ -s "$out" ]',
}, "\n")

--- The cascade candidate: the portal step with its mode, expecting the destination
--- as the next argument (the cascade's own `%s`). Its programs are still written
--- « @{name} »: the cascade that embeds it fills its whole text.
--- @param interactive boolean True for a region the desktop lets the user draw.
--- @return string command
function M.command(interactive)
	assert(type(interactive) == "boolean", "the portal step is interactive or not")
	return "/bin/sh -c " .. TextUtils.shell_quote(M.SCRIPT) .. " ergopti-portal " .. tostring(interactive)
end

return M
