--- tests/unit/hotstrings/engine/common/palette/test_palette_rows_and_choices.lua

--- The rows the palette lists from the live mappings, what its host ports do,
--- and the list offering the results of one trigger.
local helpers = require("tests.helpers")
local Catalogue = require("hotstrings.engine.catalogue.palette_catalogue")
local Ports = require("hotstrings.engine.catalogue.palette_ports")
local Choice = require("hotstrings.engine.catalogue.choice_session")

local function label(group) return "L " .. tostring(group) end

helpers.describe("common palette catalogue: the rows", function()
	helpers.it("lists each hotstring once by its first spelling and masks private text", function()
		local mappings = {
			{ trigger = "A b", output = "first", group = "g", section = "s", personal = true },
			{ trigger = "a\194\160B", output = "variant", group = "g", section = "s" },
			{ trigger = "a\226\128\175b", output = "variant", group = "g", section = "s" },
			{ trigger = "a b", output = "other section", group = "g", section = "t" },
			{ trigger = "iban", output = "secret", group = "p", is_private = true, kind = "keys" },
			{ trigger = "x", output = "y", group = "g", kind = "action" },
			{ trigger = "x", output = "y", group = "g", kind = "template" },
			{ trigger = "", output = "y", group = "g" }, { trigger = 1, output = "y" }, { trigger = "z" },
		}
		local entries, records = Catalogue.build(mappings, label)
		helpers.assert_eq(entries, {
			{ id = "h1", trigger = "A b", output = "first", category = "g", category_label = "L g", personal = true },
			{ id = "h2", trigger = "a b", output = "other section", category = "g", category_label = "L g" },
			{ id = "h3", trigger = "iban", output = "••••••", category = "p", category_label = "L p" },
		})
		helpers.assert_eq({ records.h1, records.h3 }, { mappings[1], mappings[5] })
		helpers.assert_eq(Catalogue.categories(entries), { { id = "g", label = "L g" }, { id = "p", label = "L p" } })
		helpers.assert_throws(function() Catalogue.build(nil, label) end)
		helpers.assert_throws(function() Catalogue.build({}, nil) end)
	end)
end)

--- A host that records what the ports ask of it.
local function host()
	local calls = {}
	local function note(...) calls[#calls + 1] = { ... } end
	return {
		clipboard = { read_for_display = function() return "text" end,
			write = function(value) note("write", value); return value ~= "no" end },
		recall = { history = { "h" } },
		mappings = function() return { { trigger = "t", output = "o", group = "g" } } end,
		category_label = label, keys = function() return "keys" end,
		insert = function(record) note("insert", record); return "scheduled" end,
		after_close = function(fn) note("after_close"); fn() end,
		open_editor = function(intent) note("open", intent); return "opened" end,
		pause = function() end,
	}, calls
end

helpers.describe("common palette ports", function()
	helpers.it("acts on the listed records through the host", function()
		local value, calls = host()
		local ports = Ports.new(value, { query = "q" })
		local entry = ports.entries()[1]
		helpers.assert_eq({ ports.query, entry.output, ports.categories()[1].id, ports.keys() },
			{ "q", "o", "g", "keys" })
		helpers.assert_eq(ports.insert(entry), "scheduled")
		helpers.assert_eq(ports.copy(entry), true)
		helpers.assert_eq(ports.share("no"), false)
		helpers.assert_eq(ports.edit(entry), "opened")
		ports.create("n", "m")
		helpers.assert_eq(calls[2], { "write", "o" })
		helpers.assert_eq(calls[4], { "open", { kind = "edit", trigger = "t" } })
		helpers.assert_eq(calls[5], { "open", { kind = "create", trigger = "n", output = "m" } })
		helpers.assert_eq(ports.history(), { "h" })
		ports.remember({ "i" })
		helpers.assert_eq(value.recall.history, { "i" })
		helpers.assert_eq(ports.clipboard(), { text = "text" })
		helpers.assert_eq(ports.pause, value.pause)
		helpers.assert_nil(ports.cancel())
	end)

	helpers.it("lists a given catalogue and types its choice after closing", function()
		local value, calls = host()
		local chosen
		local ports = Ports.new(value, { catalogue = { entries = { { id = "z" } }, records = { z = "record" } },
			chosen = function(record) chosen = record end })
		helpers.assert_eq(ports.entries(), { { id = "z" } })
		helpers.assert_eq(ports.insert({ id = "z" }), true)
		helpers.assert_eq({ chosen, calls }, { "record", { { "after_close" } } })
		value.clipboard.read_for_display = function() return nil, "concealed" end
		helpers.assert_eq(ports.clipboard(), { concealed = true })
	end)

	helpers.it("names a port the host lacks", function()
		for _, name in ipairs({ "mappings", "category_label", "keys", "insert", "after_close", "open_editor", "pause" }) do
			local value = host()
			value[name] = nil
			helpers.assert_contains(helpers.assert_throws(function() Ports.new(value, {}) end), name)
		end
	end)
end)

helpers.describe("common choice list session", function()
	local function open()
		local calls = {}
		local session = Choice.new({ lines = { "one", "two" }, keys = function() return "k" end,
			chosen = function(index) calls[#calls + 1] = index end,
			cancelled = function() calls[#calls + 1] = "cancelled" end })
		return session, calls
	end

	helpers.it("offers the lines under its own token", function()
		local session = open()
		local state, close = session:handle("ready")
		helpers.assert_eq(state, { session = session.token, mode = "choose", keys = "k",
			entries = { { id = "r1", output = "one" }, { id = "r2", output = "two" } } })
		helpers.assert_eq(close, false)
		helpers.assert_true(session.token ~= open().token)
	end)

	helpers.it("settles once with the row chosen", function()
		local session, calls = open()
		for _, payload in ipairs({ 3, { action = "insert", id = "r2", session = "x" },
			{ action = "insert", id = "r3", session = session.token }, { action = "insert", id = "2", session = session.token },
			{ action = "insert", id = 2, session = session.token }, { action = "insert", session = session.token },
			{ action = "other", id = "r2", session = session.token }, { action = "insert", id = "r2", session = "" } }) do
			helpers.assert_eq({ session:handle(payload) }, { nil, false })
		end
		helpers.assert_eq({ session:handle({ action = "insert", id = "r2", session = session.token }) }, { nil, true })
		session:close()
		helpers.assert_eq({ session:handle("ready") }, { nil, false })
		helpers.assert_eq(calls, { 2 })
	end)

	helpers.it("cancels once, with the token or before it arrived", function()
		for _, empty in ipairs({ true, false }) do
			local session, calls = open()
			helpers.assert_eq({ session:handle({ action = "cancel", session = empty and "" or session.token }) },
				{ nil, true })
			session:close()
			helpers.assert_eq(calls, { "cancelled" })
		end
	end)

	helpers.it("requires its lines and ports", function()
		local function f() end
		for _, opts in ipairs({ false, { keys = f }, { lines = {}, keys = f, chosen = f, cancelled = f } }) do
			helpers.assert_contains(helpers.assert_throws(function() Choice.new(opts or nil) end), "lines")
		end
		for _, name in ipairs({ "keys", "chosen", "cancelled" }) do
			local opts = { lines = { "a" }, keys = f, chosen = f, cancelled = f }
			opts[name] = nil
			helpers.assert_contains(helpers.assert_throws(function() Choice.new(opts) end), name)
		end
	end)
end)
