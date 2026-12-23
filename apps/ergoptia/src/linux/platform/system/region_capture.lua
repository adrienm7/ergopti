--- platform/system/region_capture.lua

--- ==============================================================================
--- MODULE: Region Capture Cascade (Linux)
--- DESCRIPTION:
--- Lets the user draw a region of the screen and saves it as a PNG, for the
--- « Capture → texte » action (Ctrl+O) and the anti-sleep library's « Ajouter
--- un bouton… ». Under Wayland the desktop's own screenshot portal
--- (org.freedesktop.portal.Screenshot, platform/system/portal_screenshot.lua)
--- draws the region first; grim and slurp, GNOME's and KDE's tools follow; maim
--- is X11's selector.
---
--- FEATURES & RATIONALE:
--- 1. Explicit alternatives: each tool is one step run on its own, and every
---    step is logged (absent, failed with its exit, cancelled, captured), so a
---    region that cannot be drawn names why in the log and to the caller.
--- 2. One protocol per step: exit 0 with a non-empty file is a capture, 3 is
---    the user's Escape, 127 is a tool absent from this session (the next step
---    runs), anything else is a failure (the next step runs too).
--- 3. Escape ends the cascade: a cancelled selection never opens the next
---    tool's selector, which the former single `||` chain did.
--- 4. No region capture is a reason, never a silent cancel:
---    capture_tool_missing when no step's tool is installed, capture_failed
---    when every present tool failed, capture_timed_out when one never ended.
--- 5. maim is left out under Wayland: through XWayland it sees no native
---    Wayland window, so its picture would be wrong rather than missing.
--- ==============================================================================

local M = {}

local Portal = require("platform.system.portal_screenshot")
local SystemCommands = require("core.process.engine.system_commands")

--- The step exit codes.
M.EXIT_CANCELLED = 3
M.EXIT_ABSENT = 127

-- Every step receives the destination as $1 and must leave it non-empty on success.
local function has(...)
	local checks = {}
	for index, binary in ipairs({ ... }) do checks[index] = "command -v @{" .. binary .. "} >/dev/null 2>&1" end
	return table.concat(checks, " && ")
end

--- The steps, in the order a session tries them.
M.STEPS = {
	{
		name = "portal", wayland = true,
		script = '[ -n "$WAYLAND_DISPLAY" ] && ' .. has("gdbus", "gio") .. " || exit 127; "
			.. Portal.command(true) .. ' "$1"',
	},
	{
		name = "grim_slurp", wayland = true,
		script = '[ -n "$WAYLAND_DISPLAY" ] && ' .. has("grim", "slurp") .. " || exit 127; "
			.. 'g=$(@{slurp}) && [ -n "$g" ] || exit 3; @{rm} -f -- "$1"; @{grim} -g "$g" "$1" && [ -s "$1" ]',
	},
	{
		name = "gnome_screenshot",
		script = has("gnome-screenshot") .. ' || exit 127; @{rm} -f -- "$1"; @{gnome-screenshot} -a -f "$1" || exit 1; '
			.. '[ -s "$1" ] || exit 3',
	},
	{
		name = "spectacle",
		script = has("spectacle") .. ' || exit 127; @{rm} -f -- "$1"; @{spectacle} -b -n -r -o "$1" || exit 1; '
			.. '[ -s "$1" ] || exit 3',
	},
	{
		name = "maim", x11 = true,
		script = '[ -n "$DISPLAY" ] && ' .. has("maim") .. ' || exit 127; @{rm} -f -- "$1"; '
			.. 'err=$(@{maim} -s "$1" 2>&1 >/dev/null) && [ -s "$1" ] && exit 0; '
			.. 'case "$err" in *[Cc]ancel*) exit 3;; esac; exit 1',
	},
}

--- Whether the session is Wayland, as the screen vision service reads it.
--- @param getenv function|nil os.getenv by default.
--- @return boolean
function M.is_wayland(getenv)
	getenv = getenv or os.getenv
	if getenv("XDG_SESSION_TYPE") == "wayland" then return true end
	local display = getenv("WAYLAND_DISPLAY")
	return display ~= nil and display ~= ""
end

--- The steps of one session, in order.
--- @param wayland boolean Whether the session is Wayland.
--- @return table steps
function M.steps(wayland)
	local out = {}
	for _, step in ipairs(M.STEPS) do
		if (wayland and not step.x11) or (not wayland and not step.wayland) then out[#out + 1] = step end
	end
	return out
end

--- Runs the cascade into one destination file.
--- @param ports table { wayland = boolean, destination = string,
---   run = function(script, destination, callback({ ok, code, timed_out, error })),
---   log = function(level, message, ...) }
--- @param callback function (path|nil, reason): reason "cancelled" on Escape, else
---   capture_tool_missing, capture_failed or capture_timed_out.
function M.select(ports, callback)
	for _, name in ipairs({ "run", "log" }) do
		assert(type(ports[name]) == "function", "the region capture needs the port " .. name)
	end
	assert(type(ports.destination) == "string" and ports.destination ~= "", "the region capture needs a destination")
	local steps = M.steps(ports.wayland == true)
	local absent, failed = {}, {}
	local function attempt(index)
		local step = steps[index]
		if not step then
			local reason = #failed == 0 and "capture_tool_missing" or "capture_failed"
			ports.log("warn", "No region capture (%s): absent %s; failed %s.", reason,
				#absent > 0 and table.concat(absent, ", ") or "none", #failed > 0 and table.concat(failed, ", ") or "none")
			return callback(nil, reason)
		end
		ports.run(SystemCommands.fill(step.script), ports.destination, function(result)
			if result.ok then
				ports.log("info", "Region captured with %s.", step.name)
				return callback(ports.destination)
			end
			if result.timed_out then
				ports.log("warn", "The region selection with %s timed out.", step.name)
				return callback(nil, "capture_timed_out")
			end
			if result.code == M.EXIT_CANCELLED then
				ports.log("info", "Region selection cancelled in %s.", step.name)
				return callback(nil, "cancelled")
			end
			if result.code == M.EXIT_ABSENT then
				absent[#absent + 1] = step.name
				ports.log("debug", "Region capture: %s is not available in this session.", step.name)
			else
				failed[#failed + 1] = step.name .. " (" .. tostring(result.code or result.error) .. ")"
				ports.log("warn", "Region capture with %s failed: %s; trying the next tool.", step.name,
					tostring(result.error or result.code))
			end
			attempt(index + 1)
		end)
	end
	ports.log("info", "Region capture: %s session, %d tool(s) to try.", ports.wayland and "Wayland" or "X11", #steps)
	attempt(1)
end

return M
