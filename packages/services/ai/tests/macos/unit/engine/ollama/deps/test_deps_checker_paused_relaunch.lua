--- tests/unit/ai/engine/ollama/deps/test_deps_checker_paused_relaunch.lua

--- ==============================================================================
--- MODULE: Ollama Relaunch Cut By A Second Pause
--- DESCRIPTION:
--- A resume relaunches the paused install. A second pause may land while that
--- launch is still being prepared; the next resume launches it again.
---
--- ROOT CAUSE ENCODED:
--- The callers of the paused launch were answered false although their install
--- was still due, and the launch that ended well had nobody left to tell.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

--- Publishes a pause under a new epoch.
local function pause(state)
	state.epoch, state.paused = state.epoch + 1, true
	state.owner.pause()
end

--- Publishes the resume and delivers its staged replay.
local function resume(state)
	state.epoch, state.paused = state.epoch + 1, false
	helpers.assert_true(state.owner.resume())
	F.live_timer(state, 0):fire()
end

--- Each edge pauses from inside one step of the preparation; it returns its undo.
local EDGES = {
	["the script lookup"] = function(state)
		local stat = hs.fs.attributes
		hs.fs.attributes = function(path, attribute)
			if not path:find("ensure-ollama-deps.sh", 1, true) then return stat(path, attribute) end
			pause(state)
			return nil
		end
		return function() hs.fs.attributes = stat end
	end,
	["the runtime lookup"] = function(state)
		local binary = package.loaded["ai.engine.ollama.binary"]
		local resolve = binary.resolve
		binary.resolve = function() pause(state); return resolve() end
		return function() binary.resolve = resolve end
	end,
	["a runtime lookup that finds nothing"] = function(state)
		local binary = package.loaded["ai.engine.ollama.binary"]
		local resolve = binary.resolve
		binary.resolve = function() pause(state); return nil, "no runtime" end
		return function() binary.resolve = resolve end
	end,
}

helpers.describe("an Ollama relaunch cut by a second pause", function()
	for edge, cut in pairs(EDGES) do
		helpers.it("answers its caller only once it has really run, when cut in " .. edge, function()
			F.run(nil, function(state, checker)
				local done, verdicts = F.completion()
				helpers.assert_true(checker.check_and_install_deps(done))
				pause(state)
				state.tasks[1]:complete(143)
				local undo = cut(state)
				resume(state)
				undo()
				helpers.assert_eq(#state.tasks, 1, "the paused relaunch started nothing")
				helpers.assert_eq(verdicts, {}, "a paused relaunch has no verdict yet")
				resume(state)
				helpers.assert_eq(#state.tasks, 2)
				state.tasks[2]:complete(1)
				helpers.assert_eq(verdicts, { false }, "one verdict, from the real run")
			end)
		end)
	end
end)
