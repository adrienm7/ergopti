--- tests/unit/hotstrings/engine/expander/catalogue_index/test_preference_projection.lua

--- ==============================================================================
--- MODULE: Applying Saved Hotstring Preferences
--- DESCRIPTION:
--- What applying saved preferences writes, which groups it rebuilds and in what
--- order, and how a refused step answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.section_store_world")

--- Runs body over groups of one section whose projection is `desired`.
local function with_desired(names, desired, body)
	World.with({ modules = { ["settings.engine.preferences.preferences"] = {
		project_hotstring_preferences = function() return desired end,
	} } }, function(w, s)
		for _, name in ipairs(names) do s.group(name, "one") end
		local Groups = require("hotstrings.engine.expander.registry_groups")
		s.switched = {}
		for _, call in ipairs({ "disable_group", "enable_group" }) do
			local real = Groups[call]
			Groups[call] = function(name)
				s.switched[#s.switched + 1] = call .. " " .. name
				return real(name)
			end
		end
		body(w, s, Groups)
	end)
end

local function apply(w) return w.registry.apply_hotstring_preferences({}) end

local function want(enabled, sections)
	local desired = { hotstrings = {}, section_states = {} }
	for name, on in pairs(enabled) do
		desired.hotstrings[name] = on
		desired.section_states[name] = sections and sections[name] or {}
	end
	return desired
end

helpers.describe("saved hotstring preferences", function()
	helpers.it("writes changed choices and rebuilds only their groups", function()
		with_desired({ "a", "b" }, want({ a = true, b = true }, { a = { one = true }, b = { one = true } }),
			function(w, s)
				s.values[s.key("b", "one")] = true
				helpers.assert_eq(apply(w), true)
				helpers.assert_eq(s.values[s.key("a", "one")], true)
				helpers.assert_eq(s.updates, { [s.key("a", "one")] = { present = true, value = true } })
				helpers.assert_eq(s.switched, { "disable_group a", "enable_group a" })
			end)
	end)

	helpers.it("switches groups off in name order", function()
		local names = { "e", "b", "d", "a", "c" }
		with_desired(names, want({ a = false, b = false, c = false, d = false, e = false }), function(w, s)
			helpers.assert_eq(apply(w), true)
			helpers.assert_eq(s.switched, { "disable_group a", "disable_group b", "disable_group c",
				"disable_group d", "disable_group e" })
		end)
	end)

	helpers.it("switches many groups off in name order, whatever order the table keeps them", function()
		local names = { "kilo", "alpha", "juliet", "bravo", "india", "charlie", "hotel", "delta", "golf", "echo" }
		local enabled, expected = {}, {}
		for _, name in ipairs(names) do enabled[name] = false end
		local sorted = { table.unpack(names) }
		table.sort(sorted)
		for _, name in ipairs(sorted) do expected[#expected + 1] = "disable_group " .. name end
		with_desired(names, want(enabled), function(w, s)
			helpers.assert_eq(apply(w), true)
			helpers.assert_eq(s.switched, expected)
		end)
	end)

	for label, case in pairs({
		["a group cannot be switched off"] = { false, "disable_group", false },
		["a group cannot be switched on"] = { true, "enable_group", false },
		["a group stays off although it answered yes"] = { true, "enable_group", true },
	}) do
		helpers.it("answers false and says so when " .. label, function()
			with_desired({ "g" }, want({ g = case[1] }), function(w, s, Groups)
				if case[1] then helpers.assert_eq(w.registry.disable_group("g"), true) end
				Groups[case[2]] = function() return case[3] end
				helpers.assert_eq(apply(w), false)
				helpers.assert_eq(s.logged("error Canonical hotstring preferences did not commit: false."), 1)
				helpers.assert_eq(s.logged("error Registry mutation 'canonical hotstring preferences' rolled back"), 1)
			end)
		end)
	end

	helpers.it("answers false when a choice cannot be read", function()
		with_desired({ "g" }, want({ g = true }, { g = { one = true } }), function(w, s)
			s.answer.read_exact = function() return false end
			helpers.assert_eq(apply(w), false)
			helpers.assert_nil(s.done.acquire_owned)
		end)
	end)

	helpers.it("answers false when the keys cannot be held", function()
		with_desired({ "g" }, want({ g = true }, { g = { one = true } }), function(w, s)
			s.answer.acquire_owned = function() return false end
			helpers.assert_eq(apply(w), false)
			helpers.assert_eq(s.switched, {})
		end)
	end)

	helpers.it("waits for an earlier change that still holds its keys", function()
		with_desired({ "g" }, want({ g = true }), function(w, s)
			s.answer.release_owned = function() return false end
			helpers.assert_eq(w.registry.set_sections_enabled("g", { "one" }, true), true)
			helpers.assert_eq(apply(w), false)
		end)
	end)
end)
