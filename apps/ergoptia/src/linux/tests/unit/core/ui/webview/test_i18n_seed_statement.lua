--- tests/unit/core/ui/webview/test_i18n_seed_statement.lua

--- ==============================================================================
--- MODULE: Webview Locale Seed Statement (Linux)
--- DESCRIPTION:
--- The exact seed statement, its refusals, and when it is encoded again: a
--- statement is reused only for exactly the same strings.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

--- Runs a case on a fresh seed module, counting the catalogue encodings.
local function with_seed(fn)
	local name = "core.ui.engine.webview.i18n_seed"
	local saved, encode = package.loaded[name], Json.encode
	local state = { encodings = 0 }
	package.loaded[name] = nil
	Json.encode = function(value, ...)
		if type(value) == "table" then state.encodings = state.encodings + 1 end
		return encode(value, ...)
	end
	local ok, err = pcall(function() fn(require(name), state) end)
	Json.encode, package.loaded[name] = encode, saved
	if not ok then error(err, 0) end
end

helpers.describe("webview locale seed", function()
	helpers.it("refuses what is not a non-empty string table", function()
		with_seed(function(Seed)
			for _, value in ipairs({ "text", 3, false }) do
				local statement, err = Seed.statement(value)
				helpers.assert_nil(statement)
				helpers.assert_eq(err, "catalogue is not a table")
			end
			local statement, err = Seed.statement(nil)
			helpers.assert_nil(statement)
			helpers.assert_eq(err, "catalogue is not a table")
			statement, err = Seed.statement({})
			helpers.assert_nil(statement)
			helpers.assert_eq(err, "catalogue is empty")
		end)
	end)

	helpers.it("refuses a catalogue that cannot be encoded as an object", function()
		with_seed(function(Seed)
			local statement, err = Seed.statement({ "one", "two" })
			helpers.assert_nil(statement)
			helpers.assert_eq(err, 'catalogue could not be encoded as a JSON object (["one","two"])')
			statement, err = Seed.statement({ key = function() end })
			helpers.assert_nil(statement)
			helpers.assert_true(err:find("^catalogue could not be encoded as a JSON object %(.+%)$") ~= nil, err)
		end)
	end)

	helpers.it("refuses an encoder that answers something else than text", function()
		with_seed(function(Seed)
			local counting = Json.encode
			Json.encode = function() return nil end
			local statement, err = Seed.statement({ a = "b" })
			Json.encode = counting
			helpers.assert_nil(statement)
			helpers.assert_eq(err, "catalogue could not be encoded as a JSON object (nil)")
		end)
	end)

	helpers.it("refuses a failed encoding even when the failure reads like JSON", function()
		with_seed(function(Seed)
			local counting = Json.encode
			Json.encode = function() error("{broken", 0) end
			local statement, err = Seed.statement({ a = "b" })
			Json.encode = counting
			helpers.assert_nil(statement)
			helpers.assert_eq(err, "catalogue could not be encoded as a JSON object ({broken)")
		end)
	end)

	helpers.it("escapes every opening angle bracket and answers no error", function()
		with_seed(function(Seed)
			local statement, err = Seed.statement({ k = "<a><!--" })
			helpers.assert_eq(statement, 'window._i18n_strings={"k":"\\u003ca>\\u003c!--"};')
			helpers.assert_nil(err)
		end)
	end)

	helpers.it("reuses the statement only for exactly the same strings", function()
		with_seed(function(Seed, state)
			local first = Seed.statement({ a = "1", b = "2" })
			helpers.assert_eq(state.encodings, 1)
			local again, err = Seed.statement({ b = "2", a = "1" })
			helpers.assert_eq(again, first)
			helpers.assert_nil(err)
			helpers.assert_eq(state.encodings, 1)
			helpers.assert_eq(Seed.statement({ a = "1" }), 'window._i18n_strings={"a":"1"};', "a key removed")
			helpers.assert_eq(state.encodings, 2)
			helpers.assert_eq(Seed.statement({ a = "1", b = "2" }), first, "a key added")
			helpers.assert_eq(state.encodings, 3)
			helpers.assert_eq(Seed.statement({ a = "1", b = "3" }), 'window._i18n_strings={"a":"1","b":"3"};')
			helpers.assert_eq(state.encodings, 4)
		end)
	end)
end)
