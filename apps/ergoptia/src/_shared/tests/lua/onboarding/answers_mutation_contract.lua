--- _shared/tests/lua/onboarding/answers_mutation_contract.lua

--- ==============================================================================
--- MODULE: Onboarding Catalogue Index Contract
--- DESCRIPTION:
--- The catalogue index over handwritten catalogues, so every refusal and its
--- boundary is observed on its own.
--- ==============================================================================

local function register_index_cases(helpers, t)
	local Answers = t.Answers
	local load_pages = t.load_pages
	local full_pages = t.full_pages
		helpers.it("indexes every writable path with exactly what it accepts", function()
			helpers.assert_eq(Answers.SCHEMA_VERSION, 1)
			helpers.assert_eq(Answers.CATALOGUE_PATH, "ui/_generated/onboarding_catalogue.json")
			local pages = full_pages()
			local index = load_pages(pages)
			helpers.assert_eq(index.driver, "linux")
			helpers.assert_eq(index.pages, pages)
			helpers.assert_eq(index.tap_hold_state, { path = "keys.enabled", default = false })
			helpers.assert_eq(index.entries, {
				["a.enabled"] = { kind = "switch", default = false },
				["a.sub"] = { kind = "switch", default = true },
				["a.trigger"] = { kind = "character", default = "*", max_characters = 2, validation = "one_character" },
				["g.choice"] = { kind = "choice", value = "on", default = "off" },
				["g.item"] = { kind = "choice", value = 3, default = 0 },
				["g.list"] = { kind = "members", allowed = { "x", "y" }, default = {} },
				["keys.k1"] = { kind = "tap_hold_key", key = "k1", value = true, default = false, customised = "mine" },
				["g.deep"] = { kind = "choice", value = { n = { 1, 2 } }, default = { n = {} } },
				["c.one"] = { kind = "control", default = "d1", values = { "l", "r" } },
				["c.two"] = { kind = "control", default = 9, values = { 1 } },
			})
		end)

		helpers.it("keeps no tap-hold state without a page state or a tap-hold key", function()
			local pages = full_pages()
			pages[1].state = nil
			helpers.assert_nil(load_pages(pages).tap_hold_state)
			pages = full_pages()
			table.remove(pages[1].groups[1].items, 3)
			helpers.assert_nil(load_pages(pages).tap_hold_state)
		end)
end

local function register_refused_row_cases(helpers, t)
	local Answers = t.Answers
	local load_pages = t.load_pages
	local raises = t.raises
		helpers.it("refuses text that is no catalogue of this format and driver", function()
			raises(function() Answers.load(nil, "linux") end, "the onboarding catalogue must be text")
			raises(function() Answers.load("42", "linux") end, "the onboarding catalogue is not valid JSON")
			raises(function() Answers.load('{"schema_version":2,"platforms":{"linux":{"pages":[]}}}', "linux") end,
				"the onboarding catalogue has an unsupported format")
			for _, body in ipairs({ '"platforms":1', '"platforms":{}', '"platforms":{"linux":3}',
				'"platforms":{"linux":{}}', '"platforms":{"linux":{"pages":2}}' }) do
				raises(function() Answers.load('{"schema_version":1,' .. body .. "}", "linux") end,
					"the onboarding catalogue has no pages for linux")
			end
			helpers.assert_eq(load_pages({}).entries, {})
		end)

		helpers.it("refuses an unnamed row and a path written twice", function()
			for _, path in ipairs({ "", 7 }) do
				raises(function() load_pages({ { groups = { { path = path, value = 1, default = 0 } } } }) end,
					"the onboarding catalogue has an unnamed row")
			end
			raises(function()
				load_pages({ { master = { path = "d" }, groups = { { items = { { path = "d" } } } } } })
			end, "the onboarding catalogue writes d twice")
			raises(function()
				load_pages({ { master = { path = "d" }, controls = { { available = true, choices = {
					{ writes = { { path = "d", value = 1 } } }, { writes = { { path = "d", value = 2 } } },
				} } } } })
			end, "the onboarding catalogue writes d twice")
		end)

		helpers.it("refuses a tap-hold key without an id or a customised value", function()
			for _, case in ipairs({ { "", "c" }, { 1, "c" }, { "k", "" }, { "k", 2 }, { "k", false } }) do
				raises(function()
					load_pages({ { groups = { { items = { {
						path = "p", tap_hold_key = case[1], customised_value = case[2] or nil } } } } } })
				end, "the onboarding catalogue names a tap-hold key without an id or a customised value")
			end
		end)

		helpers.it("refuses a list member without the members allowed", function()
			for _, members in ipairs({ false, "x", {} }) do
				raises(function()
					load_pages({ { groups = { { items = { { path = "p", member = "x", members = members or nil } } } } } })
				end, "the onboarding catalogue names a list member without the members allowed")
			end
		end)

		helpers.it("accepts a list member setting that allows a single member", function()
			local index = load_pages({ { groups = { { items = { { path = "p", member = "x", members = { "x" } } } } } } })
			helpers.assert_eq(index.entries.p.allowed, { "x" })
		end)
end

local function register_refused_field_cases(helpers, t)
	local load_pages = t.load_pages
	local raises = t.raises
		helpers.it("requires a whole positive length limit and a known trigger validation", function()
			local function trigger(limit, validation)
				return load_pages({ { magic_key = { path = "t", default = "*", max_characters = limit,
					validation = validation } } })
			end
			for _, limit in ipairs({ "1", 0, 0.5, 1.5, -1 }) do
				raises(function() trigger(limit) end, "the onboarding catalogue gives the trigger character no length limit")
			end
			raises(function() trigger(nil) end, "the onboarding catalogue gives the trigger character no length limit")
			raises(function() trigger(1, "two_characters") end, "the onboarding catalogue declares an unsupported trigger validation")
			helpers.assert_eq(trigger(1).entries.t,
				{ kind = "character", default = "*", max_characters = 1 })
		end)

		helpers.it("refuses a malformed control, its choices and its writes", function()
			local good = { writes = { { path = "c", value = 1, default = 0 } } }
			local function control(value) return function() load_pages({ { controls = { value } } }) end end
			for _, value in ipairs({ "x", { available = true }, { choices = "ab" }, { choices = { good } },
				{ available = false, choices = {} } }) do
				raises(control(value), "the onboarding catalogue has a malformed control")
			end
			for _, choice in ipairs({ "x", {}, { writes = "w" }, { writes = {} } }) do
				raises(control({ available = true, choices = { good, choice } }), "the onboarding catalogue has a control choice without writes")
			end
			for _, write in ipairs({ "x", {}, { path = 3 }, { path = "" } }) do
				raises(control({ available = true, choices = { good, { writes = { write } } } }),
					"the onboarding catalogue has an unnamed control write")
			end
			helpers.assert_eq(load_pages({ { controls = { { available = "yes", choices = { good, good } } } } }).entries, {})
		end)
end

return function(helpers)
	local t = require("tests.lua.onboarding.answers_fixture")(helpers)
	helpers.describe("onboarding catalogue index", function()
		register_index_cases(helpers, t)
		register_refused_row_cases(helpers, t)
		register_refused_field_cases(helpers, t)
	end)
end
