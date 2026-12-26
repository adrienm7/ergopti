--- tests/unit/hotstrings/engine/expander/catalogue_index/test_section_batches.lua

--- ==============================================================================
--- MODULE: Section Change Batches
--- DESCRIPTION:
--- What a batch of section changes accepts, what it writes, what it does to
--- each group, and how any refused step is reported and rolled back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.section_store_world")

local function batch(w, changes, enabled, publish)
	return w.registry.set_groups_sections_enabled(changes, enabled, publish)
end

local function one(extra)
	local change = { name = "g", sections = { "one" } }
	for key, value in pairs(extra or {}) do change[key] = value end
	return { change }
end

--- Runs body over a group of one section.
local function with_group(body)
	World.with(nil, function(w, s)
		s.group("g", "one")
		s.lines = {}
		body(w, s)
	end)
end

helpers.describe("section batch requests", function()
	helpers.it("refuses a request that is not a list and a yes or no", function()
		with_group(function(w, s)
			helpers.assert_eq(batch(w, one(), "yes"), false)
			helpers.assert_eq(batch(w, "g", true), false)
			helpers.assert_eq(s.logged("error set_groups_sections_enabled: changes table and boolean"), 2)
			helpers.assert_eq(batch(w, one(), true, "publish"), false)
			helpers.assert_nil(s.done.acquire_owned)
		end)
	end)

	helpers.it("accepts an empty list without touching the store", function()
		with_group(function(w, s)
			local published = 0
			helpers.assert_eq(batch(w, {}, true, function() published = published + 1 return true end), true)
			helpers.assert_eq(published, 0)
			helpers.assert_nil(s.done.acquire_owned)
		end)
	end)

	for label, change in pairs({
		["is not a table"] = 5,
		["names no group"] = { sections = {} },
		["names an empty group"] = { name = "", sections = {} },
		["names an unknown group"] = { name = "other", sections = {} },
		["lists no sections"] = { name = "g" },
		["gates with a word"] = { name = "g", sections = {}, group_enabled = "off" },
	}) do
		helpers.it("refuses a change that " .. label, function()
			with_group(function(w, s)
				helpers.assert_eq(batch(w, { change }, true), false)
				helpers.assert_eq(s.logged("error set_groups_sections_enabled: invalid or unknown group"), 1)
				helpers.assert_nil(s.done.acquire_owned)
			end)
		end)
	end

	for label, list in pairs({
		["has a named entry beside its gap"] = { nil, "one", extra = "two" },
		["has a fractional position"] = { nil, "one", [1.5] = "two" },
		["has a word for a position"] = { "one", extra = "two" },
		["has a position below the first"] = { nil, "one", [0] = "two" },
	}) do
		helpers.it("refuses a section list that " .. label, function()
			with_group(function(w, s)
				helpers.assert_eq(w.registry.set_sections_enabled("g", list, true), false)
				helpers.assert_nil(s.done.acquire_owned)
			end)
		end)
	end

	helpers.it("refuses a section name that is empty or not text", function()
		with_group(function(w, s)
			helpers.assert_eq(batch(w, { { name = "g", sections = { "" } } }, true), false)
			helpers.assert_eq(batch(w, { { name = "g", sections = { 4 } } }, true), false)
			helpers.assert_eq(s.logged("error set_groups_sections_enabled: section names must be"), 2)
			helpers.assert_nil(s.done.acquire_owned)
		end)
	end)

	helpers.it("refuses when a choice cannot be read", function()
		with_group(function(w, s)
			s.answer.read_exact = function() return false end
			helpers.assert_eq(batch(w, one(), true), false)
			helpers.assert_eq(s.logged("error Could not snapshot section setting '" .. s.key("g", "one")), 1)
			helpers.assert_nil(s.done.acquire_owned)
		end)
	end)
end)

helpers.describe("section batch writes", function()
	helpers.it("holds each key once and says what it changes", function()
		with_group(function(w, s)
			helpers.assert_eq(batch(w, { { name = "g", sections = { "one", "one" } } }, true), true)
			helpers.assert_eq(s.keys, { s.key("g", "one") })
			helpers.assert_eq(s.logged("debug Enabling 1 section setting(s) across 1 group(s)."), 1)
			helpers.assert_eq(batch(w, one(), false), true)
			helpers.assert_eq(s.logged("debug Disabling 1 section setting(s) across 1 group(s)."), 1)
		end)
	end)

	helpers.it("writes only the choices that change", function()
		World.with(nil, function(w, s)
			s.group("g", "one", "two")
			s.values[s.key("g", "one")] = true
			helpers.assert_eq(batch(w, { { name = "g", sections = { "one", "two" } } }, true), true)
			helpers.assert_eq(s.updates, { [s.key("g", "two")] = { present = true, value = true } })
			helpers.assert_eq(batch(w, { { name = "g", sections = { "one", "two" } } }, true), true)
			helpers.assert_eq(s.done.publish_owned, 1)
		end)
	end)
end)

helpers.describe("section batch groups", function()
	for label, case in pairs({
		["switches a group off"] = { true, { group_enabled = false }, false },
		["leaves an enabled group on"] = { true, {}, true },
		["switches a group on when its sections ask"] = { false, { enable_group = true }, true },
		["switches a group on when its gate asks"] = { false, { group_enabled = true }, true },
		["leaves a switched-off group off"] = { false, {}, false },
		["keeps a switched-off group off when its gate says so"] = { false, { group_enabled = false }, false },
	}) do
		helpers.it(label, function()
			with_group(function(w)
				if not case[1] then helpers.assert_eq(w.registry.disable_group("g"), true) end
				helpers.assert_eq(batch(w, one(case[2]), true), true)
				helpers.assert_eq(w.registry.is_group_enabled("g"), case[3])
			end)
		end)
	end

	for label, case in pairs({
		["cannot be switched off"] = { true, { group_enabled = false }, "disable_group" },
		["cannot be torn down for its reload"] = { true, {}, "disable_group" },
		["cannot be reloaded"] = { true, {}, "enable_group" },
		["cannot be switched on"] = { false, { enable_group = true }, "enable_group" },
	}) do
		helpers.it("rolls the choices back when a group " .. label, function()
			with_group(function(w, s)
				if not case[1] then w.registry.disable_group("g") end
				require("hotstrings.engine.expander.registry_groups")[case[3]] = function() return false end
				helpers.assert_eq(batch(w, one(case[2]), true), false)
				helpers.assert_eq(s.done.restore_owned, 1)
				helpers.assert_eq(s.logged("error Section batch rolled back: false."), 1)
				helpers.assert_eq(s.logged("error Registry mutation 'set_groups_sections_enabled' rolled back"), 1)
			end)
		end)
	end
end)
