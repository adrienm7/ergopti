--- common/tests/lua/driver_shared_logic_contract.lua

--- ==============================================================================
--- MODULE: Driver Shared Logic Contract
--- DESCRIPTION:
--- Direct controls for the small shared modules that took the logic the macOS
--- and Linux drivers each carried a copy of (maintainer decision of
--- 2026-12-07: no Lua function is duplicated between the two drivers). Both
--- drivers register these cases, so the one copy answers the same on both.
--- ==============================================================================

local M = {}

--- A logger that records its error lines.
--- @return table logger, table lines
local function recording_logger()
	local lines = {}
	return {
		error = function(tag, fmt, ...) lines[#lines + 1] = tag .. "|" .. string.format(fmt, ...) end,
	}, lines
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local InitGuard = require("core.lifecycle.engine.init_guard")

	helpers.describe("shared init guard (driver-shared-logic)", function()
		helpers.it("(driver-shared-logic) a ready module passes without a log line", function()
			local logger, lines = recording_logger()
			helpers.assert_eq(InitGuard.ready(logger, "tag", {}, "f", "M.init()", "x"), true)
			helpers.assert_eq(#lines, 0)
		end)

		helpers.it("(driver-shared-logic) an unready module refuses with the line each copy wrote", function()
			local logger, lines = recording_logger()
			helpers.assert_eq(InitGuard.ready(logger, "mod", nil, "start", "M.init()", "shared state not initialized"), false)
			helpers.assert_eq(InitGuard.ready(logger, "mod", false, "stop", "M.setup()", "bridge not functional"), false)
			helpers.assert_eq(lines[1], "mod|'start' called before M.init() — shared state not initialized.")
			helpers.assert_eq(lines[2], "mod|'stop' called before M.setup() — bridge not functional.")
		end)
	end)

	local LifecycleCallbacks = require("core.process.engine.lifecycle_callbacks")

	helpers.describe("shared process lifecycle callbacks (driver-shared-logic)", function()
		helpers.it("(driver-shared-logic) a function joins its list, anything else is refused with one warning", function()
			local warnings = {}
			local logger = { warn = function(tag, fmt, ...) warnings[#warnings + 1] = tag .. "|" .. string.format(fmt, ...) end }
			local list = {}
			local callback = function() end
			helpers.assert_eq(LifecycleCallbacks.add(list, callback, logger, "lc", "onAppQuit"), true)
			helpers.assert_eq(LifecycleCallbacks.add(list, "nope", logger, "lc", "onAppQuit"), false)
			helpers.assert_eq(#list, 1)
			helpers.assert_true(list[1] == callback, "the registered function is kept")
			helpers.assert_eq(warnings[1], "lc|onAppQuit(): argument is not a function — ignored.")
		end)
	end)

	local TableUtil = require("core.text.engine.table_util")

	helpers.describe("shared table comparisons (driver-shared-logic)", function()
		helpers.it("(driver-shared-logic) deep_equal compares scalars and tables at every depth", function()
			helpers.assert_true(TableUtil.deep_equal(1, 1) and TableUtil.deep_equal("a", "a") and TableUtil.deep_equal(nil, nil))
			helpers.assert_true(not TableUtil.deep_equal(1, "1"), "different types differ")
			helpers.assert_true(TableUtil.deep_equal({ a = { 1, 2 }, b = "x" }, { b = "x", a = { 1, 2 } }))
			helpers.assert_true(not TableUtil.deep_equal({ a = { 1, 2 } }, { a = { 1, 3 } }), "a nested value differs")
			helpers.assert_true(not TableUtil.deep_equal({ a = 1 }, { a = 1, b = 2 }), "an extra key on the right differs")
			helpers.assert_true(not TableUtil.deep_equal({ a = 1, b = 2 }, { a = 1 }), "an extra key on the left differs")
		end)

		helpers.it("(driver-shared-logic) shallow_equal compares one level of two tables only", function()
			local shared = {}
			helpers.assert_true(TableUtil.shallow_equal({ a = 1, t = shared }, { t = shared, a = 1 }))
			helpers.assert_true(not TableUtil.shallow_equal({ t = {} }, { t = {} }), "nested tables compare by identity")
			helpers.assert_true(not TableUtil.shallow_equal({ a = 1 }, { a = 1, b = false }), "an extra key differs")
			helpers.assert_true(not TableUtil.shallow_equal(1, 1), "scalars are not tables")
		end)

		helpers.it("(driver-shared-logic) count_where counts the accepted values only", function()
			helpers.assert_eq(TableUtil.count_where({ 1, 2, 3, x = 4 }, function(v) return v % 2 == 0 end), 2)
			helpers.assert_throws(function() TableUtil.count_where({}, nil) end)
		end)
	end)

	helpers.describe("shared small driver rules (driver-shared-logic)", function()
		helpers.it("(driver-shared-logic) a developer root must name the clone the driver runs from", function()
			local DevSourceRoot = require("core.lifecycle.engine.dev_source_root")
			local function env(value) return function(name) return name == DevSourceRoot.ENVIRONMENT and value or nil end end
			helpers.assert_nil(DevSourceRoot.resolve(env(nil), "/x/" .. require("core.text._generated.repo_paths").ids["ergoptia.linux"], "/" .. require("core.text._generated.repo_paths").ids["ergoptia.linux"]))
			helpers.assert_nil(DevSourceRoot.resolve(env(""), "/x", "/y"))
			helpers.assert_eq(DevSourceRoot.resolve(env("/c"), "/c/" .. require("core.text._generated.repo_paths").ids["ergoptia.macos"], "/" .. require("core.text._generated.repo_paths").ids["ergoptia.macos"]), "/c")
			helpers.assert_throws(function() DevSourceRoot.resolve(env("c"), "c/d", "/d") end)
			helpers.assert_throws(function() DevSourceRoot.resolve(env("/c/"), "/c//d", "/d") end)
			helpers.assert_throws(function() DevSourceRoot.resolve(env("/c"), "/other/d", "/d") end)
		end)

		helpers.it("(driver-shared-logic) a followed configuration directory is a path or none", function()
			local Followed = require("core.logger.engine.followed_config_dir")
			helpers.assert_eq(Followed.admit("/home/u/.config", "logger"), "/home/u/.config")
			helpers.assert_nil(Followed.admit("", "logger"))
			helpers.assert_nil(Followed.admit(nil, "logger"))
			helpers.assert_throws(function() Followed.admit(7, "logger") end)
		end)

		helpers.it("(driver-shared-logic) a slow segment is reported once per window", function()
			local Segments = require("metrics.engine.perf.hotpath_segments")
			local lines = {}
			local report = Segments.new_slow_reporter(function(fmt, ...) lines[#lines + 1] = string.format(fmt, ...) end)
			local slow = { segment = "a.b", own_ms = 7, total_ms = 9, parent = "none" }
			report(slow, 0)
			report(slow, 1)
			report(slow, Segments.LOG_WINDOW_MS + 1)
			helpers.assert_eq(#lines, 2)
			helpers.assert_eq(lines[1], "Slow a.b: 7.00 ms own, 9.00 ms total, parent none (0 similar since the last line).")
			helpers.assert_eq(lines[2], "Slow a.b: 7.00 ms own, 9.00 ms total, parent none (1 similar since the last line).")
		end)

		helpers.it("(driver-shared-logic) a scan result copy is detached and carries the key only on request", function()
			local PortsCore = require("ai.engine.local_servers.ports_core")
			local scan = { running = true, pids = { 4, 5 }, base_url = "http://127.0.0.1:1", port = 1, source = "s",
				detail = "d", api_key = "k" }
			local with_key, without = PortsCore.copy_result(scan, true), PortsCore.copy_result(scan, false)
			helpers.assert_eq(with_key.api_key, "k")
			helpers.assert_nil(without.api_key)
			helpers.assert_true(with_key.pids ~= scan.pids and with_key.pids[2] == 5, "the pids are copied")
			helpers.assert_nil(PortsCore.copy_result(nil, true))
		end)

		helpers.it("(driver-shared-logic) an unknown personal field is masked", function()
			local Mask = require("hotstrings.engine.personal_info.mask")
			local declaration = { fields = { email = { masked = false }, iban = { masked = true }, phone = {} } }
			helpers.assert_eq(Mask.is_field_masked("email", declaration), false)
			helpers.assert_eq(Mask.is_field_masked("iban", declaration), true)
			helpers.assert_eq(Mask.is_field_masked("phone", declaration), true)
			helpers.assert_eq(Mask.is_field_masked("unknown", declaration), true)
			helpers.assert_eq(Mask.is_field_masked(nil, declaration), true)
		end)

		helpers.it("(driver-shared-logic) a spawn request is refused by slot", function()
			local SpawnArgs = require("core.process.engine.spawn_args")
			helpers.assert_eq(SpawnArgs.validate("/bin/sh", { "-c", "true" }), "")
			helpers.assert_eq(SpawnArgs.validate("/bin/sh", nil), "")
			helpers.assert_eq(SpawnArgs.validate("", nil), "executable must be a non-empty string")
			helpers.assert_eq(SpawnArgs.validate("a\0b", nil), "executable must not contain NUL")
			helpers.assert_eq(SpawnArgs.validate("x", "y"), "args must be a table, got string")
			helpers.assert_eq(SpawnArgs.validate("x", { a = "1" }), "args must be a pure array, not a keyed or sparse table")
			helpers.assert_eq(SpawnArgs.validate("x", { "1", 2 }), "argument 2 must be a string, got number")
			helpers.assert_eq(SpawnArgs.validate("x", { "a\0" }), "argument 1 must not contain NUL")
		end)

		helpers.it("(driver-shared-logic) a captured facade is current until it or a captured function is replaced", function()
			local FacadeCapture = require("core.lifecycle.engine.facade_capture")
			local name = "tests.driver_shared_logic.facade"
			local facade = { run = function() end }
			package.loaded[name] = facade
			local captured = FacadeCapture.capture(name, facade, { "run" })
			helpers.assert_eq(FacadeCapture.current(captured), true)
			facade.run = function() end
			helpers.assert_eq(FacadeCapture.current(captured), false, "a replaced function withdraws the facade")
			package.loaded[name] = { run = captured.fns.run }
			helpers.assert_eq(FacadeCapture.current(captured), false, "a replaced module withdraws the facade")
			package.loaded[name] = nil
			helpers.assert_eq(FacadeCapture.current(FacadeCapture.capture(name, nil, { "run" })), false)
		end)

		helpers.it("(driver-shared-logic) only a token of the installer's shape is admitted", function()
			local Token = require("updater.engine.boot_ready_token")
			local function env(value) return function() return value end end
			helpers.assert_eq(Token.admitted(env("/tmp/ergopti-boot-ready.Ab1/ready")), "/tmp/ergopti-boot-ready.Ab1/ready")
			helpers.assert_nil(Token.admitted(env(nil)))
			local path, foreign = Token.admitted(env("/tmp/x/ready"))
			helpers.assert_nil(path)
			helpers.assert_eq(foreign, true)
			path, foreign = Token.admitted(env("/tmp/../ergopti-boot-ready.a/ready"))
			helpers.assert_nil(path)
			helpers.assert_eq(foreign, true)
		end)

		helpers.it("(driver-shared-logic) a token is written once, through a temporary file", function()
			local Token = require("updater.engine.boot_ready_token")
			local files, renames, removed = {}, {}, {}
			local function open(path)
				return { write = function(_, ...) files[path] = table.concat({ ... }); return true end,
					close = function() return true end }
			end
			local token_path = "/tmp/ergopti-boot-ready.x1/ready"
			local lines = {}
			local logger = {}
			for _, level in ipairs({ "info", "warn", "error", "success" }) do
				logger[level] = function(_, fmt, ...) lines[#lines + 1] = level .. ":" .. string.format(fmt, ...) end
			end
			local reporter = Token.new({ logger = logger, tag = "t", pid = function() return "42" end,
				getenv = function() return token_path end, io_open = open,
				rename = function(from, to) renames[#renames + 1] = from .. ">" .. to; return true end,
				remove = function(p) removed[#removed + 1] = p end,
				words = { foreign = "f", absent = "a %s", no_pid = "n", ready = "r %s", quit = "q %s" } })
			helpers.assert_eq(reporter.report("boot"), true)
			helpers.assert_eq(reporter.report("again"), false, "the report is written once")
			helpers.assert_eq(files[token_path .. ".tmp"], "42\n")
			helpers.assert_eq(renames[1], token_path .. ".tmp>" .. token_path)
			helpers.assert_eq(reporter.report_quit("quit"), true)
			helpers.assert_eq(files[token_path .. ".tmp"], Token.QUIT_REPORT .. "\n")
			helpers.assert_eq(lines[#lines], "success:q quit")
			helpers.assert_eq(#removed, 0)
		end)

		helpers.it("(driver-shared-logic) the session core admits a request in declaration order", function()
			local Core = require("diagnostics.engine.field_run.session_core")
			local spec = { schema = 1, max_request_bytes = 4096, deadline_seconds = { min = 1, default = 60, max = 600 },
				steps = { { id = "a" }, { id = "b" } } }
			spec.step_by_id = { a = spec.steps[1], b = spec.steps[2] }
			local rules = { all_steps = "all", is_request_id = function(v) return type(v) == "string" and v ~= "" end,
				allowed_key = function(k) return k == "schema" or k == "request_id" or k == "steps" end }
			local request = Core.parse_request(spec, '{"schema":1,"request_id":"r1","steps":["b","a"]}', rules)
			helpers.assert_eq(request.steps[1].id, "a")
			helpers.assert_eq(request.deadline_seconds, 60)
			local _, reason, echoed = Core.parse_request(spec, '{"schema":1,"request_id":"r2","steps":["z"]}', rules)
			helpers.assert_eq(reason, "unknown_step")
			helpers.assert_eq(echoed, "r2")
			helpers.assert_eq(select(2, Core.parse_request(spec, '{"schema":1,"request_id":"r3","steps":["a"],"x":1}', rules)),
				"malformed")
			helpers.assert_throws(function() Core.name_set({ "a", "a" }, "verdicts", error) end)
		end)

		helpers.it("(driver-shared-logic) the revalidating JSON reader decodes again only changed bytes", function()
			local SharedJson = require("core.fs.engine.shared_json")
			local text, reads = '{"a":1}', 0
			local read_json = SharedJson.revalidating(function(rel) return "/s/" .. rel end,
				function() reads = reads + 1; return text end)
			local first = read_json("x.json")
			helpers.assert_true(read_json("x.json") == first, "identical bytes answer the identical value")
			text = '{"a":2}'
			helpers.assert_eq(read_json("x.json").a, 2)
			text = "not json"
			local value, err = read_json("x.json")
			helpers.assert_nil(value)
			helpers.assert_eq(err, "common/x.json is not valid JSON")
			helpers.assert_eq(reads, 4)
		end)

		helpers.it("(driver-shared-logic) an unknown action parameter kind raises", function()
			local Validation = require("shortcuts.engine.actions.parameter_validation")
			local ports = { wrap_pair = function() return true end, send_input = function() return nil end,
				translation_valid = function() return true end, unknown = function(spec) error("unknown " .. spec) end }
			helpers.assert_eq(Validation.validate(nil, "x", ports), true)
			helpers.assert_eq(Validation.validate("url", "https://e.test/a", ports), true)
			helpers.assert_eq(Validation.validate("search_url", "https://e.test/?q=%s", ports), true)
			helpers.assert_eq(Validation.validate("search_url", "https://e.test/", ports), false)
			helpers.assert_throws(function() Validation.validate("mystery", "https://e.test", ports) end)
		end)
	end)
end

return M
