--- _shared/tests/lua/onboarding/answers_fixture.lua

--- ==============================================================================
--- MODULE: Onboarding Answers Fixture
--- DESCRIPTION:
--- Handwritten catalogues and a recording manifest reader.
--- ==============================================================================

--- Builds the helpers of one driver suite.
--- @param helpers table Driver test API.
--- @return table fixture
return function(helpers)
	local Answers = require("onboarding.engine.answers")
	local Json = require("core.text.engine.json")

	local function catalogue(pages)
		return Json.encode({ schema_version = 1, platforms = { linux = { pages = pages } } })
	end

	local function load_pages(pages)
		return Answers.load(catalogue(pages), "linux")
	end

	local function raises(fn, fragment)
		local err = tostring(helpers.assert_throws(fn, fragment))
		helpers.assert_eq(err:sub(-#fragment), fragment, "the refusal ends with its reason")
		return err
	end

	local function full_pages()
		return {
			{
				id = "first",
				master = { path = "a.enabled", default = true },
				sub_switch = { path = "a.sub", default = true },
				magic_key = { path = "a.trigger", default = "*", max_characters = 2, validation = "one_character" },
				state = { path = "keys.enabled", default = false },
				groups = {
					{ path = "g.choice", value = "on", default = "off", items = {
						{ path = "g.item", value = 3, default = 0 },
						{ path = "g.list", member = "x", members = { "x", "y" }, default = {} },
						{ path = "keys.k1", tap_hold_key = "k1", customised_value = "mine", value = true, default = false },
					}, groups = {
						{ items = { { path = "g.deep", value = { n = { 1, 2 } }, default = { n = {} } } } },
					} },
				},
				controls = {
					{ available = true, choices = {
						{ writes = { { path = "c.one", value = "l", default = "d1" }, { path = "c.two", value = 1, default = 9 } } },
						{ writes = { { path = "c.one", value = "r", default = "d2" } } },
					} },
					{ available = false, choices = {
						{ writes = { { path = "c.hidden", value = 1, default = 0 } } },
						{ writes = { { path = "c.hidden", value = 2, default = 0 } } },
					} },
				},
			},
		}
	end

	local function manifest()
		local log = {}
		local reader = { log = log }
		function reader.sparse_operation(...)
			log[#log + 1] = { count = select("#", ...), ... }
			local path, value = ...
			return { section = "s", key = path, value = value }
		end
		return reader
	end

	return { Answers = Answers, catalogue = catalogue, load_pages = load_pages,
		raises = raises, full_pages = full_pages, manifest = manifest }
end
