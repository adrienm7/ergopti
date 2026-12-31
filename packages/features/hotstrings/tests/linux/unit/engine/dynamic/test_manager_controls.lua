--- tests/unit/hotstrings/engine/dynamic/test_manager_controls.lua

--- ==============================================================================
--- MODULE: Dynamic Switches And Menu Data (Linux)
--- DESCRIPTION:
--- The master switch and its refresh after another owner wrote it, the family
--- switches, the menu's rows, labels and counts, the prefix mappings handed to
--- the matcher and the programmable-hotstring calls passed through.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.dynamic_manager_world")
local Engine = require("hotstrings.engine.dynamic.core")
local Prefix = require("hotstrings.engine.dynamic.prefix_rules")

local SECONDS = require("settings._generated.keys").KEY.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS
local CODE = require("settings._generated.keys").KEY.HOTSTRINGS_DYNAMIC_USER_CODE_ENABLED

local function family(id) return "hotstrings.dynamic." .. id .. ".enabled" end

local PERSONAL = '[info]\nfirst_name = "Ada"\nphone_number = "0612345678"\n'
	.. 'social_security_number = "12345"\niban = "FR7612"\n[letters]\np = "first_name"\n'

helpers.describe("dynamic master switch", function()
	helpers.it("logs under its own name", function()
		World.ready({}, function(manager)
			helpers.assert_eq(Seams.tags(function() manager.set_enabled("on") end), { "hotstrings.engine.dynamic.manager" })
		end)
	end)

	helpers.it("takes only a boolean and waits for pending programmable work", function()
		World.ready({}, function(manager, world)
			local lines = Seams.logs(function() helpers.assert_eq(manager.set_enabled("on"), false) end)
			helpers.assert_eq(Seams.level(lines, "error"),
				{ "Dynamic hotstring activation requires a boolean preference." })
			helpers.assert_eq(world.user, {})
			world.user_answers.invalidate = false
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_eq(World.user_calls(world, "invalidate"), { { "dynamic activation" } })
			helpers.assert_eq(world.sets, {})
			helpers.assert_eq(manager.is_enabled(), true)
		end)
	end)

	helpers.it("changes the runtime only once the choice is stored", function()
		World.ready({}, function(manager, world)
			world.persist = false
			local lines = Seams.logs(function() helpers.assert_eq(manager.set_enabled(false), false) end)
			helpers.assert_eq(Seams.level(lines, "error"),
				{ "The dynamic hotstring master was not persisted; the runtime was not changed." })
			helpers.assert_eq(manager.is_enabled(), true)
			world.persist = true
			helpers.assert_eq(manager.set_enabled(false), true)
			helpers.assert_eq(manager.is_enabled(), false)
			helpers.assert_eq(manager.set_enabled(true), true)
			helpers.assert_eq(world.sets, { { World.MASTER, false }, { World.MASTER, false }, { World.MASTER, true } })
		end)
	end)

	helpers.it("is not on with no rule to run, unless the user's rules are", function()
		World.with({}, function(manager, world)
			helpers.assert_eq(manager.set_enabled(true), false)
			world.user_enabled, world.user_count = true, 0
			helpers.assert_eq(manager.is_enabled(), false)
			world.user_count = 1
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_eq(manager.set_enabled(false), true)
			helpers.assert_eq(manager.is_enabled(), false)
			manager.set_enabled(true)
			world.user_enabled = false
			helpers.assert_eq(manager.is_enabled(), false)
		end)
	end)

	helpers.it("adopts the stored master written elsewhere", function()
		World.ready({}, function(manager, world)
			world.prefs[World.MASTER] = false
			helpers.assert_eq({ manager.refresh() }, { true })
			helpers.assert_eq(manager.is_enabled(), false)
			world.prefs[World.MASTER] = true
			helpers.assert_eq({ manager.refresh() }, { true })
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_eq(World.user_calls(world, "invalidate")[1], { "dynamic preference refresh" })
			helpers.assert_eq(World.user_calls(world, "set_enabled"), {}, "no programmable runtime is running")
		end)
		World.with({}, function(manager)
			helpers.assert_eq({ manager.refresh() }, { false, "builtin-unavailable" })
		end)
	end)
end)

helpers.describe("dynamic master switch: programmable runtime", function()
	helpers.it("refuses a refresh while programmable work cannot be canceled", function()
		World.ready({}, function(manager, world)
			world.prefs[World.MASTER] = false
			world.user_answers.invalidate = false
			helpers.assert_eq({ manager.refresh() }, { false, "programmable-refused" })
			helpers.assert_eq(manager.is_enabled(), true)
		end)
	end)

	helpers.it("brings the programmable runtime to the stored choices", function()
		local snapshot = { "snapshot" }
		World.ready({ activation = 1, prefs = { [SECONDS] = 4, [CODE] = false } }, function(manager, world)
			helpers.assert_eq({ manager.refresh() }, { true })
			helpers.assert_eq(World.user_calls(world, "set_time_activation"), { { 4 } })
			helpers.assert_eq(World.user_calls(world, "set_enabled"), { { false } })
			world.user = {}
			helpers.assert_eq({ manager.refresh(snapshot) }, { true })
			helpers.assert_eq(World.user_calls(world, "scope_adopt"), { { snapshot, 4, false } })
			helpers.assert_eq(World.user_calls(world, "set_enabled"), {})
			world.user = {}
			helpers.assert_eq({ manager.refresh(snapshot, true) }, { true })
			helpers.assert_eq(World.user_calls(world, "scope_restore"), { { snapshot } })
			helpers.assert_eq(World.user_calls(world, "scope_adopt"), {})
		end)
	end)

	helpers.it("says when the programmable runtime refused one of them", function()
		for _, case in ipairs({ { "set_time_activation" }, { "set_enabled" }, { "scope_adopt", {} },
			{ "scope_restore", {}, true } }) do
			World.ready({ activation = 1 }, function(manager, world)
				world.user_answers[case[1]] = false
				helpers.assert_eq({ manager.refresh(case[2], case[3]) }, { false, "programmable-refused" }, case[1])
			end)
		end
	end)

	helpers.it("passes the bulk selection to the scope owner with itself", function()
		local asked
		local scope = { apply = function(...) asked = { ... }; return false, "why" end }
		World.with({ modules = { ["hotstrings.engine.dynamic.scope"] = scope } }, function(manager)
			local config = {}
			helpers.assert_eq({ manager.set_scope_enabled(true, config) }, { false, "why" })
			helpers.assert_true(asked[1] == true and asked[2] == manager and asked[3] == config)
		end)
	end)

	helpers.it("passes each programmable call to its owner", function()
		World.with({}, function(manager, world)
			for facade, name in pairs({ start_user_code = "start", stop_user_code = "stop", reload_user_code = "reload",
				set_user_code_enabled = "set_enabled", user_code_source_path = "source_path",
				create_user_code_example = "create_example", user_code_problem = "problem",
				set_user_code_time_activation = "set_time_activation", user_code_scope_snapshot = "scope_snapshot",
				user_code_scope_current = "scope_current", user_code_scope_adopt = "scope_adopt",
				user_code_scope_restore = "scope_restore", invalidate_user_code = "invalidate" }) do
				world.user, world.user_answers[name] = {}, "answer of " .. name
				helpers.assert_eq(manager[facade]("argument"), "answer of " .. name, facade)
				helpers.assert_eq(world.user, { { name, "argument" } }, facade)
			end
			world.user_count, world.user_enabled, world.activation = 2, true, 9
			helpers.assert_eq({ manager.user_code_count(), manager.user_code_is_enabled(), manager.user_code_time_activation() },
				{ 2, true, 9 })
		end)
	end)
end)

helpers.describe("dynamic families and menu data", function()
	helpers.it("reads and stores one family's switch", function()
		World.with({}, function(manager, world)
			local sections = {}
			for _, row in ipairs(manager.RULE_FAMILIES) do sections[#sections + 1] = row.section or "-" end
			helpers.assert_eq(sections, { "datelongfr", "datefr", "date", "phoneprefixes", "ssnprefixes",
				"ibanprefixes", "-", "personal_info" })
			helpers.assert_eq(manager.is_rule_enabled(nil, "datefr"), true)
			world.prefs[family("date_fr")] = "yes"
			helpers.assert_eq(manager.is_rule_enabled(nil, "datefr"), false)
			helpers.assert_eq(manager.is_rule_enabled(nil, "unknown"), false)
			helpers.assert_eq(manager.is_rule_enabled(nil, nil), false)
			local lines = Seams.logs(function()
				helpers.assert_eq(manager.set_rule_enabled("personal_info", false), true)
				helpers.assert_eq(manager.set_rule_enabled("datefr", true), true)
			end)
			helpers.assert_eq(world.sets, { { family("text_expansion_personal_information"), false },
				{ family("date_fr"), true } })
			helpers.assert_eq(Seams.level(lines, "debug"),
				{ "Dynamic rule family personal_info: off.", "Dynamic rule family datefr: on." })
		end)
	end)

	helpers.it("refuses what is no family, no boolean or not stored", function()
		World.with({}, function(manager, world)
			for _, case in ipairs({ { "unknown", true }, { "date", "on" }, { nil, true } }) do
				local lines = Seams.logs(function()
					helpers.assert_eq(manager.set_rule_enabled(case[1], case[2]), false)
				end)
				helpers.assert_eq(Seams.level(lines, "error"),
					{ "set_rule_enabled(): '" .. tostring(case[1]) .. "' is not a rule family." })
			end
			helpers.assert_eq(world.sets, {})
			world.persist = false
			local lines = Seams.logs(function() helpers.assert_eq(manager.set_rule_enabled("date", false), false) end)
			helpers.assert_eq(Seams.level(lines, "error"), { "set_rule_enabled(): could not persist 'date'." })
		end)
	end)

	helpers.it("counts the expansions of the families switched on", function()
		World.with({}, function(manager)
			helpers.assert_eq(manager.get_rules_count(), 0)
			helpers.assert_eq(manager.active_count(), 3, "no tag is counted before the start")
		end)
		World.ready({ personal = PERSONAL }, function(manager, world)
			helpers.assert_eq(manager.get_rules_count(), 5)
			-- 3 dates, 2 tags (p and P), 5 phone, 1 SSN and 1 IBAN prefixes.
			helpers.assert_eq(manager.active_count(), 12)
			for id, count in pairs({ date = 1, date_fr = 1, date_long_fr = 1, text_expansion_personal_information = 2,
				phone_prefixes = 5, ssn_prefixes = 1, iban_prefixes = 1 }) do
				world.prefs[family(id)] = false
				helpers.assert_eq(manager.active_count(), 12 - count, id)
				world.prefs[family(id)] = true
			end
		end)
		World.ready({ personal = PERSONAL, modules = { ["hotstrings.engine.dynamic.prefix_rules"] = false } },
			function(manager) helpers.assert_eq(manager.active_count(), 5) end)
	end)
end)

helpers.describe("dynamic menu data and prefixes", function()
	helpers.it("lists the families with their switch, today's label and their count", function()
		local today = Engine.today_date_strings
		Engine.today_date_strings = function() return { long_fr = "lundi 1%2", fr = "01/02", iso = 7 } end
		local counts, computed = Prefix.counts, 0
		Prefix.counts = function(info) computed = computed + 1; return counts(info) end
		local ok, failure = pcall(World.ready, { personal = PERSONAL,
			prefs = { [family("ssn_prefixes")] = false },
			modules = { ["core.i18n.engine.i18n"] = { get = function(key)
				if key == "dynamichotstrings.phoneprefixes" then return "phones {date}" end
				return key .. " ({date})"
			end } } }, function(manager)
			local function entry(id, section, label, count, enabled)
				return { id = id, section = section, enabled = enabled ~= false, label = label, count = count }
			end
			helpers.assert_eq(manager.rule_families(), {
				entry("date_long_fr", "datelongfr", "dynamichotstrings.datelongfr (lundi 1%2)"),
				entry("date_fr", "datefr", "dynamichotstrings.datefr (01/02)"),
				entry("date", "date", "dynamichotstrings.date ({date})"),
				entry("phone_prefixes", "phoneprefixes", "phones {date}", 5),
				entry("ssn_prefixes", "ssnprefixes", "dynamichotstrings.ssnprefixes ({date})", 1, false),
				entry("iban_prefixes", "ibanprefixes", "dynamichotstrings.ibanprefixes ({date})", 1),
				{ separator = true },
				entry("text_expansion_personal_information", "personal_info",
					"dynamichotstrings.textexpansionpersonalinformation ({date})"),
			})
		end)
		Engine.today_date_strings, Prefix.counts = today, counts
		if not ok then error(failure, 0) end
		helpers.assert_eq(computed, 1, "one count serves the three prefix rows")
	end)

	helpers.it("still lists them without the translations, the engine or the counts", function()
		World.with({ modules = { ["core.i18n.engine.i18n"] = false, ["hotstrings.engine.dynamic.prefix_rules"] = false } },
			function(manager)
				local rows = manager.rule_families()
				helpers.assert_eq({ rows[1].label, rows[4].count }, { "dynamichotstrings.datelongfr", 0 })
			end)
		World.with({ modules = { ["hotstrings.engine.dynamic.core"] = false,
			["core.i18n.engine.i18n"] = { get = function() return "today {date}" end } } }, function(manager)
			helpers.assert_eq(manager.rule_families()[1].label, "today {date}")
		end)
	end)

	helpers.it("gives the matcher the prefixes of the families switched on", function()
		World.ready({ personal = PERSONAL, prefs = { [family("phone_prefixes")] = false } }, function(manager, world)
			local mappings = manager.prefix_mappings()
			helpers.assert_eq({ #mappings, mappings[1].trigger, mappings[2].trigger }, { 2, "12345", "FR7612" })
			world.prefs[family("phone_prefixes")] = true
			helpers.assert_eq(manager.prefix_mappings()[1].trigger, "06*", "the magic key in use")
			manager.set_enabled(false)
			helpers.assert_eq(manager.prefix_mappings(), {})
		end)
	end)

	helpers.it("says no prefix is registered without its module", function()
		World.ready({ modules = { ["hotstrings.engine.dynamic.prefix_rules"] = false } }, function(manager)
			local mappings
			local lines = Seams.logs(function() mappings = manager.prefix_mappings() end)
			helpers.assert_eq(mappings, {})
			helpers.assert_eq(Seams.level(lines, "error"),
				{ "prefix_rules module unavailable — no prefix expansion is registered." })
		end)
	end)
end)
