--- tests/unit/menu/ui/builder/test_menu_watchers_guards_mut.lua

--- ==============================================================================
--- MODULE: Menu Watcher Input Guards
--- DESCRIPTION:
--- Covers the watcher inputs of a type nothing should send: a native candidate
--- that answers the methods without being an object, and a path that is no text.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.builder_recorder_mut")

local MODULE = "menu.ui.builder.watchers"

--- Runs a body over fresh watchers whose native constructors answer `candidate`.
--- @param candidate any
--- @param body function Receives (watchers, recorder).
local function with_candidate(candidate, body)
	local recorder = Recorder.new("menu_watchers")
	local function construct() return candidate end
	Recorder.with_hs({ pathwatcher = { new = construct }, distributednotifications = { new = construct } }, function()
		Recorder.with_modules({ MODULE, "core.timing.engine.timings" },
			{ ["core.logger.engine.logger"] = recorder.logger }, function()
				helpers.provide_timings()
				body(require(MODULE), recorder)
			end)
	end)
end

--- Starts a source watcher with these self-written files.
local function start(watchers, self_written)
	return watchers.start_config_watcher("/base/", function() return true end, function() return 0 end, {}, nil, self_written)
end

helpers.describe("menu watcher: inputs of the wrong type", function()
	helpers.it("refuses a function as a native watcher even when it answers the methods", function()
		local candidate = function() end
		local previous = debug.getmetatable(candidate)
		debug.setmetatable(candidate, { __index = { start = function(self) return self end, stop = function() end } })
		local ok, detail = pcall(with_candidate, candidate, function(watchers, recorder)
			helpers.assert_eq(start(watchers), nil)
			helpers.assert_eq(watchers.start_theme_watcher(function() end), nil)
			helpers.assert_eq(recorder.take(), {
				"error menu_watchers: Failed to create config pathwatcher for '/base/': malformed watcher.",
				"error menu_watchers: Failed to create theme watcher: malformed watcher." })
		end)
		debug.setmetatable(candidate, previous)
		if not ok then error(detail, 0) end
	end)

	helpers.it("starts over a self-written list with a value that is no path", function()
		local candidate = { start = function(self) return self end, stop = function() end }
		with_candidate(candidate, function(watchers)
			-- Not a number: no table accepts it as a key.
			local owner = start(watchers, { 0 / 0, "/base/config.toml" })
			helpers.assert_eq(type(owner), "table")
			helpers.assert_eq(owner:stop(), true)
		end)
	end)
end)
