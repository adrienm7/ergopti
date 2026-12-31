--- tests/unit/platform/focus/atspi/answers/test_retained_field.lua

--- ==============================================================================
--- MODULE: Retained Field Tests
--- DESCRIPTION:
--- The resident worker keeps the exact field and window it found, asks them
--- again before each expansion, and gives both back. What it keeps is found
--- after the library's old answers were dropped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bus = require("tests.support.platform.atspi_answers_bus")
local Library = require("tests.support.platform.atspi_answers_library")
local Timings = require("core.timing.engine.timings")

--- A focused text field.
local function field(fields)
	local result = { role = 61, focused = true, bus = ":1.9", path = "/field" }
	for key, value in pairs(fields or {}) do result[key] = value end
	return Library.node(result)
end

local RECEIPT = { role = 61, active_scope = true, native_bus_name = ":1.9", native_object_path = "/field" }

helpers.describe("retained focused field", function()
	helpers.it("is found in a fresh tree, and kept with its window until released", function()
		local target = field()
		local desktop, window = Library.desktop(target)
		Library.with_focus(desktop, function(Focus, native)
			local snapshot, conclusive, handles, absent = Focus._get_native_watch_snapshot()
			helpers.assert_eq({ snapshot, conclusive, absent }, { RECEIPT, true })
			helpers.assert_true(native.cleared[1] == desktop, "the old answers of the whole tree are dropped first")
			helpers.assert_true(handles.focus == target and handles.window == window and handles.snapshot == snapshot)
			helpers.assert_eq({ native.references[target], native.references[window] }, { 1, 1 })
			Focus._release_native_watch_focus(handles)
			helpers.assert_eq({ handles.focus, handles.window }, {})
			Focus._release_native_watch_focus(handles)
			Focus._release_native_watch_focus(nil)
		end)
	end)

	helpers.it("keeps the field alone beside a page that is focused as a whole", function()
		local function page() return field({ role = 85, attributes = { tag = "#document" } }) end
		local target, first, last = field(), page(), page()
		Library.with_focus((Library.desktop(first, { target, last })), function(Focus, native)
			local snapshot, conclusive, handles = Focus._get_native_watch_snapshot()
			helpers.assert_eq({ snapshot.role, conclusive }, { 61, true })
			helpers.assert_true(handles.focus == target)
			helpers.assert_eq({ native.references[first] or 0, native.references[last] or 0 }, { 0, 0 }, "both pages are given back")
			Focus._release_native_watch_focus(handles)
		end)
	end)

	helpers.it("keeps no window when none or several are active", function()
		local alone = Library.node({ Library.node({ Library.node({ field() }) }) })
		local several = Library.node({ Library.node({ Library.node({ active = true, field() }), Library.node({ active = true }) }) })
		for scope, desktop in pairs({ [false] = alone, [true] = several }) do
			Library.with_focus(desktop, function(Focus)
				local snapshot, conclusive, handles = Focus._get_native_watch_snapshot()
				helpers.assert_eq({ snapshot.active_scope, conclusive, handles.window }, { scope, true })
				Focus._release_native_watch_focus(handles)
			end)
		end
	end)

	helpers.it("keeps nothing without one verdict, and says when no listed window is active", function()
		local unlisted = Library.node({ Library.node({ Library.node({}) }) })
		local cases = { { unlisted, true }, { Library.node({}), true }, { (Library.desktop(Library.node({}))), false },
			{ (Library.desktop(field(), { field(), field() })), false },
			{ (Library.desktop(field({ role = 40, Library.node({ focused = true, role = 61 }) }))), false } }
		for index, case in ipairs(cases) do
			Library.with_focus(case[1], function(Focus)
				helpers.assert_eq({ Focus._get_native_watch_snapshot() }, { nil, false, nil, case[2] }, "desktop " .. index)
			end)
		end
		Library.with_focus(nil, function(Focus)
			helpers.assert_eq({ Focus._get_native_watch_snapshot() }, { nil, false, nil, false }, "no desktop")
		end)
	end)
end)

helpers.describe("a walk that fails under a retained field", function()
	helpers.it("does not call the window unlisted when the applications could not be read", function()
		Library.with_focus(Library.node({}), function(Focus, native)
			native.faults.atspi_accessible_get_child_count = {}
			helpers.assert_eq({ Focus._get_native_watch_snapshot() }, { nil, false, nil, false })
		end)
	end)

	helpers.it("still says that no listed window is active when the walk raises", function()
		Library.with_focus(Library.node({ Library.node({ Library.node({}) }) }), function(Focus, native)
			native.before.atspi_accessible_get_state_set = function(nth) if nth == 2 then error("wrong argument type") end end
			helpers.assert_eq({ Focus._get_native_watch_snapshot() }, { nil, false, nil, true })
			native.references = {}
		end)
	end)

	helpers.it("gives back what it kept when the walk raises, and logs it for the diagnosis", function()
		local first = field()
		local desktop, window = Library.desktop(first, { first, field() })
		local Logger = require("core.logger.engine.shim")
		local debug, lines = Logger.debug, {}
		Library.with_focus(desktop, function(Focus, native)
			native.before.atspi_accessible_get_name = function(nth) if nth == 2 then error("wrong argument type") end end
			Logger.debug = function(source) lines[#lines + 1] = source end
			local called, snapshot, conclusive, handles, absent = pcall(Focus._get_native_watch_snapshot)
			Logger.debug = debug
			helpers.assert_eq({ called, snapshot, conclusive, handles, absent }, { true, nil, false, nil, false })
			helpers.assert_eq({ native.references[first], native.references[window] }, { 0, 0 })
			-- The interrupted walk still holds the child it was reading.
			native.references = {}
		end)
		helpers.assert_eq(lines, { "platform.focus.atspi_focus" })
	end)
end)

--- Runs a body over a kept field and what the bus answers about it.
local function with_kept(replies, body)
	local target = field()
	local desktop, window = Library.desktop(target)
	Library.with_focus(desktop, function(Focus, native)
		local bus = Bus.install(native, replies)
		local _, _, handles = Focus._get_native_watch_snapshot()
		native.cleared = {}
		body(Focus, handles, native, bus, target, window)
		Focus._release_native_watch_focus(handles)
	end)
end

helpers.describe("retained field asked again", function()
	helpers.it("answers from one grouped question, within the probe's time", function()
		with_kept({ ["/field GetState"] = { signature = "au", values = { 2 ^ 12 } }, ["/window GetState"] = { signature = "au", values = { 2 } },
			["/field GetRole"] = { signature = "u", values = { 40 } } }, function(Focus, handles, native, bus)
			local snapshot, conclusive = Focus._check_native_watch_focus(handles)
			helpers.assert_eq({ snapshot.role, conclusive, snapshot.native_object_path }, { 40, true, "/field" })
			helpers.assert_eq(native.cleared, {}, "the library is not asked")
			for _, question in ipairs(bus.sent) do
				helpers.assert_eq(question[4], Timings.ms("privacy", "atspi_probe_timeout_ms"))
			end
		end)
	end)

	helpers.it("asks the library afresh when the bus gave no whole answer", function()
		with_kept({}, function(Focus, handles, native, _, target, window)
			helpers.assert_eq({ Focus._check_native_watch_focus(handles) }, { RECEIPT, true })
			helpers.assert_true(#native.cleared == 2 and native.cleared[1] == target and native.cleared[2] == window)
			target.states = 0
			helpers.assert_eq({ Focus._check_native_watch_focus(handles) }, { nil, false }, "the field lost the focus")
			target.states, window.states = 2 ^ 12, 0
			helpers.assert_eq({ Focus._check_native_watch_focus(handles) }, { nil, false }, "the window is no longer active")
			window.states = 2
			native.faults.atspi_accessible_get_role = {}
			helpers.assert_eq({ Focus._check_native_watch_focus(handles) }, { nil, false }, "no role")
		end)
	end)

	helpers.it("withholds without both references", function()
		with_kept({}, function(Focus, handles)
			for _, kept in ipairs({ {}, { focus = handles.focus }, { window = handles.window } }) do
				kept.backend, kept.snapshot = handles.backend, handles.snapshot
				helpers.assert_eq({ Focus._check_native_watch_focus(kept) }, { nil, false })
			end
			helpers.assert_eq({ Focus._check_native_watch_focus(nil) }, { nil, false })
		end)
	end)

	helpers.it("asks one by one a reader that has no grouped question", function()
		with_kept({}, function(Focus, handles)
			handles.backend.field_state = nil
			helpers.assert_eq({ Focus._check_native_watch_focus(handles) }, { RECEIPT, true })
		end)
	end)
end)

helpers.describe("retained field's counts", function()
	for question, method in pairs({ selection_length = "_native_watch_selection_length", caret_offset = "_native_watch_caret_offset" }) do
		helpers.it(question .. " is a whole count, or nothing", function()
			local ask = require("platform.focus.atspi_focus")[method]
			local function count(answer)
				return ask({ focus = "field", backend = { [question] = function(node)
					helpers.assert_eq(node, "field")
					return answer
				end } })
			end
			for _, case in ipairs({ { 0, 0 }, { 1, 1 }, { 7, 7 }, { -1, nil }, { 0.5, nil }, { "7", nil } }) do
				helpers.assert_eq(count(case[1]), case[2], tostring(case[1]))
			end
			helpers.assert_nil(ask(nil))
			local reader = { [question] = function() return 3 end }
			for _, handles in ipairs({ { backend = reader }, { focus = "field" }, { focus = "field", backend = "reader" },
				{ focus = "field", backend = {} }, { focus = "field", backend = { [question] = 3 } } }) do
				helpers.assert_nil(ask(handles), helpers.inspect(handles))
			end
		end)
	end
end)
