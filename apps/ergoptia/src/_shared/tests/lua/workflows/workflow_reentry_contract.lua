--- _shared/tests/lua/workflows/workflow_reentry_contract.lua

--- ==============================================================================
--- MODULE: User Workflow Reentry Contract
--- DESCRIPTION:
--- Holds the shared runner, owner and screen steps to their promises, on the
--- macOS and Linux runtimes, when a port calls back into them while it is being
--- called: a stop from inside a stop, a repeated or late answer, a deadline that
--- fires while a step is announced, a restart from inside a notice.
---
--- ROOT CAUSE ENCODED:
--- A port that calls back at the wrong moment must not move a stopped run, end
--- it twice, or stop the run the user has just started again.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Owner = require("shortcuts.engine.workflows.owner")
local Runner = require("shortcuts.engine.workflows.runner")
local Screen = require("shortcuts.engine.workflows.screen")

local M = {}

local TIMEOUTS = { step_timeout_ms = 10, screen_step_timeout_ms = 20, shell_timeout_ms = 30,
	wait_max_ms = 600000, wait_for_poll_ms = 5 }

local function nothing() end

local function nap() return { kind = "wait", duration_ms = 1 } end

--- A runner of one workflow of waits over recording ports.
--- @return table runner, table world
local function started(catalogue, steps)
	local world = { timers = {}, pending = {}, ends = {} }
	local ports = {
		catalogue = catalogue,
		timeouts = TIMEOUTS,
		after = function(_, fn)
			world.timers[#world.timers + 1] = fn
			return nothing
		end,
		perform = function(_, done) world.pending[#world.pending + 1] = done end,
		cancel = function() if world.on_cancel then world.on_cancel() end end,
		approvals = { get = nothing },
		on_step = function() if world.on_step then world.on_step() end end,
		on_end = function(_, outcome) world.ends[#world.ends + 1] = outcome.op end,
	}
	local runner = Runner.new(ports)
	local list = {}
	for index = 1, steps do list[index] = nap() end
	world.start = function()
		runner.start({ id = "wf_a", name = "A", origin = "local", steps = list })
	end
	return runner, world
end

--- A cancel port that stops the run again, then does `second` at the next cancel.
local function stops_twice(runner, world, second)
	local cancels = 0
	world.on_cancel = function()
		cancels = cancels + 1
		if cancels == 1 then runner.abort("wf_a") elseif cancels == 2 then second() end
	end
end

--- Registers the runner checks.
local function register_runner(helpers, catalogue)
	helpers.it("workflows: a stop from inside a stop ends the run once", function()
		local runner, world = started(catalogue, 1)
		world.start()
		stops_twice(runner, world, nothing)
		runner.abort("wf_a")
		helpers.assert_eq(world.ends, { "aborted" })
	end)

	helpers.it("workflows: an earlier step's repeated answer moves nothing during a stop", function()
		local runner, world = started(catalogue, 3)
		world.start()
		world.pending[1]({ ok = true })
		stops_twice(runner, world, function() world.pending[1]({ ok = true }) end)
		runner.abort("wf_a")
		helpers.assert_eq(#world.pending, 2, "no third step is performed")
		helpers.assert_eq(world.ends, { "aborted" })
	end)

	helpers.it("workflows: an answer given while a timed-out step is stopped moves nothing", function()
		local runner, world = started(catalogue, 2)
		world.start()
		stops_twice(runner, world, function() world.pending[1]({ ok = true }) end)
		world.timers[1]()
		helpers.assert_eq(#world.pending, 1, "no second step is performed")
		helpers.assert_eq(world.ends, { "aborted" })
	end)

	helpers.it("workflows: a step whose deadline fires while it is announced is not performed", function()
		local _, world = started(catalogue, 1)
		world.on_step = function() world.timers[1]() end
		world.start()
		helpers.assert_eq(#world.pending, 0)
		helpers.assert_eq(world.ends, { "failed" })
	end)
end

--- An owner of wf_1, which runs wf_2, itself a wait; `on_notice` runs inside the
--- first notice only.
local function nesting_owner(context)
	local world = { notices = {}, approval_reads = 0, timers_asked = 0 }
	local effects = {}
	for _, name in ipairs({ "send_shortcut", "type_text", "open", "focus_app", "clipboard_get", "clipboard_set",
		"mouse_move", "mouse_click", "run_action", "menu_command", "notify", "shell", "app_front" }) do
		effects[name] = nothing
	end
	effects.after = function()
		world.timers_asked = world.timers_asked + 1
		if world.timers_asked == world.timer_broken_at then error("no timer left") end
		return nothing
	end
	local text = Json.encode({ schema_version = 1, workflows = Json.array({
		{ id = "wf_1", name = "One", origin = "local",
			steps = Json.array({ { kind = "run_action", action = "run_workflow", parameter = "wf_2" } }) },
		{ id = "wf_2", name = "Two", origin = "local", steps = Json.array({ nap() }) },
	}) })
	local owner = Owner.new({
		store = { path = function(name) return name end,
			read = function(path)
				if path == "workflows.json" then return text end
				world.approval_reads = world.approval_reads + 1
				if world.approval_reads == world.unreadable_at then error("approvals unreadable") end
			end,
			write = nothing, catalogue = context.catalogue,
			context = { vocabulary = context.vocabulary, timings = { wait_max_ms = 600000 } } },
		effects = effects,
		after = effects.after,
		translate = function(key) return key end,
		notify = function(notice)
			world.notices[#world.notices + 1] = notice
			local react = world.on_notice
			world.on_notice = nil
			if react then react() end
		end,
		timeouts = TIMEOUTS,
	})
	return owner, world
end

--- Registers the nested run checks.
local function register_owner(helpers, context)
	helpers.it("workflows: a restart from a stop notice survives the end of the stopped child", function()
		local owner, world = nesting_owner(context)
		helpers.assert_true(owner.start("wf_1"))
		world.on_notice = function()
			owner.abort("wf_1")
			owner.start("wf_1")
		end
		owner.abort("wf_1")
		helpers.assert_eq({ owner.is_running("wf_1"), owner.is_running("wf_2") }, { true, true })
	end)

	helpers.it("workflows: a child restarted from its stop notice is not stopped with its parent", function()
		local owner, world = nesting_owner(context)
		helpers.assert_true(owner.start("wf_1"))
		world.on_notice = function() owner.start("wf_2") end
		owner.abort("wf_2")
		helpers.assert_eq({ owner.is_running("wf_1"), owner.is_running("wf_2") }, { false, true })
	end)

	helpers.it("workflows: a child that cannot be started fails its parent's step and leaves nothing", function()
		local owner, world = nesting_owner(context)
		world.unreadable_at = 2
		owner.start("wf_1")
		helpers.assert_eq({ owner.is_running("wf_1"), owner.is_running("wf_2") }, { false, false })
		helpers.assert_eq(world.notices, { "workflows.notice.failed" })
		helpers.assert_true(owner.start("wf_1"))
		helpers.assert_eq({ owner.is_running("wf_1"), owner.is_running("wf_2") }, { true, true })
	end)

	helpers.it("workflows: a child that raises once it began does not stay running after its parent", function()
		local owner, world = nesting_owner(context)
		-- The first timer is the parent step's own deadline, the second the child's.
		world.timer_broken_at = 2
		owner.start("wf_1")
		helpers.assert_eq(world.timers_asked, 2, "the child began")
		helpers.assert_eq({ owner.is_running("wf_1"), owner.is_running("wf_2") }, { false, false })
		helpers.assert_eq(world.notices, { "workflows.notice.aborted", "workflows.notice.failed" })
		helpers.assert_true(owner.start("wf_2"), "it can be started again")
	end)
end

--- Registers the late screen answer check.
local function register_screen(helpers, catalogue)
	helpers.it("workflows: a canceled OCR step ignores whatever the reader answers late", function()
		local vision, held = {}, {}
		for _, name in ipairs({ "window_image", "template", "match", "save", "click", "click_point", "find_text",
			"after", "now_ms" }) do
			vision[name] = nothing
		end
		vision.capture = function(_, done) done({ path = "p" }) end
		vision.recognize = function(_, done) held.answer = done end
		local screen = Screen.new(vision, { catalogue = catalogue, poll_ms = 1 })
		local answers = 0
		local cancel = screen.ocr({ mode = "full" }, function() answers = answers + 1 end)
		cancel()
		held.answer(false)
		helpers.assert_eq(answers, 0)
	end)
end

--- Registers the contract.
--- @param helpers table Driver test API.
--- @param shared_path function relative -> absolute path under _shared/.
function M.register(helpers, shared_path)
	local function load(relative)
		local file = assert(io.open(shared_path(relative), "rb"))
		local text = assert(file:read("*a"))
		assert(file:close())
		return assert(Json.decode(text), relative)
	end
	local context = { catalogue = load("shortcuts/data/workflows/steps.json"),
		vocabulary = load("shortcuts/data/actions/send_keys.json") }
	helpers.describe("workflows: callbacks at the wrong moment", function()
		register_runner(helpers, context.catalogue)
		register_owner(helpers, context)
		register_screen(helpers, context.catalogue)
	end)
end

return M
