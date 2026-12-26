--- tests/unit/layouts/adapters/xkb_capture/test_xkb_native_lifecycle.lua

--- ==============================================================================
--- MODULE: Native XKB Capture Lifecycle Tests
--- DESCRIPTION:
--- Runs the production libxkbcommon backend: how it binds, which native objects it
--- owns and releases, and how the capture follows the group the desktop reports.
---
--- FEATURES & RATIONALE:
--- 1. Every refusal names its cause: keyboard_layout shows it in the diagnostics.
--- 2. A refused keymap releases what was already built. A hot reload runs for the
---    life of the daemon, so one leaked context per refusal is never recovered.
--- 3. A layout change on the desktop moves the capture's group and keeps the
---    modifiers the user is holding.
--- ==============================================================================

-- LuaJIT alone has ffi, which this file needs to reach libxkbcommon.
if not pcall(require, "ffi") then return true end

package.loaded["tests.support.layouts.adapters.xkb_native_fixture"] = nil
local Native = require("tests.support.layouts.adapters.xkb_native_fixture")
local helpers, CODE = Native.helpers, Native.CODE

local LOCALE = "en_US.UTF-8"

--- Presses and releases one key.
local function tap(capture, code)
	capture.process(code, 1)
	capture.process(code, 0)
end




-- =========================================
-- =========================================
-- ======= 1/ Binding the library ==========
-- =========================================
-- =========================================

--- Asserts that load() refuses with `reason`, then works once `repair` has run.
local function refuses_until(capture, reason, repair)
	local ok, why = capture.load(Native.keymap(), LOCALE)
	helpers.assert_eq(ok, false)
	helpers.assert_eq(why, reason)
	helpers.assert_eq(capture.is_ready(), false)
	repair()
	helpers.assert_eq(capture.load(Native.keymap(), LOCALE), true, "a repaired host binds on the next load")
end

helpers.describe("xkb_capture native: binding", function()
	helpers.it("binds the packaged library once for every keymap, and logs it once", function()
		local Logger = require("core.logger.engine.shim")
		local debug_line, logged = Logger.debug, 0
		Logger.debug = function(source)
			if source == "layouts.adapters.xkb_capture" then logged = logged + 1 end
		end
		local called, failure = pcall(Native.with_native, function(capture, state)
			helpers.assert_eq(capture.load(Native.keymap(), LOCALE), true)
			helpers.assert_eq(capture.load(Native.keymap(), LOCALE), true)
			helpers.assert_eq(state.sonames, { "libxkbcommon.so.0" })
		end)
		Logger.debug = debug_line
		if not called then error(failure, 0) end
		helpers.assert_eq(logged, 1)
	end)

	helpers.it("refuses a runtime without a usable FFI", function()
		Native.with_native(function(capture)
			local watched, preload = package.loaded.ffi, package.preload.ffi
			package.loaded.ffi, package.preload.ffi = nil, function() error("no ffi in this runtime", 0) end
			refuses_until(capture, "LuaJIT FFI unavailable", function()
				package.loaded.ffi, package.preload.ffi = watched, preload
			end)
		end)
		Native.with_native(function(capture)
			local watched = package.loaded.ffi
			package.loaded.ffi = "not a module"
			refuses_until(capture, "LuaJIT FFI unavailable", function() package.loaded.ffi = watched end)
		end)
	end)

	helpers.it("refuses declarations the runtime rejects, except those already made", function()
		Native.with_native(function(capture, state)
			state.cdef_error = "declaration specifier expected"
			refuses_until(capture, "ffi.cdef failed: declaration specifier expected", function()
				state.cdef_error = "attempt to redefine 'xkb_context'"
			end)
		end)
	end)

	helpers.it("names a library that cannot be loaded", function()
		Native.with_native(function(capture, state)
			state.load_error = "cannot open shared object file"
			refuses_until(capture, "libxkbcommon.so.0 is not loadable", function() state.load_error = nil end)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Owned native objects =========
-- =========================================
-- =========================================

-- What each refused constructor reports, and the releases that must follow it.
local REFUSALS = {
	{ "xkb_context_new", "xkb_context_new failed", {} },
	{ "xkb_keymap_new_from_string", "xkb_keymap_new_from_string rejected the active keymap",
		{ "xkb_context_unref" } },
	{ "xkb_state_new", "xkb_state_new failed", { "xkb_keymap_unref", "xkb_context_unref" } },
	{ "xkb_compose_table_new_from_locale", "no Compose table for locale en_US.UTF-8",
		{ "xkb_state_unref", "xkb_keymap_unref", "xkb_context_unref" } },
	{ "xkb_compose_state_new", "xkb_compose_state_new failed",
		{ "xkb_compose_table_unref", "xkb_state_unref", "xkb_keymap_unref", "xkb_context_unref" } },
}

local ALL_RELEASES = { "xkb_compose_state_unref", "xkb_compose_table_unref", "xkb_state_unref",
	"xkb_keymap_unref", "xkb_context_unref" }

--- The objects one live session owns, whatever was loaded before it.
local function assert_one_session(state)
	for _, constructor in ipairs({ "xkb_context_new", "xkb_keymap_new_from_string", "xkb_state_new",
		"xkb_compose_table_new_from_locale", "xkb_compose_state_new" }) do
		helpers.assert_eq(state.live[constructor], 1, constructor)
	end
end

local function ownership()
	for _, refusal in ipairs(REFUSALS) do
		helpers.it("releases what was built when the library refuses " .. refusal[1], function()
			Native.with_native(function(capture, state)
				state.override[refusal[1]] = function() return nil end
				local ok, reason = capture.load(Native.keymap(), LOCALE)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(reason, refusal[2])
				helpers.assert_eq(state.released, refusal[3])
				helpers.assert_eq(capture.is_ready(), false)
			end)
		end)
	end

	helpers.it("refuses text libxkbcommon cannot compile and keeps the live keymap", function()
		Native.with_keymap(function(capture, state)
			local ok, reason = capture.load("not a keymap", LOCALE)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "xkb_keymap_new_from_string rejected the active keymap")
			helpers.assert_eq(capture.peek_text(CODE.a), "a")
			assert_one_session(state)
		end)
	end)

	helpers.it("owns one session at a time, across reloads and resets", function()
		Native.with_keymap(function(capture, state)
			assert_one_session(state)
			helpers.assert_eq(capture.load(Native.keymap(), LOCALE), true)
			assert_one_session(state)
			helpers.assert_eq(state.released, ALL_RELEASES)
			helpers.assert_eq(capture.reset_state(), true)
			assert_one_session(state)
			helpers.assert_eq(state.freed, 3, "each session frees the keymap text it was given")
		end)
	end)

	helpers.it("releases the session and the desktop connection when cleared", function()
		Native.with_keymap(function(capture, state)
			capture.clear()
			helpers.assert_eq(state.released, ALL_RELEASES)
			helpers.assert_eq(state.closes, 1)
			helpers.assert_eq(capture.is_ready(), false)
		end)
	end)

	helpers.it("closes the desktop connection when another backend replaces it", function()
		Native.with_keymap(function(capture, state)
			capture._set_backend({})
			helpers.assert_eq(state.released, ALL_RELEASES)
			helpers.assert_eq(state.closes, 1)
			capture._set_backend({})
			capture.clear()
			helpers.assert_eq(state.closes, 1, "a backend without a desktop has no connection to close")
		end)
	end)
end

helpers.describe("xkb_capture native: object ownership", ownership)




-- =========================================
-- =========================================
-- ======= 3/ Following the desktop ========
-- =========================================
-- =========================================

local function desktop_group()
	helpers.it("starts in the group the desktop has active", function()
		Native.with_keymap(function(capture, state)
			helpers.assert_eq(capture.peek_text(CODE.a), "q", "group 2 puts q on the first letter key")
			helpers.assert_eq(state.reads[1].groups, 2)
			helpers.assert_contains(state.reads[1].identity, "xkb_symbols")
			helpers.assert_true(capture.reset_state())
			helpers.assert_eq(capture.peek_text(CODE.a), "q", "a reset asks the desktop again")
		end, { prepare = function(state) state.desktop.group = 1 end })
	end)

	helpers.it("refuses the observation that finds a new group, then admits it", function()
		Native.with_keymap(function(capture, state)
			local before = capture.source_generation()
			state.desktop = { group = 1, generation = 2 }
			local generation, reason = capture.source_generation()
			helpers.assert_nil(generation)
			helpers.assert_eq(reason, "native-group-resynchronized")
			helpers.assert_eq(capture.peek_text(CODE.a), "q")
			helpers.assert_eq(capture.source_generation(), before + 1)
		end)
	end)

	-- Each case holds one kind of modifier while the layout changes.
	for _, case in ipairs({
		{ "a held Shift", function(c) c.process(CODE.shift, 1) end, CODE.a, "Q" },
		{ "a locked CapsLock", function(c) tap(c, CODE.caps) end, CODE.a, "Q" },
		{ "a latched AltGr", function(c) tap(c, CODE.latch) end, CODE.a, "æ" },
		{ "nothing", function() end, CODE.a, "q" },
	}) do
		helpers.it("keeps " .. case[1] .. " across a desktop layout change", function()
			Native.with_keymap(function(capture, state)
				case[2](capture)
				state.desktop = { group = 1, generation = 2 }
				capture.source_generation()
				helpers.assert_eq(capture.peek_text(case[3]), case[4])
			end)
		end)
		helpers.it("keeps " .. case[1] .. " when a layout is selected", function()
			Native.with_keymap(function(capture)
				case[2](capture)
				helpers.assert_eq(capture.select_group(1), true)
				helpers.assert_eq(capture.peek_text(case[3]), case[4])
			end)
		end)
	end
end

helpers.describe("xkb_capture native: the active group", desktop_group)

local function held_modifiers()
	helpers.it("keeps a held Shift held, neither latched nor locked", function()
		Native.with_keymap(function(capture, state)
			capture.process(CODE.shift, 1)
			helpers.assert_eq(capture.select_group(1), true)
			capture.process(CODE.shift, 0)
			helpers.assert_eq(capture.peek_text(CODE.a), "q", "its release ends it after a selection")
			capture.process(CODE.shift, 1)
			state.desktop = { group = 0, generation = 2 }
			capture.source_generation()
			capture.process(CODE.shift, 0)
			helpers.assert_eq(capture.peek_text(CODE.a), "a", "and after a desktop change")
		end)
	end)

	helpers.it("locks no modifier the user only holds", function()
		-- The usual Shift key also clears a lock when released; this one does not.
		Native.with_keymap(function(capture, state)
			capture.process(CODE.latch, 1)
			helpers.assert_eq(capture.select_group(1), true)
			capture.process(CODE.latch, 0)
			helpers.assert_eq(capture.peek_text(CODE.a), "q")
			capture.process(CODE.latch, 1)
			state.desktop = { group = 0, generation = 2 }
			capture.source_generation()
			helpers.assert_eq(capture.peek_text(CODE.a), "A", "still held")
			capture.process(CODE.latch, 0)
			helpers.assert_eq(capture.peek_text(CODE.a), "a")
		end, { extra = " replace key <FK02> { type = \"ONE_LEVEL\", symbols[Group1] = [F2],"
			.. " actions[Group1] = [SetMods(modifiers=Shift)] };" })
	end)

	helpers.it("reports a selection the native state did not take", function()
		Native.with_keymap(function(capture, state)
			state.override.xkb_state_update_mask = function() return 0 end
			local ok, reason = capture.select_group(1)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "the XKB state refused layout 1")
		end)
	end)
end

helpers.describe("xkb_capture native: held modifiers", held_modifiers)




-- =========================================
-- =========================================
-- ======= 4/ Desktop evidence =============
-- =========================================
-- =========================================

--- One refusal per way the desktop's answer stops being evidence.
local EVIDENCE = {
	{ "the desktop's own refusal", "native-display-unavailable",
		function(state) state.desktop_refusal = "native-display-unavailable" end },
	{ "an answer without a currency seal", "native-source-issuer-unsealed",
		function(state) state.desktop.unsealed = true end },
	{ "a replaced probe module", "native-source-issuer-replaced",
		function(state)
			package.loaded[Native.PROBE] = { read = state.probe.read, close = state.probe.close }
		end },
	{ "a replaced probe reader", "native-source-issuer-replaced",
		function(state)
			local read = state.probe.read
			state.probe.read = function(...) return read(...) end
		end },
	{ "a replaced probe release", "native-source-issuer-replaced",
		function(state) state.probe.close = function() end end },
}

local function desktop_evidence()
	for _, case in ipairs(EVIDENCE) do
		helpers.it("refuses " .. case[1], function()
			Native.with_keymap(function(capture, state)
				helpers.assert_type(capture.source_generation(), "number")
				case[3](state)
				local generation, reason = capture.source_generation()
				helpers.assert_nil(generation)
				helpers.assert_eq(reason, case[2])
			end)
		end)
	end

	helpers.it("refuses a keymap the library cannot write back", function()
		Native.with_native(function(capture, state)
			state.override.xkb_keymap_get_as_string = function() return nil end
			helpers.assert_eq(capture.load(Native.keymap(), LOCALE), true)
			local generation, reason = capture.source_generation()
			helpers.assert_nil(generation)
			helpers.assert_eq(reason, "native-keymap-identity-unavailable")
			helpers.assert_eq(state.freed, 0, "there is no text to free")
		end)
	end)

	helpers.it("seals an observation until the desktop or its probe changes", function()
		Native.with_keymap(function(capture, state)
			local _, reason, current = capture.source_generation()
			helpers.assert_nil(reason)
			helpers.assert_eq(current(), true)
			state.desktop = { group = 0, generation = 2 }
			helpers.assert_eq(current(), false, "the desktop moved on")
			state.desktop = { group = 0, generation = 1 }
			helpers.assert_eq(current(), true)
			state.probe.close = function() end
			helpers.assert_eq(current(), false, "the probe that issued it is gone")
		end)
	end)

	helpers.it("reads CapsLock from the native lock", function()
		Native.with_keymap(function(capture)
			helpers.assert_eq(capture.caps_locked(), false)
			tap(capture, CODE.caps)
			helpers.assert_eq(capture.caps_locked(), true)
			capture.process(CODE.shift, 1)
			tap(capture, CODE.caps)
			helpers.assert_eq(capture.caps_locked(), false)
			tap(capture, CODE.num)
			helpers.assert_eq(capture.caps_locked(), false, "NumLock is another lock")
			capture.process(CODE.shift, 0)
			capture.process(CODE.latch, 1)
			helpers.assert_eq(capture.peek_text(CODE.a), "A", "this key holds capitals")
			helpers.assert_eq(capture.caps_locked(), false, "without locking them")
		end, { extra = " replace key <FK02> { type = \"ONE_LEVEL\", symbols[Group1] = [F2],"
			.. " actions[Group1] = [SetMods(modifiers=Lock)] };" })
	end)
end

helpers.describe("xkb_capture native: desktop evidence", desktop_evidence)
