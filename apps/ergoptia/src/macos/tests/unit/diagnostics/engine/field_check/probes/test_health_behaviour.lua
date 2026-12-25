--- tests/unit/diagnostics/engine/field_check/probes/test_health_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Probes, App Health Behaviour
--- DESCRIPTION:
--- Drives the app health probe and its memory breakdown
--- over scripted ports: whole ordered step lists, exact port calls and both
--- sides of every decision.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probes = require("diagnostics.engine.field_check.probes")
local Driver = require("tests.support.diagnostics.probe_driver")
local probe = Driver.probe
local step = Driver.step





-- =============================
-- =============================
-- ======= 1/ App health =======
-- =============================
-- =============================

--- @param world table etime, usage, vmmap, crashes, watches.
--- @return table ports
local function health_ports(world)
	world.commands = {}
	return {
		app_start_pid = function() return 11 end,
		pid = function() return 22 end,
		now = function() return 5000 end,
		exec = function(executable, args, timeout_s, callback)
			world.commands[#world.commands + 1] = executable .. " " .. table.concat(args, " ") .. " @" .. timeout_s
			local answer = executable == "/usr/bin/vmmap" and world.vmmap
				or args[2] == "etime=" and world.etime or world.usage
			callback(answer[1], answer[2])
		end,
		crash_counts = function(since)
			world.since = since
			return world.crashes
		end,
		ax_value_watch_counts = function() return world.watches end,
		lua_heap_kb = function() return 1536 end,
	}
end

--- @return table world
local function health_world()
	return { etime = { 0, "01:00" }, usage = { 0, "3071 2" }, vmmap = { 1, "" }, crashes = {}, watches = {} }
end

--- A vmmap summary with one region per name, the first the largest.
--- @return string
local function vmmap_of(names)
	local lines = { "Physical footprint: 3.9M", "=== ===" }
	for index, name in ipairs(names) do lines[#lines + 1] = name .. "  30M  " .. (20 - index) .. ".9M  x" end
	return table.concat(lines, "\n")
end

helpers.describe("field probes: app health steps", function()
	helpers.it("reports every step in order with empty counts as zero", function()
		local world = health_world()
		local lines, seen = probe("app_health", health_ports(world))
		helpers.assert_eq(lines, {
			"app_uptime_s|info|60", "driver_crash_reports_since_start|pass|0",
			"driver_crash_reports_earlier_24h|info|0", "app_crash_reports_since_start|pass|0",
			"app_crash_reports_earlier_24h|info|0", "other_crash_reports_24h|info|0",
			"ax_value_watch_errors_since_boot|pass|0", "ax_value_watch_already_watched|info|0",
			"app_rss_mb|info|2", "app_cpu_pct|info|2.0", "memory_footprint_mb|skip|exit_1", "lua_heap_mb|info|1.5",
		})
		helpers.assert_eq(world.commands, {
			"/bin/ps -o etime= -p 11 @10", "/bin/ps -o rss=,%cpu= -p 22 @10", "/usr/bin/vmmap --summary 22 @8",
		})
		helpers.assert_eq(world.since, 4939)
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("judges the whole day when the start cannot be read", function()
		local world = health_world()
		world.etime = { 2, "01:00" }
		helpers.assert_eq(step("app_health", health_ports(world), "app_uptime_s"), "fail|exit_2")
		helpers.assert_nil(world.since)
		world.etime = {}
		helpers.assert_eq(step("app_health", health_ports(world), "app_uptime_s"), "fail|timeout")
	end)

	helpers.it("lists three owned reports and counts every process", function()
		local world = health_world()
		world.crashes = { driver = 2, owned = { { process = "z", kind = "k1" }, { process = "a", kind = "k2" },
			{ process = "z", kind = "k3" }, { process = "b", kind = "k4" } } }
		local lines = probe("app_health", health_ports(world))
		helpers.assert_eq({ lines[2], lines[4], lines[5], lines[6], lines[7], lines[8] }, {
			"driver_crash_reports_since_start|fail|2", "app_crash_reports_since_start|fail|a:1+b:1+z:2",
			"app_crash_1|info|z:k1", "app_crash_2|info|a:k2", "app_crash_3|info|z:k3",
			"app_crash_reports_earlier_24h|info|0",
		})
	end)

	helpers.it("fails an unparsed usage and skips the CPU share", function()
		local world = health_world()
		world.usage = { 0, "junk" }
		local lines = probe("app_health", health_ports(world))
		helpers.assert_eq({ lines[9], lines[10] }, { "app_rss_mb|fail|exit_0", "app_cpu_pct|skip|unreadable" })
		world.usage = { 4, "3071 2" }
		helpers.assert_eq(step("app_health", health_ports(world), "app_rss_mb"), "fail|exit_4")
	end)

	helpers.it("reads an unparsable CPU share beside a resident size as zero", function()
		local world = health_world()
		world.usage = { 0, "2048 ." }
		helpers.assert_eq(step("app_health", health_ports(world), "app_cpu_pct"), "info|0.0")
	end)

	helpers.it("lists five regions, cleaned and cut at 32 characters", function()
		local world = health_world()
		world.vmmap = { 0, vmmap_of({ "A b.c+d-e_f", string.rep("n", 40), "r3 (x)", "r4", "r5", "r6" }) }
		local lines = probe("memory_breakdown", health_ports(world))
		helpers.assert_eq(lines, {
			"memory_footprint_mb|info|3", "memory_region_1|info|A_b.c+d-e_f:19",
			"memory_region_2|info|" .. string.rep("n", 32) .. ":18", "memory_region_3|info|r3_x_:17",
			"memory_region_4|info|r4:16", "memory_region_5|info|r5:15", "lua_heap_mb|info|1.5",
		})
		world.vmmap = {}
		helpers.assert_eq(step("memory_breakdown", health_ports(world), "memory_footprint_mb"), "skip|timeout")
		world.vmmap = { 1, vmmap_of({ "r" }) }
		helpers.assert_eq(step("memory_breakdown", health_ports(world), "memory_footprint_mb"), "skip|exit_1")
	end)
end)

helpers.describe("field probes: app health steps, part 2", function()
	helpers.it("orders equal regions by name and keeps every name", function()
		local summary = Probes.parse_vmmap_summary("Physical footprint: 1M\n=== ===\n"
			.. "c  1M  1M  x\nZ  1M  1M  x\nb  1M  1M  x\na  1M  1M  x\n")
		local names = {}
		for _, region in ipairs(summary.regions) do names[#names + 1] = region.name end
		helpers.assert_eq(names, { "Z", "a", "b", "c" })
	end)

	helpers.it("reports the peak and the resident total as whole megabytes of information", function()
		local world = health_world()
		world.vmmap = { 0, "Physical footprint: 3M\nPhysical footprint (peak): 7.9M\n=== ===\n"
			.. "r  30M  2M  x\n=== ===\nTOTAL  90M  40.9M  x\n" }
		local ports = health_ports(world)
		ports.lua_heap_kb = function() return 102400 end
		local lines = probe("memory_breakdown", ports)
		helpers.assert_eq(lines, {
			"memory_footprint_mb|info|3", "memory_footprint_peak_mb|info|7", "memory_resident_total_mb|info|40",
			"memory_region_1|info|r:2", "lua_heap_mb|info|100.0",
		})
	end)

	helpers.it("refuses an elapsed time that starts with an empty field", function()
		helpers.assert_nil(Probes.parse_elapsed("::1:2"))
	end)

	helpers.it("reads byte sizes with and without a unit", function()
		local summary = Probes.parse_vmmap_summary("Physical footprint: 2097152B\n=== ===\n"
			.. "one  1M  1048576  x\ntwo  1M  524288B  x\ndots  1M  .  x\n")
		helpers.assert_eq(summary.footprint, 2)
		helpers.assert_eq(summary.regions, { { name = "one", resident = 1 }, { name = "two", resident = 0.5 } })
		helpers.assert_nil(summary.peak)
		helpers.assert_nil(summary.total)
	end)
end)
