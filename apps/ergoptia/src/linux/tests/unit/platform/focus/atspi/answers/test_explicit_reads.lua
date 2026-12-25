--- tests/unit/platform/focus/atspi/answers/test_explicit_reads.lua

--- ==============================================================================
--- MODULE: Explicit Selection and Context Reads Tests
--- DESCRIPTION:
--- The bounded helper reads the text of the exact field that was asked, checks
--- that it still holds the focus afterwards, and never reads a password. The
--- context names the process that owns the active window.
--- ==============================================================================

local helpers = require("tests.helpers")
local Library = require("tests.support.platform.atspi_answers_library")

local LARGEST = require("ai.engine.policy.process_limits").defaults().max_output_bytes
local ASKED = { bus = ":1.9", path = "/field", role = 61 }

--- A desktop whose focused field holds "The quick fox" with "quick" selected.
local function desktop(changes, window_fields)
	local fields = { role = 61, focused = true, bus = ":1.9", path = "/field",
		text = { content = "The quick fox", caret = 9, selections = { { 4, 9 } } } }
	for key, value in pairs(changes or {}) do fields[key] = value end
	local field = Library.node(fields)
	local root, window = Library.desktop(field, window_fields)
	return root, field, window
end

--- Reads the selection of a desktop for the asked field.
--- @param options table { expected, span, context_chars, prepare, field, window }
--- @return table answers
--- @return table native
local function select_from(options)
	local root, field, window = desktop(options.field, options.window)
	local answers, used
	Library.with_focus(root, function(Focus, native)
		if options.prepare then options.prepare(native, field, window) end
		answers = { Focus._get_native_selection_snapshot(options.expected or ASKED, options.span, options.context_chars) }
		used = native
	end)
	return answers, used, field, window
end

helpers.describe("explicit selection read", function()
	helpers.it("reads the exact field that was asked, then checks it afresh", function()
		local answers, native, field, window = select_from({})
		helpers.assert_eq(answers[1], { role = 61, bus = ":1.9", path = "/field", first = 4, last = 9, text = "quick" })
		helpers.assert_eq({ answers[2], answers[4] }, { true })
		helpers.assert_true(native.cleared[1] == field and native.cleared[2] == window, "old answers are dropped before the check")
	end)

	helpers.it("reads no text of another field, nor of a password", function()
		local cases = { { expected = { bus = ":1.8", path = "/field", role = 61 } }, { expected = { bus = ":1.9", path = "/other", role = 61 } },
			{ expected = { bus = ":1.9", path = "/field", role = 79 } }, { expected = { bus = ":1.9", path = "/field", role = 40 }, field = { role = 40 } },
			{ window = { active = false } }, { field = { focused = false } }, { expected = ":1.9" } }
		for index, case in ipairs(cases) do
			local answers, native = select_from(case)
			helpers.assert_eq(answers, { nil, false }, "case " .. index)
			helpers.assert_nil(native.calls.atspi_accessible_get_text_iface, "case " .. index)
		end
	end)

	helpers.it("reads nothing when several windows are active", function()
		local first, field = desktop()
		first.children[2] = Library.node({ Library.node({ active = true }) })
		Library.with_focus(first, function(Focus, native)
			helpers.assert_eq({ Focus._get_native_selection_snapshot(ASKED) }, { nil, false })
			helpers.assert_eq({ Focus._get_native_context_snapshot() }, { nil, false })
			helpers.assert_eq(native.references[field], 0)
		end)
		Library.with_focus((desktop()), function(Focus)
			helpers.assert_eq({ Focus._get_native_selection_snapshot(nil) }, { nil, false }, "no field was asked about")
		end)
	end)

	helpers.it("answers nothing when the field changed while it was read", function()
		for _, change in ipairs({ function(field) field.states = 0 end, function(_, window) window.states = 0 end, function(field) field.role = 40 end }) do
			local answers = select_from({ prepare = function(native, field, window)
				native.before.atspi_text_get_text = function() change(field, window) end
			end })
			helpers.assert_eq({ answers[1], answers[2], answers[4] }, { nil, true })
		end
	end)

	helpers.it("says why there is none, with the text at the caret when it was asked for", function()
		local empty = { content = "The quick fox", caret = 9 }
		helpers.assert_eq((select_from({ field = { text = empty } })), { nil, true, "no_selection" })
		helpers.assert_eq((select_from({ field = { text = empty }, context_chars = 3 })),
			{ nil, true, "no_selection", { before = "ick", after = " fo", cut_before = true, cut_after = true } })
		local long = { content = "x", caret = 9, selections = { { 0, LARGEST + 1 } } }
		helpers.assert_eq((select_from({ field = { text = long }, context_chars = 3 })), { nil, true, "too_long" })
	end)

	helpers.it("answers nothing when a call raises", function()
		local answers = select_from({ context_chars = 3, prepare = function(native)
			native.before.atspi_accessible_get_text_iface = function() error("wrong argument type") end
		end })
		helpers.assert_eq(answers, { nil, false, "selection_unavailable" })
	end)
end)

helpers.describe("explicit read of an inserted span", function()
	helpers.it("takes an exact range within the limit, and no other", function()
		local text = { content = "The quick fox", caret = 9 }
		helpers.assert_eq((select_from({ field = { text = text }, span = { first = 4, last = 9 } }))[1].text, "quick")
		local start = { content = "The quick fox", caret = 1 }
		helpers.assert_eq((select_from({ field = { text = start }, span = { first = 0, last = 1 } }))[1].text, "T")
		local long = { content = ("x"):rep(LARGEST + 1), caret = LARGEST + 1 }
		helpers.assert_eq(#(select_from({ field = { text = long }, span = { first = 1, last = LARGEST + 1 } }))[1].text, LARGEST)
		for _, span in ipairs({ "4-9", { last = 9 }, { first = 4 }, { first = "4", last = 9 }, { first = 4, last = "9" }, { first = -1, last = 9 },
			{ first = 4.5, last = 9 }, { first = 4, last = 8.5 }, { first = 9, last = 9 }, { first = 9, last = 4 }, { first = 0, last = LARGEST + 1 } }) do
			local answers, native = select_from({ field = { text = long }, span = span })
			helpers.assert_eq(answers, { nil, false }, helpers.inspect(span))
			helpers.assert_nil(native.calls.atspi_get_desktop, "a wrong range asks nothing")
		end
	end)
end)

--- Reads the context of a desktop whose window belongs to a process.
--- @param pid number
--- @param stream table|false|nil What opening the process name gives; nil opens the real one.
--- @param prepare function|nil Receives the stand-in and the adapter.
--- @return table answers
--- @return string[] opened
local function context(pid, stream, prepare)
	local answers, opened = nil, {}
	local original = io.open
	Library.with_focus((desktop(nil, { pid = pid })), function(Focus, native)
		if prepare then prepare(native, Focus) end
		io.open = function(path, mode)
			if not path:match("^/proc/") then return original(path, mode) end
			opened[#opened + 1] = path .. " " .. mode
			return stream or nil
		end
		local called, snapshot, conclusive = pcall(Focus._get_native_context_snapshot)
		io.open = original
		assert(called, snapshot)
		answers = { snapshot, conclusive }
	end)
	return answers, opened
end

--- A process name stream.
local function stream(text, closed)
	local result = { closes = 0, read = function(_, format) assert(format == "*a", "the whole record is read"); return text end }
	function result.close()
		result.closes = result.closes + 1
		if closed == "raises" then error("injected close failure") end
		if closed == nil then return true end
		return closed
	end
	return result
end

helpers.describe("explicit context read", function()
	helpers.it("names the process and the window that own the field", function()
		local record = stream("editor\n")
		local answers, opened = context(1, record)
		helpers.assert_eq(answers, { { role = 61, attributes = {}, active_scope = true, native_bus_name = ":1.9", native_object_path = "/field",
			process_id = 1, app_id = "editor", window_title = "Window", window_bus_name = ":1.8", window_object_path = "/window" }, true })
		helpers.assert_eq(opened, { "/proc/1/comm r" })
		helpers.assert_eq(record.closes, 1)
	end)

	helpers.it("answers nothing without a readable process name", function()
		for index, record in ipairs({ false, stream(nil), stream(5), stream(""), stream("\n"), stream("editor\n", false), stream("editor\n", "raises") }) do
			helpers.assert_eq((context(4321, record)), { nil, false }, "stream " .. index)
			if record then helpers.assert_eq(record.closes, 1, "stream " .. index) end
		end
	end)

	helpers.it("opens no process name without a process or a window", function()
		local function refused(pid, prepare, message)
			local answers, opened = context(pid, stream("editor\n"), prepare)
			helpers.assert_eq({ answers, opened }, { { nil, false }, {} }, message)
		end
		refused(nil, nil, "no process")
		refused(-5, nil, "an invalid process")
		refused(4321, function(native) native.faults.atspi_accessible_get_process_id = { keep = true } end, "a failed answer")
		refused(4321, function(native) native.faults.atspi_accessible_get_name = { nth = 2 } end, "no window name")
		refused(4321, function(native) native.before.atspi_accessible_get_process_id = function() error("wrong argument type") end end, "a call that raises")
		for _, pid in ipairs({ 0, -1, 1.5, "7", false }) do
			refused(4321, function(_, Focus)
				local _, _, handles = Focus._get_native_watch_snapshot()
				Focus._release_native_watch_focus(handles)
				handles.backend.process_id = function() return pid end
			end, "process " .. tostring(pid))
		end
	end)
end)
