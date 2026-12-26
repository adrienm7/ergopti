--- tests/unit/ai/engine/ollama/deps/test_deps_checker_stream_pause.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Stream Revocation
--- DESCRIPTION:
--- A pause can arrive inside any window call the checker makes for a script
--- line. Nothing may be written, claimed or reported as consumed afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

--- Starts a bootstrap, opens its window when `opened`, then hands over.
local function running(opened, body)
	F.run(nil, function(state, checker)
		helpers.assert_true(checker.check_and_install_deps(nil))
		local task = state.tasks[1]
		if opened then task:chunk("OLLAMA_INSTALLING\n", "") end
		state.ui = {}
		body(state, task)
	end)
end

--- Pauses the script from inside the next window call of one name.
local function pause_inside(state, name)
	state.hooks[name] = function() state.paused = true end
end

helpers.describe("Ollama checker output revoked by a pause", function()
	helpers.it("consumes nothing once paused", function()
		running(true, function(state, task)
			state.paused = true
			helpers.assert_eq(task:chunk("line\nOLLAMA_DOWNLOAD_PROGRESS 3\nOLLAMA_VERIFIED\n", ""), false)
			helpers.assert_eq(state.ui, {})
		end)
	end)

	local lines = {
		{ name = "a progress line", stdout = "OLLAMA_DOWNLOAD_PROGRESS 3\n", stderr = "" },
		{ name = "an ordinary line", stdout = "line\n", stderr = "" },
		{ name = "an error-stream line", stdout = "", stderr = "line\n" },
	}
	for _, case in ipairs(lines) do
		helpers.it("refuses " .. case.name .. " when the pause arrives mid-chunk", function()
			running(true, function(state, task)
				-- The first line's detail write pauses; the next line must go nowhere.
				pause_inside(state, "set_detail")
				local stdout, stderr = case.stdout, case.stderr
				if stderr ~= "" then
					stderr = "first\n" .. stderr
				else
					stdout = "first\n" .. stdout
				end
				helpers.assert_eq(task:chunk(stdout, stderr), false)
				helpers.assert_eq(F.writes(state), "set_detail")
			end)
		end)
	end

	helpers.it("writes no detail when the pause arrives while ownership is checked", function()
		running(true, function(state, task)
			pause_inside(state, "session_id")
			helpers.assert_eq(task:chunk("line\n", ""), false)
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("writes no log area entry when the pause arrives between the two writes", function()
		running(true, function(state, task)
			local queries = 0
			state.hooks.session_id = function()
				queries = queries + 1
				if queries == 2 then state.paused = true end
			end
			helpers.assert_eq(task:chunk("line\n", ""), false)
			helpers.assert_eq(F.writes(state), "set_detail")
		end)
	end)

	helpers.it("sets no step when the pause arrives while ownership is checked", function()
		running(true, function(state, task)
			pause_inside(state, "session_id")
			helpers.assert_eq(task:chunk("OLLAMA_VERIFIED\n", ""), false)
			helpers.assert_eq(F.writes(state), "")
		end)
	end)
end)

helpers.describe("Ollama checker window claim revoked by a pause", function()
	helpers.it("opens nothing when the pause arrives inside the busy query", function()
		running(false, function(state, task)
			pause_inside(state, "is_active")
			helpers.assert_eq(task:chunk("OLLAMA_INSTALLING\n", ""), false)
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	for _, point in ipairs({ "show", "session_id" }) do
		helpers.it("claims no window when the pause arrives inside " .. point, function()
			F.run(nil, function(state, checker)
				helpers.assert_true(checker.check_and_install_deps(nil))
				pause_inside(state, point)
				helpers.assert_eq(state.tasks[1]:chunk("OLLAMA_INSTALLING\n", ""), false)
				-- A claim left behind would let the failure verdict write into this window.
				state.hooks = {}
				state.paused = false
				state.tasks[1]:complete(1, "", "boom\n")
				helpers.assert_eq(F.ui(state, "set_error"), {})
				helpers.assert_eq(checker.get_state(), "failed")
			end)
		end)
	end

	helpers.it("updates a window it still holds from an earlier run", function()
		F.run(nil, function(state, checker)
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.tasks[1]:complete(1, "", "boom\n")
			state.ui = {}
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.tasks[2]:chunk("OLLAMA_VERIFIED\n", "")
			helpers.assert_eq(F.writes(state), "set_step")
			state.tasks[2]:chunk("OLLAMA_STARTING\n", "")
			helpers.assert_eq(F.writes(state), "set_step,set_step")
		end)
	end)

	helpers.it("reports the chunk refused when the pause arrives inside that first step write", function()
		F.run(nil, function(state, checker)
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.tasks[1]:complete(1, "", "boom\n")
			helpers.assert_true(checker.check_and_install_deps(nil))
			pause_inside(state, "set_step")
			helpers.assert_eq(state.tasks[2]:chunk("OLLAMA_VERIFIED\n", ""), false)
		end)
	end)
end)
