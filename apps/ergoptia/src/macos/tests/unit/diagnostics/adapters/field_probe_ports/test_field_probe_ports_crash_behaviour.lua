--- tests/unit/diagnostics/adapters/field_probe_ports/test_field_probe_ports_crash_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Probe Ports Crash Reports
--- DESCRIPTION:
--- Which crash reports the field probe ports count, for which process and with
--- which closed tokens.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_probe_ports_world")

local with_ports = World.with_ports
local app = World.app





-- ================================
-- ================================
-- ======= 1/ Crash reports =======
-- ================================
-- ================================

local NOW = 2000000
local DAY = 24 * 3600
local DRIVER_DIR = "/logs/crash_reports"
local MAC_DIR = "/Users/u/Library/Logs/DiagnosticReports"

--- Runs crash_counts over scripted folders.
--- @param script table { since, driver = {{name, age, mode}}, mac = {...}, text = { name = body }, home, present }
local function crash_counts(script)
	local attributes, entries = {}, {}
	for dir, list in pairs({ [DRIVER_DIR] = script.driver or {}, [MAC_DIR] = script.mac or {} }) do
		entries[dir] = {}
		for _, file in ipairs(list) do
			entries[dir][#entries[dir] + 1] = file[1]
			if file[3] ~= "missing" then
				attributes[dir .. "/" .. file[1]] = { mode = file[3] or "file", modification = file[2] and NOW - file[2] }
			end
		end
	end
	local run = { reads = {}, listed = {}, asked = {} }
	local real_open = io.open
	local world = {
		env = { HOME = script.home == nil and "/Users/u" or script.home },
		modules = {
			["core.logger.engine.logger"] = { crash_reports_dir = function() return DRIVER_DIR .. "//" end },
			["core.fs.adapters.file_system"] = { exists = function(dir)
				run.asked[#run.asked + 1] = dir
				if script.present then return script.present[dir] end
				return true
			end },
			["core.fs.engine.dir"] = { entries = function(dir)
				run.listed[#run.listed + 1] = dir
				return entries[dir] or {}
			end },
			["core.timing.engine.timings"] = { count = function(section, key)
				run.limit = { section, key }
				return 123
			end },
		},
		hs = { fs = { attributes = function(path) return attributes[path] end } },
		globals = {
			{ os, "time", function() return NOW end },
			{ io, "open", function(path, mode)
				local name = path:match("^" .. MAC_DIR:gsub("%p", "%%%0") .. "/(.*)$")
				if not name then return real_open(path, mode) end
				local body = (script.text or {})[name]
				if body == nil then return nil end
				return {
					read = function(_, bytes)
						run.reads[#run.reads + 1] = { name, bytes, mode }
						return body or nil
					end,
					close = function() run.closed = (run.closed or 0) + 1 end,
				}
			end },
		},
	}
	with_ports(world, function(ports) run.counts = ports.crash_counts(script.since) end)
	return run
end

helpers.describe("field probe ports: crash reports", function()
	helpers.it("counts a report up to a day old and only regular dated files", function()
		local run = crash_counts({ driver = {
			{ "new", 0 }, { "edge", DAY }, { "old", DAY + 1 }, { "dir", 0, "directory" }, { "undated" },
			{ "gone", 0, "missing" },
		} })
		helpers.assert_eq(run.counts, { driver = 2, driver_earlier = 0, owned = {}, earlier = {}, other = 0 })
		helpers.assert_eq(run.asked, { DRIVER_DIR, MAC_DIR })
	end)

	helpers.it("splits the driver's reports at the app start", function()
		local run = crash_counts({ since = NOW - 100, driver = {
			{ "a", 99 }, { "b", 100 }, { "c", 101 }, { "d", 500 },
		} })
		helpers.assert_eq(run.counts.driver, 2)
		helpers.assert_eq(run.counts.driver_earlier, 2)
	end)

	helpers.it("names each owned process newest first and counts the others", function()
		local former = require("core.text._generated.identifiers").macos_former.bundle:gsub("%.app$", "")
		local run = crash_counts({ since = NOW - 1000, mac = {
			{ "Python-1.ips", 40 }, { former:lower() .. "-1.ips", 20 }, { "Karabiner-x.ips", 60 }, { "Ollama_1.ips", 50 },
			{ app.name .. "-1.ips", 30 }, { "Hammerspoon-1.ips", 10 }, { "Safari.ips", 5 }, { "my-python.ips", 5 },
			{ "not-" .. app.name .. ".ips", 5000 },
			{ "python-old.ips", 2000 }, { "python-older.ips", 3000 }, { "ollama-old.ips", 1001 },
		} })
		local processes = {}
		for _, entry in ipairs(run.counts.owned) do processes[#processes + 1] = entry.process end
		helpers.assert_eq(processes, { "hammerspoon", former:lower(), app.name:lower(), "python", "ollama", "karabiner" })
		helpers.assert_eq(run.counts.owned[1].modified, NOW - 10)
		helpers.assert_eq(run.counts.other, 3)
		helpers.assert_eq(run.counts.earlier, { python = 2, ollama = 1 })
	end)

	helpers.it("reads the closed tokens from the head of each report", function()
		local run = crash_counts({ mac = {
			{ "python-a.ips", 1 }, { "python-b.HANG", 2 }, { "python-c.spin", 3 }, { "python-d.hang.ips", 4 },
			{ "python-e.ips", 5 }, { "python-f.spin.ips", 6 },
		}, text = {
			["python-a.ips"] = '"namespace" : "DYLD_X" "signal":"SIGABRT" "type" : "EXC_BAD_ACCESS" "secret":"/Users/u"',
			["python-b.HANG"] = '"type":"other" "signal":"abrt" "namespace":"x"',
			["python-c.spin"] = false,
		} })
		local kinds = {}
		for index, entry in ipairs(run.counts.owned) do kinds[index] = entry.kind end
		helpers.assert_eq(kinds, { "crash:exc_bad_access:sigabrt:dyld_x", "hang", "spin", "crash", "crash", "crash" })
		helpers.assert_eq(run.reads[1], { "python-a.ips", 123, "rb" })
		helpers.assert_eq(run.limit, { "limits", "crash_report_head_bytes" })
		helpers.assert_eq(run.closed, 3)
	end)

	helpers.it("lists no absent folder", function()
		local run = crash_counts({ present = { [MAC_DIR] = "yes" }, driver = { { "a", 1 } }, mac = { { "x", 1 } } })
		helpers.assert_eq(#run.listed, 0)
		helpers.assert_eq(run.counts.driver + run.counts.other, 0)
	end)

	helpers.it("reads only the driver's folder without a home", function()
		local run = crash_counts({ home = false, driver = { { "a", 1 } }, mac = { { "x", 1 } } })
		helpers.assert_eq(run.listed, { DRIVER_DIR })
		helpers.assert_eq(run.counts.other, 0)
		helpers.assert_eq(run.counts.driver, 1)
	end)
end)
