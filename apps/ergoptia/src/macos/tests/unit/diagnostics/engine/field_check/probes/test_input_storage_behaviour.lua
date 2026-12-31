--- tests/unit/diagnostics/engine/field_check/probes/test_input_storage_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Probes, Input and Storage Behaviour
--- DESCRIPTION:
--- Drives the input source and storage probes
--- over scripted ports: whole ordered step lists, exact port calls and both
--- sides of every decision.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")
local Probes = require("diagnostics.engine.field_check.probes")
local Driver = require("tests.support.diagnostics.probe_driver")
local probe = Driver.probe
local step = Driver.step





-- ================================
-- ================================
-- ======= 1/ Input sources =======
-- ================================
-- ================================

--- @param world table facts, files, texts, xml answers, plutil codes.
--- @return table ports
local function source_ports(world)
	world.calls = {}
	return {
		input_source_facts = function() return world.facts end,
		layout_files = function() return world.files end,
		read_text = function(path) return world.texts[path] end,
		exec_input = function(executable, args, input, timeout_s, callback)
			world.calls[#world.calls + 1] = executable .. " " .. table.concat(args, " ") .. " @" .. timeout_s
				.. " <" .. input
			local answer = world.xml[input] or { 0 }
			callback(answer[1], "", answer[2])
		end,
		exec = function(executable, args, timeout_s, callback)
			world.calls[#world.calls + 1] = executable .. " " .. table.concat(args, " ") .. " @" .. timeout_s
			local answer = world.plutil[args[#args]] or { 0 }
			callback(answer[1], "", "")
		end,
	}
end

--- @return table world
local function source_world()
	return {
		facts = { current = "com.apple.ABC", enabled_ids = {} },
		files = { keylayouts = { "/k1", "/k2", "/k3" }, plists = { "/p1", "/p2", "/p3" } },
		texts = { ["/k1"] = "one", ["/k2"] = "two", ["/k3"] = "&#1;" },
		xml = {},
		plutil = {},
	}
end

helpers.describe("field probes: input sources steps", function()
	helpers.it("checks each file in turn with a bounded command", function()
		local world = source_world()
		local lines, seen = probe("input_sources", source_ports(world))
		helpers.assert_eq(lines, {
			"current_source|info|com.apple.ABC", "current_is_ergopti|info|no", "enabled_sources|fail|0",
			"ergopti_enabled|info|0", "layout_bundles|info|3", "keylayout_xml|pass|3_parsed",
			"bundle_plist|pass|3_parsed",
		})
		helpers.assert_eq(world.calls, {
			"/usr/bin/xmllint --noout --nonet - @10 <one", "/usr/bin/xmllint --noout --nonet - @10 <two",
			"/usr/bin/xmllint --noout --nonet - @10 <&#x20;", "/usr/bin/plutil -lint -s /p1 @10",
			"/usr/bin/plutil -lint -s /p2 @10", "/usr/bin/plutil -lint -s /p3 @10",
		})
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("recognises a layout of this project in any case and only from a string", function()
		local world = source_world()
		world.facts = { current = Identifiers.bundle_ids.launcher:upper(), enabled_ids = { Identifiers.bundle_ids.launcher, 5, "ABC" } }
		local ports = source_ports(world)
		helpers.assert_eq(step("input_sources", ports, "current_is_ergopti"), "info|yes")
		helpers.assert_eq(step("input_sources", ports, "enabled_sources"), "pass|3")
		helpers.assert_eq(step("input_sources", ports, "ergopti_enabled"), "info|1")
		world.facts = { enabled_ids = Identifiers.bundle_ids.launcher }
		local lines = probe("input_sources", source_ports(world))
		helpers.assert_eq({ lines[1], lines[2], lines[3], lines[4] }, {
			"current_source|fail|unreadable", "current_is_ergopti|info|no", "enabled_sources|fail|unreadable",
			"ergopti_enabled|skip|unreadable",
		})
	end)

	helpers.it("passes a single enabled source", function()
		local world = source_world()
		world.facts.enabled_ids = { "ABC" }
		helpers.assert_eq(step("input_sources", source_ports(world), "enabled_sources"), "pass|1")
	end)

	helpers.it("counts refusals, naming the first cause, ahead of timeouts", function()
		local world = source_world()
		world.xml = { one = {}, two = { 1, "Premature end of data" }, ["&#x20;"] = { 1, "Entity" } }
		world.plutil = { ["/p1"] = { 1 }, ["/p2"] = {}, ["/p3"] = { 2 } }
		local lines = probe("input_sources", source_ports(world))
		helpers.assert_eq(lines[6], "keylayout_xml|fail|refused_2_of_3:truncated")
		helpers.assert_eq(lines[7], "bundle_plist|fail|refused_2_of_3")
		world.xml = { one = {}, two = {} }
		world.plutil = { ["/p2"] = {}, ["/p3"] = {} }
		lines = probe("input_sources", source_ports(world))
		helpers.assert_eq(lines[6], "keylayout_xml|fail|timeout_2")
		helpers.assert_eq(lines[7], "bundle_plist|fail|timeout_2")
	end)

	helpers.it("counts an unreadable file as refused and keeps the earlier cause", function()
		local world = source_world()
		world.texts = { ["/k2"] = "two", ["/k3"] = 12 }
		world.xml = { two = { 1, "Entity" } }
		local lines = probe("input_sources", source_ports(world))
		helpers.assert_eq(lines[6], "keylayout_xml|fail|refused_3_of_3:unreadable")
		world.texts = { ["/k1"] = "one" }
		world.xml = { one = { 1, "Entity" } }
		lines = probe("input_sources", source_ports(world))
		helpers.assert_eq(lines[6], "keylayout_xml|fail|refused_3_of_3:entity")
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Storage =======
-- ==========================
-- ==========================

local SQLITE_COMMAND = "/usr/bin/sqlite3 -readonly file:/root/c/db?immutable=1 PRAGMA quick_check; @40"

--- @param world table scans, config, logs, owners, database, rebuilding.
--- @return table ports
local function storage_ports(world)
	world.events = {}
	local function event(text) world.events[#world.events + 1] = text end
	return {
		keystats_start_ms = function() return world.start_ms end,
		config_files = function() return world.config end,
		parse_toml = function(path) return path == "/good" end,
		log_facts = function() return world.logs end,
		watcher_owners = function() return world.owners end,
		keystats_database = function() return world.database end,
		hold_keystats_writes = function(seconds)
			event("hold " .. seconds)
			return world.rebuilding
		end,
		after = function(seconds, callback)
			event("after " .. seconds)
			callback()
		end,
		exec = function(executable, args, timeout_s, callback)
			event(executable .. " " .. table.concat(args, " ") .. " @" .. timeout_s)
			local scan = table.remove(world.scans, 1)
			assert(scan, "one scan too many")
			callback(scan[1], scan[2])
		end,
	}
end

--- @return table world
local function storage_world()
	return {
		start_ms = 87.5,
		config = { { name = "a", path = "/good", present = true }, { name = "b", path = "/bad", present = true },
			{ name = "c", path = "/good", present = false } },
		logs = { today_present = true, writable = true, files = 3, bytes = 2 * 1048576 - 1 },
		owners = 2,
		database = { path = "/root/c/db", present = true, expected_root = "/root/c//" },
		scans = { { 0, "ok\r\n" } },
		rebuilding = false,
	}
end

--- Runs the storage probe on a fresh world with the given database scans.
--- @return string|nil keystats_db, table world
local function scanned(scans)
	local world = storage_world()
	world.scans = scans
	return step("storage", storage_ports(world), "keystats_db"), world
end

helpers.describe("field probes: storage steps", function()
	helpers.it("reports every step in order", function()
		local world = storage_world()
		local lines, seen = probe("storage", storage_ports(world))
		helpers.assert_eq(lines, {
			"keystats_start_ms|info|88", "config_a|pass|parsed", "config_b|fail|parse_error", "config_c|skip|absent",
			"log_today|pass|present", "log_writable|pass|yes", "log_files|info|3", "log_total_mb|info|1",
			"file_watchers|pass|owners_2", "keystats_cache_place|pass|caches", "keystats_db|pass|quick_check_ok",
		})
		helpers.assert_eq(world.events, { "hold 82", SQLITE_COMMAND })
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("names absent logs, no watcher and an unresolved or absent database", function()
		local world = storage_world()
		world.start_ms = nil
		world.logs = {}
		world.owners = 0
		world.database = {}
		local lines, seen = probe("storage", storage_ports(world))
		helpers.assert_eq(lines, {
			"keystats_start_ms|info|not_started", "config_a|pass|parsed", "config_b|fail|parse_error",
			"config_c|skip|absent", "log_today|fail|absent", "log_writable|fail|no", "log_files|info|0",
			"log_total_mb|info|0", "file_watchers|fail|none", "keystats_db|skip|not_initialized",
		})
		helpers.assert_eq(seen.finished, 1)
		helpers.assert_eq(world.events, {})
		world.database = { path = "/root/c/db", present = false }
		helpers.assert_eq(step("storage", storage_ports(world), "keystats_db"), "skip|absent")
		helpers.assert_eq(world.events, {})
	end)

	helpers.it("places the cache strictly under the expected folder", function()
		local function place(path, root, legacy)
			local world = storage_world()
			world.database = { path = path, present = true, expected_root = root, legacy_present = legacy }
			return step("storage", storage_ports(world), "keystats_cache_place")
		end
		helpers.assert_eq(place("/root/c/db", "/root/c", false), "pass|caches")
		helpers.assert_eq(place("/root/c2/db", "/root/c", false), "fail|outside_caches")
		helpers.assert_eq(place("/root/c/db", nil, false), "fail|outside_caches")
		helpers.assert_eq(place("/root/c/db", "/root/c", true), "fail|legacy_left")
		helpers.assert_eq(place("/other/db", "/root/c", true), "fail|outside_caches")
	end)

	helpers.it("holds a rebuild's writes for both scans and releases them before settling", function()
		local world = storage_world()
		world.rebuilding = true
		local ports = storage_ports(world)
		local lines = {}
		Probes.storage(ports, {
			step = function(id, state, value) lines[#lines + 1] = id .. "|" .. state .. "|" .. value end,
		}, function() world.events[#world.events + 1] = "finish" end)
		helpers.assert_eq(world.events, { "hold 82", SQLITE_COMMAND, "hold 0", "finish" })
		helpers.assert_eq(lines[#lines - 1], "keystats_writes|info|rebuild_held")
		helpers.assert_eq(lines[#lines], "keystats_db|pass|quick_check_ok")
	end)

	helpers.it("rescans once after two seconds when the first scan reports issues", function()
		local verdict, world = scanned({ { 0, "bad\n" }, { 0, "ok" } })
		helpers.assert_eq(verdict, "info|concurrent_write")
		helpers.assert_eq(world.events, { "hold 82", SQLITE_COMMAND, "after 2", SQLITE_COMMAND })
		helpers.assert_eq((scanned({ { 0 }, { 0, "a\r\n\n  \nb\nc\n" } })), "fail|issues_3")
		helpers.assert_eq((scanned({ { 0 }, { 0 } })), "fail|issues_0", "an answer without a text names no issue")
		helpers.assert_eq((scanned({ { 0, "bad" }, { 5, "ok" } })), "fail|exit_5")
		helpers.assert_eq((scanned({ { 0, "bad" }, {} })), "fail|timeout")
		helpers.assert_eq((scanned({ { 0, "okay" }, { 0, "bad" } })), "fail|issues_1")
	end)
end)

helpers.describe("field probes: storage steps, part 2", function()
	helpers.it("fails a first scan that did not succeed without rescanning", function()
		for _, case in ipairs({ { { 1, "ok" }, "fail|exit_1" }, { {}, "fail|timeout" } }) do
			local verdict, world = scanned({ case[1] })
			helpers.assert_eq(verdict, case[2])
			helpers.assert_eq(world.events, { "hold 82", SQLITE_COMMAND })
		end
	end)
end)
