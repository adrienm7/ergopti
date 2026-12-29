--- tests/unit/ai/engine/local_servers/test_model_download_look_alikes.lua

--- ==============================================================================
--- MODULE: Ollama Model Download Replaced And Finished Pulls
--- DESCRIPTION:
--- What a shutdown shows and answers once its pull has ended, has lost its
--- place to another one, or cannot word its own cancellation.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ollama_pull_mutation_world")

local eq = helpers.assert_eq
local WINDOW = "updater.ui.download_window.bridge"
local I18N = "core.i18n.engine.i18n"

local function case(name, body)
	helpers.it(name, function() World.run(body) end)
end

--- Runs a body while every translation goes through `get`.
local function with_translation(get, body)
	local i18n = require(I18N)
	local original = i18n.get
	i18n.get = function(key) return get(original, key) end
	local ok, err = pcall(body)
	i18n.get = original
	if not ok then error(err, 0) end
end

--- Asks for another pull whose window does not open: the old window, which
--- would not close, keeps its session.
local function replace_without_window(world)
	local window = package.loaded[WINDOW]
	local show = window.show
	window.show = function() return nil end
	eq(world.start(nil, nil, nil, "other:1b"), false)
	window.show = show
end

--- A failed pull whose retry was refused, its transport having stopped
--- confirming that it is closed for one read.
local function refused_retry(world, admission)
	local reads = nil
	world.on_post = function(pull)
		function pull.op:is_settled()
			if reads then
				reads = reads + 1
				if reads == 2 then return false end
			end
			return self.closed
		end
	end
	helpers.assert_true(world.start(admission))
	world.answer({ ok = false })
	eq(#world.window.completions, 1)
	reads = 0
	eq(world.Download.retry(), false)
	eq(#world.pulls, 1)
end





-- =================================
-- =================================
-- ======= 1/ Finished pulls =======
-- =================================
-- =================================

helpers.describe("Ollama model download: the shutdown of a finished pull", function()
	for _, ending in ipairs({ { name = "failure", ok = false }, { name = "success", ok = true } }) do
		case("leaves its " .. ending.name .. " in the window instead of a cancellation", function(world)
			helpers.assert_true(world.start())
			if ending.ok then world.pulls[1].chunk('{"status":"success"}\n') end
			world.answer({ ok = ending.ok })
			eq(world.Download.shutdown(), true)
			eq(#world.window.completions, 1, "the outcome is not announced twice")
			eq(world.window.completions[1][2], ending.ok)
			eq(world.window.retired_session, 11)
		end)
	end

	case("asks the consent once for an answer repeated after a refused retry", function(world)
		local asked = 0
		refused_retry(world, function() asked = asked + 1; return true end)
		asked = 0
		world.pulls[1].done({ ok = false })
		eq(asked, 1)
		eq(#world.window.completions, 1)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Replaced pulls ========
-- ==================================
-- ==================================

helpers.describe("Ollama model download: a pull replaced during its own shutdown", function()
	case("writes no cancellation when it is replaced while the message is worded", function(world)
		refused_retry(world)
		local replaced = false
		with_translation(function(get, key)
			if not replaced then
				replaced = true
				replace_without_window(world)
			end
			return get(key)
		end, function() eq(world.Download.shutdown(), false) end)
		eq(replaced, true)
		eq(#world.window.completions, 1, "only the failure was shown")
		eq(world.window.retire_calls, nil)
	end)

	case("does not retire the window when it is replaced while the message is shown", function(world)
		refused_retry(world)
		world.window.during_complete = function()
			world.window.during_complete = nil
			replace_without_window(world)
		end
		eq(world.Download.shutdown(), false)
		eq(#world.window.completions, 2)
		eq(world.window.retire_calls, nil)
	end)

	case("does not report itself canceled when it is replaced while its window retires", function(world)
		local notices = 0
		helpers.assert_true(world.start(nil, nil, function() notices = notices + 1 end))
		world.answer({ ok = false })
		setmetatable(world.window, { __newindex = function(window, key, value)
			rawset(window, key, value)
			if key == "retire_calls" then replace_without_window(world) end
		end })
		eq(world.Download.shutdown(), false)
		eq(world.window.retire_calls, 1)
		eq(notices, 0)
		eq(World.count(world.lines, "info", "canceled"), 0)
	end)
end)

helpers.describe("Ollama model download: the answer of a cancel that let another pull start", function()
	for _, state in ipairs({ "runs", "failed" }) do
		case("is false while the new pull " .. state, function(world)
			world.on_post = function(pull)
				world.on_post = nil
				function pull.op:cancel()
					helpers.assert_true(world.start(nil, nil, nil, "other:1b"))
					if state == "failed" then world.answer({ ok = false }) end
					return true
				end
			end
			helpers.assert_true(world.start())
			world.answer({ ok = false })
			eq(world.Download.cancel(), false)
			eq(#world.pulls, 2)
			eq(world.Download.is_active(), state == "runs")
		end)
	end
end)





-- =======================================
-- =======================================
-- ======= 3/ Unreadable messages ========
-- =======================================
-- =======================================

helpers.describe("Ollama model download: a cancellation message that cannot be read", function()
	case("shows no raw error, and the shutdown ends once the message is readable", function(world)
		helpers.assert_true(world.start())
		with_translation(function() error("locale unreadable") end, function()
			eq(world.Download.shutdown(), false)
			eq(#world.window.completions, 0)
			eq(world.Download.is_active(), true)
		end)
		eq(world.Download.shutdown(), true)
		eq(world.window.completions[1][3], require(I18N).get("ollama.download_cancelled"))
	end)
end)
