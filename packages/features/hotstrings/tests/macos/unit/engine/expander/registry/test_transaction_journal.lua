--- tests/unit/hotstrings/engine/expander/registry/test_transaction_journal.lua

--- ==============================================================================
--- MODULE: Registry transaction journal
--- DESCRIPTION:
--- A registry transaction saves a mapping's fields when they are about to
--- change, not all of them when it opens. Every in-place edit must therefore
--- announce itself, or a refused transaction would leave it in the live corpus.
---
--- ROOT CAUSE ENCODED:
--- Each file load copied every field of every mapping loaded before it, so the
--- boot copied the catalogue once per file and a section toggle four times
--- (hs-perf-registry-journal).
--- ==============================================================================

local helpers = require("tests.helpers")
local fresh_registry = require("tests.support.hotstrings.registry_mutation_transactions_fixture").fresh_registry

local MAPPINGS = 40

--- Registers `count` mappings of one group, each with every kind of field set.
local function fill(registry, group, count, replacement)
	registry.set_group_context(group)
	for index = 1, count do
		registry.add("w" .. index .. (index % 2 == 0 and "★" or "x"), replacement .. index,
			{ auto_expand = true, is_word = index % 3 == 0, priority = 20, section = "s" .. index % 4,
				is_magic_trigger = index % 2 == 0 or nil })
	end
	registry.set_group_context(nil)
	registry.sort_mappings()
end

--- The complete corpus, fields included, by mapping identity and order.
local function image(state)
	local copy = {}
	for index, mapping in ipairs(state.mappings) do
		local fields = {}
		for key, value in pairs(mapping) do fields[key] = value end
		copy[index] = { mapping = mapping, fields = fields }
	end
	return copy
end

local function assert_image(state, expected, label)
	helpers.assert_eq(#state.mappings, #expected, label)
	for index, record in ipairs(expected) do
		local mapping = state.mappings[index]
		helpers.assert_true(rawequal(mapping, record.mapping), label .. ": another mapping at " .. index)
		for key, value in pairs(record.fields) do helpers.assert_eq(mapping[key], value, label .. ": " .. key) end
		for key in pairs(mapping) do helpers.assert_true(record.fields[key] ~= nil, label .. ": left " .. key) end
	end
end

helpers.describe("registry transactions: journal of in-place edits (hs-perf-registry-journal)", function()
	helpers.it("restores the fields an entry refresh and a magic key change edited, at every depth", function()
		local state, registry = fresh_registry()
		registry.register_lua_group("base", "", {})
		fill(registry, "base", MAPPINGS, "one")
		local initial = image(state)
		local middle
		helpers.assert_eq(registry.registry_transaction("outer", function()
			fill(registry, "base", MAPPINGS / 2, "two")
			middle = image(state)
			helpers.assert_eq(registry.registry_transaction("inner", function()
				fill(registry, "base", MAPPINGS, "three")
				helpers.assert_true(registry.update_trigger_char("§"))
				return false
			end), false)
			assert_image(state, middle, "the inner rollback keeps the outer edits")
			return false
		end), false)
		assert_image(state, initial, "the outer rollback keeps none")
		helpers.assert_true(middle[1].fields.repl ~= initial[1].fields.repl
			or middle[2].fields.repl ~= initial[2].fields.repl, "the outer transaction must have edited an entry")
	end)

	helpers.it("copies no mapping it does not change", function()
		local state, registry = fresh_registry()
		registry.register_lua_group("base", "", {})
		fill(registry, "base", MAPPINGS, "one")
		local TableUtil = require("core.text.engine.table_util")
		local shallow_copy, copied = TableUtil.shallow_copy, 0
		local registered = {}
		for _, mapping in ipairs(state.mappings) do registered[mapping] = true end
		TableUtil.shallow_copy = function(source)
			if registered[source] then copied = copied + 1 end
			return shallow_copy(source)
		end
		local ok, err = pcall(function()
			registry.register_lua_group("next", "", {})
			helpers.assert_eq(registry.registry_transaction("batch", function()
				registry.set_group_context("next")
				registry.add("fresh", "FRESH", {})
				registry.set_group_context(nil)
				return true
			end), true)
			helpers.assert_eq(copied, 0, "a transaction must not copy the mappings it leaves alone")
			helpers.assert_eq(registry.registry_transaction("refresh", function()
				fill(registry, "base", 1, "two")
				return true
			end), true)
			helpers.assert_eq(copied, 1, "the counter must see the one mapping an edit saves")
		end)
		TableUtil.shallow_copy = shallow_copy
		if not ok then error(err, 0) end
	end)

	helpers.it("knows every place that edits a registered mapping", function()
		-- The fields only a mapping has, assigned on anything.
		local FIELDS = { "plain_repl", "match_mode", "trigger_folded", "trigger_bytes", "star_base_tail_char",
			"registry_rank", "source_trigger", "tail_char" }
		local editors = {}
		local listing = assert(io.popen("/usr/bin/find '" .. helpers.driver_root() .. "' '" .. helpers.shared("hotstrings")
			.. "' -name '*.lua' -not -path '*/tests/*'"))
		for path in listing:lines() do
			local handle = assert(io.open(path, "r"))
			local code = handle:read("a"):gsub("%-%-[^\n]*", "")
			handle:close()
			for _, field in ipairs(FIELDS) do
				if code:find("[%w_%]]%." .. field .. "%s*=[^=]") then editors[path:match("([^/]+)$")] = true end
			end
		end
		listing:close()
		local names = {}
		for name in pairs(editors) do names[#names + 1] = name end
		table.sort(names)
		helpers.assert_eq(table.concat(names, " "), "registry.lua",
			"a new in-place edit must call Groups.note_mapping_change first, then join this list")
	end)
end)

helpers.describe("registry: one sort per group enabled (hs-perf-enable-sorts)", function()
	--- Counts the sorts of the whole corpus one call makes.
	local function sorts_of(call)
		local sort, sorted = table.sort, 0
		table.sort = function(list, order)
			if type(list[1]) == "table" and list[1].match_mode then sorted = sorted + 1 end
			return sort(list, order)
		end
		local ok, result = pcall(call)
		table.sort = sort
		if not ok then error(result, 0) end
		return sorted, result
	end

	helpers.it("sorts again only when a post-load hook ran", function()
		local state, registry = fresh_registry()
		local path = helpers.shared("hotstrings/data/catalogue/magickey.toml")
		registry.is_section_enabled = function() return true end
		helpers.assert_true(registry.load_toml("pack", path))
		local count = #state.mappings
		helpers.assert_true(registry.disable_group("pack"))
		local sorted, enabled = sorts_of(function() return registry.enable_group("pack") end)
		helpers.assert_true(enabled)
		helpers.assert_eq(#state.mappings, count)
		helpers.assert_eq(sorted, 1, "the load already sorted what it added")

		helpers.assert_true(registry.disable_group("pack"))
		registry.set_post_load_hook("pack", function()
			registry.set_group_context("pack")
			registry.add("hooked", "HOOKED", { priority = 99 })
			registry.set_group_context(nil)
		end)
		sorted, enabled = sorts_of(function() return registry.enable_group("pack") end)
		helpers.assert_true(enabled)
		helpers.assert_eq(sorted, 2, "what the hook added must be ranked too")
		local bucket = registry.mappings_for_tail("d", "hooked")
		helpers.assert_true(bucket ~= nil and bucket[1].repl:lower() == "hooked", "and its trigger indexed")
	end)
end)
