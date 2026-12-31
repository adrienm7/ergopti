--- tests/unit/core/lifecycle/engine/test_engine_quit_confirmation.lua

--- ==============================================================================
--- MODULE: Quit Confirmation Exact Contract
--- DESCRIPTION:
--- The toggle persists the opposite choice, redraws only on success and logs what
--- happened; the question carries its texts, and each answer is logged.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The raised message without its position prefix.
local function message_of(err) return (tostring(err):gsub("^.-:%d+: ", "")) end
-- Loaded with the real logger before any case swaps the logging shim.
require("settings.engine.scope.owner")
require("settings._generated.keys")
require("menu.engine.manifest_reader")

local KEY = "script.confirm_quit"
local MODULE = "core.lifecycle.engine.shutdown.quit_confirmation"
local TAG = "lifecycle.quit_confirmation"

--- Runs a callback on a private instance over a recording logger, store and
--- script scope, then restores every slot.
local function with_module(options, callback)
	local names = { MODULE, "core.logger.engine.shim", "core.fs.adapters.storage",
		"settings.engine.scope.script_scope" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	local state = { logs = {}, store = {}, rewrites = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "error", "info", "warn", "debug" }) do
		logger[level] = function(tag, format, ...)
			state.logs[#state.logs + 1] = { level, tag, string.format(format, ...) }
		end
	end
	state.store[KEY] = options.stored
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.fs.adapters.storage"] = {
		get = function(key, default) if state.store[key] == nil then return default end return state.store[key] end,
		set = function(key, value) state.store[key] = value; return true end,
	}
	package.loaded["settings.engine.scope.script_scope"] = {
		rewrite_configured = function(path, value)
			state.rewrites[#state.rewrites + 1] = { path, value }
			return options.refuse_save ~= true
		end,
	}
	package.loaded[MODULE] = nil
	local ok, err = pcall(function() callback(require(MODULE), state) end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

local function run(Confirmation, answer)
	local seen = { asked = 0, quits = 0 }
	seen.result = Confirmation.run({
		ask = function(...)
			seen.asked = seen.asked + 1
			seen.texts = { ... }
			if type(answer) == "function" then return answer() end
			return answer
		end,
		get = function(key) return "T:" .. key end,
		quit = function() seen.quits = seen.quits + 1; return "quitting" end,
	})
	return seen
end

helpers.describe("quit confirmation toggle (engine-quit-confirmation)", function()
	helpers.it("turns the question on then off, redrawing and logging each time", function()
		with_module({}, function(Confirmation, state)
			local redraws = 0
			local function redraw() redraws = redraws + 1 end
			helpers.assert_eq(Confirmation.toggle(redraw), true)
			helpers.assert_eq(state.store[KEY], true)
			helpers.assert_eq(Confirmation.get(), true)
			helpers.assert_eq(Confirmation.toggle(redraw), true)
			helpers.assert_eq(state.store[KEY], false)
			helpers.assert_eq(redraws, 2)
			helpers.assert_eq(state.rewrites, { { KEY, true }, { KEY, false } })
			helpers.assert_eq(state.logs, { { "info", TAG, "Quit confirmation enabled." },
				{ "info", TAG, "Quit confirmation disabled." } })
			helpers.assert_eq(Confirmation.toggle(), true, "the redraw callback is optional")
		end)
	end)

	helpers.it("reports an unsaved choice without redrawing", function()
		with_module({ refuse_save = true }, function(Confirmation, state)
			local redraws = 0
			helpers.assert_eq(Confirmation.toggle(function() redraws = redraws + 1 end), false)
			helpers.assert_eq(redraws, 0)
			helpers.assert_eq(Confirmation.get(), false)
			helpers.assert_eq(state.logs, { { "error", TAG,
				"The Quit confirmation setting could not be saved; it is unchanged." } })
		end)
	end)
end)

helpers.describe("quit confirmation question (engine-quit-confirmation)", function()
	helpers.it("requires its three ports", function()
		with_module({}, function(Confirmation)
			local quits = 0
			local function quit() quits = quits + 1 end
			local function noop() end
			for _, ports in ipairs({ false, { get = noop, quit = quit }, { ask = noop, quit = quit },
					{ ask = noop, get = noop } }) do
				local ok, err = pcall(Confirmation.run, ports or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(message_of(err), "the quit confirmation needs its ask, get and quit ports")
			end
			helpers.assert_eq(quits, 0)
		end)
	end)

	helpers.it("asks with the title, the question, the title as quit label and cancel", function()
		with_module({ stored = true }, function(Confirmation, state)
			local seen = run(Confirmation, true)
			helpers.assert_eq(seen.texts,
				{ "T:dialog.quit.title", "T:dialog.quit.question", "T:dialog.quit.title", "T:common.cancel" })
			helpers.assert_eq(seen.result, "quitting")
			helpers.assert_eq(state.logs, {})
		end)
	end)

	helpers.it("logs a cancellation and keeps running on any non-true answer", function()
		for _, answer in ipairs({ false, "yes" }) do
			with_module({ stored = true }, function(Confirmation, state)
				local seen = run(Confirmation, answer)
				helpers.assert_eq(seen.quits, 0)
				helpers.assert_nil(seen.result)
				helpers.assert_eq(state.logs,
					{ { "info", TAG, "Quit cancelled by the user; the application keeps running." } })
				helpers.assert_eq(run(Confirmation, true).quits, 1, "the next click asks again")
			end)
		end
	end)

	helpers.it("quits and logs why when the question cannot open", function()
		with_module({ stored = true }, function(Confirmation, state)
			helpers.assert_eq(run(Confirmation, nil).quits, 1)
			helpers.assert_eq(run(Confirmation, function() error("no display", 0) end).quits, 1)
			helpers.assert_eq(state.logs, {
				{ "error", TAG, "The question before quitting could not open; the quit goes on: no dialog." },
				{ "error", TAG, "The question before quitting could not open; the quit goes on: no display." },
			})
		end)
	end)

	helpers.it("ignores a second click while the question is open, without leaking state", function()
		with_module({ stored = true }, function(Confirmation)
			local inner
			local outer = run(Confirmation, function() inner = run(Confirmation, true); return false end)
			helpers.assert_eq(outer.asked, 1)
			helpers.assert_eq({ inner.asked, inner.quits }, { 0, 0 })
			helpers.assert_nil(inner.result, "false would tell the user that Quit was refused")
			helpers.assert_nil(rawget(_G, "_asking"))
		end)
	end)

	helpers.it("asks only when the choice is exactly on", function()
		with_module({ stored = "yes" }, function(Confirmation)
			local seen = run(Confirmation, false)
			helpers.assert_eq(seen.asked, 0)
			helpers.assert_eq(seen.quits, 1)
		end)
	end)
end)
