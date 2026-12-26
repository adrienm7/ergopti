--- tests/unit/hotstrings/engine/template/test_admission.lua

--- ==============================================================================
--- MODULE: Hotstring Template Admission And Draws
--- DESCRIPTION:
--- What the shared engine answers when a template cannot be trusted: a registry
--- that is malformed, an engine or an entry used wrongly, and the draws of the
--- entries with several results, of a category and of a random text.
--- ==============================================================================

local helpers = require("tests.helpers")

local Template = require("hotstrings.engine.template")
local Entry = require("hotstrings.engine.template.entry")
local Registry = require("hotstrings.engine.template.registry")
local Results = require("hotstrings.engine.template.results")
local Draws = require("hotstrings.engine.template.draws")
local Generators = require("hotstrings.engine.template.generators")

local REGISTRY_PATH = require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json")
local engine = Entry.load_engine(REGISTRY_PATH, require("core.fs.engine.file_head").read)

--- A fresh copy of the shipped registry data, free to be damaged.
local function registry_data()
	local handle = assert(io.open(REGISTRY_PATH, "rb"))
	local decoded = require("core.text.engine.json").decode(handle:read("*a"))
	handle:close()
	return decoded
end

--- Asserts that a call raises an error whose message holds a text.
local function raises(fn, fragment)
	local ok, failure = pcall(fn)
	helpers.assert_eq(ok, false, "expected an error mentioning " .. fragment)
	helpers.assert_true(tostring(failure):find(fragment, 1, true) ~= nil,
		"message " .. tostring(failure) .. " lacks " .. fragment)
end

--- Asserts that indexing a damaged registry names the damage.
local function refuses_registry(damage, fragment)
	local data = registry_data()
	damage(data)
	raises(function() Registry.index(data) end, fragment)
end

helpers.describe("template registry checks (hotstring-templates)", function()
	helpers.it("rejects a registry of another version or no registry at all", function()
		raises(function() Registry.index(nil) end, "version 1 expected")
		refuses_registry(function(data) data.version = 2 end, "version 1 expected")
	end)

	helpers.it("names the list that is missing or empty", function()
		refuses_registry(function(data) data.keys = nil end, "list keys is missing")
		refuses_registry(function(data) data.lorem_words = {} end, "list lorem_words is missing")
		refuses_registry(function(data) data.filters = "upper" end, "list filters is missing")
	end)

	helpers.it("names the table that is missing", function()
		refuses_registry(function(data) data.quote_styles = nil end, "table quote_styles is missing")
	end)

	helpers.it("needs a locale for the default language", function()
		refuses_registry(function(data) data.default_language = "zz" end, "the default language has no locale")
	end)

	helpers.it("refuses a variable or a filter declared twice", function()
		refuses_registry(function(data) data.variables[#data.variables + 1] = data.variables[1] end,
			"duplicate variable " .. registry_data().variables[1].id)
		refuses_registry(function(data) data.filters[#data.filters + 1] = data.filters[1] end,
			"duplicate filter " .. registry_data().filters[1].id)
	end)
end)

helpers.describe("template engine contract (hotstring-templates)", function()
	helpers.it("takes only a text as a template", function()
		raises(function() engine.compile(12) end, "template output must be a string")
		raises(function() engine.compile(nil) end, "template output must be a string")
	end)

	helpers.it("does not hand back a parse refusal outside the closed vocabulary", function()
		local data = registry_data()
		data.parse_refusals = { "bad_argument" }
		local damaged = Template.new(data)
		raises(function() damaged.compile("{nope}") end, "template parser returned an unknown reason")
	end)

	helpers.it("does not hand back a render refusal outside the closed vocabulary", function()
		local data = registry_data()
		data.render_refusals = { "bad_url" }
		local damaged = Template.new(data)
		local compiled = damaged.compile("{get:never}")
		raises(function() damaged.render(compiled, { os = "linux", provider = function() end }) end,
			"template renderer returned an unknown reason")
	end)

	helpers.it("answers unavailable for a value nobody fetched", function()
		local provider = Template.values_provider({ ["pi:iban"] = { value = "FR00" } })
		helpers.assert_eq(provider("pi", "iban"), "FR00")
		local value, reason = provider("pi", "bic")
		helpers.assert_nil(value)
		helpers.assert_eq(reason, "unavailable")
	end)
end)

helpers.describe("template entry admission (hotstring-templates)", function()
	helpers.it("needs the driver's operating system", function()
		raises(function() Entry.admit(engine, { output = "x" }, {}) end, "template admission needs the driver's os")
		raises(function() Entry.admit(engine, { output = "x" }) end, "template admission needs the driver's os")
		raises(function() Entry.admit(engine, { output = "x" }, { os = 1 }) end, "template admission needs the driver's os")
	end)

	helpers.it("reads the shared registry once and keeps the engine", function()
		local asked = {}
		local function shared_path(relative)
			asked[#asked + 1] = relative
			return REGISTRY_PATH
		end
		local Fresh = helpers.fresh_module("hotstrings.engine.template.entry")
		local first = Fresh.shared_engine(shared_path, require("core.fs.engine.file_head").read)
		local second = Fresh.shared_engine(shared_path, require("core.fs.engine.file_head").read)
		helpers.assert_true(rawequal(first, second), "one engine")
		helpers.assert_eq(asked, { "hotstrings/data/template_variables.json" })
	end)
end)

helpers.describe("template entries with several results (hotstring-templates)", function()
	helpers.it("tells two rows apart by mode, list and order", function()
		local function row(alternatives, pick) return { alternatives = alternatives, pick = pick } end
		helpers.assert_true(Results.same(row({ "a", "b" }, "random"), row({ "a", "b" }, "random")))
		helpers.assert_true(Results.same(row(nil, nil), row(nil, nil)))
		helpers.assert_eq(Results.same(row({ "a" }, "random"), row({ "a" }, "choose")), false)
		helpers.assert_eq(Results.same(row(nil, nil), row({}, nil)), false)
		helpers.assert_eq(Results.same(row({ "a" }), row({ "a", "b" })), false)
		helpers.assert_eq(Results.same(row({ "a", "b" }), row({ "a" })), false)
		helpers.assert_eq(Results.same(row({ "a", "b" }), row({ "b", "a" })), false)
	end)

	helpers.it("compiles every result and says it is ready", function()
		local compiled = assert(Results.compile(engine, { output = "Hi", alternatives = { "Hey" } }, { os = "linux" }))
		helpers.assert_eq(compiled.ok, true)
		helpers.assert_eq(compiled.pick, "choose")
		helpers.assert_eq(compiled.texts, { "Hi", "Hey" })
		helpers.assert_eq(compiled.secret, false)
	end)

	helpers.it("cannot draw among no result", function()
		raises(function() Results.draw(0, nil, function() return 1 end) end, "a draw needs a result")
	end)

	helpers.it("never draws for an entry the user chooses from", function()
		local compiled = assert(Results.compile(engine, { output = "a", alternatives = { "b" } }, { os = "linux" }))
		raises(function() Results.take(compiled, function() return 1 end) end, "a choice is made by the user")
	end)
end)

helpers.describe("template draws of a category and a random text (hotstring-templates)", function()
	helpers.it("lists a hotstring once when two of its names match", function()
		local entries = { { id = "1", trigger = "a", category = "Greetings", category_label = "greetings" } }
		local rows = Draws.matching(entries, { ["1"] = { section = "GREETINGS" } }, "greetings")
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq(rows[1].trigger, "a")
	end)

	helpers.it("types a plain record as written, keys and braces included", function()
		local rendered = Draws.rendered({ kind = "text", output = "{Enter}" }, { keys = {} })
		helpers.assert_eq(rendered, { ok = true, ops = { { text = "{Enter}" } }, commits = {} })
	end)

	helpers.it("marks the operations of a key record as ready", function()
		local handle = assert(io.open(require("core.fs.engine.paths").shared("shortcuts/data/actions/send_keys.json"), "rb"))
		local vocabulary = require("core.text.engine.json").decode(handle:read("*a"))
		handle:close()
		local rendered = Draws.rendered({ kind = "keys", output = "a{Tab}" }, vocabulary)
		helpers.assert_eq(rendered, { ok = true, ops = { { text = "a" }, { key = "tab" } }, commits = {} })
	end)

	helpers.it("refuses to draw a random text without the system generator", function()
		raises(function() Generators.text(engine.registry, {}, "hex_id", 4, function() end) end,
			"template env.secure_random is required")
	end)

	helpers.it("holds one character of each class of an alphabet, then shuffles", function()
		local registry = { data = { alphabets = { pair = { "ab", "cd" } } } }
		local bounds = {}
		local env = { secure_random = function(low, high)
			bounds[#bounds + 1] = low .. "-" .. high
			return high
		end }
		local text = Generators.text(registry, env, "pair", 3, function() error("refused", 0) end)
		-- "b", then "d" from the second class, then "d" from both; shuffling in place keeps the order.
		helpers.assert_eq(text, "bdd")
		helpers.assert_eq(bounds, { "1-2", "1-2", "1-4", "1-3", "1-2" })
	end)
end)
