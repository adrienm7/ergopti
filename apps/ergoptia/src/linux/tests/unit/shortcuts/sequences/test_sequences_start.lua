--- tests/unit/shortcuts/sequences/test_sequences_start.lua

--- ==============================================================================
--- MODULE: Shortcut Sequences Start Test (Linux)
--- DESCRIPTION:
--- What the daemon hands the double taps and sequences: they run only while the
--- shortcuts may, and a configuration that cannot be read never stops the boot.
--- ==============================================================================

local helpers = require("tests.helpers")

local SEQUENCES = "shortcuts.engine.sequences"

--- Starts them over a recorded engine.
--- @param daemon table Ports of one case, over neutral ones.
--- @param start function|nil The engine's own start.
--- @return table deps What the engine was given.
local function started(daemon, start)
	local saved, deps = package.loaded[SEQUENCES], nil
	package.loaded[SEQUENCES] = { start = start or function(given) deps = given end }
	local ports = { defer = function() end, app = function() return "editor" end, paused = function() return false end,
		blocks_text = function() return false end, enabled = function() return true end }
	for name, port in pairs(daemon) do ports[name] = port end
	local ok, err = pcall(require("shortcuts.engine.sequences_start").start, ports)
	package.loaded[SEQUENCES] = saved
	helpers.assert_true(ok, tostring(err))
	return deps
end

local function yes() return true end

helpers.describe("shortcut sequences: Linux start", function()
	helpers.it("(sequences-start) runs only while the shortcuts may", function()
		helpers.assert_eq(started({}).active(), true)
		helpers.assert_eq(started({ dry_run = true }).active(), false, "a dry run")
		helpers.assert_eq(started({ paused = yes }).active(), false, "a pause")
		helpers.assert_eq(started({ blocks_text = yes }).active(), false, "a protected field")
		helpers.assert_eq(started({ enabled = function() return false end }).active(), false, "the Shortcuts switch")
	end)

	helpers.it("(sequences-start) hands an action to the gestures and names it without them", function()
		local ran
		local deps = started({ gestures = { execute_action = function(action, binding) ran = action .. " " .. binding return true end } })
		helpers.assert_eq(deps.execute("copy", "sequence__x"), true)
		helpers.assert_eq(ran, "copy sequence__x")
		helpers.assert_eq(started({}).action_label("copy"), "copy")
	end)

	helpers.it("(sequences-start) survives a configuration that cannot be read", function()
		started({}, function() error("unreadable", 0) end)
	end)
end)
