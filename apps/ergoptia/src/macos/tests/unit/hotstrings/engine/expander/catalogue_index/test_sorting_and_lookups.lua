--- tests/unit/hotstrings/engine/expander/catalogue_index/test_sorting_and_lookups.lua

--- ==============================================================================
--- MODULE: Registry Sorting And Lookups
--- DESCRIPTION:
--- When a sort happens and when it waits, what the lookup calls answer around
--- it, and when a corpus is announced as changed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.registry_groups_world")

local STRICT = { is_case_sensitive = true, is_case_sensitive_strict = true }

local function add(w, trigger, options)
	local copy = { is_case_sensitive = true, is_case_sensitive_strict = true }
	for key, value in pairs(options or {}) do copy[key] = value end
	w.registry.add(trigger, "xyz", copy)
end

--- The triggers in their current order.
local function order(w)
	local out = {}
	for _, m in ipairs(w.state.mappings) do out[#out + 1] = m.trigger end
	return out
end

--- Records the sort announcements of the logger.
local function watch_sorts(w)
	local logger = package.loaded["core.logger.engine.logger"]
	logger.trace = function(_, message, ...) w.lines[#w.lines + 1] = "trace " .. string.format(message, ...) end
	logger.done = function(_, message) w.lines[#w.lines + 1] = "done " .. message end
end

helpers.describe("registry sorting", function()
	helpers.it("announces a sort and ranks the longest trigger first", function()
		World.with(nil, function(w)
			watch_sorts(w)
			add(w, "cd")
			add(w, "cde")
			w.lines = {}
			w.registry.sort_mappings()
			helpers.assert_eq(order(w), { "cde", "cd" })
			helpers.assert_eq({ w.state.mappings[1].registry_rank, w.state.mappings[2].registry_rank }, { 1, 2 })
			helpers.assert_eq(w.lines, { "trace Sorting 2 mapping(s)…", "done Mappings sorted." })
		end)
	end)

	helpers.it("waits for the end of a batch, then sorts once", function()
		World.with(nil, function(w)
			watch_sorts(w)
			w.lines = {}
			w.registry.defer_sort()
			add(w, "cd")
			add(w, "cde")
			w.registry.sort_mappings()
			helpers.assert_eq(order(w), { "cd", "cde" })
			helpers.assert_nil(w.registry.is_known_trigger("cd"))
			w.registry.flush_sort()
			helpers.assert_eq(order(w), { "cde", "cd" })
			helpers.assert_eq(w.registry.is_known_trigger("cd"), true)
			helpers.assert_eq(w.registry.is_known_trigger("zz"), false)
			helpers.assert_eq(w.lines, { "debug Sort deferred.", "trace Sorting 2 mapping(s)…",
				"done Mappings sorted.", "debug Sort flushed." })
		end)
	end)

	helpers.it("sorts nothing at the end of a batch that asked for no sort", function()
		World.with(nil, function(w)
			watch_sorts(w)
			w.registry.defer_sort()
			helpers.assert_nil(w.registry.is_known_trigger("cd"))
			w.lines = {}
			w.registry.flush_sort()
			helpers.assert_eq(w.lines, { "debug Sort flushed." })
			helpers.assert_eq(w.registry.is_known_trigger("cd"), false)
		end)
	end)

	helpers.it("announces a changed corpus when a batch opens and closes", function()
		World.with(nil, function(w)
			local before = w.groups.publication_token()
			w.registry.defer_sort()
			local deferred = w.groups.publication_token()
			helpers.assert_true(deferred > before)
			w.registry.flush_sort()
			helpers.assert_true(w.groups.publication_token() > deferred)
		end)
	end)
end)

helpers.describe("registry lookups", function()
	helpers.it("answers three booleans about a buffer", function()
		World.with(nil, function(w)
			add(w, "cde")
			w.registry.sort_mappings()
			local registry = w.registry
			helpers.assert_eq({ registry.classify_trigger("cd") }, { false, true, false })
			helpers.assert_eq({ registry.classify_trigger("de") }, { false, false, true })
			helpers.assert_eq(registry.has_trigger_prefix("cd"), true)
			helpers.assert_eq(registry.has_trigger_suffix("de"), true)
			helpers.assert_eq({ registry.classify_trigger("") }, { false, false, false })
		end)
	end)

	helpers.it("reads an already sorted corpus without announcing a change", function()
		World.with(nil, function(w)
			add(w, "cde")
			w.registry.sort_mappings()
			local before = w.groups.publication_token()
			helpers.assert_eq(w.registry.has_exact_trigger("cde"), true)
			helpers.assert_eq(w.groups.publication_token(), before)
		end)
	end)

	helpers.it("lists an instant trigger that ends in the magic key without owning it", function()
		World.with(nil, function(w)
			w.state.magic_key = "a"
			add(w, "xba", { auto_expand = true })
			add(w, "a", { auto_expand = true })
			add(w, "xbc", { auto_expand = true })
			add(w, "zza", {})
			w.registry.sort_mappings()
			local after_b = w.registry.mappings_for_literal_magic_tail("b")
			helpers.assert_eq({ #after_b, after_b[1].trigger }, { 1, "xba" })
			local bare = w.registry.mappings_for_literal_magic_tail("")
			helpers.assert_eq({ #bare, bare[1].trigger }, { 1, "a" })
			helpers.assert_nil(w.registry.mappings_for_literal_magic_tail("z"))
		end)
	end)

end)

helpers.describe("registry literal magic lookups", function()
	helpers.it("lists several literal triggers that share the letter before the magic key", function()
		World.with(nil, function(w)
			w.state.magic_key = "a"
			add(w, "xba", { auto_expand = true })
			add(w, "yba", { auto_expand = true })
			w.registry.sort_mappings()
			helpers.assert_eq(#w.registry.mappings_for_literal_magic_tail("b"), 2)
		end)
	end)

	helpers.it("narrows a long literal list by the text before the magic key", function()
		World.with(nil, function(w)
			w.state.magic_key = "a"
			for _, body in ipairs({ "xb", "yb", "qb", "rb", "sb", "tb" }) do
				add(w, body .. "a", { auto_expand = true })
			end
			w.registry.sort_mappings()
			helpers.assert_eq(#w.registry.mappings_for_literal_magic_tail("b"), 6)
			local narrowed = w.registry.mappings_for_literal_magic_tail("b", "xb")
			helpers.assert_eq({ #narrowed, narrowed[1].trigger }, { 1, "xba" })
		end)
	end)

	helpers.it("files a two-character literal trigger under its first character", function()
		World.with(nil, function(w)
			w.state.magic_key = "a"
			add(w, "xa", { auto_expand = true })
			w.registry.sort_mappings()
			local bucket = w.registry.mappings_for_literal_magic_tail("x")
			helpers.assert_eq(bucket and bucket[1].trigger, "xa")
		end)
	end)

	helpers.it("lists none while no magic key is set", function()
		World.with(nil, function(w)
			add(w, "cd", { auto_expand = true })
			w.state.magic_key = nil
			w.registry.sort_mappings()
			helpers.assert_nil(w.registry.mappings_for_literal_magic_tail("c"))
		end)
	end)
end)

helpers.describe("registry lookup costs", function()
	--- Six triggers ending alike, enough for a bucket to be worth indexing.
	local function register(w)
		for _, body in ipairs({ "xb", "yb", "qb", "rb", "sb", "tb" }) do add(w, body .. "c") end
		w.registry.sort_mappings()
	end

	helpers.it("indexes a bucket once, however many keys ask for it", function()
		World.with(nil, function(w)
			register(w)
			local SuffixIndex = require("hotstrings.engine.matcher.suffix_index")
			local build, built = SuffixIndex.new, 0
			SuffixIndex.new = function(...)
				built = built + 1
				return build(...)
			end
			local first = w.registry.mappings_for_tail("c", "xbc")
			local second = w.registry.mappings_for_tail("c", "ybc")
			SuffixIndex.new = build
			helpers.assert_eq({ first[1].trigger, second[1].trigger, built }, { "xbc", "ybc", 1 })
		end)
	end)

	helpers.it("answers a repeated question about a buffer without searching again", function()
		World.with(nil, function(w)
			register(w)
			local Text = require("core.text.engine.utils")
			local fold, folds = Text.trig_fold, 0
			local first = { w.registry.classify_trigger("xbc") }
			Text.trig_fold = function(...)
				folds = folds + 1
				return fold(...)
			end
			local second = { w.registry.classify_trigger("xbc") }
			Text.trig_fold = fold
			helpers.assert_eq(second, first)
			helpers.assert_eq(folds, 0)
		end)
	end)

	helpers.it("releases a bucket a new sort replaced", function()
		World.with(nil, function(w)
			register(w)
			local held = setmetatable({ w.registry.mappings_for_tail("c") }, { __mode = "v" })
			w.registry.mappings_for_tail("c", "xbc")
			w.registry.sort_mappings()
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(held[1])
		end)
	end)

	helpers.it("answers nothing about a word that is not text", function()
		World.with(nil, function(w)
			register(w)
			helpers.assert_nil(w.registry.is_known_trigger(5))
			helpers.assert_nil(w.registry.is_known_trigger({}))
		end)
	end)
end)
