--- tests/unit/apps/test_picker_handoff_mutation.lua

--- ==============================================================================
--- MODULE: Application Picker Presentation Handoff Mutation Guards
--- DESCRIPTION:
--- A request that arrives while a chooser is being shown: queueing, the
--- deferred handoff and its refusals.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.picker_mutation_fixture")

local with_picker = Fixture.with_picker
local messages = Fixture.messages
local build = Fixture.build
local add = Fixture.add
local finish = Fixture.finish


--- Opens request 1 and lets request 2 arrive while request 1 is being shown.
local function queue_second(picker, world)
	local rows = build(picker, world, {})
	world.on_show = function(chooser)
		world.on_show = nil
		-- The warm cache answers this second request inside the native show.
		add(rows)
		return chooser
	end
	add(rows)
	finish(world, 1)
	return rows
end

local function queue_cases()
	helpers.it("queues a result that arrives during presentation and runs it next turn", function()
		with_picker(function(picker, world)
			queue_second(picker, world)
			helpers.assert_eq(#world.choosers, 1)
			helpers.assert_eq(world.deferred[1].delay, 0)
			helpers.assert_eq(world.deferred[1].label, "app_picker.presentation")
			local joined = "\n" .. table.concat(messages(world, "debug"), "\n") .. "\n"
			helpers.assert_true(joined:find(
				"\nApplication picker request 2 queued behind native presentation.\n", 1, true))
			world.deferred[1].fn()
			helpers.assert_eq(#world.choosers, 2)
			helpers.assert_eq(#world.deferred, 1)
			world.deferred[1].fn()
			helpers.assert_eq(#world.choosers, 2, "a delivered handoff is inert")
			helpers.assert_eq(messages(world, "error"), {})
			add(build(picker, world, {}))
			helpers.assert_eq(#world.choosers, 3, "a delivered handoff releases the queue")
		end)
	end)

	helpers.it("queues behind a pending handoff and keeps the latest request", function()
		with_picker(function(picker, world)
			local rows = queue_second(picker, world)
			add(rows)
			helpers.assert_eq(#world.choosers, 1)
			world.deferred[1].fn()
			helpers.assert_eq(#world.choosers, 2)
			helpers.assert_eq(#world.deferred, 1)
		end)
	end)
end

local function refused_handoff_cases()
	helpers.it("refuses a handoff the timer does not commit, and recovers", function()
		for _, mode in ipairs({ "false", "truthy", "raise" }) do
			with_picker(function(picker, world)
				if mode == "false" then world.defer_result = false
				elseif mode == "truthy" then world.defer_result = 1
				else world.defer_raises = true end
				local rows = queue_second(picker, world)
				helpers.assert_eq(messages(world, "error"),
					{ "Application picker presentation handoff refused: deferred timer did not commit." })
				world.deferred[1].fn()
				helpers.assert_eq(#world.choosers, 1)
				world.defer_result, world.defer_raises = nil, false
				add(rows)
				helpers.assert_eq(#world.choosers, 2)
				helpers.assert_eq(#world.deferred, 1, "the refused request is not queued again")
				local joined = table.concat(messages(world, "debug"), "\n")
				helpers.assert_true(joined:find("Application picker request 3 started.", 1, true),
					"the refused request is retired")
			end)
		end
	end)

	helpers.it("reports one refusal when a synchronous timer also refuses", function()
		with_picker(function(picker, world)
			package.loaded["core.timing.engine.deferred_work"].after = function(_, fn)
				fn()
				return false
			end
			queue_second(picker, world)
			helpers.assert_eq(messages(world, "error"),
				{ "Application picker presentation handoff refused: callback arrived before presentation unwound." })
		end)
	end)

	helpers.it("never lets a refused handoff's late callback take a newer one", function()
		with_picker(function(picker, world)
			world.defer_result = false
			local rows = queue_second(picker, world)
			world.defer_result = nil
			world.on_show = function(chooser)
				world.on_show = nil
				add(rows)
				return chooser
			end
			add(rows)
			local shown = #world.choosers
			world.deferred[1].fn()
			helpers.assert_eq(#world.choosers, shown)
			world.deferred[2].fn()
			helpers.assert_eq(#world.choosers, shown + 1)
		end)
	end)

	helpers.it("refuses a callback delivered before the presentation unwound", function()
		with_picker(function(picker, world)
			local after = package.loaded["core.timing.engine.deferred_work"]
			after.after = function(_, fn)
				world.deferred[#world.deferred + 1] = { fn = fn }
				fn()
				return true
			end
			local rows = queue_second(picker, world)
			helpers.assert_eq(messages(world, "error"),
				{ "Application picker presentation handoff refused: callback arrived before presentation unwound." })
			helpers.assert_eq(#world.choosers, 1)
			add(rows)
			helpers.assert_eq(#world.choosers, 2)
		end)
	end)
end

local function obsolete_handoff_cases()
	helpers.it("does not let an obsolete scan replace the queued latest request", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			world.on_show = function(chooser)
				world.on_show = nil
				world.now = 5000
				add(rows)
				add(rows)
				finish(world, 3, "/A/latest.app")
				finish(world, 2, "/A/obsolete.app")
				return chooser
			end
			add(rows)
			finish(world, 1)
			world.deferred[1].fn()
			helpers.assert_eq(#world.choosers, 2)
			helpers.assert_eq(world.choosers[2].calls[2][2][1].text, "latest")
		end)
	end)

	helpers.it("drops a queued request that was superseded before the next turn", function()
		with_picker(function(picker, world)
			local rows = queue_second(picker, world)
			world.now = 9000
			add(rows)
			world.deferred[1].fn()
			helpers.assert_eq(#world.choosers, 1)
			helpers.assert_true(not table.concat(messages(world, "debug"), "\n")
				:find("Ignoring stale application picker", 1, true), "an inactive request is never presented")
		end)
	end)

	helpers.it("releases presentation ownership when the presentation raises", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			local raise_once = true
			world.on_log = function(level, text)
				if raise_once and level == "debug" and text:find("superseded during presentation", 1, true) then
					raise_once = false
					error("diagnostic broke")
				end
			end
			world.on_show = function(chooser)
				world.on_show = nil
				add(rows)
				return chooser
			end
			add(rows)
			local ok, err = pcall(finish, world, 1)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("diagnostic broke", 1, true) ~= nil, tostring(err))
			helpers.assert_true(not tostring(err):find("^[^\n]*engine/picker%.lua:%d+:"), tostring(err))
			world.deferred[1].fn()
			helpers.assert_eq(#world.choosers, 2, "the queued request presents on the next turn")
			helpers.assert_eq(messages(world, "error"), {})
		end)
	end)
end

helpers.describe("picker presentation handoff", function()
	queue_cases()
	refused_handoff_cases()
	obsolete_handoff_cases()
end)
