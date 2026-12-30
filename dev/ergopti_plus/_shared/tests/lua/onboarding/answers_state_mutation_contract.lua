--- _shared/tests/lua/onboarding/answers_state_mutation_contract.lua

--- ==============================================================================
--- MODULE: Onboarding Commit And Values Contract
--- DESCRIPTION:
--- The commit and the values in force, so every refusal is observed on its own.
--- ==============================================================================

--- Commit options that record the calls of both owners.
local function commit_options(t, index, log, overrides)
		local opts = {
			index = index, manifest = t.manifest(), path = "/config.toml",
			operations = { { path = "a.enabled", value = true } },
			prepare = function(...) log[#log + 1] = { "prepare", select("#", ...), ... }; return true end,
			write = function(...) log[#log + 1] = { "write", select("#", ...), ... }; return true end,
		}
		for name, value in pairs(overrides or {}) do opts[name] = value end
		return opts
end

local function register_commit_cases(helpers, t)
	local Answers, raises, manifest = t.Answers, t.raises, t.manifest
	local index = t.load_pages(t.full_pages())

	local function options(log, overrides) return commit_options(t, index, log, overrides) end

		helpers.it("prepares then writes the rows once, and answers true alone", function()
			local log = {}
			helpers.assert_eq({ Answers.commit(options(log)) }, { true })
			helpers.assert_eq(log, {
				{ "prepare", 1, "/config.toml" },
				{ "write", 2, "/config.toml", { { section = "s", key = "a.enabled", value = true } } },
			})
		end)

		helpers.it("requires a destination and both owners", function()
			local message = "onboarding commit requires a destination and its prepare and write owners"
			raises(function() Answers.commit(nil) end, message)
			for _, broken in ipairs({ { path = 3 }, { path = "" }, { prepare = "p" }, { write = "w" } }) do
				local log = {}
				raises(function() Answers.commit(options(log, broken)) end, message)
				helpers.assert_eq(log, {})
			end
		end)

		helpers.it("touches nothing when the answers are refused", function()
			local log = {}
			helpers.assert_eq({ Answers.commit(options(log, { operations = false })) },
				{ false, "the answers carry no operations" })
			helpers.assert_eq(log, {})
		end)

		helpers.it("writes only after a literal preparation", function()
			for _, case in ipairs({
				{ function() return false, "newer" end, "newer" },
				{ function() return "yes" end, "yes" },
				{ function() return false end, "false" },
				{ function() error("boom", 0) end, "boom" },
			}) do
				local log = {}
				helpers.assert_eq({ Answers.commit(options(log, { prepare = case[1] })) },
					{ false, "the destination cannot be written: " .. case[2] })
				helpers.assert_eq(log, {})
			end
		end)

		helpers.it("reports a write that raised, refused or was not confirmed", function()
			for _, case in ipairs({
				{ function() error("disk gone", 0) end, "disk gone" },
				{ function() return false, "disk full" end, "disk full" },
				{ function() return false end, "the write was not confirmed" },
				{ function() return "yes" end, "the write was not confirmed" },
				{ function() end, "the write was not confirmed" },
			}) do
				helpers.assert_eq({ Answers.commit(options({}, { write = case[1] })) }, { false, case[2] })
			end
		end)
end

local function register_current_value_cases(helpers, t)
	local Answers = t.Answers
	local load_pages = t.load_pages
	local raises = t.raises
	local full_pages = t.full_pages
	local index = t.load_pages(t.full_pages())
		helpers.it("reads each configured path and marks exactly what it read", function()
			local marks = {}
			local values = Answers.current_values(index, {
				a = { enabled = false, trigger = "é" },
				g = { list = { "y" }, deep = "kept", choice = "on" },
				keys = { k1 = true },
				c = 5,
			}, function(...) marks[#marks + 1] = table.concat({ ... }, "/") end)
			helpers.assert_eq(values, { ["a.enabled"] = false, ["a.trigger"] = "é", ["g.list"] = { "y" },
				["g.deep"] = "kept", ["g.choice"] = "on" })
			table.sort(marks)
			helpers.assert_eq(marks, { "a/enabled", "a/trigger", "g/choice", "g/deep", "g/list" })
			helpers.assert_eq(Answers.current_values(index, {}), {})
		end)

		helpers.it("shows an empty or malformed list as neutral", function()
			for _, list in ipairs({ {}, "x", { "z" }, { "x", "x" } }) do
				local marked = 0
				helpers.assert_eq(Answers.current_values(index, { g = { list = list } },
					function() marked = marked + 1 end), {})
				helpers.assert_eq(marked, 0)
			end
		end)

		helpers.it("refuses a missing index, configuration or marker", function()
			raises(function() Answers.current_values(nil, {}) end, "no catalogue index")
			raises(function() Answers.current_values({}, {}) end, "no catalogue index")
			raises(function() Answers.current_values(index, nil) end, "the configuration must be decoded")
			raises(function() Answers.current_values(index, {}, "mark") end, "the read marker must be a function")
		end)

		helpers.it("shows the tap-hold keys and a switch that differs from its default", function()
			helpers.assert_eq(Answers.tap_hold_values(index, { keys = { k1 = "recommended" } }), { ["keys.k1"] = true })
			helpers.assert_eq(Answers.tap_hold_values(index, { keys = { k1 = "customised" } }), { ["keys.k1"] = "mine" })
			helpers.assert_eq(Answers.tap_hold_values(index, { keys = {}, enabled = true }), { ["keys.enabled"] = true })
			helpers.assert_eq(Answers.tap_hold_values(index, { keys = {}, enabled = false }), {})
			helpers.assert_eq(Answers.tap_hold_values(index, { keys = {}, enabled = "true" }), {})
			local pages = full_pages()
			pages[1].state.default = true
			local on = load_pages(pages)
			helpers.assert_eq(Answers.tap_hold_values(on, { keys = {}, enabled = false }), { ["keys.enabled"] = false })
			helpers.assert_eq(Answers.tap_hold_values(on, { keys = {}, enabled = true }), {})
			pages[1].state = nil
			helpers.assert_eq(Answers.tap_hold_values(load_pages(pages), { keys = {}, enabled = true }), {})
		end)
end

local function register_report_and_loader_cases(helpers, t)
	local Answers = t.Answers
	local catalogue = t.catalogue
	local raises = t.raises
	local full_pages = t.full_pages
	local index = t.load_pages(t.full_pages())
		helpers.it("refuses a missing index or report and an unknown key state", function()
			raises(function() Answers.tap_hold_values(nil, { keys = {} }) end, "no catalogue index")
			raises(function() Answers.tap_hold_values({}, { keys = {} }) end, "no catalogue index")
			raises(function() Answers.tap_hold_values(index, nil) end, "the tap-hold report has no keys")
			raises(function() Answers.tap_hold_values(index, {}) end, "the tap-hold report has no keys")
			raises(function() Answers.tap_hold_values(index, { keys = { k1 = "half" } }) end,
				"unknown tap-hold key state half")
		end)

		helpers.it("loads the catalogue once from the generated file, for its driver", function()
			local reads = {}
			local loader = Answers.catalogue_loader(function(...)
				reads[#reads + 1] = { select("#", ...), ... }
				return catalogue(full_pages())
			end, "linux")
			local first = loader()
			helpers.assert_eq(first.driver, "linux")
			helpers.assert_true(rawequal(loader(), first))
			helpers.assert_eq(reads, { { 1, "ui/_generated/onboarding_catalogue.json" } })
		end)

		helpers.it("raises on an unreadable catalogue, with the detail, and reads again later", function()
			local answers = { {}, { nil, "gone" }, { catalogue({}) } }
			local call = 0
			local loader = Answers.catalogue_loader(function()
				call = call + 1
				return answers[call][1], answers[call][2]
			end, "linux")
			local err = raises(function() loader() end, "the onboarding catalogue is unreadable")
			helpers.assert_true(err:match("unreadable$") ~= nil, err)
			raises(function() loader() end, "the onboarding catalogue is unreadable: gone")
			helpers.assert_eq(loader().entries, {})
		end)
end

--- The Tap-Holds switch belongs to the page that declares it.
local function register_state_page_cases(helpers, t)
	helpers.it("keeps the tap-hold switch when a later page with keys declares none", function()
		local pages = t.full_pages()
		pages[2] = { id = "second", groups = { { items = {
			{ path = "keys.k2", tap_hold_key = "k2", customised_value = "mine", value = true, default = false },
		} } } }
		helpers.assert_eq(t.load_pages(pages).tap_hold_state, { path = "keys.enabled", default = false })
	end)
end

return function(helpers)
	local t = require("tests.lua.onboarding.answers_fixture")(helpers)
	helpers.describe("onboarding commit", function()
		register_commit_cases(helpers, t)
	end)

	helpers.describe("onboarding values in force", function()
		register_current_value_cases(helpers, t)
		register_report_and_loader_cases(helpers, t)
		register_state_page_cases(helpers, t)
	end)
end
