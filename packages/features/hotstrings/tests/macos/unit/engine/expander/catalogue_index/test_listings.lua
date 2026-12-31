--- tests/unit/hotstrings/engine/expander/catalogue_index/test_listings.lua

--- ==============================================================================
--- MODULE: Registry Listings
--- DESCRIPTION:
--- What the palette and the collision report list for a live registry.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.registry_groups_world")

local function strict(extra)
	local options = { is_case_sensitive = true, is_case_sensitive_strict = true }
	for key, value in pairs(extra or {}) do options[key] = value end
	return options
end

--- Registers one mapping in a group, or outside any when `group` is nil.
local function add(w, group, trigger, output, extra)
	w.registry.set_group_context(group)
	w.registry.add(trigger, output, strict(extra))
	w.registry.set_group_context(nil)
end

local function rows(w)
	local out = {}
	for _, row in ipairs(w.registry.palette_mappings()) do out[row.trigger] = row end
	return out
end

helpers.describe("palette listing", function()
	helpers.it("names the kind of each mapping and what it types", function()
		World.with(nil, function(w)
			local Files = require("hotstrings.engine.catalogue.personal_files")
			local personal = require("hotstrings.engine.catalogue.files").PERSONAL_CATEGORY
			add(w, "g", "text", "xyz", { section = "s" })
			add(w, "g", "keys", "l{Left}")
			add(w, "g", "act", "xyz", { action = "open" })
			add(w, "g", "flow", "xyz", { workflow = {} })
			add(w, "g", "tpl", "{date}", { template = {} })
			add(w, personal, "mine", "xyz", { is_private = true })
			add(w, "g", "filed", "xyz", { personal_source = Files.describe({ "a.toml" }) })
			local listed = rows(w)
			helpers.assert_eq(listed.text, { trigger = "text", output = "xyz", repl = "xyz", group = "g",
				section = "s", is_private = false, personal = false, kind = "text" })
			helpers.assert_eq({ listed.keys.kind, listed.keys.repl }, { "keys", "l{Left}" })
			helpers.assert_eq(listed.keys.output, w.live().keys.plain_repl)
			helpers.assert_eq({ listed.act.kind, listed.flow.kind, listed.tpl.kind },
				{ "action", "action", "template" })
			helpers.assert_eq(listed.tpl.output, "{date}")
			helpers.assert_eq({ listed.mine.personal, listed.mine.is_private, listed.filed.personal },
				{ true, true, true })
		end)
	end)
end)

helpers.describe("collision report", function()
	local function report(build)
		local line
		World.with(nil, function(w)
			build(w)
			line = w.registry.collision_report()
		end)
		return line
	end

	helpers.it("answers nothing when no two groups disagree", function()
		helpers.assert_nil(report(function(w) add(w, "a", "cd", "one") end))
	end)

	helpers.it("names both sources and lets the earlier group win at equal priority", function()
		local line = report(function(w)
			w.state.groups.first = { enabled = true, group_order = 1 }
			w.state.groups.second = { enabled = true, group_order = 2 }
			add(w, "second", "cd", "two", { section = "late" })
			add(w, "first", "cd", "one", { section = "early" })
		end)
		helpers.assert_contains(line, "first.early")
		helpers.assert_contains(line, "second.late")
		helpers.assert_true(line:find("first.early", 1, true) < line:find("second.late", 1, true), line)
	end)

	helpers.it("counts a mapping added outside any group and leaves its label empty", function()
		local line = report(function(w)
			add(w, nil, "cd", "by hand")
			add(w, "a", "cd", "filed")
		end)
		helpers.assert_contains(line, "cd")
		helpers.assert_true(line:find("mutated", 1, true) == nil, line)
		helpers.assert_true(line:find("nil", 1, true) == nil, line)
	end)

	helpers.it("never names a private mapping or a switched-off group", function()
		helpers.assert_nil(report(function(w)
			add(w, "a", "cd", "secret", { is_private = true })
			add(w, "b", "cd", "other")
			add(w, "c", "cd", "off")
			w.state.groups.c = { enabled = false }
		end))
	end)

	helpers.it("compares what a key output types, not how it is written", function()
		helpers.assert_nil(report(function(w)
			add(w, "a", "cd", "x{Left}")
			local typed = w.state.mappings[1].plain_repl
			add(w, "b", "cd", typed, { literal_output = true })
		end))
	end)

	helpers.it("credits the personal source that outranks a bundled one", function()
		local line = report(function(w)
			local Files = require("hotstrings.engine.catalogue.personal_files")
			add(w, "a", "cd", "bundled", { priority = 10 })
			add(w, "b", "cd", "own", { priority = 50, personal_source = Files.describe({ "a.toml" }) })
		end)
		helpers.assert_contains(line, "personal")
	end)

	helpers.it("leaves two casings matched as written out of the report", function()
		helpers.assert_nil(report(function(w)
			add(w, "a", "Cd", "one")
			add(w, "b", "cd", "two")
		end))
	end)

	helpers.it("reports two casings when one of them folds case", function()
		helpers.assert_true(report(function(w)
			w.registry.set_group_context("a")
			w.registry.add("Cd", "one", { is_case_sensitive = true })
			w.registry.set_group_context("b")
			w.registry.add("cd", "two", { is_case_sensitive = true })
		end) ~= nil)
	end)
end)
