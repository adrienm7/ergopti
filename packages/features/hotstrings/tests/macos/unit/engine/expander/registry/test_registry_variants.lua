--- tests/unit/hotstrings/engine/expander/registry/test_registry_variants.lua

--- ==============================================================================
--- MODULE: Registered Trigger Variants And Listings
--- DESCRIPTION:
--- Which triggers one mapping registers, which entry goes first, what the
--- palette lists, what a refusal answers and what a rename of the magic key says.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.expander_world")

local STAR = World.STAR

--- "trigger>output" of every mapping, sorted.
local function registered(w)
	local out = {}
	for _, m in ipairs(w.state.mappings) do out[#out + 1] = m.trigger .. ">" .. m.repl end
	table.sort(out)
	return out
end

helpers.describe("registered trigger variants", function()
	helpers.it("keeps the title casing for a one-letter magic trigger", function()
		World.with(nil, function(w)
			w.add("e" .. STAR, "xyz", { auto_expand = true })
			local found = {}
			for _, entry in ipairs(registered(w)) do found[entry] = true end
			helpers.assert_true(found["E" .. STAR .. ">Xyz"])
			helpers.assert_nil(found["E" .. STAR .. ">XYZ"])
		end)
	end)

	helpers.it("registers the semicolon forms of a comma trigger", function()
		World.with(nil, function(w)
			w.add(",a", "xyz", { auto_expand = true })
			local found = {}
			for _, entry in ipairs(registered(w)) do found[entry] = true end
			helpers.assert_true(found[";a>Xyz"], "the lower alias")
			helpers.assert_true(found[";A>XYZ"], "the upper alias")
			helpers.assert_true(found["\u{00A0};a>Xyz"], "the spaced alias")
		end)
	end)

	helpers.it("keeps a punctuation magic key out of the casing of the letters before it", function()
		World.with(nil, function(w)
			w.state.magic_key = ","
			w.add("ab,", "xyz", { auto_expand = true, is_magic_trigger = true })
			local entries = registered(w)
			helpers.assert_eq(#entries, 3, table.concat(entries, " "))
			helpers.assert_true(entries[1]:find("^AB.+:>XYZ$") ~= nil, "the shifted comma, spaced: " .. entries[1])
			helpers.assert_eq({ entries[2], entries[3] }, { "Ab,>Xyz", "ab,>xyz" })
		end)
	end)

	helpers.it("puts the entry of the earlier group first, whatever registered first", function()
		World.with(nil, function(w)
			w.state.groups.early = { enabled = true, group_order = 1 }
			w.state.groups.late = { enabled = true, group_order = 2 }
			w.add("ab", "from late", { group = "late", auto_expand = true, is_case_sensitive = true,
				is_case_sensitive_strict = true })
			w.add("ab", "from early", { group = "early", auto_expand = true, is_case_sensitive = true,
				is_case_sensitive_strict = true })
			helpers.assert_eq(w.state.mappings[1].repl, "from early")
		end)
	end)

	helpers.it("does not list a plain magic trigger among the literal ones", function()
		World.with(nil, function(w)
			w.add("ab" .. STAR, "xyz", { auto_expand = true })
			for _, bucket in pairs(w.state.mappings_by_magic_base_tail_char or {}) do
				helpers.assert_true(#bucket > 0)
			end
			w.add("cd", "xyz", { auto_expand = true })
			for _, bucket in pairs(w.state.mappings_by_magic_base_tail_char or {}) do
				for _, m in ipairs(bucket) do helpers.assert_true(m.has_magic, m.trigger) end
			end
		end)
	end)
end)

helpers.describe("registry answers", function()
	helpers.it("lists what each mapping types for the palette", function()
		World.with(nil, function(w)
			w.add("ab", "xyz", { group = "custom", is_case_sensitive = true, is_case_sensitive_strict = true })
			w.add("cd", "l{Left}", { group = "other", is_case_sensitive = true, is_case_sensitive_strict = true })
			local by = {}
			for _, row in ipairs(w.registry.palette_mappings()) do by[row.trigger] = row end
			helpers.assert_eq(by.ab.kind, "text")
			helpers.assert_eq(by.ab.output, "xyz")
			helpers.assert_eq(by.cd.kind, "keys")
			helpers.assert_eq(by.ab.personal, false)
			helpers.assert_eq(by.cd.personal, false)
		end)
	end)

	helpers.it("refuses a personal source it cannot describe and an empty magic key", function()
		World.with(nil, function(w)
			helpers.assert_eq(w.registry.add("ab", "xyz", { personal_source = "file" }), false)
			helpers.assert_eq(#w.state.mappings, 0)
			helpers.assert_eq(w.registry.update_trigger_char(""), false)
			helpers.assert_eq(w.state.magic_key, STAR)
		end)
	end)

	helpers.it("moves its publication token when the indexes are rebuilt", function()
		World.with(nil, function(w)
			local Groups = require("hotstrings.engine.expander.registry_groups")
			w.add("ab", "xyz", {})
			w.registry.defer_sort()
			local before = Groups.publication_token()
			w.registry.flush_sort()
			local flushed = Groups.publication_token() - before
			w.registry.sort_mappings()
			helpers.assert_true(Groups.publication_token() - before > flushed, "a rebuild is a new corpus")
		end)
	end)

	helpers.it("says the magic key was renamed, and names the shipped tiers", function()
		local done = {}
		World.with(nil, function(w)
			local Logger = package.loaded["core.logger.engine.logger"]
			Logger.success = function(_, message, ...) done[#done + 1] = string.format(message, ...) end
			w.add("ab" .. STAR, "xyz", { auto_expand = true })
			helpers.assert_eq(w.registry.update_trigger_char("!"), true)
			helpers.assert_contains(table.concat(done, "\n"), "Magic-key rename complete (")
			helpers.assert_eq(w.registry.PRIORITY_PERSONAL, w.registry.source_priority("custom"))
		end)
	end)

	helpers.it("keeps a tier its shared file does not give", function()
		local Json = require("core.fs.adapters.json_codec")
		local partial = setmetatable({ decode = function(raw)
			local data, failure = Json.decode(raw)
			if type(data) == "table" and data.common and data.package then return { common = 1 } end
			return data, failure
		end }, { __index = Json })
		local plain
		World.with(nil, function(w) plain = w.registry.PRIORITY_PACKAGE end)
		World.with({ modules = { ["core.fs.adapters.json_codec"] = partial } }, function(w)
			helpers.assert_eq(w.registry.PRIORITY_COMMON, 1)
			helpers.assert_eq(w.registry.PRIORITY_PACKAGE, plain)
		end)
	end)
end)


helpers.describe("registry answers about its corpus", function()
	helpers.it("moves its publication token when a lookup has to build the indexes", function()
		World.with(nil, function(w)
			local Groups = require("hotstrings.engine.expander.registry_groups")
			w.state.current_group = "g"
			w.registry.add("abc", "xyz", {})
			local before = Groups.publication_token()
			w.registry.classify_trigger("ab")
			helpers.assert_true(Groups.publication_token() > before)
		end)
	end)

	helpers.it("refuses an unusable magic key before touching anything", function()
		World.with(nil, function(w)
			local Groups = require("hotstrings.engine.expander.registry_groups")
			local before = Groups.publication_token()
			helpers.assert_eq(w.registry.update_trigger_char(""), false)
			helpers.assert_eq(Groups.publication_token(), before)
			helpers.assert_contains(w.errors[#w.errors], "update_trigger_char: candidate refused")
		end)
	end)
end)
