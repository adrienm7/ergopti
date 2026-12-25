--- tests/unit/hotstrings/engine/injector/test_inline_completion_erase.lua

--- ==============================================================================
--- MODULE: Regression — an address bar's inline completion eats one Backspace
--- DESCRIPTION:
--- In a browser address bar, « abc » shows « abc|def.com » with the completed
--- suffix selected. The expansion's first Backspace only cleared that
--- selection, so « abc★ » left « ab » before the output (maintainer, macOS,
--- 2026-12-09; fixed on macOS and Windows first). On Linux every erase of a
--- replacement, a template's included, now asks the inline completion port
--- once, and the resident focus worker answers the selected length (offsets,
--- never text) only to a selection request.
--- ==============================================================================

local helpers = require("tests.helpers")
local EvdevCodes = require("platform.input.evdev_codes")

local LAYOUT = {
	["B"] = { keycode = 48, level = 2, mods = { "shift" } },
	["o"] = { keycode = 24, level = 1, mods = {} },
}

--- Loads the injector over a recording channel, with no pause.
--- @return table injector, table channel
local function load()
	package.loaded["layouts.adapters.xkb_capture"] = nil
	local Capture = require("layouts.adapters.xkb_capture")
	Capture.caps_locked = function() return false end
	local layout = helpers.load_module("layouts.adapters.keyboard_layout")
	layout._set_table_for_test(LAYOUT)
	local channel = { emitted = {} }
	channel.is_open = function() return true end
	channel.emit = function(code, value)
		channel.emitted[#channel.emitted + 1] = { code = code, value = value }
		return true
	end
	channel.sync = function() return true end
	package.loaded["hotstrings.engine.injector"] = nil
	local injector = require("hotstrings.engine.injector")
	injector._set_uinput(channel)
	injector._set_nanosleep_for_test(function() end)
	injector.set_erase_pacing(function() return false end)
	return injector, channel
end

local function done()
	package.loaded["layouts.adapters.xkb_capture"] = nil
	package.loaded["hotstrings.engine.injector"] = nil
end

--- Counts the Backspace presses a channel received.
--- @param channel table
--- @return integer
local function backspaces(channel)
	local count = 0
	for _, event in ipairs(channel.emitted) do
		if event.code == EvdevCodes.KEY_BACKSPACE and event.value == 1 then count = count + 1 end
	end
	return count
end

--- Installs a port answering `length` and counting its calls.
--- @return function calls
local function port(injector, length)
	local calls = 0
	helpers.assert_true(injector.set_inline_completion(function() calls = calls + 1; return length end))
	return function() return calls end
end

helpers.describe("injector: an inline completion is cleared before the trigger (inline-completion-erase)", function()
	helpers.it("(inline-completion-erase) erases the whole trigger of an address bar that selected a completion", function()
		local injector, channel = load()
		local calls = port(injector, 7)
		helpers.assert_true(injector.inject(4, "Bo").ok)
		helpers.assert_eq(backspaces(channel), 5, "one more Backspace for the selection")
		helpers.assert_eq(calls(), 1, "asked once per replacement")
		done()
	end)

	helpers.it("(inline-completion-erase) keeps the exact count in a field with nothing selected", function()
		local injector, channel = load()
		port(injector, 0)
		helpers.assert_true(injector.inject(3, "Bo").ok)
		helpers.assert_eq(backspaces(channel), 3)
		done()
	end)

	helpers.it("(inline-completion-erase) asks nothing for an output that erases nothing", function()
		local injector, channel = load()
		local calls = port(injector, 5)
		helpers.assert_true(injector.inject(0, "Bo").ok)
		helpers.assert_eq(backspaces(channel), 0)
		helpers.assert_eq(calls(), 0, "no focus read without an erase")
		done()
	end)

	helpers.it("(inline-completion-erase) counts the selection on every erase path, a template's included", function()
		local cases = {
			{ "inject_fields", function(injector) return injector.inject_fields(3, { "B", "o" }) end },
			{ "inject_tokens", function(injector) return injector.inject_tokens(3, { { kind = "text", value = "Bo" } }) end },
			{ "inject_template", function(injector) return injector.inject_template(3, { { text = "Bo" } }) end },
		}
		for _, case in ipairs(cases) do
			local injector, channel = load()
			local calls = port(injector, 7)
			helpers.assert_true(case[2](injector).ok, case[1])
			helpers.assert_eq(backspaces(channel), 4, case[1] .. " clears the selection first")
			helpers.assert_eq(calls(), 1, case[1] .. " asks once")
			done()
		end
	end)

	helpers.it("erases the exact count when the port fails", function()
		local injector, channel = load()
		injector.set_inline_completion(function() error("focus unreadable") end)
		helpers.assert_true(injector.inject(3, "Bo").ok)
		helpers.assert_eq(backspaces(channel), 3)
		done()
	end)

	helpers.it("refuses a port that is not a function", function()
		local injector = load()
		helpers.assert_eq(injector.set_inline_completion(7), false)
		done()
	end)
end)

helpers.describe("daemon: only a known browser is asked (inline-completion-erase)", function()
	helpers.it("(inline-completion-erase) names the browsers by application id", function()
		local WordReset = helpers.fresh_module("hotstrings.engine.word_reset")
		helpers.assert_true(WordReset.is_browser_app("firefox"))
		helpers.assert_true(WordReset.is_browser_app("org.mozilla.firefox"))
		helpers.assert_true(WordReset.is_browser_app("Google-chrome"))
		helpers.assert_eq(WordReset.is_browser_app("gedit"), false)
		helpers.assert_eq(WordReset.is_browser_app(nil), false)
	end)

	helpers.it("(inline-completion-erase) the daemon's port reads the worker only for a browser", function()
		local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
		local source = file:read("*a"); file:close()
		local body = source:match("injector%.set_inline_completion%(function%(%)(.-)\n\tend%)")
		helpers.assert_true(body ~= nil, "the daemon installs the inline completion port")
		helpers.assert_true(body:find("WordReset.is_browser_app(_cached_app_id)", 1, true) ~= nil
			and body:find("selection_length(", 1, true) ~= nil, "a browser check guards the worker read")
	end)
end)

helpers.describe("focus worker: the selected length answers a selection request only (inline-completion-erase)", function()
	--- Connects the actual parent watcher to the actual worker bodies.
	local function watcher_fixture()
		local Json = require("core.text.engine.json")
		local worker = require("tests.support.platform.focus_watch_worker_fixture").new()
		local next_message = 1
		local operation = { started = true }
		function operation:is_running() return true end
		function operation:is_settled() return false end
		function operation:on_settled() end
		function operation:cancel() return false end
		local transport = {}
		function transport.command() return "controlled-resident-worker", {} end
		function transport.cleanup() return true end
		function transport.close() return true end
		function transport.read()
			local message = worker.messages[next_message]
			if not message then return nil, "again" end
			next_message = next_message + 1
			return Json.encode(message) .. "\n"
		end
		function transport.request(request, selection)
			if selection == true then worker.request_selection(request) else worker.request(request) end
			worker.publish()
			return true
		end
		local watch = require("platform.focus.atspi_focus_watch").new({
			now_ms = function() return worker.now end, create_transport = function() return transport end,
			start_process = function() return operation end,
			pause = function() worker.now = worker.now + 1; worker.publish() end,
		})
		assert(watch.start()); worker.ready(); assert(watch.pump())
		return watch, worker
	end

	helpers.it("(inline-completion-erase) answers the focused field's selected length, never its text", function()
		local watch, worker = watcher_fixture()
		worker.fields.A.selected = 7
		helpers.assert_eq(watch.selection_length(), 7)
		local last = worker.messages[#worker.messages]
		helpers.assert_eq(last.selected, 7)
		helpers.assert_eq(last.text, nil, "the private pipe carries a count only")
		worker.fields.A.selected = 0
		helpers.assert_eq(watch.selection_length(), 0)
		watch.stop()
	end)

	helpers.it("(inline-completion-erase) an ordinary barrier reads no selection", function()
		local watch, worker = watcher_fixture()
		worker.fields.A.selected = 7
		local reads = worker.selection_reads
		helpers.assert_true(watch.barrier() ~= nil)
		helpers.assert_eq(worker.selection_reads, reads, "a key's barrier pays no text interface call")
		helpers.assert_eq(worker.messages[#worker.messages].selected, nil)
		watch.stop()
	end)
end)

-- The shared vectors every driver replays, through the injector's own count.
require("tests.lua.hotstrings.inline_completion_erase_contract").register(helpers,
	require("core.fs.engine.paths").shared("tests/corpus/hotstrings/inline_completion_erase_vectors.json"),
	function(erase, selected)
		local injector = load()
		injector.set_inline_completion(function() return selected end)
		local count = injector.erase_count_for_field(erase)
		done()
		return count
	end, "Linux")
