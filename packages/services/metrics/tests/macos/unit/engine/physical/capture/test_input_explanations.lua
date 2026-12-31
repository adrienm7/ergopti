--- tests/unit/metrics/engine/physical/capture/test_input_explanations.lua

--- ==============================================================================
--- MODULE: What The Capture Owner Says About A Bad Input (macOS)
--- DESCRIPTION:
--- A setup mistake stops the physical count before it begins. Without the exact
--- reason a maintainer would only see that keys are no longer counted.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

--- Asserts that a call raises an error whose text holds `expected`.
local function raises(expected, call, ...)
	local ok, message = pcall(call, ...)
	helpers.assert_eq(ok, false, expected)
	helpers.assert_true(tostring(message):find(expected, 1, true) ~= nil, expected .. " | " .. tostring(message))
end

--- Builds `count` valid arguments.
local function arguments(count)
	local list = {}
	for index = 1, count do list[index] = "--flag" .. index end
	return list
end

helpers.describe("native ports the capture owner refuses", function()
	helpers.it("names what was wrong and stays uninitialized", function()
		local function port(name, value)
			return function(controls)
				controls.dependencies[name] = value
				return controls.dependencies
			end
		end
		local media = { resolve = print, is_known = print, emit = print }
		for expected, ports in pairs({
			["Missing physical capture native ports"] = function() return nil end,
			["Missing physical capture port: spawn"] = port("spawn", nil),
			["Invalid physical baseline observer"] = port("baseline_ready", "observer"),
			["Invalid physical verdict observer"] = port("on_verdict", "observer"),
			["Invalid physical capture media capability"] = port("media", "media"),
			["Missing physical capture media port: emit_release"] = port("media", media),
		}) do
			with_capture(function(capture, _, controls)
				raises(expected, capture.init, ports(controls))
				helpers.assert_eq(capture.status(), { state = "uninitialized", settled = true })
			end)
		end
	end)
end)

helpers.describe("start options the capture owner refuses", function()
	helpers.it("needs its ports before any start", function()
		with_capture(function(capture, observed, controls)
			raises("Physical capture owner is not initialized", capture.start, controls.options)
			helpers.assert_eq(observed.spawns, {})
		end)
	end)

	helpers.it("names the wrong one and runs no native task", function()
		local pinned = "Missing pinned physical executable requirement"
		local argument = "Invalid physical capture argument"
		for _, case in ipairs({
			{ "Physical capture requires an absolute executable", "executable", "runtime/karabiner_cli" },
			{ pinned, "requirement", nil }, { pinned, "requirement", "" }, { pinned, "requirement", 12 },
			{ pinned, "requirement", "certificate\nleaf" }, { pinned, "requirement", "certificate\0leaf" },
			{ argument, "arguments", { 25 } }, { argument, "arguments", { "--hs274\0capture" } },
			{ "Invalid physical integer", "arguments", arguments(257) },
			{ "Invalid physical capture batch_limit", "batch_limit", 0 },
			{ "Invalid physical capture frame_limit", "frame_limit", 1.5 },
		}) do
			with_capture(function(capture, observed, controls)
				capture.init(controls.dependencies)
				controls.options[case[2]] = case[3]
				raises(case[1], capture.start, controls.options)
				helpers.assert_eq({ #observed.spawns, capture.status().state }, { 0, "idle" })
			end)
		end
		with_capture(function(capture, _, controls)
			capture.init(controls.dependencies)
			raises("Missing physical capture options", capture.start, nil)
		end)
	end)

	helpers.it("accepts the smallest and the largest ones", function()
		for _, case in ipairs({
			{ "arguments", {} }, { "arguments", arguments(256) }, { "batch_limit", 1 }, { "frame_limit", 1 },
		}) do
			with_capture(function(capture, observed, controls)
				capture.init(controls.dependencies)
				controls.options[case[1]] = case[2]
				helpers.assert_eq(capture.start(controls.options), true, case[1])
				helpers.assert_eq(#observed.spawns, 1)
			end)
		end
	end)
end)

helpers.describe("owners the capture refuses to bind", function()
	helpers.it("says what is missing", function()
		with_capture(function(capture, _, controls)
			raises("Missing physical history scope owner", capture.bind_history_scope, nil)
			raises("Missing managed physical source owner", capture.bind_managed_source, nil)
			helpers.assert_eq({ capture.bind_managed_source({}) }, { nil, "source_uninitialized" })
			capture.init(controls.dependencies)
			helpers.assert_eq(type(capture.bind_managed_source({})), "table")
		end)
	end)
end)
