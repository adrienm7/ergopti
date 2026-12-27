--- tests/unit/shortcuts/actions/test_action_input_boundaries.lua

--- ==============================================================================
--- MODULE: Action Input Boundaries Tests (Linux)
--- DESCRIPTION:
--- What the action modules do with inputs their callers rarely send: how often a
--- selection reads the environment, how two window identities are told apart,
--- and what a non-string action id costs.
--- ==============================================================================

local helpers = require("tests.helpers")

local OpenTarget = require("shortcuts.engine.open_target")

--- Runs `body` with the given modules in package.loaded, then restores them.
local function with_modules(modules, body)
	local saved = {}
	for name, stub in pairs(modules) do
		saved[name] = package.loaded[name]
		package.loaded[name] = stub
	end
	local ok, err = pcall(body)
	for name in pairs(modules) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

helpers.describe("open target environment reads", function()
	helpers.it("reads the environment once for a selection without sentence punctuation", function()
		for _, text in ipairs({ "$DIR/notes", "~/notes" }) do
			local reads = 0
			local found = OpenTarget.classify(text, function()
				reads = reads + 1
				return "/home/reader" .. reads
			end)
			helpers.assert_eq(reads, 1, text)
			helpers.assert_eq(found.target, "/home/reader1/notes", text)
			helpers.assert_nil(found.exact_path, text)
		end
	end)
end)

helpers.describe("file manager window identity (Linux)", function()
	--- Captures a file manager identified by one native answer, then reads it
	--- again as another: the retained check must refuse the second window.
	local function still_admitted(first, second)
		local current = first
		local admitted
		with_modules({
			["platform.focus.window_info"] = { focused_snapshot = function()
				return { appId = "nautilus" }, current.identity
			end },
			["platform.focus.atspi_focus"] = { get_context_snapshot = function()
				return { app_id = "nautilus", window_bus_name = current.bus, window_object_path = current.path }, true
			end },
		}, function()
			local Subject = require("shortcuts.engine.open_selection")
			Subject._set_deps_for_test(nil)
			local check = Subject.capture_file_manager()
			helpers.assert_eq(check(), true, "the captured window is admitted")
			current = second
			admitted = check()
		end)
		return admitted
	end

	helpers.it("never takes a native identity for an accessibility one", function()
		helpers.assert_eq(still_admitted({ bus = ":1.5", path = "/window/1" },
			{ identity = ":1.5:/window/1" }), false)
	end)

	helpers.it("keeps the bus name and the object path of a window apart", function()
		helpers.assert_eq(still_admitted({ bus = ":1.1", path = "1/window" },
			{ bus = ":1.11", path = "/window" }), false)
	end)
end)

helpers.describe("actions that run while paused (Linux)", function()
	helpers.it("answers a non-string action id without reading the catalogue", function()
		with_modules({
			["shortcuts.engine.script_chords"] = { catalogue = function()
				error("the catalogue is not read")
			end },
		}, function()
			local Subject = helpers.fresh_module("shortcuts.engine.script_actions")
			helpers.assert_eq(Subject.runs_while_paused(nil), false)
			helpers.assert_eq(Subject.runs_while_paused(7), false)
		end)
	end)
end)
