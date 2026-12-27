--- tests/unit/keyboard/engine/onboarding_steps/karabiner_onboarding_world.lua

--- ==============================================================================
--- MODULE: Karabiner Onboarding World
--- DESCRIPTION:
--- Runs keyboard/engine/runtime/onboarding.lua in the shared installer fixture
--- and records everything a person or a maintainer can read: its log lines, its
--- notifications, its dialogs and the commands it runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding.install_fixture")
local Log = require("tests.support.onboarding.mutation_log")
local Scenario = require("tests.support.onboarding.install_scenarios")

local M = {
	CACHE_PATH = Fixture.CACHE_PATH,
	TEST_SHA = Fixture.TEST_SHA,
	TAG = "karabiner.onboarding",
	MODULE = "keyboard.engine.runtime.onboarding",
	PATHS_MODULE = "keyboard.adapters.karabiner.ke_paths",
	argument_after = Fixture.argument_after,
	tasks_for_stage = Scenario.tasks_for_stage,
	level = Log.level,
	raised = Log.raised,
}

-- Modules a scenario may replace, beyond the shared fixture's own.
local EXTRA_MODULES = {
	"core.timing.engine.timings",
	"keyboard.adapters.karabiner.ke_lifecycle",
	"onboarding.adapters.privacy_settings",
	"updater.ui.download_window",
}

--- Records the notifications, dialogs, commands and log lines of a scenario.
--- @param world table Observations; `answers` maps a command's part to its result
---   { output, ok } and `choices` holds the dialogs' answers in order.
local function record(world)
	local logger, lines = Log.new()
	local shared_logger = package.loaded["core.logger.engine.logger"]
	world.all_lines, world.lines = lines, {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		rawset(shared_logger, level, function(tag, ...)
			logger[level](tag, ...)
			if tag:sub(1, 5) ~= "core." then world.lines[#world.lines + 1] = lines[#lines] end
		end)
	end
	package.loaded["core.ui.engine.notifications"].notify = function(message, detail, kind)
		world.notices[#world.notices + 1] = { message, kind, detail }
	end
	package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
		world.dialogs[#world.dialogs + 1] = { ... }
		return table.remove(world.choices, 1)
	end }
	package.loaded["core.text.engine.utils"].shell_quote = function(value) return "'" .. value .. "'" end
	hs.host.uuid = function()
		world.uuids = world.uuids + 1
		return "ID-" .. world.uuids
	end
	local execute = hs.execute
	hs.execute = function(command)
		world.commands[#world.commands + 1] = command
		for part, answer in pairs(world.answers) do
			if command:find(part, 1, true) then
				if answer.raises then error(answer.raises, 0) end
				return answer[1], answer[2]
			end
		end
		return execute(command)
	end
end

--- Runs a scenario in a fresh world.
--- @param options table|nil The shared fixture's options, plus `answers`,
---   `choices`, and `bare` for the module as shipped: its own manifest, cache
---   path and system paths.
--- @param scenario function fn(world), whose onboarding, calls and files are the
---   fixture's.
function M.run(options, scenario)
	options = options or {}
	helpers.with_fresh_modules(EXTRA_MODULES, function()
		Fixture.with_fixture(options, function(onboarding, calls, files)
			local world = { answers = options.answers or {}, calls = calls, choices = options.choices or {}, commands = {},
				dialogs = {}, files = files, notices = {}, onboarding = onboarding, outcomes = {}, uuids = 0 }
			record(world)
			if options.bare then
				package.loaded[M.PATHS_MODULE] = nil
				package.loaded[M.MODULE] = nil
				if options.before_load then options.before_load(world) end
				world.onboarding = require(M.MODULE)
			end
			scenario(world)
		end)
	end)
end

--- Starts an install and keeps its outcomes in the world.
--- @param world table Scenario world.
--- @return any started
function M.install(world)
	return world.onboarding.install_karabiner_elements(function(ok, detail)
		world.outcomes[#world.outcomes + 1] = { ok, detail }
	end)
end

--- The newest task of one stage.
--- @param world table Scenario world.
--- @param stage string download | checksum | mount | install.
--- @return table task
function M.task(world, stage)
	local tasks = M.tasks_for_stage(world.calls, stage)
	return assert(tasks[#tasks], "no " .. stage .. " task was constructed")
end

local SUCCESS = {
	download = function(task) task:complete(0, "", "") end,
	checksum = function(task) task:complete(0, M.TEST_SHA .. "  partial.dmg\n", "") end,
	mount = function(task) task:complete(0, "/dev/disk9\tApple_HFS\t/Volumes/Karabiner Test\n", "") end,
	install = function(task) task:complete(0, "", "") end,
}

--- Completes one stage with success.
--- @param world table Scenario world.
--- @param stage string download | checksum | mount | install.
function M.succeed(world, stage)
	SUCCESS[stage](M.task(world, stage))
end

--- Starts an install and completes every stage before the requested one.
--- @param world table Scenario world.
--- @param stage string Stage left running.
--- @return table task
function M.advance(world, stage)
	helpers.assert_eq(M.install(world), true)
	for _, before in ipairs({ "download", "checksum", "mount", "install" }) do
		if before == stage then break end
		M.succeed(world, before)
	end
	return M.task(world, stage)
end

--- Asserts the last log line.
--- @param world table Scenario world.
--- @param level string Expected level.
--- @param message string Expected message.
function M.assert_last_line(world, level, message)
	helpers.assert_eq(world.lines[#world.lines], level .. "|" .. M.TAG .. "|" .. message)
end

--- Asserts one log line is present, by its start: a traceback may follow it.
--- @param world table Scenario world.
--- @param level string Expected level.
--- @param start string Expected start of the message.
function M.assert_logged(world, level, start)
	local wanted = level .. "|" .. M.TAG .. "|" .. start
	for _, line in ipairs(world.lines) do
		if line:sub(1, #wanted) == wanted then return end
	end
	helpers.assert_eq(world.lines, wanted, "the line is missing")
end

--- Asserts no log line of a level starts with a message.
--- @param world table Scenario world.
--- @param level string Level.
--- @param start string Start of the message.
function M.assert_not_logged(world, level, start)
	local unwanted = level .. "|" .. M.TAG .. "|" .. start
	for _, line in ipairs(world.lines) do
		helpers.assert_true(line:sub(1, #unwanted) ~= unwanted, "unexpected line: " .. line)
	end
end

return M
