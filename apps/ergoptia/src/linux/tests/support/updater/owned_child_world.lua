--- tests/support/updater/owned_child_world.lua

--- ==============================================================================
--- MODULE: Owned Install Child World
--- DESCRIPTION:
--- The owned install over the modeled namespace, with its two children (the
--- receipt owner and the updated wrapper's smoke) and the admission timer held
--- until the test moves them.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.install_world")

local M = {}

local function modeled_uv(h, options)
	if options.no_timers then return {} end
	return { new_timer = function()
		if options.new_timer then return options.new_timer() end
		local timer = { stops = 0, closes = 0 }
		function timer:start(delay, interval, tick)
			if options.timer_start then options.timer_start() end
			timer.delay, timer.interval, timer.tick = delay, interval, tick
		end
		function timer:stop() timer.stops = timer.stops + 1 end
		function timer:close() timer.closes = timer.closes + 1 end
		h.timers[#h.timers + 1] = timer
		return timer
	end }
end

local function modeled_runner(h, options)
	return {
		supported = function() return options.unsupported ~= true end,
		spawn = function(executable, arguments, on_exit, admitted)
			local child = { executable = executable, arguments = arguments, admitted = admitted, settled = false,
				terminated = {} }
			function child.exit(code) child.settled = true; on_exit(code) end
			h.children[#h.children + 1] = child
			return {
				start = function()
					if options.start then return options.start(child) end
					return true
				end,
				isSettled = function() return child.settled end,
				terminate = function(force)
					child.terminated[#child.terminated + 1] = force
					if options.dies_at_once then child.settled = true end
				end,
			}
		end,
	}
end

local function modeled_factory(h)
	local function answered(done, result)
		local operation = {}
		function operation:is_settled() return true end
		function operation:request_cancel() return true end
		function operation:on_settled(listener) listener(); return true end
		done(result)
		return operation
	end
	local listings = { names = "linux/\n_shared/\nbin/\ninstall.sh\n", verbose = "drwxr-xr-x linux/\n" }
	return {
		install_current = function()
			h.asked = h.asked + 1
			return h.current(h)
		end,
		install_feed = function(_, kind, dir, done, consent)
			h.consent = consent
			h.fed[#h.fed + 1] = kind
			if kind == "extract" then return answered(done, { ok = h.world.ops.extract(World.ARCHIVE, dir) }) end
			return answered(done, { ok = true, stdout = listings[kind] })
		end,
		finish_install = function(_, keep, done)
			h.finished[#h.finished + 1] = keep and "retire" or "consume"
			return answered(done, { ok = true })
		end,
	}
end

local MODULES = { "luv", "core.process.adapters.program_runner", "updater.engine.ownership_receipt",
	"updater.engine.installer" }

--- Starts an owned install. options: { current, no_timers, unsupported,
--- new_timer, timer_start, start, dies_at_once, hooks }
--- @return table h
function M.start(options)
	options = options or {}
	local h = { world = World.new({ hooks = options.hooks }), children = {}, timers = {}, fed = {}, finished = {}, answers = {}, asked = 0,
		current = options.current or function() return true end }
	local held = {}
	for _, name in ipairs(MODULES) do held[name] = package.loaded[name]; package.loaded[name] = nil end
	package.loaded.luv = modeled_uv(h, options)
	package.loaded["core.process.adapters.program_runner"] = modeled_runner(h, options)
	package.loaded["updater.engine.ownership_receipt"] = {
		read_schema = function() return { MANIFEST = "receipt" } end,
		read_current = function() return nil, "absent" end,
		parse = function() end,
		verify = function() end,
	}
	local ran, failure = pcall(function()
		local installer = helpers.load_module("updater.engine.installer")
		local real = {}
		for name, port in pairs(h.world.ops) do
			real[name] = installer.DEFAULT_OPS[name]
			if real[name] then installer.DEFAULT_OPS[name] = port end
		end
		local ok, reason = pcall(function()
			h.operation = installer.install_owned({ factory = modeled_factory(h), reservation = "reservation",
				context = World.context(), expected_version = "v4.0.0" }, function(installed, detail)
				h.answers[#h.answers + 1] = { installed, detail }
			end)
		end)
		for name, port in pairs(real) do installer.DEFAULT_OPS[name] = port end
		assert(ok, reason)
	end)
	for _, name in ipairs(MODULES) do package.loaded[name] = held[name] end
	assert(ran, failure)
	return h
end

--- The child running now.
function M.child(h) return h.children[#h.children] end

--- Lets the running child exit and its admission timer see it.
function M.exit(h, code)
	M.child(h).exit(code)
	h.timers[#h.timers].tick()
	return h
end

return M
