--- common/tests/lua/workflows/workflow_owner_edges_contract.lua

--- ==============================================================================
--- MODULE: User Workflow Owner Edge Contract
--- DESCRIPTION:
--- Holds the shared owner and the driver module it builds, on the macOS and
--- Linux runtimes: the notices and log lines of each refusal, a workflow run
--- by a step of another one that ends badly, the editor's test run, and the
--- one initialization of a driver's module.
---
--- ROOT CAUSE ENCODED:
--- A nested workflow that could not start, or was stopped, must end its parent
--- too: a parent left waiting never ends and blocks its next trigger.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Model = require("shortcuts.engine.workflows.model")

local M = {}

local OWNER = "shortcuts.engine.workflows.owner"
local RUNNER = "shortcuts.engine.workflows.runner"
local SHIM = "core.logger.engine.shim"

local function load_json(shared_path, relative)
	local file = assert(io.open(shared_path(relative), "rb"))
	local text = assert(file:read("*a")); assert(file:close())
	return assert(Json.decode(text), relative)
end

--- The owner module, its log lines recorded.
local function load_owner()
	local lines, tags = {}, {}
	local logger = {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			tags[tag] = true
			lines[#lines + 1] = level .. ": " .. format:format(...)
		end
	end
	local saved = { package.loaded[OWNER], package.loaded[RUNNER], package.loaded[SHIM] }
	package.loaded[OWNER], package.loaded[RUNNER], package.loaded[SHIM] = nil, nil, logger
	local ok, Owner = pcall(require, OWNER)
	package.loaded[OWNER], package.loaded[RUNNER], package.loaded[SHIM] = saved[1], saved[2], saved[3]
	assert(ok, Owner)
	return Owner, lines, tags
end

local function typed(text) return { kind = "type_text", text = text } end
local function nap(ms) return { kind = "wait", duration_ms = ms or 5 } end
local function call(id) return { kind = "run_action", action = "run_workflow", parameter = id } end

--- A workflows.json of workflows wf_1, wf_2…, each given as its steps.
local function file_of(...)
	local workflows = {}
	for index, steps in ipairs({ ... }) do
		workflows[index] = { id = "wf_" .. index, name = "W" .. index, origin = "local", steps = Json.array(steps) }
	end
	return Json.encode({ schema_version = 1, workflows = Json.array(workflows) })
end

--- The Owner.new options over recording ports.
local function options_of(context, world)
	local function ok_port(...) local done = select(select("#", ...), ...); done(true) end
	local effects = { send_shortcut = ok_port, open = ok_port, focus_app = ok_port, clipboard_set = ok_port,
		mouse_move = ok_port, mouse_click = ok_port, run_action = ok_port, notify = ok_port, menu_command = ok_port,
		clipboard_get = function(done) done("clip") end,
		type_text = function(text, done)
			world.typed[#world.typed + 1] = text
			done(text ~= "refused")
		end,
		after = function(ms, fn)
			local timer = { ms = ms, fn = fn, live = true }
			world.timers[#world.timers + 1] = timer
			return function() timer.live = false end
		end,
		shell = function(_, _, _, done) done(true, "") end,
		app_front = function(_, done) done(false) end }
	return {
		store = {
			path = function(name) return "/cfg/" .. name end,
			read = function(path) return world.files[path] end,
			write = function(path, text) world.files[path] = text end,
			catalogue = context.catalogue,
			context = { vocabulary = context.vocabulary, timings = { wait_max_ms = 600000 } },
		},
		effects = effects,
		after = effects.after,
		translate = function(key) return "<" .. key .. ">{1}|{2}|{3}|{4}" end,
		notify = function(text) world.notices[#world.notices + 1] = text end,
		timeouts = { step_timeout_ms = 10, screen_step_timeout_ms = 20, shell_timeout_ms = 30,
			wait_max_ms = 600000, wait_for_poll_ms = 5 },
	}
end

local function new_world(text)
	return { files = { ["/cfg/workflows.json"] = text }, typed = {}, notices = {}, timers = {} }
end

--- An owner over one config folder.
local function harness(context, text)
	local Owner, lines, tags = load_owner()
	local world = new_world(text)
	world.lines, world.tags, world.module = lines, tags, Owner
	world.options = options_of(context, world)
	return Owner.new(world.options), world
end

--- Fires every live timer of one duration.
local function wake(world, ms)
	for _, timer in ipairs(world.timers) do
		if timer.live and timer.ms == ms then timer.live = false; timer.fn() end
	end
end

local function logged(world, wanted)
	for _, line in ipairs(world.lines) do if line == wanted then return true end end
	return false
end

local function raises(helpers, fn, says)
	local ok, message = pcall(fn)
	helpers.assert_eq(ok, false, says)
	helpers.assert_true(tostring(message):find(says, 1, true) ~= nil, tostring(message))
	return tostring(message)
end

--- Registers the text and store port checks.
local function register_helpers_checks(helpers, context)
	local Owner = load_owner()

	helpers.it("workflows: a notice fills its numbered places once", function()
		helpers.assert_eq(Owner.fill("{1} then {2} and {1}", { "a%1{2}", 4 }), "a%1{2} then 4 and a%1{2}")
		helpers.assert_eq(Owner.fill("{1} {3}", { "a" }), "a {3}")
	end)

	helpers.it("workflows: a step path is read with its branches", function()
		helpers.assert_eq(Owner.readable_path("3.then.2"), "3 › ✓ 2")
		helpers.assert_eq(Owner.readable_path("3.else.1.4"), "3 › ✗ 1 › 4")
		helpers.assert_eq(Owner.readable_path("12"), "12")
		for _, path in ipairs({ "", false, 3 }) do helpers.assert_eq(Owner.readable_path(path), "?", tostring(path)) end
		helpers.assert_eq(Owner.readable_path(nil), "?")
	end)

	helpers.it("workflows: the files of a driver answer absent, a body, or why they cannot", function()
		local answer = { nil, "absent" }
		local written = true
		local ports = Owner.store_ports({
			config_path = function(name) return "/cfg/" .. name end,
			read_with_status = function() return answer[1], answer[2], answer[3] end,
			write = function() return written, "disk full" end,
			catalogue = context.catalogue, vocabulary = context.vocabulary, wait_max_ms = 42,
		})
		helpers.assert_eq(ports.path("x"), "/cfg/x")
		helpers.assert_nil(ports.read("/cfg/x"))
		answer = { "body", "ok" }
		helpers.assert_eq(ports.read("/cfg/x"), "body")
		answer = { nil, "denied", "no access" }
		raises(helpers, function() ports.read("/cfg/x") end, "workflows: cannot read /cfg/x: no access")
		ports.write("/cfg/x", "t")
		written = false
		raises(helpers, function() ports.write("/cfg/x", "t") end, "workflows: cannot write /cfg/x: disk full")
		helpers.assert_true(ports.catalogue == context.catalogue)
		helpers.assert_true(ports.context.vocabulary == context.vocabulary)
		helpers.assert_eq(ports.context.timings, { wait_max_ms = 42 })
	end)

	helpers.it("workflows: an owner refuses to start without its ports", function()
		local world = new_world(nil)
		local complete = options_of(context, world)
		raises(helpers, function() Owner.new(nil) end, "a workflow owner needs its store and effect ports")
		for _, name in ipairs({ "store", "effects", "translate", "notify", "after" }) do
			for _, value in ipairs({ false, "x" }) do
				local options = {}
				for key, item in pairs(complete) do options[key] = item end
				options[name] = value or nil
				local says = (name == "store" or name == "effects") and "a workflow owner needs its store and effect ports"
					or "a workflow owner needs translate, notify and after"
				raises(helpers, function() Owner.new(options) end, says)
			end
		end
	end)
end

--- Registers the refusal and log checks.
local function register_refusals(helpers, context)
	helpers.it("workflows: each refusal to start is told and logged", function()
		local owner, world = harness(context, nil)
		helpers.assert_eq(owner.start("gone"), false)
		helpers.assert_true(logged(world, "warn: Workflow gone is assigned but no longer exists."),
			table.concat(world.lines, "\n"))
		for _, fields in ipairs({ false, "wf_1", {}, { id = 1 } }) do
			helpers.assert_eq(owner.run(fields or nil), false)
		end
		helpers.assert_true(logged(world, "warn: run_workflow ignored: no valid workflow is stored for the binding."))
		helpers.assert_eq(#world.notices, 1)
		world.files["/cfg/workflows.json"] = "{"
		helpers.assert_eq(owner.start("wf_1"), false)
		helpers.assert_eq(world.notices[2], "<workflows.notice.file_invalid>"
			.. "<workflows.refusal.not_object>{1}|{2}|{3}|{4}|/|{3}|{4}")
		helpers.assert_true(logged(world,
			"error: workflows.json is invalid (not_object at ): workflow wf_1 not run."), table.concat(world.lines, "\n"))
		helpers.assert_nil(owner.choices())
		helpers.assert_eq(world.notices[3], world.notices[2])
	end)

	helpers.it("workflows: the refusal of an invalid file points at the fault", function()
		local owner, world = harness(context, '{"schema_version":1,"workflows":[{"id":"a"}]}')
		owner.choices()
		helpers.assert_true(world.notices[1]:find("|/workflows/0/name|", 1, true) ~= nil, world.notices[1])
		owner.start("a")
		helpers.assert_eq(world.notices[2], world.notices[1])
	end)

	helpers.it("workflows: the owner and its runs log under the workflows tag", function()
		local owner, world = harness(context, file_of({ typed("a") }))
		owner.start("wf_1")
		owner.start("gone")
		helpers.assert_eq(world.tags, { workflows = true })
	end)

	helpers.it("workflows: a second trigger of a running workflow only logs", function()
		local owner, world = harness(context, file_of({ nap() }))
		local ends = {}
		helpers.assert_eq(owner.start("wf_1", { on_end = function(o) ends[#ends + 1] = o.op end }), true)
		helpers.assert_eq(owner.start("wf_1", { on_end = function() ends[#ends + 1] = "second" end }), false)
		helpers.assert_true(logged(world, "info: Workflow wf_1 is already running; this trigger is ignored."))
		wake(world, 5)
		helpers.assert_eq(ends, { "done" }, "the first listener stays")
		helpers.assert_eq(#world.notices, 0)
	end)

	helpers.it("workflows: a listener follows one run and is forgotten after it", function()
		local owner, world = harness(context, file_of({ typed("a"), typed("b") }))
		local steps, ends = {}, 0
		owner.start("wf_1", { on_step = function(effect) steps[#steps + 1] = effect.path end,
			on_end = function() ends = ends + 1 end })
		owner.start("wf_1")
		owner.start("wf_1", {})
		helpers.assert_eq(steps, { "1", "2" })
		helpers.assert_eq(ends, 1)
		helpers.assert_eq(#world.typed, 6)
	end)

	helpers.it("workflows: stopping the owner stops its runs and says how many", function()
		local owner, world = harness(context, file_of({ nap() }, { nap() }))
		owner.start("wf_1")
		owner.start("wf_2")
		helpers.assert_eq(owner.is_running("wf_2"), true)
		owner.stop()
		helpers.assert_eq(owner.is_running(), false)
		helpers.assert_true(logged(world, "info: Workflow owner stopped (2 run(s) aborted)."),
			table.concat(world.lines, "\n"))
		helpers.assert_eq(owner.abort("wf_1"), false)
		helpers.assert_true(owner.catalogue() == context.catalogue)
		helpers.assert_true(owner.context() == world.options.store.context)
	end)
end

--- Registers the checks of what a refused nested run leaves behind.
local function register_leftovers(helpers, context)
	helpers.it("workflows: a child that could not start is not remembered as a child", function()
		local owner, world = harness(context, file_of({ call("wf_2") }))
		owner.start("wf_1")
		-- The file now holds it, and it runs the workflow that once asked for it.
		world.files["/cfg/workflows.json"] = file_of({ typed("back") }, { call("wf_1") })
		helpers.assert_eq(owner.start("wf_2"), true)
		helpers.assert_eq(world.typed, { "back" })
	end)
end

--- Registers the nested run checks.
local function register_nested(helpers, context)
	local function ends_of(owner)
		local ends = {}
		owner.start("wf_1", { on_end = function(outcome) ends[#ends + 1] = outcome end })
		return ends
	end

	helpers.it("workflows: a nested run that cannot start fails the step, and leaves no trace", function()
		for _, id in ipairs({ "wf_9", "not an id!" }) do
			local owner, world = harness(context, file_of({ call(id), typed("never") }))
			local ends = ends_of(owner)
			helpers.assert_eq(ends[1].reason, "step_failed", id)
			helpers.assert_eq(#world.typed, 0)
			helpers.assert_eq(owner.is_running(), false)
		end
	end)

	helpers.it("workflows: a nested run of a workflow already running is refused as such", function()
		local owner = harness(context, file_of({ call("wf_2") }, { nap() }))
		owner.start("wf_2")
		helpers.assert_eq(ends_of(owner)[1].reason, "already_running")
		helpers.assert_eq(owner.is_running("wf_2"), true)
	end)

	helpers.it("workflows: a workflow that runs itself is a loop", function()
		local owner, world = harness(context, file_of({ typed("a") }))
		world.files["/cfg/workflows.json"] = file_of({ typed("a"), call("wf_1") })
		local outcome
		owner.test_run(Json.decode_lossless(file_of({ call("wf_1") })).workflows[1],
			{ on_end = function(o) outcome = o end })
		helpers.assert_eq(outcome.reason, "workflow_loop")
	end)

	helpers.it("workflows: a failing nested run fails its step, and each ends once", function()
		local owner, world = harness(context, file_of({ call("wf_2"), typed("never") }, { typed("refused") }))
		local ends = ends_of(owner)
		helpers.assert_eq(#ends, 1)
		helpers.assert_eq(ends[1].op, "failed")
		helpers.assert_eq(ends[1].reason, "step_failed")
		helpers.assert_eq(ends[1].path, "1")
		helpers.assert_eq(#world.notices, 2)
	end)

	helpers.it("workflows: a finished nested run may be run again by a later step", function()
		local owner, world = harness(context, file_of({ call("wf_2"), call("wf_2"), typed("end") }, { typed("b") }))
		helpers.assert_eq(ends_of(owner)[1].op, "done")
		helpers.assert_eq(world.typed, { "b", "b", "end" })
		helpers.assert_eq(#world.notices, 0)
	end)

	helpers.it("workflows: the workflow a parent ran is free again, and no longer its child", function()
		-- wf_2 runs wf_1 back only when started on its own: its earlier parent is forgotten.
		local owner, world = harness(context, file_of({ call("wf_2") }, { typed("b") }))
		owner.start("wf_1")
		world.files["/cfg/workflows.json"] = file_of({ typed("back") }, { call("wf_1") })
		owner.start("wf_2")
		helpers.assert_eq(world.typed, { "b", "back" })
		helpers.assert_eq(#world.notices, 0)
	end)

	helpers.it("workflows: stopping a parent cancels its child once, without ending the step twice", function()
		local owner, world = harness(context, file_of({ call("wf_2"), typed("never") }, { nap() }))
		local ends = ends_of(owner)
		helpers.assert_eq(owner.abort("wf_1"), true)
		helpers.assert_eq(#ends, 1)
		helpers.assert_eq(ends[1].op, "aborted")
		helpers.assert_eq(owner.is_running(), false)
		helpers.assert_eq(#world.notices, 2)
		helpers.assert_eq(#world.typed, 0)
	end)

	helpers.it("workflows: stopping an effect of a parent cancels that effect, not a child", function()
		local owner, world = harness(context, file_of({ call("wf_2"), nap(9) }, { typed("b") }))
		owner.start("wf_1")
		owner.abort("wf_1")
		for _, timer in ipairs(world.timers) do helpers.assert_eq(timer.live, false, timer.ms) end
	end)
end

--- Registers the check of an end that cannot be told.
local function register_untold_end(helpers, context)
	helpers.it("workflows: a notice that cannot be shown keeps no workflow waiting", function()
		for _, port in ipairs({ "notify", "translate" }) do
			local owner, world = harness(context, file_of({ call("wf_2") }, { nap(), typed("refused") }))
			local ends = {}
			owner.start("wf_1", { on_end = function(outcome) ends[#ends + 1] = outcome end })
			world.options[port] = function() error("no screen", 0) end
			wake(world, 5)
			helpers.assert_eq(owner.is_running(), false, port)
			helpers.assert_eq(#ends, 1, port)
			helpers.assert_eq(ends[1].reason, "step_failed", port)
			for _, id in ipairs({ "wf_2", "wf_1" }) do
				helpers.assert_true(logged(world, "error: The end of workflow " .. id .. " could not be told: no screen."), id)
			end
		end
	end)
end

--- Registers the test run and driver module checks.
local function register_module(helpers, context)
	helpers.it("workflows: the editor's test run checks the workflow first and runs one at a time", function()
		local owner, world = harness(context, nil)
		local started, why = owner.test_run({ id = "t" }, {})
		helpers.assert_eq(started, false)
		helpers.assert_eq(why.reason, "missing_field")
		helpers.assert_eq(why.path, "/name")
		local workflow = Json.decode_lossless(file_of({ nap() })).workflows[1]
		local ops = {}
		helpers.assert_eq(owner.test_run(workflow, { on_end = function(o) ops[#ops + 1] = o.op end }), true)
		helpers.assert_eq(owner.test_run(workflow, { on_end = function() ops[#ops + 1] = "second" end }), false)
		wake(world, 5)
		helpers.assert_eq(ops, { "done" })
		helpers.assert_eq(#world.notices, 0)
	end)

	helpers.it("workflows: a driver module needs its log, services and options", function()
		local Owner = load_owner()
		local complete = { log = "l", default_services = function() end, options = function() end }
		raises(helpers, function() Owner.driver_module(nil) end, "a workflow driver module needs its log, services and options")
		for _, name in ipairs({ "log", "default_services", "options" }) do
			local spec = {}
			for key, value in pairs(complete) do spec[key] = value end
			spec[name] = 1
			raises(helpers, function() Owner.driver_module(spec) end, "a workflow driver module needs its log, services and options")
		end
	end)

	helpers.it("workflows: a driver module builds one owner and releases it at stop", function()
		local Owner, lines = load_owner()
		local world = new_world(file_of({ nap() }))
		local built, seen = 0, nil
		local module = Owner.driver_module({ log = "drv",
			default_services = function() return { a = "default", b = "default" } end,
			options = function(services)
				built, seen = built + 1, services
				return options_of(context, world)
			end })
		helpers.assert_eq(module.on_escape(), false)
		helpers.assert_eq(module.abort_all(), 0)
		module.stop()
		helpers.assert_eq(built, 0, "none of these needs an owner")
		local overrides = { b = "other" }
		local owner = module.init(overrides)
		helpers.assert_eq(seen, { a = "default", b = "other" })
		helpers.assert_true(lines[#lines] == "info: Workflow owner initialized.", lines[#lines])
		helpers.assert_true(module.init(overrides) == owner)
		helpers.assert_true(module.init() == owner)
		helpers.assert_true(module.owner() == owner)
		local message = raises(helpers, function() module.init({}) end,
			"workflows: the owner is already initialized with other ports")
		helpers.assert_true(message:find("workflow_owner_edges_contract", 1, true) ~= nil, message)
		helpers.assert_eq(built, 1)
		helpers.assert_eq(module.on_escape(), false)
		helpers.assert_eq(module.choices(), { { value = "wf_1", label = "W1" } })
		helpers.assert_eq(module.run({ id = "wf_1" }), true)
		helpers.assert_eq(module.on_escape(), true)
		module.run({ id = "wf_1" })
		helpers.assert_eq(module.abort_all(), 1)
		module.run({ id = "wf_1" })
		module.stop()
		helpers.assert_eq(owner.is_running(), false)
		helpers.assert_true(module.init({}) ~= owner, "a stopped module builds anew")
		helpers.assert_eq(built, 2)
	end)
end

--- Registers the owner edge checks.
--- @param helpers table Driver test API.
--- @param shared_path function Driver resolver for a path under common/.
function M.register(helpers, shared_path)
	local context = { catalogue = load_json(shared_path, Model.CATALOGUE_PATH),
		vocabulary = load_json(shared_path, "shortcuts/data/actions/send_keys.json") }
	helpers.describe("workflows: owner edges", function()
		register_helpers_checks(helpers, context)
		register_refusals(helpers, context)
		register_nested(helpers, context)
		register_untold_end(helpers, context)
		register_leftovers(helpers, context)
		register_module(helpers, context)
	end)
end

return M
