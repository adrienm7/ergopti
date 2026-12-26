--- tests/support/ai/ollama/ollama_resume_fixture.lua

--- ==============================================================================
--- MODULE: Ollama Resume Fixture
--- DESCRIPTION:
--- Pauses a warmup in flight and stages its resume over the Ollama world.
--- ==============================================================================

local M = {}
local helpers = require("tests.helpers")

M.OK = { status = 200 }

--- Pauses one warmup in flight and reports it paused to the script owner.
--- @param world table
function M.pause_warm(world)
	world.api.warmup("phi")
	-- A taskless POST stays physically unsettled until its native answer
	world.warmup.settled = false
	helpers.assert_eq(world.api.pause_warmup(), true)
	world.paused = true
	world.logs = {}
end

--- Stages the resume while the script is still paused, then reports it resumed.
--- @param world table
function M.stage(world)
	M.pause_warm(world)
	helpers.assert_eq(world.api.resume_warmup(), true)
	world.paused = false
end

--- How many warmups were posted.
--- @param world table
--- @return number
function M.posts(world) return #world.warmup.requests end

return M
