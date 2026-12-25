--- tests/unit/diagnostics/ui/healthcheck/test_bridge_mutants.lua

--- ==============================================================================
--- MODULE: Diagnostics Bridge Collector Edges (Linux)
--- DESCRIPTION:
--- The edges of the machine collectors and of the snapshot's own checks that
--- the value tests of test_bridge_behaviour.lua do not separate: partial
--- modules, odd device listings, exact budget and timing limits, schema drift.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bridge = require("tests.support.diagnostics.healthcheck_bridge")

local with_bridge, sections, logged = Bridge.with_bridge, Bridge.sections, Bridge.logged

--- Runs body with table[key] replaced, restoring it even when body raises.
local function replaced(target, key, value, body)
	local kept = target[key]
	target[key] = value
	local ok, err = pcall(body)
	target[key] = kept
	if not ok then error(err, 0) end
end

--- One /proc/bus/input/devices block.
local function device(bus, name, handlers)
	return string.format('I: Bus=%s Vendor=0001 Product=0002 Version=0000\nN: Name="%s"\nH: Handlers=%s',
		bus, name, handlers)
end

helpers.describe("diagnostics bridge (linux): collector edges", function()
	helpers.it("separates the vendor from the product when the files end without a newline", function()
		with_bridge(function(bridge, w)
			w.files["/sys/class/dmi/id/sys_vendor"], w.files["/sys/class/dmi/id/product_name"] = "ACME", "Box"
			helpers.assert_eq(sections(bridge).hardware.model, "ACME Box")
		end)
	end)

	helpers.it("counts uptime in thousands of milliseconds", function()
		with_bridge(function(bridge, w)
			w.uptime = 1000
			helpers.assert_eq(sections(bridge).system.uptime, 1)
		end)
	end)

	helpers.it("keeps the model of an AI module that has no switch nor backend reader", function()
		with_bridge(function(bridge, w)
			local llm = { get_current_model = function() return "m2" end }
			helpers.assert_eq(sections(bridge, { llm = llm }).ai, { ai_model = "m2" })
			helpers.assert_true(not logged(w, "AI backend"))
		end)
	end)

	helpers.it("ignores a listing block without a bus line", function()
		with_bridge(function(bridge, w)
			w.files["/proc/bus/input/devices"] = 'N: Name="Ghost"\nH: Handlers=kbd event9\n'
			helpers.assert_eq(sections(bridge).peripherals.items, {})
		end)
	end)

	for _, case in ipairs({
		{ "skips an earlier node that is no keyboard",
			{ device("0003", "M", "mouse0 event1"), device("0011", "K", "sysrq kbd event2") } },
		{ "accepts kbd as the first handler",
			{ device("0011", "K", "kbd event2") } },
		{ "skips a keyboard handler without an event node",
			{ device("0011", "N", "kbd"), device("0011", "K", "sysrq kbd event2") } },
	}) do
		helpers.it("picks the keyboard node: " .. case[1], function()
			with_bridge(function(bridge, w)
				w.files["/proc/bus/input/devices"] = table.concat(case[2], "\n\n") .. "\n"
				helpers.assert_eq(sections(bridge).permissions.items[1].state, "granted")
				helpers.assert_eq(w.stat_path, "/dev/input/event2")
			end)
		end)
	end

	for _, word in ipairs({ "Touchpad", "Trackpad" }) do
		helpers.it("recognises a name that begins with " .. word, function()
			with_bridge(function(bridge, w)
				w.files["/proc/bus/input/devices"] = device("0018", word .. " Pro", "mouse0 event1") .. "\n"
				helpers.assert_eq(sections(bridge).peripherals.items[1].kind, "touchpad")
			end)
		end)
	end

	helpers.it("names a permission that has no reader", function()
		with_bridge(function(bridge, w)
			replaced(bridge.config().schema.permissions.linux, "bogus", {}, function()
				helpers.assert_eq(sections(bridge).permissions, {})
				helpers.assert_true(logged(w, "no reader for the permission bogus"))
			end)
		end)
	end)

	helpers.it("collects from an empty state when none is given", function()
		with_bridge(function(bridge, w)
			local input = bridge.build_snapshot(nil, false).sections.input
			helpers.assert_eq(input.remap_phase, "active")
			helpers.assert_true(not logged(w, "raised"))
		end)
	end)
end)

helpers.describe("diagnostics bridge (linux): snapshot limits", function()
	helpers.it("times every collector by name and the whole collection by difference", function()
		with_bridge(function(bridge, w)
			local schema = bridge.config().schema
			local tick = schema.phase_a_budget_ms
			w.tick = tick
			replaced(schema, "phase_a_slowest_named", 100, function() bridge.build_snapshot({}, false) end)
			local line
			for _, entry in ipairs(w.logs) do
				if entry:find("slowest: ", 1, true) then line = entry end
			end
			helpers.assert_true(line ~= nil, "the overrun is noted")
			for _, name in ipairs({ "paths", "versions", "hardware", "system", "input", "features",
				"platform_coverage", "ai", "permissions", "peripherals", "issues", "developer" }) do
				helpers.assert_contains(line, string.format(" %s=%.1f ms", name, tick))
			end
		end)
	end)

	helpers.it("subtracts the start time from the end time", function()
		with_bridge(function(bridge, w)
			w.now = 1000
			helpers.assert_eq(bridge.build_snapshot({}, false).sections.developer.phase_a_ms, 0)
		end)
	end)

	helpers.it("accepts a collection that takes exactly the budget", function()
		with_bridge(function(bridge, w)
			replaced(bridge.config().schema, "phase_a_budget_ms", 0, function() bridge.build_snapshot({}, false) end)
			helpers.assert_true(not logged(w, "over the"))
		end)
	end)

	helpers.it("reports a single field the schema does not declare", function()
		with_bridge(function(bridge, w)
			local fields
			for _, section in ipairs(bridge.config().schema.sections) do
				if section.id == "system" then fields = section.fields end
			end
			local index
			for i, field in ipairs(fields) do
				if field.id == "kernel" then index = i end
			end
			local removed = table.remove(fields, index)
			local ok, err = pcall(bridge.build_snapshot, {}, false)
			table.insert(fields, index, removed)
			helpers.assert_true(ok, tostring(err))
			helpers.assert_true(logged(w,
				"error: The diagnostics snapshot carries fields the schema does not declare: system.kernel."))
		end)
	end)

	helpers.it("logs no configuration failure when the configuration was read", function()
		with_bridge(function(bridge, w)
			bridge.build_snapshot({}, false, false, true)
			helpers.assert_true(w.completed ~= nil)
			helpers.assert_true(not logged(w, "could not be collected"))
		end)
	end)
end)
