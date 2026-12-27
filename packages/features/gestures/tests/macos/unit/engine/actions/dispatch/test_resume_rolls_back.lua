--- tests/unit/gestures/engine/actions/dispatch/test_resume_rolls_back.lua

--- ==============================================================================
--- MODULE: Resume opens every owner or none
--- DESCRIPTION:
--- A resume cleans up, opens the seven lifecycle children one after the other,
--- asks them all again and only then admits actions. A child that refuses, raises
--- or changes its mind, and a pause that arrives meanwhile, close again exactly
--- the children that were opened, last one first.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local eq = helpers.assert_eq
local IDS = Dispatch.CHILD_IDS

local function throws() error("owner exploded") end

--- The steps of a cleanup: each child is paused, then asked twice.
local function cleanup_steps(steps)
	for _, id in ipairs(IDS) do
		for _, edge in ipairs({ "pause", "paused", "pending" }) do steps[#steps + 1] = id .. "." .. edge end
	end
	return steps
end

--- Appends the steps of the first `count` children of one pass.
local function add_pass(steps, count, edges)
	for index = 1, count do
		for _, edge in ipairs(edges) do steps[#steps + 1] = IDS[index] .. "." .. edge end
	end
	return steps
end

--- Appends the closing of the first `count` children, last one first.
local function add_rollback(steps, count)
	for index = count, 1, -1 do steps[#steps + 1] = IDS[index] .. ".pause" end
	return steps
end

local OPENING, CHECKING = { "resume", "paused", "pending" }, { "paused", "pending" }

--- Answers a query normally `count` times once a resume has begun, then `fault`.
local function after_resume(world, id, edge, count, fault)
	local asked = 0
	world.faults[id .. "." .. edge] = function(parent, normal)
		if not world.resuming then return normal(parent) end
		asked = asked + 1
		if asked <= count then return normal(parent) end
		return fault(parent, normal)
	end
end

--- Notes when the first child is resumed: the cleanup before it is over.
local function watch_resume(world)
	world.faults["native_switcher.resume"] = function(parent, normal)
		world.resuming = true
		return normal(parent)
	end
end

--- Checks that a refused resume left the parent closed, then that it can reopen.
local function assert_closed_then_reopens(world)
	eq(world.actions.execute_single("open_config", "tap_3"), false)
	eq(#world.calls.open, 0)
	for _, id in ipairs(IDS) do eq(world.child_paused[id].gestures, true, id .. " is paused again") end
	world.faults = {}
	eq(world.actions.resume_after_cleanup("gestures"), true)
	eq(world.actions.execute_single("open_config", "tap_3"), true)
	world.begin()
end

helpers.describe("a resume that every child accepts", function()
	Dispatch.children_it("opens each child, asks all of them again, then admits actions", function(world)
		eq(world.actions.resume_after_cleanup("gestures"), true)
		eq(world.trace, add_pass(add_pass(cleanup_steps({}), #IDS, OPENING), #IDS, CHECKING))
		eq(world.logged("error"), 0)
		eq(world.actions.execute_single("open_config", "tap_3"), true)
	end)

	Dispatch.children_it("still opens after another resume ran inside its cleanup", function(world)
		local nested
		world.faults["screenshot.pending"] = function()
			world.faults = {}
			nested = world.actions.resume_after_cleanup("gestures")
			return false
		end
		eq(world.actions.resume_after_cleanup("gestures"), true)
		eq(nested, true)
		eq(world.actions.execute_single("open_config", "tap_3"), true)
	end)

	Dispatch.children_it("starts nothing when its cleanup is refused", function(world)
		world.faults["mouse.pause"] = function() return false end
		eq(world.actions.resume_after_cleanup("gestures"), false)
		eq(world.trace, cleanup_steps({}))
	end)

	Dispatch.children_it("starts nothing when an owner disappears after the cleanup", function(world)
		local text = package.loaded["shortcuts.engine.actions.text"]
		world.faults["screenshot.pending"] = function()
			package.loaded["shortcuts.engine.actions.text"] = "broken owner"
			return false
		end
		eq(world.actions.resume_after_cleanup("gestures"), false)
		eq(world.trace, cleanup_steps({}))
		package.loaded["shortcuts.engine.actions.text"] = text
		assert_closed_then_reopens(world)
	end)
end)

helpers.describe("a resume that one child does not accept", function()
	local FIRST_PASS = {
		{ "refuses to open", "resume", function(parent, normal) normal(parent); return false end, true },
		{ "answers nothing when opened", "resume", function(parent, normal) normal(parent) end, true },
		{ "raises when opened", "resume", function(parent, normal) normal(parent); throws() end, true },
		{ "still says paused", "paused", function() return true end },
		{ "does not say whether it is paused", "paused", function() end },
		{ "raises when asked if paused", "paused", throws },
		{ "has work pending", "pending", function() return true end },
		{ "does not say whether work is pending", "pending", function() end },
		{ "raises when asked about pending work", "pending", throws },
	}
	for index, id in ipairs(IDS) do
		Dispatch.children_it("closes the children opened up to " .. id, function(world)
			for _, case in ipairs(FIRST_PASS) do
				watch_resume(world)
				if case[2] == "resume" then
					world.faults[id .. ".resume"] = case[3]
				else
					after_resume(world, id, case[2], 0, case[3])
				end
				eq(world.actions.resume_after_cleanup("gestures"), false, case[1])
				eq(world.trace, add_rollback(add_pass(cleanup_steps({}), index, OPENING), index), case[1])
				eq(world.logged("error", id, "resume", "gestures"), case[4] and 1 or 0, case[1])
				assert_closed_then_reopens(world)
			end
		end)

		Dispatch.children_it("closes all children when " .. id .. " changes its answer", function(world)
			for _, case in ipairs(FIRST_PASS) do
				if case[2] ~= "resume" then
					watch_resume(world)
					after_resume(world, id, case[2], 1, case[3])
					eq(world.actions.resume_after_cleanup("gestures"), false, case[1])
					local steps = add_pass(cleanup_steps({}), #IDS, OPENING)
					eq(world.trace, add_rollback(add_pass(steps, index, CHECKING), #IDS), case[1])
					assert_closed_then_reopens(world)
				end
			end
		end)
	end

	Dispatch.children_it("refuses an action asked for while it closes again", function(world)
		local during
		world.faults["screenshot.resume"] = function() return false end
		world.faults["screenshot.pause"] = function(parent, normal)
			if world.child_paused.auxiliary.gestures == false then
				during = world.actions.execute_single("open_config", "tap_3")
			end
			return normal(parent)
		end
		eq(world.actions.resume_after_cleanup("gestures"), false)
		eq(during, false)
		assert_closed_then_reopens(world)
	end)
end)

helpers.describe("a pause that arrives during a resume", function()
	--- Pauses the parent from inside one step; the child itself answers as opened.
	local function pause_during(world, id, edge, count)
		local answer = edge == "resume"
		local function fault()
			world.faults = {}
			local before = #world.trace
			eq(world.actions.force_cleanup("gestures"), true)
			for index = #world.trace, before + 1, -1 do world.trace[index] = nil end
			return answer
		end
		if edge == "resume" then world.faults[id .. ".resume"] = fault
		else after_resume(world, id, edge, count, fault) end
	end

	--- The steps of the first `count` children, the last of them cut after `edge`.
	local function add_cut_pass(steps, count, edges, edge)
		add_pass(steps, count - 1, edges)
		for _, step in ipairs(edges) do
			steps[#steps + 1] = IDS[count] .. "." .. step
			if step == edge then return steps end
		end
		return steps
	end

	for _, index in ipairs({ 1, 4, #IDS }) do
		for _, edge in ipairs(OPENING) do
			Dispatch.children_it("while " .. IDS[index] .. " opens, in " .. edge, function(world)
				watch_resume(world)
				pause_during(world, IDS[index], edge, 0)
				eq(world.actions.resume_after_cleanup("gestures"), false)
				eq(world.trace, add_rollback(add_cut_pass(cleanup_steps({}), index, OPENING, edge), index),
					"nothing more is asked or opened after the pause")
				assert_closed_then_reopens(world)
			end)
			if edge ~= "resume" then
				Dispatch.children_it("while " .. IDS[index] .. " is asked again, in " .. edge, function(world)
					watch_resume(world)
					pause_during(world, IDS[index], edge, 1)
					eq(world.actions.resume_after_cleanup("gestures"), false)
					local steps = add_pass(cleanup_steps({}), #IDS, OPENING)
					eq(world.trace, add_rollback(add_cut_pass(steps, index, CHECKING, edge), #IDS))
					assert_closed_then_reopens(world)
				end)
			end
		end
	end

	Dispatch.children_it("leaves the resume that replaced it open", function(world)
		local nested
		world.faults["native_switcher.resume"] = function(parent, normal)
			world.faults = {}
			nested = world.actions.resume_after_cleanup(parent)
			return normal(parent)
		end
		eq(world.actions.resume_after_cleanup("gestures"), false)
		eq(nested, true)
		eq(world.actions.execute_single("open_config", "tap_3"), true,
			"an attempt that was replaced does not close its successor")
	end)
end)
