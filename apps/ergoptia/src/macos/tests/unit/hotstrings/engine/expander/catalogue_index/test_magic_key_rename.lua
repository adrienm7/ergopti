--- tests/unit/hotstrings/engine/expander/catalogue_index/test_magic_key_rename.lua

--- ==============================================================================
--- MODULE: Magic Key Rename
--- DESCRIPTION:
--- What changing the magic key does to registered mappings, which lines report
--- it, when it is refused, and what a rolled back change restores.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.registry_groups_world")

local STAR = World.STAR

--- Records the lifecycle lines the world logger does not keep.
local function watch(w)
	local logger = package.loaded["core.logger.engine.logger"]
	logger.start = function(_, message, ...) w.lines[#w.lines + 1] = "start " .. string.format(message, ...) end
end

--- One instant magic mapping, one folding one, one bare key and one plain one.
local function register(w)
	w.registry.add("cd" .. STAR, "xyz", { auto_expand = true })
	w.registry.add("Ef" .. STAR, "xyz", { is_case_sensitive = true })
	w.registry.add(STAR, "xyz", { auto_expand = true })
	w.registry.add("gh", "xyz", { is_case_sensitive = true })
	w.registry.sort_mappings()
end

local function by_trigger(w) return w.live() end

helpers.describe("magic key rename", function()
	helpers.it("renames every magic mapping and what is derived from it", function()
		World.with(nil, function(w)
			register(w)
			helpers.assert_eq(w.registry.update_trigger_char("Ê"), true)
			local live = by_trigger(w)
			local cd, ef, bare = live["cdÊ"], live["EfÊ"], live["Ê"]
			helpers.assert_eq({ cd.trigger_bytes, cd.tlen, cd.tail_char, cd.has_magic },
				{ 4, 3, "ê", true })
			helpers.assert_eq({ cd.star_base, cd.star_base_bytes, cd.star_base_tail_char }, { "cd", 2, "d" })
			helpers.assert_eq(ef.trigger_folded, "efê")
			helpers.assert_nil(cd.trigger_folded)
			helpers.assert_eq({ bare.star_base, bare.star_base_bytes, bare.star_base_tail_char }, { "", 0, "" })
			helpers.assert_eq(live.gh.has_magic, false)
			helpers.assert_eq(w.registry.mappings_for_star_tail("d")[1].trigger, "cdÊ")
			helpers.assert_eq(w.registry.has_exact_trigger("cdÊ"), true)
		end)
	end)

	helpers.it("still updates a renamed mapping in place when it is registered again", function()
		World.with(nil, function(w)
			register(w)
			local count = #w.state.mappings
			helpers.assert_eq(w.registry.update_trigger_char("!"), true)
			w.registry.add("cd" .. STAR, "new", { auto_expand = true })
			helpers.assert_eq(#w.state.mappings, count)
			helpers.assert_eq(by_trigger(w)["cd!"].repl, "new")
		end)
	end)

	helpers.it("reports the rename, the mappings it moved and a change of byte length", function()
		World.with(nil, function(w)
			watch(w)
			register(w)
			w.lines = {}
			helpers.assert_eq(w.registry.update_trigger_char("!"), true)
			helpers.assert_eq(w.logged("start Renaming magic key '" .. STAR .. "' → '!' across 6 mapping(s)…"), 1)
			helpers.assert_eq(w.logged("debug Magic-key byte length changed (3 → 1)"), 1)
			helpers.assert_eq(w.logged("success Magic-key rename complete (5 mapping(s) renamed)."), 1)
		end)
	end)

	helpers.it("says nothing about byte length when the new key is as long", function()
		World.with(nil, function(w)
			register(w)
			helpers.assert_eq(w.registry.update_trigger_char("\u{2606}"), true)
			helpers.assert_eq(w.logged("byte length changed"), 0)
			helpers.assert_eq(w.logged("Magic-key rename complete"), 1)
		end)
	end)

	helpers.it("renames nothing for the key already in use, but still announces a change", function()
		World.with(nil, function(w)
			watch(w)
			register(w)
			w.lines = {}
			local before = w.groups.publication_token()
			helpers.assert_eq(w.registry.update_trigger_char(STAR), true)
			helpers.assert_eq(w.logged("debug update_trigger_char: key unchanged ('" .. STAR .. "')"), 1)
			helpers.assert_eq(w.logged("start "), 0)
			helpers.assert_true(w.groups.publication_token() > before)
		end)
	end)

	helpers.it("leaves every mapping alone when the terminators refuse the key", function()
		World.with(nil, function(w)
			register(w)
			-- The shim hands out the shared module, which outlives this case.
			local Terminators = require("hotstrings.engine.expander.terminators")
			local commit = Terminators.update_magic_key
			Terminators.update_magic_key = function() return false end
			local answer = w.registry.update_trigger_char("!")
			Terminators.update_magic_key = commit
			helpers.assert_eq(answer, false)
			helpers.assert_eq(w.logged("error update_trigger_char: terminator update did not commit."), 1)
			helpers.assert_eq(by_trigger(w)["cd" .. STAR].repl, "xyz")
			helpers.assert_eq(w.state.magic_key, STAR)
		end)
	end)
end)

helpers.describe("rolled back registry changes", function()
	helpers.it("gives every renamed mapping its old trigger back", function()
		World.with(nil, function(w)
			register(w)
			helpers.assert_eq(w.registry.registry_transaction("rename", function()
				helpers.assert_eq(w.registry.update_trigger_char("!"), true)
				helpers.assert_not_nil(by_trigger(w)["cd!"])
				return false
			end), false)
			local live = by_trigger(w)
			helpers.assert_eq(live["cd" .. STAR] and live["cd" .. STAR].star_base, "cd")
			helpers.assert_nil(live["cd!"])
		end)
	end)

	helpers.it("gives a mapping registered again its old replacement back", function()
		World.with(nil, function(w)
			register(w)
			helpers.assert_eq(w.registry.registry_transaction("replace", function()
				w.registry.add("gh", "new", { is_case_sensitive = true })
				return false
			end), false)
			helpers.assert_eq(by_trigger(w).gh.repl, "xyz")
		end)
	end)
end)
