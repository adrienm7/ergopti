--- tests/unit/hotstrings/engine/expander/catalogue_index/test_registration_refusals.lua

--- ==============================================================================
--- MODULE: Registration Refusals And Defaults
--- DESCRIPTION:
--- Which mappings the registry turns away, what it says when it does, and what a
--- mapping carries when its options are left out.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.registry_groups_world")

local STAR = World.STAR

--- Asserts that one add call registered nothing and logged one error.
local function assert_refused(w, fragment, ...)
	w.lines = {}
	w.registry.add(...)
	helpers.assert_eq(#w.state.mappings, 0, fragment)
	helpers.assert_eq(#w.lines, 1, table.concat(w.lines, " | "))
	helpers.assert_contains(w.lines[1], "error " .. fragment)
end

helpers.describe("registration refusals", function()
	helpers.it("names what is wrong with a trigger, a replacement or a source", function()
		World.with(nil, function(w)
			assert_refused(w, "add: trigger must be a non-empty string", "", "xyz")
			assert_refused(w, "add: trigger must be a non-empty string", 4, "xyz")
			assert_refused(w, "add: replacement must be a string (got 'number')", "ab", 4)
			assert_refused(w, "add: invalid personal source descriptor", "ab", "xyz", { personal_source = {} })
		end)
	end)

	helpers.it("refuses a magic mapping whose trigger does not end with the magic key", function()
		World.with(nil, function(w)
			local wanted = "add: is_magic_trigger requires a trigger ending in the active magic key"
			assert_refused(w, wanted, "ab", "xyz", { is_magic_trigger = true })
			assert_refused(w, wanted, "abcdefgh", "xyz", { is_magic_trigger = true })
			w.state.magic_key = "<<<"
			assert_refused(w, wanted, "a", "xyz", { is_magic_trigger = true })
		end)
	end)

	helpers.it("refuses a magic mapping while no magic key is usable, without failing", function()
		World.with(nil, function(w)
			local wanted = "add: is_magic_trigger requires a trigger ending in the active magic key"
			w.state.magic_key = nil
			assert_refused(w, wanted, "ab" .. STAR, "xyz")
			assert_refused(w, wanted, "ab", "xyz", { is_magic_trigger = true })
			w.state.magic_key = ""
			assert_refused(w, wanted, "ab", "xyz", { is_magic_trigger = true })
		end)
	end)
end)

helpers.describe("registration defaults", function()
	helpers.it("carries the word boundary only when it was asked for", function()
		World.with(nil, function(w)
			w.registry.add("cd", "xyz", { is_word = true, is_case_sensitive = true })
			w.registry.add("ef", "xyz", { is_case_sensitive = true })
			local live = w.live()
			helpers.assert_eq({ live.cd.is_word, live.ef.is_word }, { true, false })
			helpers.assert_eq({ live.cd.auto, live.cd.priority }, { false, w.registry.PRIORITY_COMMON })
		end)
	end)

	helpers.it("numbers mappings in the order they were registered", function()
		World.with(nil, function(w)
			w.registry.add("cd", "xyz", { is_case_sensitive = true })
			w.registry.add("ef", "xyz", { is_case_sensitive = true })
			local live = w.live()
			helpers.assert_true(live.cd.seq < live.ef.seq, "the first registered has the lower number")
		end)
	end)

	helpers.it("types a literal replacement and a template as they are written", function()
		World.with(nil, function(w)
			w.registry.add("cd", "a{Left}", { is_case_sensitive = true, literal_output = true })
			w.registry.add("ef", "{U+0041}", { is_case_sensitive = true, template = {} })
			w.registry.add("gh", "a{Left}", { is_case_sensitive = true })
			local live = w.live()
			helpers.assert_eq(live.cd.plain_repl, "a{Left}")
			helpers.assert_eq({ live.ef.repl, live.ef.plain_repl, live.ef.final_result },
				{ "{U+0041}", "{U+0041}", true })
			helpers.assert_true(live.gh.plain_repl ~= "a{Left}", "a key token is not text")
		end)
	end)

	helpers.it("leaves a mapping added outside any file ahead of a file's", function()
		World.with(nil, function(w)
			local strict = { is_case_sensitive = true, is_case_sensitive_strict = true }
			w.registry.set_group_context("file")
			w.registry.add("cd", "from the file", strict)
			w.registry.set_group_context(nil)
			w.registry.add("cd", "added by hand", strict)
			w.registry.sort_mappings()
			helpers.assert_eq(w.state.mappings[1].repl, "added by hand")
		end)
	end)

	helpers.it("keeps a bare magic key reachable for any buffer", function()
		World.with(nil, function(w)
			w.registry.add(STAR, "xyz", { auto_expand = true })
			w.registry.sort_mappings()
			local bucket = w.registry.mappings_for_star_tail("")
			helpers.assert_eq(bucket and bucket[1].trigger, STAR)
		end)
	end)
end)
