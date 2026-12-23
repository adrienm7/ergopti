--- tests/unit/platform/focus/atspi/test_state_round_trips.lua

--- ==============================================================================
--- MODULE: Field State Round Trips Tests
--- DESCRIPTION:
--- Confirming the focused field asks the application three questions: is the
--- field still focused, is its window still active, what is its role. Each one is
--- a round trip the expansion waits for, twice per expansion.
--- atspi_state_set_contains() asks the application again for the states it was
--- just given, which made five. The scripted library below counts the questions.
--- ==============================================================================

local helpers = require("tests.helpers")

-- AtspiStateType values, spelled as the answer of GetState carries them.
local ACTIVE, FOCUSED, ENABLED = 1, 12, 8

--- A desktop of one application, one window and one field, behind a libatspi
--- whose set names its node (the layout of atspi-stateset.h) or not.
--- @param options table { layout_known = boolean, field = states, window = states }
--- @return table ffi
--- @return table asked Round trips by question.
local function scripted(options)
	local asked = { states = 0, role = 0 }
	local field = { states = options.field or { FOCUSED, ENABLED }, children = {}, role = 61 }
	local window = { states = options.window or { ACTIVE, ENABLED }, children = { field }, role = 23 }
	local desktop = { states = {}, children = { { states = {}, children = { window }, role = 75 } }, role = 14 }
	local function nothing() return nil end
	local function mask(node)
		local sum = 0
		for _, state in ipairs(node.states) do sum = sum + 2 ^ state end
		return sum
	end
	local libraries = {
		["libatspi.so.0"] = {
			atspi_is_initialized = function() return 1 end,
			atspi_get_desktop = function() return desktop end,
			atspi_accessible_get_child_count = function(node) return #node.children end,
			atspi_accessible_get_child_at_index = function(node, index) return node.children[index + 1] end,
			atspi_accessible_get_state_set = function(node)
				if node.gone then return nil end
				asked.states = asked.states + 1
				return { accessible = options.layout_known and node or nil, states = mask(node), node = node }
			end,
			atspi_state_set_contains = function(set, state)
				asked.states = asked.states + 1
				for _, present in ipairs(set.node.states) do if present == state then return 1 end end
				return 0
			end,
			atspi_accessible_get_role = function(node) asked.role = asked.role + 1; return node.role end,
			atspi_accessible_get_name = nothing, atspi_accessible_get_attributes = nothing,
			atspi_accessible_clear_cache = nothing,
		},
		["libgobject-2.0.so.0"] = { g_object_ref = function(node) return node end, g_object_unref = nothing },
		["libglib-2.0.so.0"] = { g_free = nothing, g_error_free = nothing },
	}
	return { cdef = nothing, new = function() return {} end, string = tostring,
		cast = function(_, set) return set end,
		load = function(name) return assert(libraries[name], name) end }, asked, field, window
end

--- Runs `body` with a fresh module over the scripted library.
local function with_library(options, body)
	local names = { "ffi", "platform.focus.atspi_native_identity", "platform.focus.atspi.field_state", "platform.focus.atspi_focus" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	local ffi, asked, field, window = scripted(options)
	package.loaded["ffi"], package.loaded["platform.focus.atspi_native_identity"] = ffi, {}
	package.loaded["platform.focus.atspi.field_state"], package.loaded["platform.focus.atspi_focus"] = nil, nil
	local ok, err = pcall(function() body(require("platform.focus.atspi_focus"), asked, field, window) end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

helpers.describe("field state round trips (expansion-focus-round-trips)", function()
	helpers.it("confirms a field with one question each for its focus, its window and its role", function()
		with_library({ layout_known = true }, function(Focus, asked, field, window)
			local _, conclusive, handles = Focus._get_native_watch_snapshot()
			helpers.assert_true(conclusive)
			asked.states, asked.role = 0, 0
			local snapshot, confirmed = Focus._check_native_watch_focus(handles)
			helpers.assert_true(confirmed)
			helpers.assert_eq(snapshot.role, 61)
			helpers.assert_eq(asked, { states = 2, role = 1 })
			-- Each verdict still comes from the application's present answer.
			window.states = { ENABLED }
			helpers.assert_eq({ Focus._check_native_watch_focus(handles) }, { nil, false }, "an inactive window withholds")
			window.states, field.states = { ACTIVE }, { ENABLED, FOCUSED + 1, FOCUSED - 1 }
			helpers.assert_eq({ Focus._check_native_watch_focus(handles) }, { nil, false }, "a field that lost the focus withholds")
			field.states = { FOCUSED, 40 }
			helpers.assert_true(select(2, Focus._check_native_watch_focus(handles)), "states above 32 bits do not hide the focus")
			field.gone = true
			helpers.assert_eq({ Focus._check_native_watch_focus(handles) }, { nil, false }, "no answer withholds")
		end)
	end)

	helpers.it("asks the library when the set does not have the published layout", function()
		with_library({ layout_known = false }, function(Focus, asked, field)
			local _, conclusive, handles = Focus._get_native_watch_snapshot()
			helpers.assert_true(conclusive)
			asked.states = 0
			helpers.assert_true(select(2, Focus._check_native_watch_focus(handles)))
			helpers.assert_eq(asked.states, 4)
			field.states = { ENABLED }
			helpers.assert_eq({ Focus._check_native_watch_focus(handles) }, { nil, false })
		end)
	end)
end)
