--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_source.lua

--- ==============================================================================
--- MODULE: Programmable Source Loading
--- DESCRIPTION:
--- How the personal source is read, rechecked and run: each refusal has its own
--- reason, and only an absent file may receive the example.
--- ==============================================================================

local helpers = require("tests.helpers")
local Source = require("hotstrings.engine.dynamic.user_source")

local function reader(content, status)
	return function() return content, status or "ok" end
end

local VALID = 'return function() return { { id = "a", suffix = "@a", preview = "A", callback = print } } end'

local function load_problem(content)
	local rules, receipt, problem = Source.load(reader(content), "/p", {})
	helpers.assert_nil(rules, content)
	helpers.assert_eq(receipt.content, content)
	return problem
end

helpers.describe("programmable source: reading", function()
	helpers.it("tells an absent file from its bytes and from a failed read", function()
		for _, status in ipairs({ "missing", "absent" }) do
			local receipt = Source.read(reader(nil, status), "/p")
			helpers.assert_eq(receipt.path, "/p")
			helpers.assert_eq(receipt.present, false)
			helpers.assert_eq(receipt.content, "")
		end
		local receipt = Source.read(reader("x"), "/p")
		helpers.assert_eq(receipt.present, true)
		helpers.assert_eq(receipt.content, "x")
		helpers.assert_eq(receipt.path, "/p")
		for _, read in ipairs({ reader("x", "denied"), reader(nil), reader(4), function() error("io") end }) do
			local none, problem = Source.read(read, "/p")
			helpers.assert_nil(none)
			helpers.assert_eq(problem, "source-read")
		end
	end)

	helpers.it("is current only for the same presence and bytes", function()
		local present = { path = "/p", present = true, content = "x" }
		helpers.assert_eq(Source.current(reader("x"), present), true)
		helpers.assert_eq(Source.current(reader("y"), present), false)
		helpers.assert_eq(Source.current(reader(nil, "absent"), present), false)
		helpers.assert_eq(Source.current(reader("x", "denied"), present), false)
		helpers.assert_eq(Source.current(reader(""), { path = "/p", present = false, content = "" }), false)
		helpers.assert_eq(Source.current(reader(nil, "absent"), { path = "/p", present = false, content = "" }), true)
	end)

	helpers.it("writes the example only at an absent path, on an acknowledged write", function()
		local written
		local function publish(answer)
			return function(path, text, expected) written = { path, text, expected.status }; return answer end
		end
		helpers.assert_eq(Source.create_example(reader(nil, "absent"), publish(true), "/p"), true)
		helpers.assert_eq(written[1], "/p")
		helpers.assert_eq(written[2], Source.EXAMPLE_TEXT)
		helpers.assert_eq(written[3], "absent")
		helpers.assert_eq(Source.create_example(reader(nil, "absent"), publish("yes"), "/p"), false)
		written = nil
		helpers.assert_eq(Source.create_example(reader("x"), publish(true), "/p"), false)
		helpers.assert_eq(Source.create_example(reader("x", "denied"), publish(true), "/p"), false)
		helpers.assert_nil(written)
	end)
end)

helpers.describe("programmable source: loading", function()
	helpers.it("runs the factory with the native API and keeps the chunk name", function()
		local content = [[return function(api)
			return { { id = "a", suffix = api.suffix, preview = debug.getinfo(1, "S").source,
				callback = print } } end]]
		local rules, receipt, problem = Source.load(reader(content), "/p", { suffix = "@z" })
		helpers.assert_nil(problem)
		helpers.assert_eq(rules[1].suffix, "@z")
		helpers.assert_eq(rules[1].preview, "@/p")
		helpers.assert_eq(receipt.content, content)
	end)

	helpers.it("publishes no rule for an absent file and nothing for an unread one", function()
		local rules, receipt = Source.load(reader(nil, "absent"), "/p", {})
		helpers.assert_eq(#rules, 0)
		helpers.assert_eq(receipt.present, false)
		local none, no_receipt, problem = Source.load(reader("x", "denied"), "/p", {})
		helpers.assert_nil(none)
		helpers.assert_nil(no_receipt)
		helpers.assert_eq(problem, "source-read")
	end)

	helpers.it("names why a source is refused", function()
		helpers.assert_eq(load_problem("not lua!"), "source-syntax")
		helpers.assert_eq(load_problem('error("x")'), "source-factory")
		helpers.assert_eq(load_problem("return {}"), "source-factory")
		helpers.assert_eq(load_problem('return function() error("x") end'), "source-factory")
		helpers.assert_eq(load_problem("return function() return 1 end"), "invalid-rules")
	end)

	helpers.it("refuses a source that changed while it ran", function()
		local reads = 0
		local function read()
			reads = reads + 1
			return reads == 1 and VALID or VALID .. " ", "ok"
		end
		local rules, receipt, problem = Source.load(read, "/p", {})
		helpers.assert_nil(rules)
		helpers.assert_eq(receipt.content, VALID)
		helpers.assert_eq(problem, "source-changed")
	end)

	helpers.it("ships an example that loads and types the time", function()
		local rules = assert(Source.load(reader(Source.EXAMPLE_TEXT), "/p", {}))
		helpers.assert_eq(#rules, 1)
		helpers.assert_eq(rules[1].suffix, "@clock")
		helpers.assert_eq(rules[1].callback({ cancelled = function() return true end }), false)
		local value = rules[1].callback({ cancelled = function() return false end })
		helpers.assert_true(value:match("^%d%d:%d%d$") ~= nil)
	end)
end)

helpers.describe("programmable source: what a script is", function()
	local Loader = require("hotstrings.engine.dynamic.user_source")
	local RULES = '{ { id = "a", suffix = "@c", preview = "A", callback = print } }'

	local function load(content)
		return Loader.load(function() return content, "ok" end, "/owned/rules.lua", {})
	end

	helpers.it("can find its own file", function()
		local rules = load('local at = debug.getinfo(1, "S").source return function() return '
			.. '{ { id = "a", suffix = "@c", preview = at, callback = print } } end')
		helpers.assert_eq(rules[1].preview, "@/owned/rules.lua")
	end)

	helpers.it("returns a function, not something that can be called like one", function()
		local rules, _, kind = load("return setmetatable({}, { __call = function() return "
			.. RULES .. " end })")
		helpers.assert_nil(rules)
		helpers.assert_eq(kind, "source-factory")
	end)

	helpers.it("is refused when it raises, whatever it raises", function()
		local rules, _, kind = load("error(function() return " .. RULES .. " end)")
		helpers.assert_nil(rules)
		helpers.assert_eq(kind, "source-factory")
	end)
end)
