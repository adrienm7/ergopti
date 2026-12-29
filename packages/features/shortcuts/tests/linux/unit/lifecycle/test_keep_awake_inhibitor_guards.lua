--- tests/unit/shortcuts/lifecycle/test_keep_awake_inhibitor_guards.lua

--- ==============================================================================
--- MODULE: What the idle inhibitor ignores, refuses and reports (Linux)
--- DESCRIPTION:
--- Only the live child's own complete ready marker on its standard output
--- announces the inhibitor; every refusal and loss is logged and notified; the
--- child is named, waited for its whole bound and given up once; and a resume
--- gives the inhibitor back once, never over one the user restarted.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()

local READY = "ERGOPTI_INHIBITED\n"

--- One owner over recorded ports.
--- @param world table|nil { present, refuse_start, cancel_refused, unarmed, known }
--- @return table owner, table seen
local function fixture(world)
	world = world or {}
	local seen = { children = {}, notices = {}, logs = {}, tags = {}, polls = {}, inputs_cancelled = 0,
		present = world.present ~= false, cancel_refused = world.cancel_refused, asked = {} }
	replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
		return function(tag, message, ...)
			seen.tags[tag] = true
			seen.logs[#seen.logs + 1] = level .. ": " .. string.format(message, ...)
		end
	end }))
	replace("core.i18n.engine.i18n", { get = function(key) return "T:" .. key end })
	replace("core.process.engine.system_commands", { resolve = function(name)
		if (world.known or { sh = true, cat = true })[name] then return "/t/" .. name end
		return nil, name .. " is missing"
	end })
	local previous = package.loaded["shortcuts.engine.keep_awake"]
	package.loaded["shortcuts.engine.keep_awake"] = nil
	local KeepAwake = require("shortcuts.engine.keep_awake")
	package.loaded["shortcuts.engine.keep_awake"] = previous
	local owner = KeepAwake.new({
		timings = { ms = function(_, key) return key == "inhibitor_poll_ms" and 10 or 31 end,
			sec = function() return 0.01 end },
		has_command = function() return seen.present end,
		pipe = function() return { cancel = function() seen.inputs_cancelled = seen.inputs_cancelled + 1 end } end,
		start = function(_, args, options)
			local child = { args = args, options = options, started = world.refuse_start ~= true,
				settled = false, running = true, cancels = 0 }
			function child:is_running() return self.running end
			function child:is_settled() return self.settled end
			function child:on_settled(fn) self.listener = fn return true end
			function child:cancel() self.cancels = self.cancels + 1 return false end
			function child:say(chunk, kind) self.options.on_output(chunk, kind or "stdout") end
			function child:exit() self.settled = true self.listener() end
			seen.children[#seen.children + 1] = child
			return child
		end,
		scheduler = { every = function(_, fn) seen.polls[#seen.polls + 1] = fn return { armed = world.unarmed ~= true } end,
			cancel = function() return not seen.cancel_refused end },
		notify = function(key) seen.notices[#seen.notices + 1] = key end,
		now_ms = function() return 0 end,
		record_session = function() return true end,
	})
	return owner, seen
end

--- Runs one case, restoring the replaced modules whatever it did.
local function case(name, world, body)
	helpers.it("(mutation-keep-awake) " .. name, function()
		local ok, err = pcall(function() body(fixture(world)) end)
		put_back()
		if not ok then error(err, 0) end
	end)
end

local function count(list, value)
	local n = 0
	for _, each in ipairs(list) do if each == value then n = n + 1 end end
	return n
end

helpers.describe("Linux idle inhibitor: the child and its ready marker", function()
	case("the child is named to logind with its translated reason", nil, function(owner, seen)
		owner.toggle()
		local args = seen.children[1].args
		helpers.assert_eq({ args[1], args[2], args[3], args[4], args[5] }, { "--what=idle", "--mode=block",
			"--who=Ergopti", "--why=T:sg_actions.activity_simulation", "--" })
		helpers.assert_eq(seen.children[1].options.capture_tail, true)
	end)

	case("only a complete marker on standard output announces it, once", nil, function(owner, seen)
		owner.toggle()
		local child = seen.children[1]
		child:say(READY, "stderr")
		child:say("ERGOPTI_")
		helpers.assert_eq(owner.is_active(), false)
		child:say("INHIBITED\n")
		child:say(READY)
		helpers.assert_eq(owner.is_active(), true)
		helpers.assert_eq(seen.notices, { "keepawake.started" })
		helpers.assert_eq(count(seen.logs, "info: Session idle inhibitor acquired."), 1)
		helpers.assert_eq(seen.tags, { ["shortcuts.engine.keep_awake"] = true })
	end)

	case("a marker after the stop, or from an ended child, announces nothing", nil, function(owner, seen)
		owner.toggle()
		local first = seen.children[1]
		owner.stop()
		first:say(READY)
		helpers.assert_eq(seen.notices, {})
		first:exit()
		owner.toggle()
		first:say(READY)
		helpers.assert_eq(owner.is_active(), false, "the new child has not answered")
		helpers.assert_eq(seen.notices, {})
	end)

	case("an ended session credited to the metrics warns about nothing", nil, function(owner, seen)
		owner.toggle()
		seen.children[1]:say(READY)
		owner.stop()
		seen.children[1]:exit()
		for _, line in ipairs(seen.logs) do helpers.assert_true(line:sub(1, 5) ~= "warn:", line) end
	end)

	case("the child is waited for its whole bound, then given up", nil, function(owner, seen)
		owner.toggle()
		for _ = 1, 3 do seen.polls[1]() end
		helpers.assert_eq(seen.notices, {})
		seen.polls[1]()
		helpers.assert_eq(seen.notices, { "notify.keep_awake_failed" })
		helpers.assert_eq(count(seen.logs,
			"error: Keep-awake lost or refused: the session idle inhibitor is unavailable."), 1)
		helpers.assert_eq(seen.children[1].cancels, 1)
	end)

	case("a poll while stopping only retries the cleanup", nil, function(owner, seen)
		owner.toggle()
		local child = seen.children[1]
		owner.stop()
		child.running = false
		seen.polls[1]()
		helpers.assert_eq(child.cancels, 2)
		helpers.assert_eq(seen.notices, {})
	end)
end)

helpers.describe("Linux idle inhibitor: refusals and losses", function()
	case("a missing systemd-inhibit is logged and notified", { present = false }, function(owner, seen)
		helpers.assert_eq(owner.toggle(), false)
		helpers.assert_eq(seen.logs, { "error: Keep-awake refused: systemd-inhibit is not installed." })
		helpers.assert_eq(seen.notices, { "notify.keep_awake_failed" })
	end)

	for _, missing in ipairs({ "sh", "cat" }) do
		case("a missing " .. missing .. " is named in the refusal",
			{ known = { sh = missing ~= "sh", cat = missing ~= "cat" } }, function(owner, seen)
			helpers.assert_eq(owner.toggle(), false)
			helpers.assert_eq(seen.logs, { "error: Keep-awake refused: " .. missing .. " is missing." })
		end)
	end

	case("a child that cannot start is logged, canceled and its input closed", { refuse_start = true },
		function(owner, seen)
			helpers.assert_eq(owner.toggle(), false)
			helpers.assert_eq(seen.logs[1], "error: Keep-awake refused: inhibitor process could not start.")
			helpers.assert_eq(seen.children[1].cancels, 1)
			helpers.assert_eq(seen.inputs_cancelled, 1)
		end)

	case("a poll that cannot be armed is notified", { unarmed = true }, function(owner, seen)
		helpers.assert_eq(owner.toggle(), false)
		helpers.assert_eq(seen.notices, { "notify.keep_awake_failed" })
	end)

	case("a child that exits by itself is logged and notified", nil, function(owner, seen)
		owner.toggle()
		seen.children[1]:exit()
		helpers.assert_eq(seen.logs[1],
			"error: Keep-awake lost or refused: the inhibitor process settled unexpectedly.")
		helpers.assert_eq(seen.notices, { "notify.keep_awake_failed" })
	end)

	case("a stop whose poll cannot be retired is not settled", { cancel_refused = true }, function(owner, seen)
		owner.toggle()
		seen.children[1].settled = true
		helpers.assert_eq(owner.stop(), false)
		seen.cancel_refused = false
		helpers.assert_eq(owner.stop(), true)
	end)

	case("a settlement listener is told once, and only a function is one", nil, function(owner, seen)
		helpers.assert_eq(owner.when_settled(nil), false)
		owner.toggle()
		helpers.assert_eq(owner.when_settled("later"), false)
		local calls = 0
		owner.when_settled(function() calls = calls + 1 end)
		owner.stop()
		seen.children[1]:exit()
		owner.toggle()
		owner.stop()
		seen.children[2]:exit()
		helpers.assert_eq(calls, 1)
	end)

	case("a pause state that is no boolean is refused at its caller", nil, function(owner)
		local line
		local ok, err = pcall(function()
			line = debug.getinfo(1, "l").currentline owner.set_paused("yes")
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("test_keep_awake_inhibitor_guards.lua:" .. line
			.. ": keep_awake.set_paused() needs a boolean pause state", 1, true) ~= nil, tostring(err))
	end)
end)

--- Turns an owner's inhibitor on and confirms it.
local function running(owner, seen)
	owner.toggle()
	seen.children[#seen.children]:say(READY)
end

helpers.describe("Linux idle inhibitor: what a resume gives back", function()
	case("two resumes waiting on one old child try once", nil, function(owner, seen)
		running(owner, seen)
		for _ = 1, 2 do
			owner.set_paused(true)
			owner.set_paused(false)
		end
		seen.present = false
		seen.children[1]:exit()
		helpers.assert_eq(count(seen.logs, "error: Keep-awake could not start again on resume."), 1)
		helpers.assert_eq(count(seen.notices, "notify.keep_awake_failed"), 1)
	end)

	case("an inhibitor the user turned off is not given back by a later pause", nil, function(owner, seen)
		running(owner, seen)
		owner.set_paused(true)
		seen.children[1]:exit()
		owner.set_paused(false)
		owner.toggle()
		seen.children[2]:exit()
		owner.set_paused(true)
		owner.set_paused(false)
		helpers.assert_eq(#seen.children, 2)
	end)

	case("a resume leaves alone an inhibitor already started again", nil, function(owner, seen)
		running(owner, seen)
		owner.set_paused(true)
		owner.when_settled(function() owner.toggle() end)
		owner.set_paused(false)
		seen.children[1]:exit()
		helpers.assert_eq(#seen.children, 2)
		helpers.assert_eq(seen.children[2].cancels, 0)
	end)
end)
