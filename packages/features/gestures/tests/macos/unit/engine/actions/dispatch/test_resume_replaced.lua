--- tests/unit/gestures/engine/actions/dispatch/test_resume_replaced.lua

--- ==============================================================================
--- MODULE: A resume leaves its successor alone
--- DESCRIPTION:
--- Runs a whole resume inside one step of another. The later one has opened the
--- parent and its seven children, so the earlier one gives up without closing any
--- of them, else every action would be refused although the last resume succeeded.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local eq = helpers.assert_eq
local IDS = Dispatch.CHILD_IDS

local PARENTS = { { "gestures", "tap_3" }, { "shortcut_bindings", "keyboard__primary_1" } }

--- Checks that the parent, all its children and its actions are open.
local function assert_open(world, parent, binding, message)
	for _, id in ipairs(IDS) do eq(world.child_paused[id][parent], false, id .. " stays open, " .. message) end
	eq(world.actions.execute_single("open_config", binding), true, message)
end

for _, case in ipairs(PARENTS) do
	local parent, binding = case[1], case[2]

	--- Runs a resume the `turn`-th time one step of the outer resume is reached.
	local function resume_inside(world, step, turn)
		local reached, nested = 0, {}
		world.faults["native_switcher.resume"] = function(_, normal)
			world.resuming = true
			return normal(parent)
		end
		local before = world.faults[step]
		world.faults[step] = function(_, normal)
			if before then before(parent, normal) end
			if world.resuming then reached = reached + 1 end
			if reached ~= turn then return normal(parent) end
			world.faults = {}
			nested.opened = world.actions.resume_after_cleanup(parent)
			return normal(parent)
		end
		return nested
	end

	helpers.describe("a resume of " .. parent .. " replaced by a later one", function()
		for _, id in ipairs(IDS) do
			Dispatch.children_it("closes no child at " .. id, function(world)
				for _, step in ipairs({ { "resume", 1 }, { "paused", 1 }, { "pending", 1 }, { "paused", 2 }, { "pending", 2 } }) do
					local message = "in " .. step[1] .. " " .. step[2]
					local nested = resume_inside(world, id .. "." .. step[1], step[2])
					eq(world.actions.resume_after_cleanup(parent), false, message)
					eq(nested.opened, true, message)
					assert_open(world, parent, binding, message)
					world.begin()
				end
			end)
		end

		Dispatch.children_it("while it closes again, leaves the other children open", function(world)
			local nested
			world.faults["screenshot.resume"] = function() return false end
			world.faults["pixel.pause"] = function(_, normal)
				if world.child_paused.pixel[parent] ~= false then return normal(parent) end
				world.faults = {}
				nested = world.actions.resume_after_cleanup(parent)
				return true
			end
			eq(world.actions.resume_after_cleanup(parent), false)
			eq(nested, true)
			assert_open(world, parent, binding, "after the refused one")
		end)

		Dispatch.children_it("keeps a question asked since that one opened", function(world)
			local answer, done = nil, 0
			package.loaded["gestures.engine.action_confirm"] = { ask = function(_, on_confirmed)
				answer = on_confirmed
				return true
			end }
			package.loaded["gestures.engine.system_actions"] = { empty_trash = function()
				done = done + 1
				return true
			end }
			world.faults["text.resume"] = function(_, normal)
				world.faults = {}
				eq(world.actions.resume_after_cleanup(parent), true)
				eq(world.actions.execute_single("empty_trash", binding), true)
				return normal(parent)
			end
			eq(world.actions.resume_after_cleanup(parent), false)
			answer("editor")
			eq(done, 1, "the parent has not been closed since the question")
		end)

		Dispatch.children_it("still closes its children when a pause followed that one", function(world)
			world.faults["apps.resume"] = function(_, normal)
				world.faults = {}
				eq(world.actions.resume_after_cleanup(parent), true)
				eq(world.actions.force_cleanup(parent), true)
				return normal(parent)
			end
			eq(world.actions.resume_after_cleanup(parent), false)
			eq(world.child_paused.apps[parent], true, "the child that opened after the pause is closed")
			eq(world.actions.execute_single("open_config", binding), false)
		end)
	end)
end
