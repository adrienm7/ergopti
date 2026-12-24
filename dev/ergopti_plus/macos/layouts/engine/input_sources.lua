--- layouts/engine/input_sources.lua

--- ==============================================================================
--- MODULE: Keyboard Input Sources
--- DESCRIPTION:
--- Enumerates and switches the macOS keyboard input sources (the live HIToolbox
--- list), maps the layouts an installed bundle declares to their TIS identifiers,
--- adds or removes any installed .keylayout in the enabled list, and selects a
--- source via the isolated native launcher. Extracted from layouts/ui/menu/keyboard_layout.lua
--- (audit F4) — the ~660-line input-source layer that the submenu builder drives.
---
--- FEATURES & RATIONALE:
--- 1. Subprocess-free menu opens: the expensive HIToolbox probe is memoised in
---    _active_layouts_cache and refreshed asynchronously off the click path.
--- 2. Legacy-id migration: upgrades pre-namespace Ergopti ids to the current TIS
---    namespace so older installs keep working.
--- 3. Isolated mutations: TIS calls run in their own subprocess so a hang cannot
---    stall the Hammerspoon run loop.
---
--- Owns the active-layout probe cache; depends on layout_install for on-disk
--- bundle detection (highest_installed / bundle_variants) and the install dirs.
--- ==============================================================================

local hs      = hs
local Logger  = require("core.logger.engine.logger")
local NativePath = require("core.fs.engine.native_path")
local Timings = require("core.timing.engine.timings")
local install = require("layouts.engine.registry.install")
local ShellRunner = require("core.process.adapters.shell_runner")
local TimerScheduler = require("core.events.timer_scheduler")
local OpenStepPlist = require("core.fs.engine.openstep_plist")
local PythonInterpreter = require("ai.adapters.python_interpreter")
local InputSourceSelector = require("layouts.adapters.input_source_selector")
local LOG     = "menu.keyboard_layout"

-- Install-layer helpers used by the enumeration / selection logic below.
local highest_installed  = install.highest_installed
local version_gt         = install.version_gt
local USER_LAYOUTS_DIR   = install.USER_LAYOUTS_DIR
local SYSTEM_LAYOUTS_DIR = install.SYSTEM_LAYOUTS_DIR

-- Throttle window for the async active-layout refresh (seconds). Bounds probe
-- spawns even if the user reopens the menu rapidly.
local ACTIVE_LAYOUTS_REFRESH_THROTTLE_SEC = 5

-- A wedged cfprefsd, SystemUIServer, or TIS bridge must never park the single
-- Hammerspoon runloop. Every mutating child is owned through this deadline.
local INPUT_SOURCE_OPERATION_TIMEOUT_SEC =
	Timings.sec("ui", "input_source_operation_timeout_ms")

-- Records from the (expensive) HIToolbox active-layout probe. nil until first
-- computed; refreshed asynchronously so menu opens never pay a subprocess.
local _active_layouts_cache = nil
-- Awake seconds of the last refresh attempt; nil admits the initial sample, including zero.
local _active_layouts_last_refresh = nil
-- Exact active read-only probe owner. ShellRunner retains every native task
-- through settlement; this owner additionally fences cache publication and the
-- watchdog so a late terminal cannot overwrite a successor.
local _active_probe_owner = nil
-- A successful enabled-list edit retires every earlier read's cache authority.
local _active_layouts_generation = 0

-- Input-source mutations are serialized. A timed-out child remains the exact
-- owner until its native completion callback settles, so a successor cannot
-- overlap a still-running defaults/TIS transaction.
local _mutation_owner = nil


--- Invokes one optional mutation callback with visible traceback handling.
--- @param label string Callback label.
--- @param on_done function|nil Completion callback.
--- @param ... any Callback arguments.
local function invoke_mutation_done(label, on_done, ...)
	if type(on_done) ~= "function" then return end
	Logger.callback(LOG, label, on_done, ...)
end


--- Rejects a mutation before any in-process or native side effect when an exact
--- prior owner is still settling.
--- @param label string Operation label.
--- @param on_done function|nil Completion callback.
--- @return boolean busy True when the caller must return without mutating.
local function reject_if_mutation_busy(label, on_done)
	if _mutation_owner == nil then return false end
	Logger.warn(LOG, "%s refused: another input-source mutation is still settling.", label)
	invoke_mutation_done(label .. ".busy", on_done, false, nil, "busy", nil)
	return true
end


--- Releases the serialized mutation slot after both native owners settle.
--- @param owner table Exact mutation owner.
local function release_mutation_if_settled(owner)
	if _mutation_owner == owner
		and owner.task_settled == true
		and owner.deadline_settled == true then
		_mutation_owner = nil
	end
end


--- Runs one argv subprocess behind an owned hard deadline.
--- @param label string Operation label for logs and callback diagnostics.
--- @param executable string Absolute executable path.
--- @param args table Argument vector.
--- @param on_done function|nil fn(ok, stdout, reason, stderr).
--- @param environment table|nil Exact child environment overrides.
--- @return boolean accepted True only when the subprocess start commits.
local function run_bounded_process(label, executable, args, on_done, environment)
	if reject_if_mutation_busy(label, on_done) then return false end

	local owner = {
		label = label,
		terminal_sent = false,
		task_settled = false,
		deadline_settled = false,
		pending_terminal = nil,
	}
	_mutation_owner = owner

	local function publish_terminal(ok, stdout, reason, stderr)
		if owner.terminal_sent == true then return false end
		owner.terminal_sent = true
		invoke_mutation_done(label .. ".done", on_done, ok, stdout, reason, stderr)
		return true
	end

	local function publish_pending_terminal()
		local pending = owner.pending_terminal
		if pending == nil
			or owner.task_settled ~= true
			or owner.deadline_settled ~= true then
			return false
		end
		owner.pending_terminal = nil
		-- Both native owners have settled: free the slot first, so a terminal
		-- callback that starts the next mutation (a rollback) is admitted.
		release_mutation_if_settled(owner)
		return publish_terminal(pending.ok, pending.stdout, pending.reason, pending.stderr)
	end

	local handle = ShellRunner.spawn(executable, args, function(exit_code, stdout, stderr)
		if owner.terminal_sent == true then return end
		local process_reason = nil
		if exit_code ~= 0 then process_reason = "process_failed" end
		owner.pending_terminal = {
			ok = exit_code == 0,
			stdout = stdout,
			reason = process_reason,
			stderr = stderr,
		}
		local deadline_settled = TimerScheduler.cancel(owner.deadline)
		if deadline_settled == true then owner.deadline_settled = true end
		publish_pending_terminal()
		release_mutation_if_settled(owner)
	end, nil, environment)
	owner.handle = handle

	local observed_task = handle.onSettled(function()
		owner.task_settled = true
		publish_pending_terminal()
		release_mutation_if_settled(owner)
	end)
	if observed_task ~= true then
		Logger.error(LOG, "%s could not observe subprocess settlement.", label)
	end
	if handle.isSettled() then
		owner.task_settled = true
		owner.deadline_settled = true
		publish_terminal(false, nil, "construction_failed", nil)
		release_mutation_if_settled(owner)
		return false
	end

	local deadline, deadline_committed = TimerScheduler.after(
		INPUT_SOURCE_OPERATION_TIMEOUT_SEC,
		function()
			if owner.terminal_sent == true then
				release_mutation_if_settled(owner)
				return
			end
			Logger.error(LOG, "%s timed out after %.1f seconds; terminating the exact child.",
				label, INPUT_SOURCE_OPERATION_TIMEOUT_SEC)
			-- Fence the business terminal before terminate(): a hostile native
			-- implementation may synchronously deliver completion from terminate().
			publish_terminal(false, nil, "timeout", nil)
			local terminated, state = handle.terminate()
			if terminated ~= true then
				Logger.error(LOG, "%s termination was refused; exact ownership is retained.", label)
			elseif state == "settled" then
				owner.task_settled = true
			end
			release_mutation_if_settled(owner)
		end)
	owner.deadline = deadline
	local observed_deadline = TimerScheduler.onSettled(deadline, function()
		owner.deadline_settled = true
		publish_pending_terminal()
		release_mutation_if_settled(owner)
	end)
	if observed_deadline ~= true then
		Logger.error(LOG, "%s could not observe deadline settlement.", label)
	end
	if deadline_committed ~= true then
		Logger.error(LOG, "%s refused: the subprocess deadline did not commit.", label)
		publish_terminal(false, nil, "deadline_unavailable", nil)
		local terminated, state = handle.terminate()
		if terminated == true and state == "settled" then owner.task_settled = true end
		release_mutation_if_settled(owner)
		return false
	end

	local started = handle.start()
	if started ~= true then
		Logger.error(LOG, "%s subprocess start did not commit.", label)
		local deadline_settled = TimerScheduler.cancel(deadline)
		if deadline_settled == true then owner.deadline_settled = true end
		publish_terminal(false, nil, "start_failed", nil)
		if handle.isSettled() then owner.task_settled = true end
		release_mutation_if_settled(owner)
		return false
	end
	return true
end

--- Clears the active-layout cache and resets the throttle so the next menu open
--- recomputes immediately. Called after the enabled input-source set changes.
local function invalidate_active_layouts_cache()
	_active_layouts_generation = _active_layouts_generation + 1
	_active_layouts_cache        = nil
	_active_layouts_last_refresh = nil
end

--- Test seam: overwrite the active-layout cache directly (latency tests prime it
--- without spawning the probe). Mirrors the former inline M._set_active_layouts_cache.
local function set_active_layouts_cache(records)
	_active_layouts_cache = records
end




-- ============================================
-- ============================================
-- ======= 1/ Input Source Enumeration ========
-- ============================================
-- ============================================

--- Extracts the Ergopti version embedded in an input-source identifier.
--- Supports both legacy ("com.apple.keyboardlayout.ergopti.v2_2_0") and
--- current macOS-standard ("com.apple.keylayout.ergopti.v2.2.1") forms.
--- @param name string Raw or cleaned layout name.
--- @return table|nil Numeric version components or nil if not an Ergopti id.
local function extract_ergopti_version(name)
	if type(name) ~= "string" then return nil end
	local lower = name:lower()
	if not lower:find("ergopti", 1, true) then return nil end
	-- Match v<major>(_|.)<minor>(_|.)<patch> after the ergopti keyword
	local maj, min, pat = lower:match("ergopti[._]v(%d+)[._%-](%d+)[._%-](%d+)")
	if maj then return { tonumber(maj), tonumber(min), tonumber(pat) } end
	-- Match shorter forms like ergopti_v2.2 or ergopti.v2
	local m1, m2 = lower:match("ergopti[._]v(%d+)[._%-](%d+)")
	if m1 then return { tonumber(m1), tonumber(m2), 0 } end
	local m = lower:match("ergopti[._]v(%d+)")
	if m then return { tonumber(m), 0, 0 } end
	-- An Ergopti layout with no version suffix is treated as version 0
	return { 0, 0, 0 }
end

--- Renders an Ergopti input-source identifier as a human-friendly display
--- name (e.g. "Ergopti+ v2.2.0 ANSI"). macOS normally provides this string
--- via the bundle's InfoPlist.strings file, but bundles generated before the
--- v2.2.2 fix used the keylayout filename as the localisation key instead of
--- the TISInputSourceID, so hs.keycodes fell back to the raw ID. This helper
--- recovers the pretty form purely from the ID structure.
--- @param id string Raw or already-prefix-stripped Ergopti identifier.
--- @return string|nil Friendly display name, or nil if the id is not Ergopti.
local function format_ergopti_display(id)
	if type(id) ~= "string" then return nil end
	local lower = id:lower()
	if not lower:find("ergopti", 1, true) then return nil end
	-- Variant detection — order matters: ++ before +, and symbol forms before word forms.
	-- "plus_plus" / "plus.plus" cover bundle IDs; "++" / "+" cover localised names
	-- returned by hs.keycodes (e.g. "Ergopti+" when TIS osascript is unavailable).
	local variant
	if lower:find("plus_plus") or lower:find("plus%.plus") or id:find("%+%+") then
		variant = "++"
	elseif lower:find("plus") or id:find("%+") then
		variant = "+"
	else
		variant = ""
	end
	local is_ansi = lower:find("ansi") ~= nil
	local v = extract_ergopti_version(id)
	local version_part = ""
	if v and (v[1] ~= 0 or v[2] ~= 0 or v[3] ~= 0) then
		version_part = string.format(" v%d.%d.%d", v[1] or 0, v[2] or 0, v[3] or 0)
	end
	local ansi_part = is_ansi and " ANSI" or ""
	return "Ergopti" .. variant .. ansi_part .. version_part
end

--- Enumerates enabled keyboard-layout input sources through the isolated
--- defaults reader. Returns a list of records:
---
---     { id = "com.apple.keylayout.ergopti.plus",
---       name = "Ergopti+",
---       selected = false }
---
--- The result is filtered to ``kTISTypeKeyboardLayout`` so non-keyboard
--- entries that always sit in ``AppleEnabledInputSources`` (PressAndHold,
--- CharacterPalette, IMEs) are dropped at the source rather than after the
--- fact. A unique name match carries ``selected = true``; an ambiguous name
--- cannot identify the active source and therefore selects no row.
---
--- A defensive Lua-side filter also drops ids that look like input methods
--- or services in case the TIS type predicate is partially honoured by
--- older macOS versions.
---
--- Returns an empty list when osascript or TIS fails (logged), so callers
--- can fall back to a "no layout" placeholder without having to handle
--- nil. Pure-Lua test runs without the native task adapter hit this branch silently.
--- @return table List of input-source records (possibly empty).
--- Reads AppleEnabledInputSources from HIToolbox and returns a list of records
--- {id, name, selected} for every enabled keyboard layout. HIToolbox is the
--- macOS source of truth, read through cfprefsd: changes in System Settings are
--- reflected immediately, without the TIS cache lag from osascript/hs.keycodes
--- and without the stale entries a direct read of the plist file can return.
-- The probe is the system's own `defaults`, which prints the one key as an
-- old-style property list that infra.openstep_plist decodes; reading the key
-- alone avoids the duplicate entries a regex over the whole domain once gave.
-- It never runs Python: this probe runs at every boot, and /usr/bin/python3
-- runs the active developer folder's python3, x86_64 only on a Mac migrated
-- from Intel, where macOS then announced an Intel app (hardening-h-no-rosetta).
local ACTIVE_LAYOUTS_EXECUTABLE = "/usr/bin/defaults"
local ACTIVE_LAYOUTS_ARGS = { "read", "com.apple.HIToolbox", "AppleEnabledInputSources" }

--- Returns whether a record is the currently-selected layout, comparing the raw
--- KeyboardLayout Name and the localised display against the current layout name.
--- hs.keycodes.currentLayout() may return the localised display name, the raw
--- KeyboardLayout Name, or a version-stripped variant — all three are accepted.
--- @param kl_name string Raw KeyboardLayout Name (record id).
--- @param display string Localised display name.
--- @param current_name string|nil hs.keycodes.currentLayout() value.
--- @return boolean
local function is_record_selected(kl_name, display, current_name)
	if not current_name then return false end
	if kl_name == current_name or display == current_name then return true end
	local display_no_space = display:gsub("%s+", ""):lower()
	local current_lower    = current_name:lower():gsub("%s+", "")
	return display_no_space == current_lower
end

--- A localized current name can match several distinct source identities.
--- Refuse to choose when that happens: the name alone cannot prove which is live.
--- @param records table Input-source records.
--- @param current_name string|nil Current layout name.
local function select_unique_record(records, current_name)
	local match = nil
	local ambiguous = false
	for _, record in ipairs(records) do
		record.selected = false
		if is_record_selected(record.id or "", record.name or "", current_name) then
			if match then ambiguous = true else match = record end
		end
	end
	if match and not ambiguous then match.selected = true end
end

--- Parses the enabled input sources the HIToolbox probe printed into menu
--- records: every entry whose kind is a keyboard layout (or unset) and that
--- names its layout. Pure (no I/O), so it is unit-testable and never runs a
--- subprocess. `selected` is computed live against current_name.
--- @param raw_out string|nil Probe stdout (`defaults read` of the array).
--- @param current_name string|nil hs.keycodes.currentLayout() value.
--- @return table|nil records, or nil when raw_out is not a well-formed array of entries.
local function parse_active_layouts(raw_out, current_name)
	if type(raw_out) ~= "string" then return nil end
	local sources = OpenStepPlist.decode(raw_out)
	if not OpenStepPlist.is_array(sources) then return nil end
	local names = {}
	for _, source in ipairs(sources) do
		if type(source) ~= "table" or OpenStepPlist.is_array(source) then return nil end
		local kind = source.InputSourceKind or ""
		local name = source["KeyboardLayout Name"] or ""
		if type(kind) ~= "string" or type(name) ~= "string" then return nil end
		if name ~= "" and (kind == "Keyboard Layout" or kind == "") then names[#names + 1] = name end
	end
	local out = {}
	for _, kl_name in ipairs(names) do
		-- For Ergopti entries the localised name is produced by format_ergopti_display
		-- (e.g. "Ergopti+" for "Ergopti_v2_2_2_plus"). Other layouts: strip the
		-- underscores and any version suffix. This localised name is what
		-- hs.keycodes.setLayout() and currentLayout() understand.
		local ergopti_display = format_ergopti_display(kl_name)
		local display = ergopti_display or kl_name:gsub("_", " "):gsub("%s+v%d.*$", "")
		out[#out + 1] = { id = kl_name, name = display, selected = false }
	end
	select_unique_record(out, current_name)
	return out
end

--- Fast, in-process active-layout list via hs.keycodes (no subprocess). Used as
--- the cold-cache fallback so the FIRST menu open stays instant; the accurate
--- HIToolbox list replaces it asynchronously. May briefly show TIS-cache-lagged
--- or duplicate entries — corrected on the next open.
--- @param current_name string|nil hs.keycodes.currentLayout() value.
--- @return table records (possibly empty).
local function compute_active_layouts_fast(current_name)
	local out = {}
	if hs.keycodes and type(hs.keycodes.layouts) == "function" then
		local layouts = hs.keycodes.layouts() or {}
		for _, name in ipairs(layouts) do
			local display = format_ergopti_display(name) or name
			out[#out + 1] = { id = name, name = display, selected = false }
		end
	end
	select_unique_record(out, current_name)
	return out
end

--- Delivers every completion waiter owned by one probe exactly once.
--- @param owner table Probe owner.
local function deliver_probe_waiters(owner)
	local waiters = owner.waiters or {}
	owner.waiters = {}
	for _, waiter in ipairs(waiters) do
		Logger.pcall(LOG, waiter)
	end
end


--- Retires one logical probe without discarding its native task capability.
--- ShellRunner keeps a timed-out task pinned until the real completion callback;
--- the generation identity here only controls cache and successor publication.
--- @param owner table Probe owner.
local function retire_active_probe(owner)
	if owner.retired == true then return false end
	owner.retired = true
	if _active_probe_owner == owner then
		_active_probe_owner = nil
	end
	deliver_probe_waiters(owner)
	return true
end


--- Publishes a terminal only after every capability required by that outcome
--- has settled. Timeout may release the read-only slot after SIGTERM acceptance;
--- ordinary completion waits for both task and watchdog settlement.
--- @param owner table Probe owner.
local function finalize_active_probe(owner)
	if owner.retired == true then return false end
	if owner.timed_out == true then
		if owner.deadline_settled == true
			and (owner.termination_accepted == true or owner.task_settled == true) then
			return retire_active_probe(owner)
		end
		return false
	end
	if owner.failure_reason ~= nil then
		if owner.deadline_settled == true and owner.task_settled == true then
			return retire_active_probe(owner)
		end
		return false
	end
	if owner.completion_received ~= true
		or owner.deadline_settled ~= true
		or owner.task_settled ~= true then
		return false
	end
	if _active_probe_owner == owner and owner.cache_generation == _active_layouts_generation then
		local records = parse_active_layouts(owner.raw_output, owner.current_name)
		if records then
			_active_layouts_cache = records
			Logger.debug(LOG, "Active layouts refreshed asynchronously: %d.", #records)
		else
			Logger.warn(LOG,
				"Async active-layout probe returned unparseable output — keeping previous cache.")
		end
	end
	return retire_active_probe(owner)
end


--- Retries termination of a timed-out exact probe.
--- @param owner table Probe owner.
--- @return boolean accepted
local function retry_active_probe_termination(owner)
	if owner.retired == true or owner.timed_out ~= true then return false end
	local accepted, state = owner.handle.terminate()
	if accepted ~= true then
		Logger.error(LOG,
			"Active keyboard-layout probe termination was refused; exact ownership is retained.")
		return false
	end
	owner.termination_accepted = true
	if state == "settled" then owner.task_settled = true end
	finalize_active_probe(owner)
	return true
end


--- Refreshes _active_layouts_cache asynchronously through one deadline-owned
--- `defaults` process. Concurrent callers join the same owner. A timed-out task
--- remains pinned by ShellRunner but loses cache authority before a successor is
--- admitted, so a late native callback cannot clear or overwrite that successor.
--- @param on_done function|nil Callback invoked after this logical probe settles.
--- @return boolean accepted True only when a new probe start commits.
local function refresh_active_layouts_async(on_done)
	if _active_probe_owner ~= nil then
		if type(on_done) == "function" then
			_active_probe_owner.waiters[#_active_probe_owner.waiters + 1] = on_done
		end
		if _active_probe_owner.timed_out == true
			and _active_probe_owner.termination_accepted ~= true then
			retry_active_probe_termination(_active_probe_owner)
		end
		return false
	end

	local owner = {
		cache_generation = _active_layouts_generation,
		waiters = {},
		current_name = (hs.keycodes and type(hs.keycodes.currentLayout) == "function")
			and hs.keycodes.currentLayout() or nil,
		deadline_settled = false,
		task_settled = false,
		completion_received = false,
		termination_accepted = false,
		timed_out = false,
		retired = false,
	}
	if type(on_done) == "function" then owner.waiters[1] = on_done end
	_active_probe_owner = owner

	local handle = ShellRunner.spawn(ACTIVE_LAYOUTS_EXECUTABLE, ACTIVE_LAYOUTS_ARGS,
		function(exit_code, stdout, _stderr)
			if owner.retired == true or owner.timed_out == true then return end
			owner.completion_received = true
			owner.raw_output = exit_code == 0 and stdout or nil
			if TimerScheduler.cancel(owner.deadline) == true then
				owner.deadline_settled = true
			end
			finalize_active_probe(owner)
		end)
	owner.handle = handle
	local observed_task = handle.onSettled(function()
		owner.task_settled = true
		finalize_active_probe(owner)
	end)
	if observed_task ~= true then
		Logger.error(LOG, "Active keyboard-layout probe settlement could not be observed.")
	end
	if handle.isSettled() then
		owner.task_settled = true
		owner.deadline_settled = true
		owner.failure_reason = "construction_failed"
		finalize_active_probe(owner)
		return false
	end

	local deadline, deadline_committed = TimerScheduler.after(
		INPUT_SOURCE_OPERATION_TIMEOUT_SEC,
		function()
			if owner.retired == true or owner.completion_received == true then return end
			owner.timed_out = true
			Logger.error(LOG,
				"Active keyboard-layout probe timed out after %.1f seconds; terminating the exact child.",
				INPUT_SOURCE_OPERATION_TIMEOUT_SEC)
			retry_active_probe_termination(owner)
		end)
	owner.deadline = deadline
	local observed_deadline = TimerScheduler.onSettled(deadline, function()
		owner.deadline_settled = true
		finalize_active_probe(owner)
	end)
	if observed_deadline ~= true then
		Logger.error(LOG, "Active keyboard-layout probe deadline settlement could not be observed.")
	end
	if deadline_committed ~= true then
		owner.failure_reason = "deadline_unavailable"
		local terminated, state = handle.terminate()
		if terminated == true and state == "settled" then owner.task_settled = true end
		finalize_active_probe(owner)
		return false
	end

	if handle.start() ~= true then
		owner.failure_reason = "start_failed"
		if TimerScheduler.cancel(deadline) == true then owner.deadline_settled = true end
		if handle.isSettled() then owner.task_settled = true end
		finalize_active_probe(owner)
		return false
	end
	return true
end

--- Schedules a throttled async active-layout refresh so rapid menu opens never
--- spawn overlapping probes.
--- @param force boolean|nil When true, bypasses the throttle (startup prime).
local function maybe_refresh_active_layouts(force)
	local now = TimerScheduler.awake_time()
	if not force and _active_layouts_last_refresh ~= nil
		and (now - _active_layouts_last_refresh) < ACTIVE_LAYOUTS_REFRESH_THROTTLE_SEC then
		return
	end
	_active_layouts_last_refresh = now
	refresh_active_layouts_async(nil)
end

--- Returns the active keyboard-layout records for the menu WITHOUT blocking.
--- Serves the memoised HIToolbox result when available (recomputing the live
--- `selected` flag so a layout switch reflects instantly), otherwise an in-process
--- fast list. Either way it schedules a throttled async refresh so the cache is
--- accurate for the next open. This call used to run a python3 probe
--- SYNCHRONOUSLY here, which is what made the menubar take ~1 s to open.
--- @return table List of input-source records (possibly empty).
local function list_active_keyboard_layouts()
	local current_name = (hs.keycodes and type(hs.keycodes.currentLayout) == "function")
		and hs.keycodes.currentLayout() or nil
	if _active_layouts_cache then
		select_unique_record(_active_layouts_cache, current_name)
		maybe_refresh_active_layouts(false)
		return _active_layouts_cache
	end
	maybe_refresh_active_layouts(false)
	return compute_active_layouts_fast(current_name)
end

-- Forward-declared because set_input_source_async (below) calls it in its TIS fallback
-- path, but the definition appears later in the file. Without this the name resolves
-- to a global nil at the call site (silently) and the fallback never runs.
local build_kl_name_to_tis_id

--- Activates the given keyboard layout.
--- Strategy (in order):
---   1. hs.keycodes.setLayout(localised_name) — works for standard layouts and
---      Ergopti when the bundle localisation is intact. "French" and "Ergopti+"
---      are the forms macOS publishes; the raw KeyboardLayout Name (e.g.
---      "Ergopti_v2_2_2_plus") is NOT accepted by setLayout.
---   2. hs.keycodes.setLayout(kl_name) — fallback using the internal name in case
---      the localised form differs from what hs.keycodes expects.
---   3. TISSelectInputSource via the native launcher: installed Ergopti layouts
---      use their declared stable ID; other menu names resolve uniquely within
---      one native inventory, preserving the exact ID candidate when present.
--- @param localised_name string The display / localised name (r.name), e.g. "French".
--- @param kl_name string The raw KeyboardLayout Name (r.id), e.g. "Ergopti_v2_2_2_plus".
--- @param on_done function|nil fn(ok, output, reason).
--- @return boolean accepted True for an immediate switch or committed fallback child.
local function set_input_source_async(localised_name, kl_name, on_done)
	if reject_if_mutation_busy("Input-source selection", on_done) then return false end
	if hs.keycodes and type(hs.keycodes.setLayout) == "function" then
		-- Both attempts bind `changed` — pcall's SECOND return, i.e. setLayout's
		-- own result. setLayout returns a boolean and does NOT raise on an
		-- unknown or unswitchable layout, so reading only pcall's status made
		-- `ok` true on every call: the function returned success at the first
		-- attempt, the kl_name retry and the TIS fallback below became dead
		-- code, and a failed switch was affirmatively logged as a success.
		-- Try the localised name first — this is what hs.keycodes expects
		if type(localised_name) == "string" and localised_name ~= "" then
			local ok, changed = pcall(hs.keycodes.setLayout, localised_name)
			if ok and changed == true then
				Logger.info(LOG, "Active layout switched to '%s' (hs.keycodes, localised).", localised_name)
				invoke_mutation_done("set_input_source.localised", on_done, true, nil, nil)
				return true
			end
			Logger.debug(LOG, "hs.keycodes declined the localised name '%s' — trying the next strategy…", localised_name)
		end
		-- Try the raw KeyboardLayout Name as a secondary candidate
		if type(kl_name) == "string" and kl_name ~= "" and kl_name ~= localised_name then
			local ok, changed = pcall(hs.keycodes.setLayout, kl_name)
			if ok and changed == true then
				Logger.info(LOG, "Active layout switched to '%s' (hs.keycodes, kl_name).", kl_name)
				invoke_mutation_done("set_input_source.kl_name", on_done, true, nil, nil)
				return true
			end
			Logger.debug(LOG, "hs.keycodes declined the kl_name '%s' — falling back to TIS…", kl_name)
		end
	end
	-- A menu's raw name ("French") is not a TIS ID. Resolve names and native
	-- identities from the same Carbon inventory rather than pairing two separate
	-- hs.keycodes.layouts() snapshots, whose ordering can change between calls.
	local tis_id = kl_name or localised_name or ""
	local mapped_id = nil
	if type(kl_name) == "string" and kl_name ~= "" then
		local kl_map = build_kl_name_to_tis_id() or {}
		mapped_id = kl_map[kl_name]
		tis_id = mapped_id or kl_name
	end
	local executable, arguments, environment, resolve_reason
	if mapped_id == nil and type(localised_name) == "string" and localised_name ~= "" then
		executable, arguments, environment, resolve_reason = InputSourceSelector.command_named(localised_name, tis_id)
	else
		executable, arguments, environment, resolve_reason = InputSourceSelector.command(tis_id)
	end
	if executable == nil then
		Logger.warn(LOG, "Native input-source selection could not resolve its exact helper: %s.",
			tostring(resolve_reason))
		invoke_mutation_done("set_input_source.tis", on_done, false, nil, resolve_reason)
		return false
	end
	return run_bounded_process("Native input-source selection", executable, arguments, function(process_ok, out, reason)
		local out_text = tostring(out or ""):gsub("[\r\n]+$", "")
		-- Carbon returns an OSStatus independently of the helper's process exit.
		-- Finding the source does not prove the native selection was accepted.
		local switched = process_ok == true and out_text == "0"
		if switched then
			Logger.info(LOG, "Active layout switched to '%s' (TIS subprocess, tis_id=%s).",
				localised_name or kl_name, tis_id)
			invoke_mutation_done("set_input_source.tis", on_done, true, out_text, nil)
			return
		end
		local failure_reason = reason or "invalid_output"
		Logger.warn(LOG, "Failed to switch active layout to '%s' / '%s' (tis_id=%s, reason=%s, result=%s).",
			tostring(localised_name), tostring(kl_name), tis_id, failure_reason, out_text)
		invoke_mutation_done("set_input_source.tis", on_done, false, out_text, failure_reason)
	end, environment)
end

--- Builds a mapping from KeyboardLayout Name (internal HIToolbox name) to stable TIS ID
--- for every layout the installed bundle declares in its Info.plist (the system scope
--- first). Returns nil if no bundle is installed. The bundle itself says what it
--- installs, so no list of variants is written here.
--- Example: { ["Ergopti_v2_2_2_plus"] = "com.apple.keyboardlayout.ergopti.plus", ... }
--- @param installed table|nil { system, user } highest_installed() of both scopes, read once
---        by a caller that needs them several times (the menu build); read here when nil.
--- @return table|nil map
--- @return table|nil variants The bundle_variants() list the map was built from.
function build_kl_name_to_tis_id(installed)
	local sb_sys  = installed and installed.system or not installed and highest_installed(SYSTEM_LAYOUTS_DIR) or nil
	local sb_user = installed and installed.user or not installed and highest_installed(USER_LAYOUTS_DIR) or nil
	local sb      = sb_sys or sb_user
	local sb_dir  = sb_sys and SYSTEM_LAYOUTS_DIR or (sb_user and USER_LAYOUTS_DIR) or nil
	if not sb or not sb_dir then return nil end
	local bundle_path = NativePath.without_trailing_separators(sb_dir) .. "/" .. sb.name
	local map = {}
	local variants = install.bundle_variants(bundle_path)
	for _, variant in ipairs(variants) do
		map[variant.name] = variant.tis_id
	end
	return map, variants
end


-- Edits the user's enabled input-source list (AppleEnabledInputSources of
-- com.apple.HIToolbox) through `defaults export` / `defaults import`. macOS
-- reads that list at login: a layout written while the session runs is listed
-- by the preference at once but turned on only at the next login (macOS 26
-- field probe, TODO.md L25). Whether it is on now is read
-- separately, from the live list (is_live_enabled).
--
-- The script used to end with `launchctl kickstart -k user/<uid>/
-- com.apple.SystemUIServer`. That service is not in the user domain
-- (SystemUIServer is com.apple.SystemUIServer.agent in gui/<uid>), so launchctl
-- answered 113 after every successful write, the script exited 1 and every
-- enable was reported "process_failed" (L52). Nothing was ever restarted, so
-- removing it changes no effect; whether any re-read makes the write take
-- effect without a logout is what the probe's P9 measures.
--
-- The Carbon TIS ObjC-bridge approach (TISCreateInputSourceList +
-- TISEnableInputSource called from osascript) was tried extensively but
-- crashes silently on macOS Sequoia: NSMutableDictionary bridged to
-- CFDictionaryRef causes osascript to exit without writing any output,
-- leaving the Lua caller with status=<no-output>. The `defaults write`
-- approach is what Karabiner-Elements and other third-party tools use and
-- is known to work reliably on macOS 12–15.
--
-- argv: mode ("enable" with the .keylayout path, "disable" with the
-- KeyboardLayout Name, "disable_prefix" with the start every removed
-- KeyboardLayout Name shares), target, and the global deadline in seconds.
-- The entry format matches macOS built-in layouts (e.g. French):
--   InputSourceKind     → "Keyboard Layout"
--   KeyboardLayout ID   → integer id= from the .keylayout XML (no Bundle ID needed)
--   KeyboardLayout Name → name= from the .keylayout XML
-- Adding a Bundle ID or using a string for KeyboardLayout ID causes macOS to silently
-- ignore the entry at next login / SystemUIServer restart.
local ENABLED_LIST_SCRIPT = [[
import subprocess, sys, plistlib, re, os, signal, time

DOMAIN        = "com.apple.HIToolbox"
KEY           = "AppleEnabledInputSources"
# By its absolute path: a defaults that a user's PATH puts first must never
# read or rewrite the enabled list (field report 2026-12-20).
DEFAULTS      = "/usr/bin/defaults"
MODE          = sys.argv[1]
TARGET        = sys.argv[2]
CHILD_TIMEOUT = float(sys.argv[3])
DEADLINE      = time.monotonic() + CHILD_TIMEOUT
ACTIVE_CHILD  = None

def stop_active_child():
    global ACTIVE_CHILD
    child = ACTIVE_CHILD
    if child is None or child.poll() is not None:
        return
    try:
        os.killpg(child.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    try:
        child.wait(timeout=1)
    except Exception:
        pass

def terminate_with_parent(_signum, _frame):
    stop_active_child()
    raise SystemExit(124)

signal.signal(signal.SIGTERM, terminate_with_parent)

def run_child(args, capture_stdout=False):
    global ACTIVE_CHILD
    remaining = DEADLINE - time.monotonic()
    if remaining <= 0:
        raise subprocess.TimeoutExpired(args, CHILD_TIMEOUT)
    stdout_target = subprocess.PIPE if capture_stdout else subprocess.DEVNULL
    previous_mask = signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGTERM})
    try:
        child = subprocess.Popen(
            args, stdout=stdout_target, stderr=subprocess.DEVNULL,
            start_new_session=True)
        ACTIVE_CHILD = child
    finally:
        signal.pthread_sigmask(signal.SIG_SETMASK, previous_mask)
    try:
        stdout, _stderr = child.communicate(timeout=remaining)
    except subprocess.TimeoutExpired:
        stop_active_child()
        raise
    finally:
        ACTIVE_CHILD = None
    if child.returncode != 0:
        raise subprocess.CalledProcessError(child.returncode, args)
    return stdout

if MODE == "enable":
    # KeyboardLayout ID (integer) and Name, both from the .keylayout XML itself.
    try:
        with open(TARGET, "r", encoding="utf-8") as f:
            content = f.read(4096)
        m = re.search(r'<keyboard\b[^>]*\bid=["\']?(-?\d+)["\']?', content)
        n = re.search(r'<keyboard\b[^>]*\bname="([^"]+)"', content)
        if not m or not n:
            print("PARSE_ERR:no id= or name= in " + TARGET); sys.exit(1)
        kl_id = int(m.group(1))
        INTERNAL_NAME = n.group(1)
    except Exception as e:
        print("PARSE_ERR:" + str(e)); sys.exit(1)
elif MODE in ("disable", "disable_prefix"):
    INTERNAL_NAME = TARGET
else:
    print("ARG_ERR:unknown mode " + MODE); sys.exit(2)

try:
    raw = run_child([DEFAULTS, "export", DOMAIN, "-"], capture_stdout=True)
    prefs = plistlib.loads(raw)
except Exception as e:
    print("READ_ERR:" + str(e)); sys.exit(1)

sources = prefs.get(KEY, [])

if MODE == "enable":
    # Remove only entries that are stale for THIS layout:
    #   - any Ergopti entry that still has a Bundle ID (wrong legacy format), OR
    #   - the exact same KeyboardLayout Name we are about to add (dedup).
    # Other layouts already listed are left untouched.
    def is_stale_entry(s):
        bid  = s.get("Bundle ID", "")
        name = s.get("KeyboardLayout Name", "")
        if "ergopti" in bid.lower(): return True
        if name == INTERNAL_NAME: return True
        return False

    sources = [s for s in sources if not is_stale_entry(s)]
    sources.append({
        "InputSourceKind":     "Keyboard Layout",
        "KeyboardLayout ID":   kl_id,
        "KeyboardLayout Name": INTERNAL_NAME,
    })
elif MODE == "disable_prefix":
    kept = [s for s in sources if not s.get("KeyboardLayout Name", "").startswith(INTERNAL_NAME)]
    if len(kept) == len(sources):
        print("ABSENT"); sys.exit(0)
    sources = kept
else:
    kept = [s for s in sources if s.get("KeyboardLayout Name", "") != INTERNAL_NAME]
    if len(kept) == len(sources):
        print("ABSENT"); sys.exit(0)
    sources = kept
prefs[KEY] = sources

plist_bytes = plistlib.dumps(prefs, fmt=plistlib.FMT_XML)
import tempfile
with tempfile.NamedTemporaryFile(suffix=".plist", delete=False) as f:
    f.write(plist_bytes)
    tmp = f.name

try:
    run_child([DEFAULTS, "import", DOMAIN, tmp])
finally:
    os.unlink(tmp)

print("OK")
]]

--- Runs ENABLED_LIST_SCRIPT under the one deadline-bounded mutation owner.
--- @param mode string "enable", "disable" or "disable_prefix".
--- @param target string The .keylayout path (enable), KeyboardLayout Name (disable) or its prefix (disable_prefix).
--- @param display string Name used in log messages.
--- @param accepted table Outputs that mean success, e.g. { OK = true }.
--- @param on_done function|nil fn(ok, output, reason).
--- @return boolean accepted True only when the child start commits.
local function edit_enabled_list_async(mode, target, display, accepted, on_done)
	local label = mode == "enable" and "enable_source" or "disable_source"
	local verb = mode == "enable" and "enabled" or "disabled"
	local nested_timeout = math.max(1, INPUT_SOURCE_OPERATION_TIMEOUT_SEC - 1)
	-- Only an interpreter this Mac runs natively: none starts nothing and
	-- offers the install (hardening-h-no-rosetta).
	local python_bin, python_state = PythonInterpreter.resolve()
	if not python_bin then
		require("ai.ui.python_runtime_offer").offer(python_state)
		invoke_mutation_done(label .. ".done", on_done, false, nil, "python_unavailable")
		return false
	end
	return run_bounded_process("Edit enabled keyboard input sources", python_bin,
		{ "-c", ENABLED_LIST_SCRIPT, mode, target, tostring(nested_timeout) },
		function(process_ok, out, reason)
			local out_text = tostring(out or ""):gsub("[\r\n]+$", "")
			if process_ok == true and accepted[out_text] then
				invalidate_active_layouts_cache()
				Logger.success(LOG, "Input source '%s' %s (%s).", display, verb, out_text)
				invoke_mutation_done(label .. ".done", on_done, true, out_text, nil)
				return
			end
			local failure_reason = reason or "invalid_output"
			Logger.warn(LOG, "Input source '%s' not %s — reason=%s.", display, verb, failure_reason)
			invoke_mutation_done(label .. ".done", on_done, false, out_text, failure_reason)
		end)
end

-- Reads, and optionally registers or refreshes, one keyboard layout from a
-- FRESH process. The macOS 26 field probe (v5, P5 and P9) showed that the
-- enabled-sources preference turns a layout on at once, but a process that
-- already used TIS keeps its stale list (it answers enabled=false and select
-- -50), while a process started after the write sees enabled=true and selects
-- it. Hammerspoon's own list (hs.keycodes) is such a stale cache, so the state
-- is read here, in a child started after the write. P8 a: new content of an
-- enabled loose layout applies once the file is registered again.
--
-- argv: KeyboardLayout Name, the .keylayout path to register ("" for none),
-- and comma-separated flags: "enable" calls TISEnableInputSource on a listed
-- source that reads off, "refresh" selects another layout and back when the
-- target is selected (so a rewritten layout is reloaded), then the pause in
-- seconds after each of those selections. Prints one JSON object:
--   {"listed", "id", "enabled", "select_capable", "selected", "register", "enable", "refreshed"}
-- Carbon is called through ctypes: the AppleScript ObjC bridge crashes on these
-- calls (see ENABLED_LIST_SCRIPT), the C API does not.
local CONFIRM_SOURCE_SCRIPT = [[
import ctypes, json, math, sys, time

TARGET = sys.argv[1]
REGISTER_PATH = sys.argv[2]
FLAGS = sys.argv[3].split(",")
if len(sys.argv) != 5:
    raise ValueError("input-source confirmation requires an explicit settle delay")
SETTLE_SEC = float(sys.argv[4])
if not math.isfinite(SETTLE_SEC) or SETTLE_SEC <= 0:
    raise ValueError("input-source settle delay must be finite and positive")
REFRESH = "refresh" in FLAGS
ENABLE = "enable" in FLAGS
UTF8 = 0x08000100

cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
tis = ctypes.CDLL("/System/Library/Frameworks/Carbon.framework/Carbon")
P = ctypes.c_void_p
cf.CFArrayGetCount.argtypes = [P]
cf.CFArrayGetCount.restype = ctypes.c_long
cf.CFArrayGetValueAtIndex.argtypes = [P, ctypes.c_long]
cf.CFArrayGetValueAtIndex.restype = P
cf.CFStringGetCString.argtypes = [P, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]
cf.CFStringGetCString.restype = ctypes.c_bool
cf.CFBooleanGetValue.argtypes = [P]
cf.CFBooleanGetValue.restype = ctypes.c_bool
cf.CFRelease.argtypes = [P]
cf.CFRelease.restype = None
cf.CFURLCreateFromFileSystemRepresentation.argtypes = [P, ctypes.c_char_p, ctypes.c_long, ctypes.c_bool]
cf.CFURLCreateFromFileSystemRepresentation.restype = P
tis.TISCreateInputSourceList.argtypes = [P, ctypes.c_bool]
tis.TISCreateInputSourceList.restype = P
tis.TISGetInputSourceProperty.argtypes = [P, P]
tis.TISGetInputSourceProperty.restype = P
tis.TISSelectInputSource.argtypes = [P]
tis.TISSelectInputSource.restype = ctypes.c_int32
tis.TISRegisterInputSource.argtypes = [P]
tis.TISRegisterInputSource.restype = ctypes.c_int32
tis.TISEnableInputSource.argtypes = [P]
tis.TISEnableInputSource.restype = ctypes.c_int32

def key(name):
    return P.in_dll(tis, name).value

K_ID = key("kTISPropertyInputSourceID")
K_NAME = key("kTISPropertyLocalizedName")
K_TYPE = key("kTISPropertyInputSourceType")
K_ENABLED = key("kTISPropertyInputSourceIsEnabled")
K_SELECT_CAPABLE = key("kTISPropertyInputSourceIsSelectCapable")
K_SELECTED = key("kTISPropertyInputSourceIsSelected")

def text(ref):
    if not ref:
        return None
    buffer = ctypes.create_string_buffer(1024)
    return buffer.value.decode("utf-8") if cf.CFStringGetCString(ref, buffer, 1024, UTF8) else None

def string_property(source, name):
    return text(tis.TISGetInputSourceProperty(source, name))

def flag(source, name):
    ref = tis.TISGetInputSourceProperty(source, name)
    return bool(ref) and bool(cf.CFBooleanGetValue(ref))

def sources():
    listed = tis.TISCreateInputSourceList(None, True)
    if not listed:
        print(json.dumps({"error": "TISCreateInputSourceList returned nothing"}))
        sys.exit(1)
    return listed, [cf.CFArrayGetValueAtIndex(listed, i) for i in range(cf.CFArrayGetCount(listed))]

def is_target(source):
    source_id = string_property(source, K_ID) or ""
    return string_property(source, K_NAME) == TARGET or source_id == TARGET or source_id.endswith("." + TARGET)

register = None
if REGISTER_PATH:
    raw = REGISTER_PATH.encode("utf-8")
    url = cf.CFURLCreateFromFileSystemRepresentation(None, raw, len(raw), False)
    if not url:
        print(json.dumps({"error": "the layout path is not a URL"}))
        sys.exit(1)
    register = tis.TISRegisterInputSource(url)
    cf.CFRelease(url)

listed, everything = sources()
target = next((source for source in everything if is_target(source)), None)
enable = None
if target is not None and ENABLE and not flag(target, K_ENABLED):
    # The preference already lists it; this asks the text-input system too. The
    # answer of this process can stay stale: the caller reads again, fresh.
    enable = tis.TISEnableInputSource(target)
refreshed = None
if target is not None and REFRESH and flag(target, K_SELECTED):
    layout_type = "TISTypeKeyboardLayout"
    other = next((source for source in everything if source != target
        and string_property(source, K_TYPE) == layout_type
        and flag(source, K_ENABLED) and flag(source, K_SELECT_CAPABLE)), None)
    if other is not None:
        away = tis.TISSelectInputSource(other)
        time.sleep(SETTLE_SEC)
        back = tis.TISSelectInputSource(target)
        time.sleep(SETTLE_SEC)
        refreshed = {"away": away, "back": back}
    else:
        refreshed = {"away": None, "back": None}

state = {"listed": target is not None, "register": register, "enable": enable, "refreshed": refreshed}
if target is not None:
    state.update({
        "id": string_property(target, K_ID),
        "enabled": flag(target, K_ENABLED),
        "select_capable": flag(target, K_SELECT_CAPABLE),
        "selected": flag(target, K_SELECTED),
    })
cf.CFRelease(listed)
print(json.dumps(state))
]]

--- Reads one keyboard layout's state from a fresh process (CONFIRM_SOURCE_SCRIPT).
--- @param keyboard_name string KeyboardLayout Name (the .keylayout's name=).
--- @param options table|nil { register_path = string|nil, refresh = boolean|nil, enable = boolean|nil }.
--- @param on_done function fn(ok, state, reason): state is the decoded JSON object.
--- @return boolean accepted True only when the child start commits.
local function confirm_source_async(keyboard_name, options, on_done)
	options = options or {}
	if type(keyboard_name) ~= "string" or keyboard_name == "" then
		invoke_mutation_done("confirm_source.reject", on_done, false, nil, "invalid_name")
		return false
	end
	local python_bin, python_state = PythonInterpreter.resolve()
	if not python_bin then
		require("ai.ui.python_runtime_offer").offer(python_state)
		invoke_mutation_done("confirm_source.done", on_done, false, nil, "python_unavailable")
		return false
	end
	local register_path = type(options.register_path) == "string" and options.register_path or ""
	local flags = {}
	if options.refresh == true then flags[#flags + 1] = "refresh" end
	if options.enable == true then flags[#flags + 1] = "enable" end
	return run_bounded_process("Confirm keyboard input source", python_bin,
		{ "-c", CONFIRM_SOURCE_SCRIPT, keyboard_name, register_path, table.concat(flags, ","),
			tostring(Timings.sec("ui", "input_source_reselect_settle_ms")) },
		function(process_ok, out, reason)
			local decoded_ok, state = pcall(require("core.text.engine.json").decode, tostring(out or ""))
			if process_ok ~= true or not decoded_ok or type(state) ~= "table" or type(state.listed) ~= "boolean" then
				local failure_reason = reason or "invalid_output"
				Logger.warn(LOG, "The state of '%s' could not be read from a fresh process (reason=%s, output=%s).",
					keyboard_name, failure_reason, tostring(out))
				invoke_mutation_done("confirm_source.done", on_done, false, nil, failure_reason)
				return
			end
			Logger.info(LOG, "Input source '%s' seen by a fresh process: listed=%s enabled=%s selected=%s register=%s enable=%s.",
				keyboard_name, tostring(state.listed), tostring(state.enabled), tostring(state.selected),
				tostring(state.register), tostring(state.enable))
			invoke_mutation_done("confirm_source.done", on_done, true, state, nil)
		end)
end

-- The 12:51 field run (2026-10-28) read the composed layout 140 ms after the
-- preference write and found it off, while probe v5 read it seconds later and
-- found it on: the system needs a moment to apply the write. Fresh reads
-- are repeated with a doubling delay within one bounded window ([ui]
-- input_source_confirm_retry_base_ms and input_source_confirm_window_ms, read
-- when a confirmation starts, so loading this module reads only its deadline).

--- Registers and enables a layout from a fresh process, then reads it again from
--- new fresh processes until it is on or the window ends.
--- @param keyboard_name string KeyboardLayout Name (the .keylayout's name=).
--- @param options table|nil { register_path, refresh } for the first child, which also enables.
--- @param on_done function fn(ok, state, reason): the last state read.
--- @return boolean accepted True only when the first child start commits.
local function confirm_enabled_async(keyboard_name, options, on_done)
	options = options or {}
	local window = Timings.sec("ui", "input_source_confirm_window_ms")
	local waited, delay, reads = 0, Timings.sec("ui", "input_source_confirm_retry_base_ms"), 0
	local function settle(ok, state, reason)
		reads = reads + 1
		if not ok or state.enabled == true or state.listed ~= true or waited + delay > window then
			if ok and state.enabled ~= true then
				Logger.warn(LOG, "Input source '%s' still reads off after %d fresh read(s) over %.1f s.",
					keyboard_name, reads, waited)
			elseif ok and reads > 1 then
				Logger.info(LOG, "Input source '%s' reads on after %d fresh read(s) over %.1f s.",
					keyboard_name, reads, waited)
			end
			invoke_mutation_done("confirm_enabled.done", on_done, ok, state, reason)
			return
		end
		local wait = delay
		waited = waited + wait
		delay = delay * 2
		local _, committed = TimerScheduler.after(wait, function()
			confirm_source_async(keyboard_name, {}, settle)
		end)
		if committed ~= true then
			Logger.error(LOG, "The next fresh read of '%s' could not be scheduled.", keyboard_name)
			invoke_mutation_done("confirm_enabled.done", on_done, false, nil, "deadline_unavailable")
		end
	end
	return confirm_source_async(keyboard_name, {
		register_path = options.register_path, refresh = options.refresh, enable = true,
	}, settle)
end

-- Reads, from a FRESH process, the selected keyboard input source and the exact
-- enabled-sources preference, so a caller that changes them (the field run's
-- layout rows check) can put back exactly what it found. argv: the timeout of
-- the defaults child in seconds. Prints {"selected": id|null, "enabled": [...]|null}.
local SOURCES_STATE_SCRIPT = [[
import ctypes, json, plistlib, subprocess, sys

TIMEOUT = float(sys.argv[1])
UTF8 = 0x08000100
enabled = None
try:
    exported = subprocess.run(["/usr/bin/defaults", "export", "com.apple.HIToolbox", "-"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=TIMEOUT, check=True).stdout
    enabled = plistlib.loads(exported).get("AppleEnabledInputSources", [])
except Exception:
    enabled = None

cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
tis = ctypes.CDLL("/System/Library/Frameworks/Carbon.framework/Carbon")
P = ctypes.c_void_p
cf.CFStringGetCString.argtypes = [P, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]
cf.CFStringGetCString.restype = ctypes.c_bool
cf.CFRelease.argtypes = [P]
cf.CFRelease.restype = None
tis.TISCopyCurrentKeyboardInputSource.argtypes = []
tis.TISCopyCurrentKeyboardInputSource.restype = P
tis.TISGetInputSourceProperty.argtypes = [P, P]
tis.TISGetInputSourceProperty.restype = P
selected = None
source = tis.TISCopyCurrentKeyboardInputSource()
if source:
    ref = tis.TISGetInputSourceProperty(source, P.in_dll(tis, "kTISPropertyInputSourceID").value)
    buffer = ctypes.create_string_buffer(1024)
    if ref and cf.CFStringGetCString(ref, buffer, 1024, UTF8):
        selected = buffer.value.decode("utf-8")
    cf.CFRelease(source)
print(json.dumps({"selected": selected, "enabled": enabled}, sort_keys=True, default=str))
]]

--- Reads the selected source and the enabled-sources preference from a fresh process.
--- @param on_done function fn(ok, state, reason): state { selected, enabled, enabled_json }.
--- @return boolean accepted True only when the child start commits.
local function read_sources_state_async(on_done)
	local python_bin, python_state = PythonInterpreter.resolve()
	if not python_bin then
		require("ai.ui.python_runtime_offer").offer(python_state)
		invoke_mutation_done("sources_state.done", on_done, false, nil, "python_unavailable")
		return false
	end
	local child_timeout = math.max(1, INPUT_SOURCE_OPERATION_TIMEOUT_SEC - 1)
	return run_bounded_process("Read keyboard input sources", python_bin,
		{ "-c", SOURCES_STATE_SCRIPT, tostring(child_timeout) },
		function(process_ok, out, reason)
			local Json = require("core.text.engine.json")
			local decoded_ok, state = pcall(Json.decode, tostring(out or ""))
			if process_ok ~= true or not decoded_ok or type(state) ~= "table" then
				Logger.warn(LOG, "The input sources could not be read from a fresh process (reason=%s).",
					tostring(reason or "invalid_output"))
				invoke_mutation_done("sources_state.done", on_done, false, nil, reason or "invalid_output")
				return
			end
			-- Compared as the child encoded it (sorted keys): an exact restore is equal text.
			state.enabled_json = type(state.enabled) == "table" and Json.encode(state.enabled) or nil
			Logger.info(LOG, "Input sources seen by a fresh process: selected=%s, %s enabled.",
				tostring(state.selected), type(state.enabled) == "table" and tostring(#state.enabled) or "unreadable")
			invoke_mutation_done("sources_state.done", on_done, true, state, nil)
		end)
end

--- Adds an installed .keylayout to the user's enabled input sources. Its
--- KeyboardLayout ID and Name are read from the file, so any layout works,
--- whether it sits in a bundle or on its own in ~/Library/Keyboard Layouts.
--- Success means the preference lists it; macOS turns it on at the next login
--- unless it already is: callers read is_live_enabled for the state now.
--- @param keylayout_path string Absolute path of the installed .keylayout.
--- @param label string Human-readable label used in log messages.
--- @param on_done function|nil fn(ok, output, reason).
--- @return boolean accepted True only when the child start commits.
local function enable_keylayout_source_async(keylayout_path, label, on_done)
	if type(keylayout_path) ~= "string" or not keylayout_path:match("%.keylayout$") then
		Logger.error(LOG, "enable_keylayout_source_async: '%s' is not a .keylayout path.", tostring(keylayout_path))
		invoke_mutation_done("enable_source.reject", on_done, false, nil, "invalid_path")
		return false
	end
	local display = (type(label) == "string" and label ~= "") and label or keylayout_path
	return edit_enabled_list_async("enable", keylayout_path, display, { OK = true, ALREADY_PRESENT = true }, on_done)
end

--- Removes a keyboard layout from the user's enabled input sources. A layout
--- that is not listed is already removed.
--- @param keyboard_name string KeyboardLayout Name (the .keylayout's name=).
--- @param label string Human-readable label used in log messages.
--- @param on_done function|nil fn(ok, output, reason).
--- @return boolean accepted True only when the child start commits.
local function disable_keylayout_source_async(keyboard_name, label, on_done)
	if type(keyboard_name) ~= "string" or keyboard_name == "" then
		invoke_mutation_done("disable_source.reject", on_done, false, nil, "invalid_name")
		return false
	end
	local display = (type(label) == "string" and label ~= "") and label or keyboard_name
	return edit_enabled_list_async("disable", keyboard_name, display, { OK = true, ABSENT = true }, on_done)
end

--- Removes from the user's enabled input sources every keyboard layout whose
--- KeyboardLayout Name starts with a prefix. None listed is already removed.
--- @param prefix string Start of the KeyboardLayout Names to remove.
--- @param label string Human-readable label used in log messages.
--- @param on_done function|nil fn(ok, output, reason).
--- @return boolean accepted True only when the child start commits.
local function disable_keylayout_prefix_async(prefix, label, on_done)
	if type(prefix) ~= "string" or prefix == "" then
		invoke_mutation_done("disable_source.reject", on_done, false, nil, "invalid_prefix")
		return false
	end
	return edit_enabled_list_async("disable_prefix", prefix, label, { OK = true, ABSENT = true }, on_done)
end

--- Whether the text-input system has a keyboard layout turned on right now, by
--- its KeyboardLayout Name: a loose layout is listed under that name and as
--- org.unknown.keylayout.<name>, an Ergopti bundle layout under its display.
--- @param keyboard_name string KeyboardLayout Name (the .keylayout's name=).
--- @param layouts table|nil Override of the live list, for tests.
--- @return boolean|nil live
--- @return string|nil error Why the live list could not be read.
local function is_live_enabled(keyboard_name, layouts)
	if type(keyboard_name) ~= "string" or keyboard_name == "" then return nil, "invalid_name" end
	local err
	-- Required here: the adapter reads its limits when loaded, and the menu
	-- layer loads this module long before any layout is installed.
	if layouts == nil then layouts, err = require("layouts.adapters.keyboard_source_probe").enabled_layouts() end
	if type(layouts) ~= "table" then
		Logger.error(LOG, "The live keyboard layouts cannot be read: %s.", tostring(err))
		return nil, "live_state_unreadable"
	end
	local display = format_ergopti_display(keyboard_name)
	for _, name in ipairs(layouts.names or {}) do
		if name == keyboard_name or (display ~= nil and name == display) then return true, nil end
	end
	local suffix = "." .. keyboard_name
	for _, id in ipairs(layouts.ids or {}) do
		if id == keyboard_name or id:sub(-#suffix) == suffix then return true, nil end
	end
	return false, nil
end

--- Returns true if the given layout name looks like a legacy versioned Ergopti
--- identifier (pre-v2.2.2 form: 'com.apple.keyboardlayout.ergopti.v2_2_1.plus'),
--- OR the short-namespace form mistakenly used between v2.2.2 and the
--- com.apple.keylayout.* fix ('com.apple.keylayout.ergopti.*' — never registered
--- by macOS, but may be in users' active-list from a previous install attempt).
--- Both forms must be replaced by their stable third-party counterparts.
--- @param name string
--- @return boolean
local function is_legacy_ergopti_id(name)
	if type(name) ~= "string" then return false end
	local lower = name:lower()
	local raw_suffixes = { [""] = true, ["_plus"] = true, ["_ansi"] = true,
		["_plus_ansi"] = true, ["_plus_plus"] = true, ["_plus_plus_ansi"] = true }
	local id_suffixes = { [""] = true, [".plus"] = true, [".ansi"] = true,
		[".plus.ansi"] = true, [".plus_plus"] = true, [".plus_plus.ansi"] = true }
	local raw = lower:match("^ergopti(.*)$")
	local versioned_id = lower:match("^com%.apple%.keyboardlayout%.ergopti(.*)$")
	local short_id = lower:match("^com%.apple%.keylayout%.ergopti(.*)$")
	if short_id ~= nil and id_suffixes[short_id] then return true end
	local tail, suffixes = raw or versioned_id or short_id, raw and raw_suffixes or id_suffixes
	if tail == nil then return false end
	if raw and raw_suffixes[tail] then return true end
	-- Version numbers consist of digits separated by dots or underscores. Only
	-- known variant suffixes may follow, so a third-party name cannot claim a
	-- source merely by beginning with an Ergopti-looking version.
	local remainder = tail:match("^[._]v%d+(.*)$")
	if remainder == nil then return false end
	while true do
		local after = remainder:match("^[._]%d+(.*)$")
		if after == nil then break end
		remainder = after
	end
	-- The old prefix-free ID spelling (ergopti.v2_2_0.plus) uses ID suffixes.
	return suffixes[remainder] == true or (raw and id_suffixes[remainder] == true) or false
end

--- Maps a legacy Ergopti identifier to its v2.2.2+ stable equivalent.
--- com.apple.keyboardlayout.ergopti.v2_2_0[.suffix] → com.apple.keyboardlayout.ergopti[.suffix]
--- com.apple.keylayout.ergopti[.suffix]            → com.apple.keyboardlayout.ergopti[.suffix]
--- @param old string
--- @return string
local function migrate_legacy_id(old)
	if type(old) ~= "string" then return old end
	-- Lift the short reserved namespace to the third-party one.
	local m = old:gsub("^com%.apple%.keylayout%.", "com.apple.keyboardlayout.")
	-- Strip the version segment .vX_Y_Z (or .vX.Y.Z) wherever it appears.
	m = m:gsub("%.v%d+[._]%d+[._]%d+", "")
	m = m:gsub("%.v%d+[._]%d+", "")
	m = m:gsub("%.v%d+", "")
	return m
end

--- Replaces legacy Ergopti entries in the user's active input-source list with
--- their v2.2.2+ stable-id equivalents, then re-activates the appropriate
--- variant. The native launcher retains every source before invoking the
--- typed Carbon mutations, and refuses a missing replacement before any effect.
--- The latest bundle MUST already be installed locally — TIS only enables
--- input sources for layouts present on disk.
--- @param legacy_active table TIS ids from list_active_keyboard_layouts() that look legacy.
--- @param on_done function|nil fn(ok, output, reason).
--- @return boolean accepted True only when the child start commits.
local function upgrade_active_list_async(legacy_active, on_done)
	if type(legacy_active) ~= "table" or #legacy_active == 0 then
		invoke_mutation_done("upgrade_active_list.reject", on_done, false, nil, "invalid_entries")
		return false
	end
	local requested_upgrades = #legacy_active
	local replacements = {}
	local entry_count = 0
	for index, old in pairs(legacy_active) do
		if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > requested_upgrades then
			invoke_mutation_done("upgrade_active_list.reject", on_done, false, nil, "invalid_entries")
			return false
		end
		if not is_legacy_ergopti_id(old) then
			invoke_mutation_done("upgrade_active_list.reject", on_done, false, nil, "invalid_entries")
			return false
		end
		entry_count = entry_count + 1
		replacements[index] = { old_id = old, new_id = migrate_legacy_id(old) }
	end
	if entry_count ~= requested_upgrades then
		invoke_mutation_done("upgrade_active_list.reject", on_done, false, nil, "invalid_entries")
		return false
	end
	local executable, arguments, environment, resolve_reason = InputSourceSelector.upgrade(replacements)
	if executable == nil then
		Logger.error(LOG, "Native input-source upgrade could not resolve its exact command: %s.",
			tostring(resolve_reason))
		invoke_mutation_done("upgrade_active_list.done", on_done, false, nil, resolve_reason)
		return false
	end
	Logger.start(LOG, "Upgrading %d legacy Ergopti entry(ies) in the active input-source list…", requested_upgrades)
	return run_bounded_process("Native input-source upgrade", executable, arguments, function(process_ok, out, reason)
		-- Process exit alone cannot acknowledge the complete native operation.
		-- Every requested replacement must be present in the enabled count.
		local out_text = tostring(out or ""):gsub("[\r\n]+$", "")
		local _disabled_n, enabled_n = out_text:match("^(%d+)%s*/%s*(%d+)$")
		local upgraded = process_ok == true and tonumber(enabled_n) == requested_upgrades
		if upgraded then
			invalidate_active_layouts_cache()
			Logger.success(LOG, "List upgrade applied (%s).", out_text)
			invoke_mutation_done("upgrade_active_list.done", on_done, true, out_text, nil)
			return
		end
		local failure_reason = reason or "invalid_output"
		Logger.error(LOG, "List upgrade failed (expected=%d, reason=%s, result=%s).",
			requested_upgrades, failure_reason, out_text)
		invoke_mutation_done("upgrade_active_list.done", on_done, false, out_text, failure_reason)
	end, environment)
end

--- Strips the Apple keylayout / keyboardlayout / inputmethod prefixes from a
--- raw input-source identifier and reformats Ergopti entries into their
--- friendly form (e.g. "Ergopti+ v2.2.0 ANSI"). Non-Ergopti layouts keep
--- their verbose-prefix-stripped form so "com.apple.keylayout.French"
--- becomes "French".
--- @param name string Raw layout name as returned by hs.keycodes.layouts.
--- @return string Cleaned name suitable for display.
local function clean_layout_name(name)
	if type(name) ~= "string" then return tostring(name) end
	-- For Ergopti, prefer the pretty formatter so a broken-localisation bundle
	-- still renders nicely in the menu
	local pretty = format_ergopti_display(name)
	if pretty then return pretty end
	return (name
		:gsub("^com%.apple%.keylayout%.", "")
		:gsub("^com%.apple%.keyboardlayout%.", "")
		:gsub("^com%.apple%.inputmethod%.", "")
		:gsub("^com%.apple%.inputsource%.", ""))
end

--- Returns the highest Ergopti version installed across the user and system
--- keyboard-layout directories, or nil when none is present.
--- @param installed table|nil { system, user } both scopes already read; read here when nil.
--- @return table|nil Numeric version components, e.g. {2,2,1}.
local function resolve_installed_ergopti_version(installed)
	local user_best   = installed and installed.user or not installed and highest_installed(USER_LAYOUTS_DIR) or nil
	local system_best = installed and installed.system or not installed and highest_installed(SYSTEM_LAYOUTS_DIR) or nil
	if user_best and system_best then
		return version_gt(user_best.version, system_best.version)
			and user_best.version or system_best.version
	end
	return (user_best and user_best.version) or (system_best and system_best.version) or nil
end

--- Inspects the active input-source list and reports whether an Ergopti
--- layout is present along with the version the user is running.
---
--- v2.2.2+ bundles publish a stable TIS id (``com.apple.keylayout.ergopti.plus``)
--- with no version segment, so :func:`extract_ergopti_version` returns
--- ``{0,0,0}`` for those entries — the version lives only in the bundle
--- filename. We fall back to the highest version found on disk so the menu
--- never has to display ``v0.0.0`` for an entry that the user is happily
--- running.
--- @param records table List of records from :func:`list_active_keyboard_layouts`.
--- @param installed table|nil { system, user } both scopes already read; read here when nil.
--- @return table { present = boolean, name = string|nil, id = string|nil, version = table|nil }
local function ergopti_in_active_layouts(records, installed)
	for _, r in ipairs(records) do
		local id = (r and r.id) or ""
		if type(id) == "string" and id:lower():find("ergopti", 1, true) then
			local v = extract_ergopti_version(id)
			-- Stable-id entries (no version embedded): substitute the version
			-- of whatever bundle is installed locally.
			if v and v[1] == 0 and v[2] == 0 and v[3] == 0 then
				v = resolve_installed_ergopti_version(installed) or v
			end
			return { present = true, name = r.name, id = id, version = v }
		end
	end
	return { present = false }
end



return {
	extract_ergopti_version       = extract_ergopti_version,
	format_ergopti_display        = format_ergopti_display,
	parse_active_layouts          = parse_active_layouts,
	compute_active_layouts_fast   = compute_active_layouts_fast,
	refresh_active_layouts_async  = refresh_active_layouts_async,
	list_active_keyboard_layouts  = list_active_keyboard_layouts,
	set_input_source_async        = set_input_source_async,
	enable_keylayout_source_async = enable_keylayout_source_async,
	is_live_enabled               = is_live_enabled,
	confirm_source_async          = confirm_source_async,
	confirm_enabled_async         = confirm_enabled_async,
	read_sources_state_async      = read_sources_state_async,
	disable_keylayout_source_async = disable_keylayout_source_async,
	disable_keylayout_prefix_async = disable_keylayout_prefix_async,
	is_legacy_ergopti_id          = is_legacy_ergopti_id,
	migrate_legacy_id             = migrate_legacy_id,
	upgrade_active_list_async     = upgrade_active_list_async,
	clean_layout_name             = clean_layout_name,
	resolve_installed_ergopti_version = resolve_installed_ergopti_version,
	ergopti_in_active_layouts     = ergopti_in_active_layouts,
	build_kl_name_to_tis_id       = build_kl_name_to_tis_id,
	set_active_layouts_cache      = set_active_layouts_cache,
}
