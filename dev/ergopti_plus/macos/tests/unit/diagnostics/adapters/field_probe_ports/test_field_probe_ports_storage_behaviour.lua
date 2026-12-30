--- tests/unit/diagnostics/adapters/field_probe_ports/test_field_probe_ports_storage_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Probe Ports Storage
--- DESCRIPTION:
--- The configuration files, logs folder, watcher and keystats database readings
--- of the field probe ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_probe_ports_world")

local with_ports = World.with_ports





-- ==========================
-- ==========================
-- ======= 1/ Storage =======
-- ==========================
-- ==========================

--- A logger double over one logs folder that records nothing.
local function logs_logger(dir)
	return { logs_dir = function() return dir end, today_log_path = function() return "/logs/today.log" end }
end

--- Runs log_facts over a scripted folder and probe file.
--- @param script table { dir, today, write, close, remove, attributes, names }
local function scripted_log_facts(script)
	local facts
	local trace = { opened = {}, removed = {}, listed = {} }
	local world = {
		modules = {
			["core.logger.engine.logger"] = logs_logger(script.dir),
			["core.fs.adapters.file_system"] = { exists = function(path)
				trace.asked = path
				return script.today
			end },
			["core.fs.engine.dir"] = { entries = function(dir)
				trace.listed[#trace.listed + 1] = dir
				return script.names or {}
			end },
		},
		hs = { fs = { attributes = function(path) return (script.attributes or {})[path] end } },
		globals = {
			{ io, "open", function(path, mode)
				trace.opened[#trace.opened + 1] = { path, mode }
				if script.open == false then return nil end
				return {
					write = function(self, text)
						trace.written = text
						if script.write == false then return nil end
						return self
					end,
					close = function()
						trace.closed = true
						return script.close ~= false
					end,
				}
			end },
			{ os, "remove", function(path)
				trace.removed[#trace.removed + 1] = path
				return script.remove
			end },
		},
	}
	with_ports(world, function(ports) facts = ports.log_facts() end)
	return facts, trace
end

helpers.describe("field probe ports: storage", function()
	helpers.it("lists the configuration files with whether each exists", function()
		local asked = {}
		local paths = { ConfigTomlPath = "/c/config.toml", TapHoldConfigPath = "", PersonalTomlPath = "/c/mine.toml",
			PersonalInfoTomlPath = "/c/info.toml" }
		with_ports({ modules = {
			["settings.engine.paths"] = { get = function(key) return paths[key] end },
			["core.fs.adapters.file_system"] = { exists = function(path)
				asked[#asked + 1] = path
				if path == "/c/config.toml" then return true end
				return "yes"
			end },
		} }, function(ports)
			helpers.assert_eq(ports.config_files(), {
				{ name = "config_toml", path = "/c/config.toml", present = true },
				{ name = "tap_hold_toml", path = "", present = false },
				{ name = "personal_toml", path = "/c/mine.toml", present = false },
				{ name = "personal_info_toml", path = "/c/info.toml", present = false },
			})
		end)
		helpers.assert_eq(asked, { "/c/config.toml", "/c/mine.toml", "/c/info.toml" })
	end)

	helpers.it("parses a configuration file and warns only when the reader raises", function()
		local warned, asked = {}, {}
		with_ports({ modules = {
			["core.logger.engine.logger"] = { warn = function(...) warned[#warned + 1] = { ... } end },
			["core.text.engine.toml.reader"] = { parse = function(path)
				asked[#asked + 1] = path
				if path == "/bad" then error("line 3", 0) end
				if path == "/empty" then return nil end
				return {}
			end },
		} }, function(ports)
			helpers.assert_eq(ports.parse_toml("/good"), true)
			helpers.assert_eq(ports.parse_toml("/empty"), false)
			helpers.assert_eq(#warned, 0)
			helpers.assert_eq(ports.parse_toml("/bad"), false)
		end)
		helpers.assert_eq(asked, { "/good", "/empty", "/bad" })
		helpers.assert_eq(warned, { { "diagnostics.adapters.field_probe_ports",
			"A configuration file did not parse: %s.", "line 3" } })
	end)
end)

helpers.describe("field probe ports: logs folder", function()
	helpers.it("probes the logs folder with one write and sums its regular files", function()
		local facts, trace = scripted_log_facts({
			dir = "/logs///", today = true, remove = true,
			names = { "a.log", "b.log", "sub", "gone", "odd" },
			attributes = {
				["/logs/a.log"] = { mode = "file", size = 10 },
				["/logs/b.log"] = { mode = "file", size = 7 },
				["/logs/sub"] = { mode = "directory", size = 4096 },
				["/logs/odd"] = { mode = "file" },
			},
		})
		helpers.assert_eq(facts, { today_present = true, writable = true, files = 2, bytes = 17 })
		helpers.assert_eq(trace.asked, "/logs/today.log")
		local probe = trace.opened[1][1]
		helpers.assert_true(probe:match("^/logs/%.%a+%-field%-probe$") ~= nil, probe)
		helpers.assert_eq(trace.opened, { { probe, "wb" } })
		helpers.assert_eq(trace.written, "field run\n")
		helpers.assert_true(trace.closed)
		helpers.assert_eq(trace.removed, { probe })
		helpers.assert_eq(trace.listed, { "/logs" })
	end)

	helpers.it("is not writable when the open, the write, the close or the removal fails", function()
		local cases = {
			{ open = false, remove = true },
			{ write = false, remove = true },
			{ close = false, remove = true },
			{ remove = nil },
		}
		for index, case in ipairs(cases) do
			case.dir, case.today = "/logs", "yes"
			local facts = scripted_log_facts(case)
			helpers.assert_eq(facts.writable, false, "case " .. index)
			helpers.assert_eq(facts.today_present, false, "only true means present")
		end
	end)

	helpers.it("touches nothing without a logs folder", function()
		for _, dir in ipairs({ "", false }) do
			local facts, trace = scripted_log_facts({ dir = dir or nil, today = true, remove = true })
			helpers.assert_eq(facts, { today_present = true, writable = false, files = 0, bytes = 0 })
			helpers.assert_eq(#trace.opened, 0)
			helpers.assert_eq(#trace.listed, 0)
		end
	end)

	helpers.it("counts the published file watcher owners", function()
		for _, case in ipairs({ { false, 0 }, { "x", 0 }, { { 1, 2, 3 }, 3 } }) do
			with_ports({ globals = { { _G, "script_watchers", case[1] or nil } } }, function(ports)
				helpers.assert_eq(ports.watcher_owners(), case[2])
			end)
		end
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Keystats storage =======
-- ===================================
-- ===================================

--- Runs keystats_database with a log manager double.
local function keystats_database(manager, tmp, present)
	local answer, asked = nil, {}
	with_ports({ env = { TMPDIR = tmp }, modules = {
		["core.fs.adapters.file_system"] = { exists = function(path)
			asked[#asked + 1] = path
			if type(present) == "function" then return present(path) end
			return present[path]
		end },
		["settings.engine.paths"] = { metrics_cache_dir = function() return "/cache" end },
		["metrics.engine.journal.log_manager"] = manager,
	} }, function(ports)
		package.loaded["metrics.engine.journal.log_manager"] = manager or nil
		answer = ports.keystats_database()
	end)
	return answer, asked
end

helpers.describe("field probe ports: keystats database", function()
	local function manager_for(path) return { get_sqlite_path = function() return path end } end

	helpers.it("is absent without a resolved path", function()
		for _, manager in ipairs({ false, {}, manager_for(nil), manager_for(""), manager_for(3) }) do
			local answer, asked = keystats_database(manager, "/tmp", {})
			helpers.assert_eq(answer, { present = false })
			helpers.assert_eq(#asked, 0)
		end
	end)

	helpers.it("names the database, its expected root and the legacy cache", function()
		local database = "/data/dev-1/db.sqlite"
		local function legacy_only(path) return path:match("^/var/t/%a+_metrics/dev%-1/db%.sqlite$") ~= nil end
		local answer, asked = keystats_database(manager_for(database), "/var/t//",
			function(path) return path == database or legacy_only(path) end)
		helpers.assert_eq(answer, { path = database, present = true, expected_root = "/cache", legacy_present = true })
		helpers.assert_eq(asked[2], "/var/t/" .. World.brand:lower() .. "_metrics/dev-1/db.sqlite")
		answer = keystats_database(manager_for(database), "/var/t",
			function(path) return legacy_only(path) and "yes" or false end)
		helpers.assert_eq(answer.present, false)
		helpers.assert_eq(answer.legacy_present, false)
	end)

	helpers.it("looks for no legacy cache without an absolute TMPDIR and a device database", function()
		for _, case in ipairs({ { "/data/dev-1/db.sqlite", "relative" }, { "/data/dev-1/db.sqlite", false },
			{ "/data/dev-1/other.sqlite", "/tmp" }, { "/data/dev-1/db.sqlite.bak", "/tmp" } }) do
			local answer, asked = keystats_database(manager_for(case[1]), case[2], {})
			helpers.assert_eq(answer.legacy_present, false)
			helpers.assert_eq(asked, { case[1] })
		end
	end)

	helpers.it("holds the recovery and reports it only on an explicit true", function()
		local held
		local manager = {
			hold_recovery = function(seconds) held = seconds; return true end,
			is_recovering = function() return true end,
		}
		with_ports({ modules = { ["metrics.engine.journal.log_manager"] = manager } }, function(ports)
			helpers.assert_eq(ports.hold_keystats_writes(7), true)
			helpers.assert_eq(held, 7)
			helpers.assert_eq(ports.keystats_recovering(), true)
			manager.hold_recovery = function() return "yes" end
			manager.is_recovering = function() return 1 end
			helpers.assert_eq(ports.hold_keystats_writes(7), false)
			helpers.assert_eq(ports.keystats_recovering(), false)
			package.loaded["metrics.engine.journal.log_manager"] = nil
			helpers.assert_eq(ports.hold_keystats_writes(7), false)
			helpers.assert_eq(ports.keystats_recovering(), false)
		end)
	end)
end)
