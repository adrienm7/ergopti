--- tests/unit/core/logger/test_bootstrap_record.lua

--- ==============================================================================
--- MODULE: Pre-sink Fatal Record
--- DESCRIPTION:
--- One closed line per fatal outcome, in the default logs folder, with the
--- severity of the outcome; a folder or file that refuses is answered, never
--- raised.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.logger.engine.bootstrap_log"

--- Runs one case with the folder, process and writer ports held in memory.
--- @param setup table Refusals: unresolved, open, write, close.
--- @param body function Receives (Bootstrap, state).
local function with_bootstrap(setup, body)
	local state = { commands = {}, opens = {}, written = "", closes = 0 }
	local doubles = {
		["settings.engine.paths"] = { default_logs_dir = function()
			if setup.unresolved then error("no state folder") end
			return "/state/ergopti/logs"
		end },
		["core.fs.engine.regular_file_writer"] = { open = function(path, mode)
			state.opens[#state.opens + 1] = { path, mode }
			if setup.open then return nil, "refused" end
			return {
				write = function(self, ...)
					if setup.write then return nil, "refused" end
					state.written = state.written .. table.concat({ ... })
					return self
				end,
				close = function()
					state.closes = state.closes + 1
					if setup.close then return nil, "refused" end
					return true
				end,
			}
		end },
	}
	local saved, previous = {}, package.loaded[MODULE]
	for name, double in pairs(doubles) do saved[name] = package.loaded[name]; package.loaded[name] = double end
	package.loaded[MODULE] = nil
	local execute = os.execute
	os.execute = function(command) state.commands[#state.commands + 1] = command; return 0 end
	local ok, err = xpcall(function() body(require(MODULE), state) end, debug.traceback)
	os.execute = execute
	package.loaded[MODULE] = previous
	for name in pairs(doubles) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

helpers.describe("linux-bootstrap-record", function()
	helpers.it("writes each code with its severity to the default folder, creating it first", function()
		for code, severity in pairs({
			session_lock_refused = "ERROR", privacy_admission_refused = "ERROR",
			second_instance_yielded = "WARNING", boot_failed = "ERROR",
		}) do
			with_bootstrap({}, function(Bootstrap, state)
				helpers.assert_eq(Bootstrap.severity(code), severity, code)
				local written, reason = Bootstrap.append(code)
				helpers.assert_eq(written, true, code)
				helpers.assert_nil(reason)
				helpers.assert_eq(state.opens, { { "/state/ergopti/logs/bootstrap.log", "a" } })
				helpers.assert_eq(state.commands,
					{ helpers.program("mkdir") .. " -p '/state/ergopti/logs' 2>/dev/null" })
				helpers.assert_true(state.written:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d %[" .. severity
					.. "%] %[bootstrap%] [^\n]+\n$") ~= nil, state.written)
				helpers.assert_contains(state.written, Bootstrap.CODES[code])
				helpers.assert_eq(state.closes, 1)
			end)
		end
	end)

	helpers.it("an explicit folder replaces the default one", function()
		with_bootstrap({ unresolved = true }, function(Bootstrap, state)
			helpers.assert_eq(Bootstrap.append("boot_failed", { dir = "/fixture" }), true)
			helpers.assert_eq(state.opens[1][1], "/fixture/bootstrap.log")
		end)
		with_bootstrap({}, function(Bootstrap, state)
			helpers.assert_eq(Bootstrap.append("boot_failed", {}), true)
			helpers.assert_eq(state.opens[1][1], Bootstrap.path())
		end)
	end)

	helpers.it("an unknown code touches nothing", function()
		with_bootstrap({}, function(Bootstrap, state)
			local written, reason = Bootstrap.append("free text")
			helpers.assert_eq(written, false)
			helpers.assert_eq(reason, "unknown bootstrap code")
			helpers.assert_eq(#state.commands + #state.opens, 0)
		end)
	end)

	helpers.it("every refusal is answered with its reason", function()
		for _, case in ipairs({
			{ { unresolved = true }, "default logs folder unresolved" },
			{ { open = true }, "bootstrap log not writable" },
			{ { write = true }, "bootstrap log write refused" },
			{ { close = true }, "bootstrap log write refused" },
		}) do
			with_bootstrap(case[1], function(Bootstrap, state)
				local written, reason = Bootstrap.append("boot_failed")
				helpers.assert_eq(written, false, case[2])
				helpers.assert_eq(reason, case[2])
				if case[1].write then helpers.assert_eq(state.closes, 1, "a failed write still closes") end
			end)
		end
	end)
end)
