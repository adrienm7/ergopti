--- layouts/adapters/keyboard_layout.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Adapter (Linux)
--- DESCRIPTION:
--- Answers the question injection actually has: to type this character, which
--- keycode do I press, and with which modifiers?
---
--- WHY THE QUESTION IS THIS SHAPE:
--- uinput sends keycodes. The compositor applies the user's XKB layout on top —
--- identically under X11 and Wayland, because XKB is the only mapping stage
--- there is. So typing a character is the inverse problem, and it has exactly one
--- correct source: the keymap the server has actually loaded. ydotool assumes US
--- and produces gibberish on AZERTY, BÉPO, Dvorak and German; this driver's
--- replacements are overwhelmingly accented French, so that is the common path
--- here rather than an edge case.
---
--- Note what this does NOT imply. Capture and injection remain display-server
--- agnostic — evdev in, uinput out, no branch. The only thing that differs is
--- which command prints the keymap, which is one line in this file.
---
--- FEATURES & RATIONALE:
--- 1. The lowest level wins. A character reachable both unshifted and at level 3
---    is typed unshifted: fewer synthetic modifiers means fewer ways for a
---    modifier to be left held if an injection is interrupted.
--- 2. Built once, cached, rebuilt on demand. Dumping and parsing a keymap costs
---    a subprocess and a few thousand pattern matches — fine at startup, absurd
---    per keystroke. refresh() exists because a user can change layout at
---    runtime and the table would otherwise be wrong until the next login.
--- 3. Degrades to nothing, never to a guess. With no keymap available every
---    resolve() returns nil, and the caller routes through the clipboard instead.
---    Falling back to a built-in US table is exactly the bug this replaces: it
---    does not fail, it types the wrong characters.
--- 4. An explicit override exists. A user whose session cannot be probed at all
---    can name a keymap file in the config, which is the one escape hatch that
---    does not involve guessing on their behalf.
--- ==============================================================================

local M = {}
local TableUtil = require("core.text.engine.table_util")
local SystemCommands = require("core.process.engine.system_commands")

local Logger = require("core.logger.engine.shim")
local Shell = require("core.process.adapters.shell_runner")
local DisplayServer = require("core.ui.engine.display_server")
local XkbKeymap = require("layouts.engine.xkb_keymap")
local Keysym = require("platform.input.keysym")
local XkbCapture = require("layouts.adapters.xkb_capture")
local inverse_table, inverse_current = XkbCapture.inverse_table, XkbCapture.inverse_current
local inverse_republish = XkbCapture.inverse_republish
local inverse_retarget = XkbCapture.inverse_retarget
local retarget_is_x11 = DisplayServer.is_x11
local XkbRmlvo = require("layouts.engine.xkb_rmlvo")
local ConfigPaths = require("settings.engine.paths")
local EvdevCodes = require("platform.input.evdev_codes")
local Timings = require("core.timing.engine.timings")
local Utf8 = require("core.lifecycle.engine.compat.utf8")

local LOG = "layouts.adapters.keyboard_layout"

-- How the keymap is obtained, in order of preference.
--   xkbcli dump-keymap-{wayland,x11} — libxkbcommon 1.8.0+ (Feb 2025), the
--     only command that works on both servers and the reason this is one code
--     path rather than two.
--   xkbcomp — the pre-xkbcli X11 answer, present wherever xorg is. On Wayland
--     it reads XWAYLAND's keymap, which is exact rather than approximate:
--     XWayland is a Wayland client and receives the compositor's keymap
--     through wl_keyboard.keymap like any other. Xwayland itself needs xkbcomp,
--     so every Wayland desktop that runs X applications has it.
--   xkbcli compile-keymap from the session's layout names — the last resort,
--     for a compositor without XWayland on a libxkbcommon older than 1.8.
--     Every LTS distribution shipped such a libxkbcommon when this was written
--     (Ubuntu 24.04: 1.6), and without these two fallbacks the daemon refused
--     the keyboard and exited on their default Wayland session.
-- Bounded: the dump waits for a wl_keyboard keymap event, which a seat with no
-- keyboard never sends, and an unbounded wait hung the daemon's start-up
-- (libxkbcommon 1.13, sway headless). `timeout` takes whole seconds everywhere,
-- BusyBox included.
local WAYLAND_DUMP = string.format("@{timeout} %d @{xkbcli} dump-keymap-wayland 2>/dev/null",
	math.ceil(Timings.ms("adapters", "wayland_keymap_dump_timeout_ms") / 1000))
local X11_DUMP     = "@{xkbcli} dump-keymap-x11 2>/dev/null"
local X11_FALLBACK = "@{xkbcomp} -xkb \"$DISPLAY\" - 2>/dev/null"
-- The log name of the in-process X11 dump (adapters/xkb_source_probe.dump_keymap).
local NATIVE_X11_DUMP = "libxkbcommon-x11 (in process)"

-- Where each desktop keeps the layout names, read in this order. GNOME's most
-- recently used source is the active one; `sources` is only its fallback when
-- the MRU list has never been written.
local GNOME_MRU     = "@{gsettings} get org.gnome.desktop.input-sources mru-sources 2>/dev/null"
local GNOME_SOURCES = "@{gsettings} get org.gnome.desktop.input-sources sources 2>/dev/null"
local GNOME_OPTIONS = "@{gsettings} get org.gnome.desktop.input-sources xkb-options 2>/dev/null"
local LOCALECTL     = "@{localectl} status 2>/dev/null"
-- The active layout of a KDE Plasma session (the keyboard daemon, Plasma 5.21
-- and later), as a 0-based index into the layouts KWin compiled into the one
-- keymap it sends. KWin switches the group itself, so the dumped keymap says
-- nothing about which layout is active. GNOME needs no such question: Mutter
-- compiles the current input source alone (plus a Latin fallback after it for
-- a non-Latin source), so its first group is the active one.
local KDE_ACTIVE_LAYOUT = "@{gdbus} call --session --dest org.kde.keyboard --object-path /Layouts"
	.. " --method org.kde.KeyboardLayouts.getLayout 2>/dev/null"
local KEYBOARD_DEFAULTS = { "/etc/default/keyboard", "/etc/vconsole.conf" }

-- A parsed keymap with fewer entries than this is a parse that went wrong, not a
-- minimal layout: the smallest real keymap still carries a full alphabet, digits
-- and punctuation across several levels.
local MIN_PLAUSIBLE_ENTRIES = 60

-- char → { keycode = integer, level = integer, mods = table }. nil until built.
local _table = nil
local _cohort = nil
local _refresh_epoch = 0
local _selection_override = nil
local _plan_receipts = setmetatable({}, { __mode = "k" })

-- What produced the loaded keymap (a command or "override"), for diagnostics.
local _source = nil

-- evdev keycode → its level-1 keysym, from the same dump. nil until built.
local _base = nil

-- The name the loaded keymap gives its active group ("French (Ergopti)"),
-- for diagnostics; nil until built or when the dump names no group.
local _layout_name = nil

-- The loaded dump and the 1-based group the two values above were read in, and
-- the group of a later renewal whose labels nobody asked for yet: reading them
-- parses the whole dump, which the keystroke that renews must not wait for.
local _labelled_text, _labelled_group, _renewed_group = nil, nil, nil

-- The spacing symbol of each dead keysym a layout puts on a key, for a label:
-- a dead key types nothing on its own, so Keysym.to_char has no character for
-- it, yet the key is labelled with its accent everywhere.
local DEAD_SYMBOLS = {
	dead_grave       = "`",
	dead_acute       = "´",
	dead_circumflex  = "^",
	dead_tilde       = "~",
	dead_macron      = "¯",
	dead_breve       = "˘",
	dead_abovedot    = "˙",
	dead_diaeresis   = "¨",
	dead_abovering   = "˚",
	dead_doubleacute = "˝",
	dead_caron       = "ˇ",
	dead_cedilla     = "¸",
	dead_ogonek      = "˛",
}

-- Set once when no keymap could be obtained, so the reason is logged once rather
-- than per expansion.
local _reported_absent = false


--- Detaches keystroke data from producers and callers.
--- @param row table
--- @return table
local function copy_step(row)
	local mods = {}
	for index, mod in ipairs(row.mods) do mods[index] = mod end
	return { keycode = row.keycode, level = row.level, mods = mods }
end

--- Returns the exact current cohort after any source-observation callback.
--- @param cached boolean|nil True for the final observation-only RAM seal.
--- @return table|nil
local function current_cohort(cached)
	local cohort = _cohort
	if not cohort or cohort.revoked then return nil end
	local function refuse()
		cohort.revoked = true
		return nil
	end
	if _table ~= cohort.built then return refuse() end
	if cohort.receipt then
		if XkbCapture.inverse_table ~= inverse_table or XkbCapture.inverse_current ~= cohort.check then return refuse() end
		local ok, current = pcall(cohort.check, cohort.receipt, cached)
		if not ok or current ~= true then return refuse() end
	end
	if _cohort ~= cohort or _table ~= cohort.built then return refuse() end
	return cohort
end

--- Publishes private data with its exact native or explicit fixture owner.
--- @param built table
--- @param receipt table|nil Native receipt; nil only at an explicit test seam.
local function publish(built, receipt)
	local owned = {}
	for char, row in pairs(built) do owned[char] = copy_step(row) end
	_table = owned
	_cohort = { built = owned, receipt = receipt, check = inverse_current }
end


--- Reads the key labels and the layout's name in one group of a keymap.
--- @param text string Keymap dump.
--- @param group integer 1-based XKB group.
--- @return table base evdev keycode → keysym name.
--- @return table names Group index → layout name.
local function labels_in(text, group)
	return M.build_base(text, group), XkbKeymap.group_names(text)
end

--- Publishes the labels read in one group of a keymap.
--- @param text string Keymap dump.
--- @param group integer 1-based XKB group.
--- @param base table From labels_in.
--- @param names table From labels_in.
local function publish_labels(text, group, base, names)
	_labelled_text, _labelled_group, _renewed_group = text, group, nil
	_base, _layout_name = base, names[group]
end

--- Reads the labels of the group the table was last renewed in, when due.
local function follow_renewed_group()
	if _renewed_group == nil then return end
	publish_labels(_labelled_text, _renewed_group, labels_in(_labelled_text, _renewed_group))
end

-- New typing requests and readiness may renew the inverse after a native X11
-- source change: a different group, or the same group with an identical
-- server keymap (a slave-keyboard switch's new-keyboard notify, decided by the
-- maintainer on 2026-11-11). Existing plan checks and explicit overrides keep
-- their old refusal contract.
local typing_lookup = false
local function typing_cohort()
	if typing_lookup then return nil end
	typing_lookup = true
	local previous, epoch, source, base, selection = _cohort, _refresh_epoch, _source, _base, _selection_override
	local function selection_current()
		return rawequal(package.loaded["layouts.adapters.keyboard_layout"], M)
			and rawequal(_cohort, previous) and _refresh_epoch == epoch and _source == source
			and rawequal(_base, base) and _selection_override == selection
			and previous ~= nil and rawequal(_table, previous.built)
			and rawequal(package.loaded["layouts.adapters.xkb_capture"], XkbCapture)
			and rawequal(package.loaded["core.ui.engine.display_server"], DisplayServer)
			and rawequal(DisplayServer.is_x11, retarget_is_x11)
			and rawequal(XkbCapture.inverse_retarget, inverse_retarget)
			and rawequal(XkbCapture.inverse_table, inverse_table) and rawequal(XkbCapture.inverse_current, inverse_current)
	end
	local called, result = pcall(function()
		local current = current_cohort()
		if current then return current end
		if not selection_current() or not previous.revoked or not previous.receipt
			or selection ~= nil or source == "override" or type(inverse_retarget) ~= "function" then return nil end
		if not retarget_is_x11() or not selection_current() then return nil end
		local built, _, receipt = inverse_retarget(previous.receipt)
		if not selection_current() or type(built) ~= "table" or getmetatable(built) ~= nil or not receipt then return nil end
		local count = TableUtil.count(built)
		if count < MIN_PLAUSIBLE_ENTRIES then return nil end
		local group = XkbCapture.inverse_receipt_group(receipt)
		if not group then return nil end
		local checked, current_receipt = pcall(inverse_current, receipt)
		if not checked or current_receipt ~= true or not selection_current() then return nil end
		local sealed, final = pcall(inverse_current, receipt, true)
		if not sealed or final ~= true or not selection_current() then return nil end
		publish(built, receipt)
		_renewed_group = group ~= _labelled_group and group or nil
		return _cohort
	end)
	typing_lookup = false
	return called and result or nil
end





-- ===============================================
-- ===============================================
-- ======= 1/ Obtaining the keymap ===============
-- ===============================================
-- ===============================================

--- Reads a whole file, or nil.
--- @param path string
--- @return string|nil
local function read_file(path)
	local fh = require("core.fs.engine.regular_file_reader").open_source(path)
	if not fh then return nil end
	local text = fh:read("*a")
	local closed = fh:close()
	if type(text) ~= "string" or not closed then return nil end
	return text
end

--- Admits session metadata only after its command acknowledges success.
--- @param cmd string Static desktop query.
--- @return string|nil Captured metadata, or nil on command refusal.
local function checked_session_output(cmd)
	local ok, output, err = Shell.exec_checked(SystemCommands.fill(cmd))
	if ok then return output end
	Logger.warn(LOG, "Session layout query refused via %s — %s.", cmd, tostring(err))
	return nil
end

--- The session's layout names, from the first acknowledged desktop store.
--- @return table|nil Descriptor from layouts/engine/xkb_rmlvo.lua.
local function session_layout_names()
	if Shell.has_command("gsettings") then
		local options = checked_session_output(GNOME_OPTIONS)
		-- Failed options are unknown, never an acknowledged empty/default set.
		if options ~= nil then
			local desc = XkbRmlvo.parse_gnome(checked_session_output(GNOME_MRU), options)
				or XkbRmlvo.parse_gnome(checked_session_output(GNOME_SOURCES), options)
			if desc then return desc end
		end
	end

	local desc = XkbRmlvo.parse_kxkbrc(read_file(ConfigPaths.config_home() .. "/kxkbrc"))
		or XkbRmlvo.from_env()
	if desc then return desc end
	-- systemd-localed is absent from minimal and non-systemd systems.
	if Shell.has_command("localectl") then
		desc = XkbRmlvo.parse_localectl(checked_session_output(LOCALECTL))
		if desc then return desc end
	end

	for _, path in ipairs(KEYBOARD_DEFAULTS) do
		desc = XkbRmlvo.parse_keyboard_defaults(read_file(path))
		if desc then return desc end
	end
	return nil
end

--- The XKB options of the session (« grp:ctrl_shift_toggle »), from the desktop's
--- own settings. It runs the desktop's query tools: never from the key path.
--- @return string options Comma-separated, "" when none is set or no store answers.
function M.session_options()
	local names = session_layout_names()
	return names and names.options or ""
end

--- The 0-based layout the desktop reports as active, for a session whose
--- compositor switches the keymap's group itself (KDE Plasma on Wayland).
--- @param source string What produced the keymap.
--- @return integer|nil group nil when the desktop is not asked.
--- @return string|nil problem Why the desktop could not answer.
local function desktop_active_group(source)
	if source == "override" or not DisplayServer.is_wayland() or not DisplayServer.desktop_is("kde") then
		return nil, nil
	end
	if not Shell.has_command("gdbus") then return nil, "gdbus is not installed" end
	local ok, out = Shell.exec_checked(SystemCommands.fill(KDE_ACTIVE_LAYOUT))
	local index = ok and require("layouts.adapters.input_source_switch").parse_kde_index(out) or nil
	if index == nil then return nil, "the KDE keyboard daemon did not report its active layout" end
	return index, nil
end

--- Runs the dump command appropriate to this session.
--- @return string|nil The keymap text, or nil when nothing could produce one.
--- @return string|nil The command that produced it, for the log.
local function dump_keymap()
	-- X11 first in process: the source probe serializes the server keymap
	-- through libxkbcommon-x11, the text `xkbcli dump-keymap-x11` prints,
	-- without forking a dump tool (about 40 ms a resolve through xkbcomp,
	-- which Ubuntu 24.04's libxkbcommon 1.6 left as the only X11 dump). The
	-- commands below remain the route when the native libraries are absent.
	if DisplayServer.is_x11() then
		local text, reason = require("layouts.adapters.xkb_source_probe").dump_keymap()
		if text and text:find("xkb_keymap", 1, true) then return text, NATIVE_X11_DUMP end
		Logger.debug(LOG, "In-process X11 keymap dump unavailable (%s); trying the dump tools.", tostring(reason))
	end
	local candidates = {}
	if DisplayServer.is_wayland() then
		candidates[#candidates + 1] = WAYLAND_DUMP
		local display = os.getenv("DISPLAY")
		if display and display ~= "" then candidates[#candidates + 1] = X11_FALLBACK end
	elseif DisplayServer.is_x11() then
		candidates[#candidates + 1] = X11_DUMP
		candidates[#candidates + 1] = X11_FALLBACK
	else
		-- No display server means no keymap to read and nothing to type into.
		return nil, nil
	end

	for _, candidate in ipairs(candidates) do
		local cmd = SystemCommands.fill(candidate)
		local ok, out = Shell.exec_checked(cmd)
		if ok and out:find("xkb_keymap", 1, true) then
			return out, cmd
		end
	end

	local desc = session_layout_names()
	if desc then
		local cmd = XkbRmlvo.compile_command(desc)
		local ok, out = Shell.exec_checked(cmd)
		if ok and out:find("xkb_keymap", 1, true) then
			return out, cmd .. " (layout names from " .. desc.source .. ")"
		end
		Logger.warn(LOG, "Compiling the session layout (%s from %s) produced no keymap.",
			desc.layout, desc.source)
	end
	return nil, nil
end

--- Reads a user-supplied keymap file, when one is configured.
--- @param path string|nil Absolute path to a keymap dump.
--- @return string|nil
local function read_override(path)
	if type(path) ~= "string" or path == "" then return nil end
	local text = read_file(path)
	if not text then
		Logger.error(LOG, "Keymap override '%s' is not readable.", path)
		return nil
	end
	return text
end




-- ===============================================
-- ===============================================
-- ======= 2/ Building the table =================
-- ===============================================
-- ===============================================

--- Builds char → (keycode, level, mods) from a keymap dump, by text alone.
---
--- NOT what refresh() uses. The text model assumes every key follows the
--- standard four-level type (level 2 = Shift, 3 = AltGr), which the keypad
--- (NumLock) and the Ergopti layout (Shift on level 3) are not; the live table
--- comes from libxkbcommon through XkbCapture.inverse_table(). This remains the
--- libxkbcommon-free model the planner's fixture tests drive plan() with.
--- @param text string Keymap dump.
--- @param group integer|nil 1-based active XKB group; group 1 when nil.
--- @return table char → { keycode, level, mods }, and the count.
function M.build(text, group)
	local built = {}
	local entries = XkbKeymap.parse(text or "", group)

	for _, entry in ipairs(entries) do
		local char = Keysym.to_char(entry.keysym)
		if char then
			local existing = built[char]
			-- Lowest level wins. Every extra level is a synthetic modifier held
			-- across the keystroke, and a modifier is the thing that stays stuck
			-- when an injection is interrupted.
			if not existing or entry.level < existing.level then
				built[char] = {
					keycode = entry.keycode,
					level   = entry.level,
					mods    = XkbKeymap.LEVEL_MODIFIERS[entry.level] or {},
				}
			end
		end
	end

	return built, TableUtil.count(built)
end




-- ===============================================
-- ===============================================
-- ======= 3/ Public API =========================
-- ===============================================
-- ===============================================

--- Re-publishes the selected inverse after the hook resets its capture state.
--- Keeps the current capture state, including the CapsLock seed, unchanged.
--- A receipt still current needs no republication: a tray layout change
--- refreshes the map and then asks this same publisher with no capture reset
--- between them, and republishing refused the fresh receipt's provenance, so
--- the legitimate change was reported as refused.
--- @param override_path string|nil The unchanged selected keymap override route.
--- @return boolean True only when the published inverse holds a current genuine receipt.
function M.publish_current_capture(override_path)
	local cohort, epoch, source, base = _cohort, _refresh_epoch, _source, _base
	if not cohort or not cohort.receipt or type(inverse_republish) ~= "function"
		or override_path ~= _selection_override then return false end
	local require_source = source ~= "override" and DisplayServer.is_x11()
	local function same_selection()
		return _cohort == cohort and _refresh_epoch == epoch and _source == source and _base == base
			and _selection_override == override_path
			and XkbCapture.inverse_table == inverse_table and XkbCapture.inverse_current == inverse_current
			and XkbCapture.inverse_republish == inverse_republish
	end
	if not same_selection() then return false end
	local live_checked, live = pcall(inverse_current, cohort.receipt)
	if not same_selection() then return false end
	if live_checked and live == true then
		Logger.debug(LOG, "Current capture inverse already published; nothing to republish.")
		return true
	end
	local ok, built, reason, receipt = pcall(inverse_republish, cohort.receipt, require_source)
	if not same_selection() then return false end
	if not ok or not built or not receipt then
		_table, _cohort = nil, nil
		Logger.error(LOG, "Current capture inverse publication refused — %s.", tostring(ok and reason or built))
		return false
	end
	local count = TableUtil.count(built)
	if count < MIN_PLAUSIBLE_ENTRIES then _table, _cohort = nil, nil; return false end
	local checked, current = pcall(inverse_current, receipt)
	if not checked or current ~= true or not same_selection() then return false end
	Logger.success(LOG, "Current capture inverse published: %d typable character(s).", count)
	if not same_selection() then return false end
	checked, current = pcall(inverse_current, receipt, true)
	if not checked or current ~= true or not same_selection() then return false end
	publish(built, receipt)
	return true
end


--- Builds the table from the running session, replacing any cached one.
--- @param override_path string|nil Optional keymap file to use instead of probing.
--- @return boolean True when a usable table is loaded.
function M.refresh(override_path)
	_selection_override = override_path
	_refresh_epoch = _refresh_epoch + 1
	local epoch = _refresh_epoch
	_table, _base, _cohort, _layout_name, _renewed_group = nil, nil, nil, nil, nil
	Logger.start(LOG, "Resolving the active keyboard layout…")

	local text, source = read_override(override_path), "override"
	if not text and type(override_path) == "string" and override_path ~= "" then return false end
	if not text then text, source = dump_keymap() end

	if not text then
		if _refresh_epoch == epoch then _table, _base, _cohort = nil, nil, nil end
		if not _reported_absent then
			_reported_absent = true
			Logger.error(LOG,
				"No keymap available (%s session) — keys cannot be captured or typed. "
					.. "Install libxkbcommon-tools (xkbcli) or check the compositor's keymap.",
				DisplayServer.kind())
		end
		return false
	end

	-- Capture and injection consume the SAME server dump. Loading capture first
	-- is intentional: libxkbcommon validates the complete keymap and publishes a
	-- fresh state atomically, while the inverse table below is only an injection
	-- optimisation. If that partial parser cannot cover a valid keymap, capture
	-- must still mirror what the desktop types and injection can safely fall back
	-- to the clipboard.
	local capture_ok, capture_err = XkbCapture.load(text)
	if _refresh_epoch ~= epoch then return false end
	if not capture_ok then
		if _refresh_epoch == epoch then _table, _base, _cohort = nil, nil, nil end
		Logger.error(LOG, "Active keymap cannot initialise XKB capture via %s — %s.",
			tostring(source), tostring(capture_err))
		return false
	end

	-- The dumped keymap's fresh state sits in group 1; KWin may have another
	-- layout active, and capture and injection must both read that one.
	local desktop_group, group_problem = desktop_active_group(source)
	if group_problem then
		Logger.warn(LOG, "The active layout is unknown (%s); the keymap's first layout is used.", group_problem)
	elseif desktop_group ~= nil then
		local selected, select_err = XkbCapture.select_group(desktop_group)
		if _refresh_epoch ~= epoch then return false end
		if not selected then
			_table, _base, _cohort = nil, nil, nil
			Logger.error(LOG, "The desktop's active layout %d cannot be followed via %s — %s.",
				desktop_group + 1, tostring(source), tostring(select_err))
			return false
		end
	end

	-- Asked of libxkbcommon on the keymap capture just validated, not parsed
	-- from the text: the parser assumed standard four-level types, which the
	-- keypad (NumLock) and the Ergopti layout (Shift on level 3) are not.
	if XkbCapture.inverse_table ~= inverse_table or XkbCapture.inverse_current ~= inverse_current then return false end
	-- Explicit files remain the user's logical override. Automatic X11 source
	-- selection must retain the acknowledgement already owned by the native probe.
	local require_source = source ~= "override" and DisplayServer.is_x11()
	local built, inverse_err, receipt = inverse_table(require_source)
	if _refresh_epoch ~= epoch then return false end
	if not built or not receipt then
		if _refresh_epoch == epoch then _table, _cohort = nil, nil end
		Logger.error(LOG, "Cannot enumerate the keymap via %s — %s.", tostring(source), tostring(inverse_err))
		return false
	end
	local count = TableUtil.count(built)
	if count < MIN_PLAUSIBLE_ENTRIES then
		-- A keymap that parsed to almost nothing is a parse failure wearing the
		-- shape of a success, and the consequence is silent: every expansion
		-- quietly reroutes to the clipboard and nobody knows why.
		if _refresh_epoch == epoch then _table, _base, _cohort = nil, nil, nil end
		Logger.error(LOG, "Keymap parsed to %d character(s) via %s — refusing it as a parse failure.",
			count, tostring(source))
		return false
	end

	-- The labels follow the group the native table was taken in: with several
	-- layouts active, group 1's symbols would name another layout's keys.
	local group, group_err = XkbCapture.inverse_receipt_group(receipt)
	if not group then
		if _refresh_epoch == epoch then _table, _base, _cohort = nil, nil, nil end
		Logger.error(LOG, "Cannot read the active XKB group via %s — %s.", tostring(source), tostring(group_err))
		return false
	end
	local base, names = labels_in(text, group)
	local check = inverse_current
	local ok, current = pcall(check, receipt)
	if _refresh_epoch ~= epoch or XkbCapture.inverse_current ~= check or not ok or current ~= true then return false end
	publish(built, receipt)
	_source = source
	publish_labels(text, group, base, names)
	_reported_absent = false
	Logger.success(LOG, "Layout resolved: \"%s\" (group %d of %d), %d typable character(s) via %s.",
		_layout_name or "unnamed", group, math.max(TableUtil.count(names), group), count, tostring(source))
	return true
end

--- Resolves the layout again unless the published one is provably current.
--- Current means bound to the desktop's XKB source (X11's native probe), whose
--- keymap and group notifications revoke it, and still live by that check. Any
--- other source (a Wayland dump, an override file) cannot prove it and is
--- dumped again, as refresh() always did.
--- @param override_path string|nil The same override refresh() takes.
--- @return boolean True when a usable table is loaded.
function M.refresh_unless_current(override_path)
	local cohort = override_path == nil and _source ~= "override" and current_cohort() or nil
	if cohort and cohort.receipt and XkbCapture.inverse_receipt_watched(cohort.receipt) then
		Logger.debug(LOG, "Layout still current on the desktop source; not dumped again.")
		return true
	end
	return M.refresh(override_path)
end

--- The name the loaded keymap gives its active group, or nil when none is
--- loaded or the dump names no group (diagnostics only).
--- @return string|nil
function M.layout_name()
	if not current_cohort() then return nil end
	follow_renewed_group()
	return _layout_name
end

--- What produced the loaded keymap, or nil when none is loaded.
--- @return string|nil
function M.source()
	return current_cohort() and _source or nil
end

--- The key a shortcut on `char` (Ctrl+V, Super+1, Alt+.) must press in the
--- live layout.
---
--- Applications match Ctrl+V by the SYMBOL the key produces, so the physical key
--- depends on the layout: the same on QWERTY and AZERTY for c, v and t, but not
--- for w (Ctrl+KEY_W is Ctrl+Z, undo, on AZERTY), and different for nearly every
--- letter on Ergopti, where KEY_V types a comma.
---
--- A mark the layout types only on a higher level is pressed on that key and
--- level: "." is Shift+KEY_COMMA on AZERTY, where KEY_DOT types ":" and
--- Ctrl+KEY_DOT reached every application as Ctrl+colon. Two cases keep
--- `us_code` instead: a character the layout cannot type at all (a Cyrillic
--- layout), which is exactly the key GTK and Qt fall back to, and a letter or
--- a digit on a level of its own US key (a digit on AZERTY), which toolkits
--- read as the plain shortcut while Shift would make it another one (Ctrl+V
--- against Ctrl+Shift+V).
--- @param char string A single ASCII letter, digit or punctuation mark.
--- @param us_code integer The character's evdev code on a US layout.
--- @return integer keycode
--- @return table level_mods The evdev codes to hold with it for its level, often none.
function M.shortcut_keycode(char, us_code)
	local cohort = current_cohort()
	local hit = cohort and cohort.built[char]
	if not hit then return us_code, {} end
	if #hit.mods == 0 then return hit.keycode, {} end
	if char:match("^%w$") then return us_code, {} end
	local level_mods = {}
	for _, name in ipairs(hit.mods) do
		level_mods[#level_mods + 1] = assert(EvdevCodes.LEVEL_MODIFIER_CODE[name],
			"no key for the level modifier " .. tostring(name))
	end
	return hit.keycode, level_mods
end

--- True when a layout table is loaded.
--- @return boolean
function M.is_ready()
	return current_cohort() ~= nil or typing_cohort() ~= nil
end

--- Resolves one character to the keystroke that produces it.
--- @param char string A single UTF-8 character.
--- @return table|nil { keycode = integer, level = integer, mods = table }.
function M.resolve(char)
	if type(char) ~= "string" or char == "" then return nil end
	local cohort = typing_cohort()
	local hit = cohort and cohort.built[char]
	return hit and copy_step(hit) or nil
end

--- Resolves a whole string, stopping at the first character the layout cannot
--- type.
---
--- All-or-nothing on purpose: a partial keystroke plan would type the first half
--- of a replacement and drop the rest, which is worse than not typing it at all
--- because the trigger has already been erased. The caller routes an
--- unresolvable string through the clipboard instead.
--- @param text string
--- @return table|nil Array of { keycode, mods } in order, or nil.
--- @return string|nil The untypable character; nil when the input is malformed.
--- @return table|nil Opaque receipt retaining the exact cohort and plan.
function M.plan(text)
	if type(text) ~= "string" then return nil, nil end
	-- A pattern walk can skip malformed bytes and falsely approve a partial plan.
	if not Utf8.len(text) then return nil, nil end
	local cohort = typing_cohort()
	if not cohort then return nil, text:sub(1, 1) end

	local plan = {}
	for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		local hit = cohort.built[char]
		if not hit then return nil, char end
		plan[#plan + 1] = copy_step(hit)
	end
	local receipt = {}
	local retained = {}
	for index, step in ipairs(plan) do retained[index] = copy_step(step) end
	_plan_receipts[receipt] = { cohort = cohort, steps = retained }
	return plan, nil, receipt
end

--- Checks the exact source owner of a previously admitted plan.
--- @param receipt table Opaque receipt returned by plan().
--- @param cached boolean|nil True for the final observation-only RAM seal.
--- @return boolean
function M.plan_current(receipt, cached)
	local owned = _plan_receipts[receipt]
	return owned ~= nil and current_cohort(cached) == owned.cohort
end

--- Returns a fresh copy of the retained plan, never caller-modified data.
--- @param receipt table Opaque receipt returned by plan().
--- @return table|nil
function M.plan_view(receipt)
	local owned = _plan_receipts[receipt]
	if not owned or current_cohort() ~= owned.cohort then return nil end
	local plan = {}
	for index, step in ipairs(owned.steps) do plan[index] = copy_step(step) end
	return plan
end

--- The level-1 keysym of every key, by evdev keycode: what a plain press types.
---
--- The reverse of build()'s question, asked by labels rather than by injection:
--- the menu names a physical key by what it types under the loaded keymap.
--- @param text string Keymap dump.
--- @param group integer|nil 1-based active XKB group; group 1 when nil.
--- @return table evdev keycode → keysym name.
function M.build_base(text, group)
	local base = {}
	for _, entry in ipairs(XkbKeymap.parse(text or "", group)) do
		if entry.level == 1 then base[entry.keycode] = entry.keysym end
	end
	return base
end

--- What a plain press of a key types under the loaded keymap.
--- @param keycode integer evdev keycode.
--- @return table|nil { text = string, dead = boolean }; nil when no keymap is
---   loaded or the key types nothing printable.
function M.base_symbol(keycode)
	follow_renewed_group()
	if not _base then return nil end
	local keysym = _base[keycode]
	if type(keysym) ~= "string" then return nil end
	local dead = DEAD_SYMBOLS[keysym]
	if dead then return { text = dead, dead = true } end
	local char = Keysym.to_char(keysym)
	if type(char) ~= "string" or char == "" or char:match("^%s+$") then return nil end
	return { text = char, dead = false }
end

--- Test seam: loads both tables from a keymap dump, or clears them with nil.
--- @param text string|nil
function M._load_keymap_for_test(text)
	_refresh_epoch = _refresh_epoch + 1
	_renewed_group = nil
	if text == nil then
		_table, _base, _cohort = nil, nil, nil
	else
		publish(M.build(text), nil)
		_base = M.build_base(text)
	end
	_reported_absent = false
end

--- Test seam: installs a table directly, bypassing the probe.
--- @param built table|nil
function M._set_table_for_test(built)
	_refresh_epoch = _refresh_epoch + 1
	if built then publish(built, nil) else _table, _cohort = nil, nil end
	_reported_absent = false
end

return M
