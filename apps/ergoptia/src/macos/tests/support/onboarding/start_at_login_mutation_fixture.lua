--- tests/support/onboarding/start_at_login_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Login Startup Menu Fixture
--- DESCRIPTION:
--- Shared ports and helpers of the login startup menu behaviour tests.
--- ==============================================================================

local helpers = require("tests.helpers")


local NAME = "onboarding.ui.menu_start_at_login"
local TAG = "onboarding.ui.menu_start_at_login"
local TITLE = "menu.global.start_at_login"
local EXECUTABLE = "/fixture/" .. require("core.text._generated.identifiers").app.name

local FAKED = { NAME, "keyboard.adapters.karabiner.lease_helper", "core.process.adapters.shell_runner",
	"core.logger.engine.logger", "core.i18n.engine.i18n", "core.ui.engine.dialog_util",
	"core.ui.engine.notifications", "menu.engine.feature_notice" }

--- Builds the ports of one scenario and the log they write to.
--- @return table ctx
local function make()
	local ctx = { log = {}, workers = {}, environment = { MARK = "env" }, resolves = 0 }
	local function push(line) ctx.log[#ctx.log + 1] = line end
	ctx.push = push
	local function level(name)
		return function(tag, message, ...)
			push(name .. " " .. tag .. " " .. string.format(message, ...))
		end
	end
	ctx.deps = {
		resolver = { resolve = function()
			ctx.resolves = ctx.resolves + 1
			if ctx.missing then return nil, ctx.missing end
			return EXECUTABLE, nil, ctx.environment
		end },
		logger = { error = level("error"), warn = level("warn"), info = level("info") },
		i18n = { get = function(key) return "<" .. key .. ">" end },
		dialog = { block_alert = function(...)
			local count = select("#", ...)
			local title, body, button, other, style = ...
			helpers.assert_eq(count, 5, "the dialog takes five arguments")
			helpers.assert_eq(other, nil, "a notice has a single button")
			push("dialog " .. title .. " " .. body .. " " .. button .. " " .. style)
		end },
		notifications = { notify = function(text, body, kind)
			helpers.assert_eq(body, nil, "the notice has no body")
			push("notify " .. text .. " " .. kind)
			return true
		end },
		shell = { spawn = function(executable, args, done, stream, environment)
			local worker = { executable = executable, args = args, done = done,
				stream = stream, environment = environment, starts = 0 }
			ctx.workers[#ctx.workers + 1] = worker
			push("spawn " .. table.concat(args, " "))
			if ctx.spawn then return ctx.spawn(worker) end
			return { start = function() worker.starts = worker.starts + 1; return true end }
		end },
	}
	ctx.changed = function() push("changed") end
	return ctx
end

--- Loads a fresh module and runs the scenario with its ports.
--- @param scenario function scenario(module, ctx)
local function with_module(scenario)
	helpers.with_fresh_modules(FAKED, function()
		scenario(require(NAME), make())
	end)
end

--- Answers the latest worker.
local function answer(ctx, code, stdout)
	ctx.workers[#ctx.workers].done(code, stdout)
end

--- Clears the log and returns what it held.
local function drain(ctx)
	local log = ctx.log
	ctx.log = {}
	return log
end

local REFUSED_TOGGLE = {
	"error " .. TAG .. " Startup setting failed: native settings query was refused.",
	"dialog <" .. TITLE .. "> <dialog.start_at_login.failed> <button.ok> critical",
}

local function notice(state, kind)
	return {
		"info " .. TAG .. " Start at login changed from the menu: " .. state .. ".",
		"notify <notify.start_at_login." .. state .. "> " .. kind,
	}
end

local function join(...)
	local out = {}
	for _, list in ipairs({ ... }) do
		for _, line in ipairs(list) do out[#out + 1] = line end
	end
	return out
end

local warning = "warn " .. TAG .. " Start at login is unavailable on this system."

local dialog = "dialog <" .. TITLE .. "> <dialog.start_at_login.failed> <button.ok> informational"

local FAILED = {
	"spawn --login-startup toggle",
	"error " .. TAG .. " Startup setting failed: native worker could not start.",
	"dialog <" .. TITLE .. "> <dialog.start_at_login.failed> <button.ok> critical",
}

local refusals = {
	["spawn raises"] = function() error("spawn", 0) end,
	["spawn answers nothing"] = function() return nil end,
	["spawn answers no table"] = function() return "task" end,
	["the task has no start"] = function() return {} end,
	["start raises"] = function() return { start = function() error("start", 0) end } end,
	["start answers false"] = function() return { start = function() return false end } end,
	["start answers a truthy non-boolean"] = function() return { start = function() return 1 end } end,
	["only the settle query exists"] = function()
		return { start = function() return false end, isSettled = function() return false end }
	end,
	["only the settle subscription exists"] = function()
		return { start = function() return false end, onSettled = function() error("never subscribed", 0) end }
	end,
	["the task already settled"] = function()
		return { start = function() return false end, isSettled = function() return true end,
			onSettled = function() error("never subscribed", 0) end }
	end,
}

local observed = {
	["the task is unsettled"] = { settled = function() return false end },
	["the settle query raises"] = { settled = function() error("gone", 0) end },
	["the settle query answers a truthy non-boolean"] = { settled = function() return 1 end },
}

local M = {}

M.TAG = TAG
M.TITLE = TITLE
M.EXECUTABLE = EXECUTABLE
M.with_module = with_module
M.answer = answer
M.drain = drain
M.REFUSED_TOGGLE = REFUSED_TOGGLE
M.notice = notice
M.join = join
M.warning = warning
M.dialog = dialog
M.FAILED = FAILED
M.refusals = refusals
M.observed = observed

return M
