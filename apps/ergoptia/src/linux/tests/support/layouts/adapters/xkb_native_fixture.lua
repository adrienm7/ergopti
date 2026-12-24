--- tests/support/layouts/adapters/xkb_native_fixture.lua

--- ==============================================================================
--- MODULE: Shared fixture for the native half of xkb_capture
--- DESCRIPTION:
--- Runs the production LuaJIT FFI backend over the installed libxkbcommon and a
--- small keymap whose every key is known here, so a test states which character a
--- chord must give without trusting a second implementation.
---
--- FEATURES & RATIONALE:
--- 1. Counted native objects. Every xkb_*_new and xkb_*_unref goes to the real
---    library through a counting table, so a leaked or doubly released object is
---    visible: with_native() asserts the balance after every scenario.
--- 2. Injected native refusals. libxkbcommon refuses a state only when memory is
---    exhausted; state.override replaces one library function to say so.
--- 3. A controlled desktop. The X11 probe needs a server, so its module is replaced
---    by a table with the same read/close/read_input_state surface and arity.
--- ==============================================================================

local helpers = require("tests.helpers")

local CAPTURE = "layouts.adapters.xkb_capture"
local PROBE = "layouts.adapters.xkb_source_probe"

local M = {}

-- Evdev codes of the keys KEYMAP defines.
M.CODE = { one = 2, six = 7, q = 16, e = 18, a = 30, dead = 40, shift = 42, x = 45, altgr = 100,
	caps = 58, ctrl = 29, alt = 56, super = 125, keypad = 79, long = 48, control = 46, iso = 86,
	exotic = 200, num = 69, latch = 60, beyond = 767, first_beyond = 59, group_lock = 97 }

--- The fixture keymap: two groups, four levels, dead keys, locks and a keypad.
--- @param options table|nil euros and letters: how many euro signs then letters x
---   the key CODE.long types at once; extra: symbols that replace those below;
---   names: keycode definitions extra needs.
--- @return string
function M.keymap(options)
	options = options or {}
	local units = {}
	for _ = 1, options.euros or 1 do units[#units + 1] = "EuroSign" end
	for _ = 1, options.letters or 0 do units[#units + 1] = "x" end
	local long = #units > 1 and "{" .. table.concat(units, ", ") .. "}" or units[1]
	return table.concat({
		"xkb_keymap {",
		"xkb_keycodes { include \"evdev+aliases(qwerty)\"",
		" maximum = 800; <BIG0> = 208; <BIG1> = 775; <BIG2> = 776;" .. (options.names or "") .. " };",
		"xkb_types { include \"complete\"",
		" type \"CHORD\" { modifiers = Shift+Control+Mod1+Mod4;",
		"  map[Shift] = Level2; map[Control] = Level3; map[Mod1] = Level4; map[Mod4] = Level5;",
		"  map[Control+Mod1] = Level6; };",
		" type \"NUMLOCKED\" { modifiers = Shift+Mod2; map[Shift] = Level2; map[Mod2] = Level2; }; };",
		"xkb_compat { include \"complete\" };",
		"xkb_symbols {",
		" name[Group1]=\"One\"; name[Group2]=\"Two\";",
		" key <LFSH> {[Shift_L]}; key <RTSH> {[Shift_R]}; key <CAPS> {[Caps_Lock]};",
		" key <LCTL> {[Control_L]}; key <LALT> {[Alt_L]}; key <LWIN> {[Super_L]};",
		" key <RALT> {[ISO_Level3_Shift]}; key <RCTL> {[ISO_Next_Group]};",
		" key <NMLK> {[Num_Lock]}; key <FK02> {[ISO_Level3_Latch]};",
		" modifier_map Shift {<LFSH>, <RTSH>}; modifier_map Lock {<CAPS>};",
		" modifier_map Control {<LCTL>}; modifier_map Mod1 {<LALT>};",
		" modifier_map Mod4 {<LWIN>}; modifier_map Mod5 {<RALT>}; modifier_map Mod2 {<NMLK>};",
		" key <AE01> {[1, exclam], [ampersand, 1]}; key <AE02> {[2, at], [2, at]};",
		" key <AE03> { type = \"ALPHABETIC\", symbols[Group1] = [3, numbersign] };",
		" key <AE04> { type = \"NUMLOCKED\", symbols[Group1] = [4, dollar] };",
		" key <AE05> {[5, percent], [5, percent]}; key <AE06> {[6, dead_circumflex], [6, asciicircum]};",
		" key <AE07> {[7, ampersand], [7, ampersand]}; key <AE08> {[8, asterisk], [8, asterisk]};",
		" key <AE09> {[9, parenleft], [9, parenleft]}; key <AE10> {[0, parenright], [0, parenright]};",
		" key <AD01> {[q, Q], [a, A]}; key <AD03> {[e, E, EuroSign, cent], [e, E, EuroSign, cent]};",
		" key <AC01> {[a, A, ae, AE], [q, Q, ae, AE]}; key <AC11> {[dead_acute], [ugrave]};",
		" key <AB02> {[x, X], [x, X]}; key <LSGT> {[less, greater], [less, greater]};",
		" key <KP1> {[KP_End, KP_1], [KP_End, KP_1]};",
		" key <AB03> { type = \"CHORD\", symbols[Group1] = [c, C, ccedilla, cacute, ccaron, cent] };",
		" key <AB05> {[" .. long .. "]};",
		" key <FK01> {[copyright]}; key <BIG0> {[a, section]}; key <BIG1> {[registered]};",
		" key <BIG2> {[yen]};",
		options.extra or "",
		"}; };",
	}, "\n")
end

-- Constructors and the releases that must answer them.
local RELEASE_OF = {
	xkb_context_new = "xkb_context_unref",
	xkb_keymap_new_from_string = "xkb_keymap_unref",
	xkb_state_new = "xkb_state_unref",
	xkb_compose_table_new_from_locale = "xkb_compose_table_unref",
	xkb_compose_state_new = "xkb_compose_state_unref",
}

--- A table that forwards to the real library, counting objects and answering the
--- functions named in state.override instead of the library.
local function counting_library(real, state)
	local release_kind = {}
	for constructor, release in pairs(RELEASE_OF) do release_kind[release] = constructor end
	return setmetatable({}, { __index = function(_, name)
		local overridden = state.override[name]
		local call = overridden and function(...) return overridden(real, ...) end or real[name]
		if RELEASE_OF[name] then
			return function(...)
				local object = call(...)
				if object ~= nil then state.live[name] = (state.live[name] or 0) + 1 end
				return object
			end
		end
		if release_kind[name] then
			return function(object)
				local kind = release_kind[name]
				state.live[kind] = (state.live[kind] or 0) - 1
				state.released[#state.released + 1] = name
				return call(object)
			end
		end
		return call
	end })
end

--- The FFI module as production sees it, with ffi.load, ffi.cdef and free watched.
local function watched_ffi(real_ffi, state)
	local watched = setmetatable({}, { __index = real_ffi })
	watched.load = function(name)
		state.sonames[#state.sonames + 1] = name
		if state.load_error then error(state.load_error, 0) end
		return counting_library(real_ffi.load(name), state)
	end
	watched.cdef = function(text)
		real_ffi.cdef(text)
		if state.cdef_error then error(state.cdef_error, 0) end
	end
	watched.C = setmetatable({ free = function(pointer)
		state.freed = state.freed + 1
		return real_ffi.C.free(pointer)
	end }, { __index = real_ffi.C })
	return watched
end

--- The probe's surface over a controlled desktop: state.desktop is what the X server
--- would answer, state.desktop_refusal its refusal.
local function controlled_probe(state)
	local probe = {}
	function probe.read(identity, groups)
		state.reads[#state.reads + 1] = { identity = identity, groups = groups }
		if state.on_read then state.on_read(#state.reads) end
		if state.desktop_refusal then return nil, state.desktop_refusal end
		local seen = state.desktop
		local group, generation = seen.group, seen.generation
		return { group = group, generation = generation, backend = "x11",
			observed_current = not seen.unsealed and function()
				return state.desktop.group == group and state.desktop.generation == generation
			end or nil }
	end
	function probe.read_input_state(identity, groups)
		state.input_reads[#state.input_reads + 1] = { identity = identity, groups = groups }
		if state.desktop_refusal then return nil, state.desktop_refusal end
		local input = { backend = "x11" }
		for key, value in pairs(state.input) do input[key] = value end
		input.group, input.generation = state.desktop.group, state.desktop.generation
		input.observed_current = function() return true end
		return input
	end
	function probe.close() state.closes = state.closes + 1 end
	return probe
end

--- Asserts that every native object made in the scenario was released once.
local function assert_released(state)
	for constructor, count in pairs(state.live) do
		helpers.assert_eq(count, 0, constructor .. " objects left after the capture was cleared")
	end
end

--- Runs body over a fresh capture bound to the real library.
--- @param body function body(capture, state)
--- @param options table|nil prepare(state) runs before the capture module loads.
function M.with_native(body, options)
	local real_ffi = require("ffi")
	local state = { live = {}, released = {}, override = {}, sonames = {}, reads = {}, input_reads = {},
		closes = 0, freed = 0, desktop = { group = 0, generation = 1 },
		input = { mods = 0, base_mods = 0, latched_mods = 0, locked_mods = 0,
			locked_generation = 1, input_generation = 1 } }
	local prior_preload = package.preload.ffi
	local prior_probe, prior_capture = package.loaded[PROBE], package.loaded[CAPTURE]
	local probe = controlled_probe(state)
	state.probe = probe
	package.loaded[PROBE], package.loaded[CAPTURE] = probe, nil
	package.loaded.ffi = watched_ffi(real_ffi, state)
	local called, failure = xpcall(function()
		if options and options.prepare then options.prepare(state) end
		local capture = require(CAPTURE)
		body(capture, state)
		package.loaded[PROBE], state.override = probe, {}
		capture._reset_backend()
		assert_released(state)
	end, debug.traceback)
	package.loaded.ffi, package.preload.ffi = real_ffi, prior_preload
	package.loaded[PROBE], package.loaded[CAPTURE] = prior_probe, prior_capture
	if not called then error(failure, 0) end
end

--- with_native over the loaded fixture keymap.
function M.with_keymap(body, options)
	M.with_native(function(capture, state)
		local ok, reason = capture.load(M.keymap(options), "en_US.UTF-8")
		helpers.assert_true(ok, tostring(reason))
		body(capture, state)
	end, options)
end

--- Compiles a second keymap for the time of body(keymap), beside the live session.
function M.with_compiled(text, body)
	local lib = require("ffi").load("libxkbcommon.so.0")
	local context = lib.xkb_context_new(0)
	local keymap = lib.xkb_keymap_new_from_string(context, text, 1, 0)
	local called, failure = pcall(body, keymap)
	lib.xkb_keymap_unref(keymap)
	lib.xkb_context_unref(context)
	if not called then error(failure, 0) end
end

M.helpers = helpers
M.PROBE = PROBE

return M
