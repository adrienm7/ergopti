--- tests/unit/hotstrings/engine/expander/catalogue_index/test_reregistration.lua

--- ==============================================================================
--- MODULE: Registering A Trigger Again
--- DESCRIPTION:
--- The same source registering a trigger again keeps one mapping and takes
--- every value of the newest registration.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.registry_groups_world")

helpers.describe("registering a trigger again", function()
	helpers.it("takes every value of the newest registration", function()
		World.with(nil, function(w)
			local Files = require("hotstrings.engine.catalogue.personal_files")
			local source = Files.describe({ "mine.toml" })
			w.registry.set_group_context("g")
			w.registry.add("cd", "old", { is_case_sensitive = true })
			local first = w.state.mappings[1]
			local template, conflicts, workflow = {}, { "fr" }, {}
			w.state.groups.g.group_order = 9
			first.group = "stale"
			w.registry.add("cd", "new{Left}", { is_case_sensitive = true, priority = 77, section = "s",
				is_private = true, field = "phone", personal_source = source, action = "open",
				workflow = workflow, conflicts = conflicts, source_trigger = "written", template = template })
			helpers.assert_eq(#w.state.mappings, 1)
			local now = w.state.mappings[1]
			helpers.assert_true(now == first, "the mapping keeps its identity")
			helpers.assert_eq({ now.repl, now.plain_repl, now.priority, now.section, now.is_private, now.field },
				{ "new{Left}", "new{Left}", 77, "s", true, "phone" })
			helpers.assert_eq({ now.group, now.group_order, now.final_result, now.action, now.source_trigger },
				{ "g", 9, true, "open", "written" })
			helpers.assert_true(now.workflow == workflow and now.conflicts == conflicts)
			helpers.assert_true(now.template == template)
			helpers.assert_eq(now.personal_source, source)
			helpers.assert_true(now.erase_trigger ~= nil)
		end)
	end)

	helpers.it("keeps the same trigger apart per word boundary and firing mode", function()
		World.with(nil, function(w)
			local strict = { is_case_sensitive = true, is_case_sensitive_strict = true }
			w.registry.add("cd", "one", strict)
			strict.is_word = true
			w.registry.add("cd", "two", strict)
			strict.auto_expand = true
			w.registry.add("cd", "three", strict)
			helpers.assert_eq(#w.state.mappings, 3)
		end)
	end)

	helpers.it("still finds its mapping after a group left and the lookup was rebuilt", function()
		World.with(nil, function(w)
			local strict = { is_case_sensitive = true, is_case_sensitive_strict = true }
			w.registry.register_lua_group("gone", "Gone", {})
			w.registry.set_group_context("gone")
			w.registry.add("zz", "xyz", strict)
			w.registry.set_group_context("kept")
			w.registry.add("cd", "old", strict)
			w.registry.set_group_context(nil)
			w.registry.add("ef", "old", strict)
			local before = w.groups.publication_token()
			helpers.assert_eq(w.registry.disable_group("gone"), true)
			helpers.assert_true(w.groups.publication_token() > before)
			w.registry.set_group_context("kept")
			w.registry.add("cd", "new", strict)
			w.registry.set_group_context(nil)
			w.registry.add("ef", "new", strict)
			helpers.assert_eq(#w.state.mappings, 2)
			local live = w.live()
			helpers.assert_eq({ live.cd.repl, live.ef.repl }, { "new", "new" })
		end)
	end)
end)
