--- tests/support/layouts/source_probe_fixture.lua

--- ==============================================================================
--- MODULE: Keyboard Source Proof Fixture
--- DESCRIPTION:
--- Task, deadline and launcher doubles whose refusals a test selects, around
--- layouts/adapters/keyboard_source_probe.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local NAME = "layouts.adapters.keyboard_source_probe"
local SCOPE = { NAME, "core.process.adapters.shell_runner", "core.events.timer_scheduler",
	"core.fs.adapters.json_codec", "keyboard.adapters.karabiner.lease_helper", "core.logger.engine.logger" }
local ID = "com.example.layout"

--- A receipt answering the given codes.
--- @param codes table
--- @param keyboard_type any
--- @return table
local function receipt_for(codes, keyboard_type)
	local levels = {}
	for index, code in ipairs(codes) do levels[index] = { code = code, text = "a", dead = false, direct = true } end
	return { version = 1, source_id = ID, keyboard_type = keyboard_type or 40, levels = levels }
end

--- Calls every observer registered so far.
--- @param list table
local function notify(list)
	for _, observer in ipairs({ (table.unpack or unpack)(list) }) do observer() end
end

--- Builds the task double and the controls that complete and settle it.
--- @param world table
--- @return table task
local function task_double(world)
	local knobs, observers, settled = world.knobs, {}, false
	function world.complete(stdout, code) world.completion(code or 0, stdout) end
	function world.settle_silently() settled = true end
	function world.observers_fire() notify(observers) end
	function world.task_settles()
		settled = true
		notify(observers)
	end
	function world.finish(stdout, code)
		settled = true
		world.complete(stdout, code)
		notify(observers)
	end
	return {
		isSettled = function()
			if knobs.settled_raises then error("state unknown") end
			return settled
		end,
		onSettled = function(observer)
			if knobs.observe_raises then error("no observer") end
			observers[#observers + 1] = observer
			if knobs.settled_on_observe then settled = true end
			if settled then observer() end
			return true
		end,
		start = function()
			world.starts = world.starts + 1
			if knobs.start_raises then error("no launch") end
			return not knobs.start_refused
		end,
		terminate = function()
			world.stops = world.stops + 1
			if knobs.stop_refused then return false end
			if knobs.stops_at_once then
				settled = true
				return true, "settled"
			end
			return true, "pending"
		end,
	}
end

--- Builds the deadline scheduler double and its autonomous settlement.
--- @param world table
--- @return table scheduler
local function timer_double(world)
	local knobs, observers = world.knobs, {}
	world.timer = { timer = {} }
	function world.deadline_settles()
		world.timer.timer = nil
		notify(observers)
	end
	return {
		after = function(delay, callback)
			world.delay, world.expire = delay, callback
			if knobs.after_raises then error("no timer") end
			if knobs.after_nothing then return nil, true end
			return world.timer, true
		end,
		onSettled = function(handle, observer)
			if type(handle) ~= "table" then return false end
			if knobs.timer_observe_raises then error("no observer") end
			observers[#observers + 1] = observer
			return true
		end,
		cancel = function(handle)
			world.order[#world.order + 1] = "timer cancelled"
			if knobs.cancel_refused then return false end
			handle.timer = nil
			notify(observers)
			return true
		end,
	}
end

--- Installs every collaborator double for one probe instance.
--- @param world table
local function install_doubles(world)
	local knobs = world.knobs
	local task = task_double(world)
	local logger = helpers.make_logger_stub()
	logger.error = function() world.errors = world.errors + 1 end
	for _, level in ipairs({ "start", "success", "warn" }) do
		logger[level] = function() world.logged[level] = (world.logged[level] or 0) + 1 end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.fs.adapters.json_codec"] = { decode = function(text)
		if knobs.decode_raises then error("decoder broke") end
		if knobs.decoded then return knobs.decoded end
		return Json.decode(text)
	end }
	package.loaded["keyboard.adapters.karabiner.lease_helper"] = { resolve = function()
		if knobs.resolve_raises then error("no bundle") end
		return knobs.executable == nil and "/signed/launcher" or knobs.executable, nil, {}
	end }
	package.loaded["core.process.adapters.shell_runner"] = { spawn = function(_, args, completion)
		world.spawns, world.args, world.completion = world.spawns + 1, args, completion
		if knobs.spawn_raises then error("spawn refused") end
		if knobs.spawn_nothing then return false end
		return task
	end }
	package.loaded["core.events.timer_scheduler"] = timer_double(world)
end

--- Builds the probe over doubles whose behaviour the knobs select, then runs.
--- @param knobs table Fields read by the doubles at call time.
--- @param body function Receives the probe and the recording world.
local function scoped(knobs, body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { knobs = knobs, results = {}, errors = 0, spawns = 0, starts = 0, stops = 0, order = {}, logged = {},
			source = ID }
		install_doubles(world)
		local probe = helpers.load_with_stubs(NAME, { keycodes = {
			currentSourceID = function() return world.source end,
			layouts = function(identities)
				if knobs.layouts_raises then error("no layouts") end
				if identities then return knobs.ids end
				return knobs.names
			end,
		} })
		function world.request(request)
			return probe.request(request or { source_id = ID, codes = { 41 } }, function(receipt, reason)
				world.results[#world.results + 1] = { receipt = receipt, reason = reason }
				world.order[#world.order + 1] = "result"
			end)
		end
		body(probe, world)
	end)
end

return { ID = ID, receipt_for = receipt_for, scoped = scoped }
