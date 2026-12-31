--- tests/unit/core/lifecycle/daemon/test_daemon_boot_load.lua

--- ==============================================================================
--- MODULE: What The Entry Does While It Loads
--- DESCRIPTION:
--- The interpreter it prepares, the modules it takes, what it hands them and
--- how it reports a load that fails, before main() reads a command line.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")


--- Runs a case, then puts back the globals it replaced.
local function keeping_globals(body)
	local collect, shim = collectgarbage, utf8
	local ok, detail = pcall(body)
	_G.collectgarbage, _G.utf8 = collect, shim
	collect("restart")
	if not ok then error(detail, 0) end
end

--- Records what the collector is asked, in the order of the world's calls.
local function recording_collector(world)
	local collect = collectgarbage
	_G.collectgarbage = function(option, ...)
		Ports.note(world, "gc." .. tostring(option))
		return collect(option, ...)
	end
end

local function sequence(world)
	local out = {}
	for _, name in ipairs(world.order) do
		if name:match("^gc%.") or name == "settings.apply" then out[#out + 1] = name end
	end
	return out
end

local function printed(world)
	local out = {}
	for _, call in ipairs(world.called("print")) do out[#out + 1] = tostring(call[1]) end
	return out
end

local function stderr(world)
	local out = {}
	for _, call in ipairs(world.called("stderr")) do
		for _, part in ipairs(call) do out[#out + 1] = tostring(part) end
	end
	return table.concat(out)
end

--- Makes one module of the tree unloadable for a boot.
local function unloadable(name, loader, installed, more, body)
	World.run({ prepare = function(world)
		package.loaded["core.logger.engine.sink"].is_installed = function() return installed end
		package.loaded[name] = nil
		package.preload[name] = loader
		if more then more(world) end
	end }, function(world)
		package.preload[name] = nil
		body(world)
	end)
end

helpers.describe("the interpreter it prepares", function()
	helpers.it("collects nothing while loading, then collects again in main", function()
		keeping_globals(function()
			World.ready({ prepare = recording_collector }, function(world)
				helpers.assert_eq(sequence(world), { "gc.stop", "gc.restart", "settings.apply" })
			end)
		end)
	end)

	helpers.it("collects again after a load that failed", function()
		keeping_globals(function()
			unloadable("hotstrings.engine.injector", function() error("half updated tree") end, false,
				recording_collector, function(world)
					helpers.assert_eq(sequence(world), { "gc.stop", "gc.restart" })
				end)
		end)
	end)

	helpers.it("installs the utf8 functions the shared modules use", function()
		keeping_globals(function()
			World.ready({ prepare = function() _G.utf8 = nil end }, function()
				helpers.assert_eq(utf8 and utf8.len("é★"), 2)
			end)
		end)
	end)

	helpers.it("leaves no file open behind it", function()
		keeping_globals(function()
			World.ready({ prepare = function()
				local collect = collectgarbage
				collect("stop")
				_G.collectgarbage = function(option, ...)
					if option ~= "restart" then return collect(option, ...) end
				end
			end }, function()
				local ffi = require("ffi")
				pcall(ffi.cdef, "long readlink(const char *, char *, size_t);")
				local buffer, open = ffi.new("char[4096]"), {}
				for descriptor = 0, 1023 do
					local length = tonumber(ffi.C.readlink("/proc/self/fd/" .. descriptor, buffer, 4096))
					if length > 0 then
						local target = ffi.string(buffer, length)
						if target:find("/entry_guard.lua", 1, true) then open[#open + 1] = target end
					end
				end
				helpers.assert_eq(open, {})
			end)
		end)
	end)
end)

helpers.describe("what it hands the modules it takes", function()
	helpers.it("takes the host environment and the program folders before anything runs", function()
		World.ready({ prepare = function(world)
			package.loaded["core.process.adapters.host_environment"].install = function() Ports.note(world, "host.install") end
			package.loaded["core.process.engine.system_commands"].init = function(deps) Ports.note(world, "commands.init", deps) end
			local undone = false
			package.loaded["updater.engine.config_backup"].recover = function() undone = true end
			package.loaded["updater.engine.config_backup"].tell_undone = function() Ports.note(world, "told", world.count("adopt")) end
			package.loaded["settings.engine.scope.script_scope"].adopt_configured = function() Ports.note(world, "adopt", undone) end
		end }, function(world)
			helpers.assert_eq(world.count("host.install"), 1)
			helpers.assert_eq(world.called("commands.init"), { { {} } })
			helpers.assert_eq(world.called("adopt"), { { true } }, "a cut restore is undone first (config-cut)")
			helpers.assert_eq(world.called("told"), { { 1 } }, "and told in the language of the settings (config-cut)")
		end)
	end)

	helpers.it("signs its log lines with its own name", function()
		World.ready({ prepare = function(world)
			local log = package.loaded["core.logger.engine.shim"]
			local info = log.info
			log.info = function(owner, message, ...)
				if tostring(message):find("Using device", 1, true) then Ports.note(world, "owner", owner) end
				return info(owner, message, ...)
			end
		end }, function(world)
			helpers.assert_eq(world.called("owner"), { { "ergopti_hotstrings" } })
		end)
	end)

	helpers.it("gives the focus guard the secure field probe it found", function()
		local detector = {}
		World.ready({ optional = { ["platform.focus.secure_field_detector"] = detector } }, function(world)
			helpers.assert_true(world.guard_options.detector == detector)
		end)
	end)

	helpers.it("lets the report shortcut read the keys of the daemon's own windows", function()
		World.ready({ prepare = Optional.with({ "webview" }, function()
			package.loaded["diagnostics.ui.report_shortcut"] = { on_key_press = function(event) return "took " .. event end }
		end) }, function()
			local webview = package.loaded["core.ui.ui.webview_manager"]
			helpers.assert_eq(webview.own_window_key("F9"), "took F9")
		end)
	end)

	helpers.it("explains in its usage what observing the keyboard costs", function()
		World.run({ args = { "--help" } }, function(world)
			local lines = printed(world)
			helpers.assert_eq(lines[2], "", "a blank line after the usage line")
			local text = table.concat(lines, "\n")
			for _, words in ipairs({ "Physical keys then reach the application", "expansion is being typed",
				"Use only if the grab misbehaves" }) do
				helpers.assert_true(text:find(words, 1, true) ~= nil, words)
			end
		end)
	end)
end)

helpers.describe("a load that fails", function()
	helpers.it("stops when WebKit's collector cannot leave the reload signal", function()
		World.run({ prepare = function()
			package.loaded["core.lifecycle.engine.shutdown.signal_handlers"].reserve_webkit_gc_signal = function()
				return false, "no free signal"
			end
		end }, function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_eq(world.count("hook.start"), 0)
			helpers.assert_true(world.logged("error", "Daemon boot failed before its main loop: no free signal\n"))
		end)
	end)

	helpers.it("keeps the stack in its log, without a crash reporter yet", function()
		unloadable("hotstrings.engine.injector", function() error("half updated tree") end, true, function(world)
			package.loaded["diagnostics.engine.reports.crash_reporter"] = nil
			local log = package.loaded["core.logger.engine.shim"]
			local write = log.error
			log.error = function(owner, ...)
				Ports.note(world, "owner", owner)
				return write(owner, ...)
			end
		end, function(world)
			helpers.assert_eq(world.called("owner"), { { "ergopti_hotstrings" } })
			helpers.assert_eq(world.exit, 1)
			helpers.assert_true(world.logged("error", "half updated tree"))
			helpers.assert_true(world.logged("error", "stack traceback:"))
		end)
	end)

	helpers.it("prints the stack on its own line when no log can take it", function()
		unloadable("hotstrings.engine.injector", function() error("half updated tree") end, false, nil, function(world)
			local text = stderr(world)
			helpers.assert_true(text:find("stack traceback:", 1, true) ~= nil, text)
			helpers.assert_eq(text:sub(-1), "\n")
		end)
	end)

	helpers.it("refuses to run without the shared word terminators", function()
		local name = "layouts.engine.layers.terminators"
		for _, loader in ipairs({ function() return false end, function() error("catalogue gone") end }) do
			unloadable(name, loader, true, nil, function(world)
				helpers.assert_eq(world.exit, 1)
				helpers.assert_eq(world.count("hook.start"), 0)
				helpers.assert_true(world.logged("error", "shared " .. name .. " failed to load ("))
				helpers.assert_true(world.logged("error",
					": shared " .. name .. " is required but failed to load"))
			end)
		end
	end)
end)

return helpers
