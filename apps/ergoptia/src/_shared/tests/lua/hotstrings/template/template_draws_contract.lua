--- _shared/tests/lua/hotstrings/template/template_draws_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Draws And Choices Contract
--- DESCRIPTION:
--- What the macOS and Linux hosts share to type a hotstring of a category and to show
--- the results of one trigger: the rows a category names, the draw that never repeats,
--- the operations a hotstring's output becomes, the lines of the list, and the page
--- contract of the list, which settles exactly once.
--- ==============================================================================

local M = {}

local ENTRIES = {
	{ id = "h1", trigger = "bjr", output = "Bonjour", category = "personal", category_label = "Personnel" },
	{ id = "h2", trigger = "slt", output = "Salut", category = "personal", category_label = "Personnel" },
	{ id = "h3", trigger = "cv★", output = "ça va", category = "magickey", category_label = "Étoile" },
}
local RECORDS = {
	h1 = { section = "Greetings" }, h2 = { section = "other" }, h3 = {},
}

--- The triggers of rows, joined.
local function triggers(rows)
	local list = {}
	for index, row in ipairs(rows) do list[index] = row.trigger end
	return table.concat(list, " ")
end

--- The cases of a category draw.
local function draw_cases(helpers, vocabulary)
	local Draws = require("hotstrings.engine.template.draws")

	helpers.it("(template-draws) a category is its id, its name or a section, in any case", function()
		local function named(category) return triggers(Draws.matching(ENTRIES, RECORDS, category)) end
		helpers.assert_eq(named("personal"), "bjr slt")
		helpers.assert_eq(named("PERSONNEL"), "bjr slt")
		helpers.assert_eq(named("étoile"), "cv★")
		helpers.assert_eq(named("greetings"), "bjr", "a section of the user's own file")
		helpers.assert_eq(named("person"), "", "a part of a name is not the name")
	end)

	helpers.it("(template-draws) the same hotstring never comes twice in a row, once it was typed", function()
		local rows, compiled = Draws.matching(ENTRIES, RECORDS, "personal"), {}
		local first, typed = Draws.take(compiled, rows, function(low) return low end)
		helpers.assert_eq(first.trigger, "bjr")
		helpers.assert_eq(Draws.take(compiled, rows, function(low) return low end).trigger, "bjr", "a refused draw may come again")
		typed()
		helpers.assert_eq(Draws.take(compiled, rows, function(low) return low end).trigger, "slt")
		helpers.assert_eq(Draws.take(compiled, { ENTRIES[1] }, function(low) return low end).trigger, "bjr", "the only one is drawn again")
	end)

	helpers.it("(template-draws) an output becomes the operations that type it", function()
		local text = Draws.rendered({ kind = "text", output = "a {b}" }, vocabulary)
		helpers.assert_eq(text, { ok = true, ops = { { text = "a {b}" } }, commits = {} })
		local keys = Draws.rendered({ kind = "keys", output = "()", repl = "(){Left 2}x{Enter}" }, vocabulary)
		helpers.assert_eq(keys.ops, { { text = "()" }, { key = "left" }, { key = "left" }, { text = "x" }, { key = "enter" } })
	end)
end

--- The cases of the choice list.
local function choice_cases(helpers, registry_path)
	local Draws = require("hotstrings.engine.template.draws")
	local Session = require("hotstrings.engine.catalogue.choice_session")
	local Entry = require("hotstrings.engine.template.entry")

	helpers.it("(template-draws) the list shows each result, and its own text when a value is missing", function()
		local engine = Entry.load_engine(registry_path, require("core.fs.engine.file_head").read)
		local admitted = assert(Entry.admit(engine, { template = true, output = "Hi", alternatives = { "{password}", "see {clipboard}" } },
			{ os = "linux", executor = true }))
		local lines = Draws.lines(engine, admitted.template, function()
			return { os = "linux", provider = function() return nil, "empty" end }
		end)
		helpers.assert_eq(lines[1], "Hi")
		helpers.assert_eq(lines[2], "‹password›", "a secret is named, never drawn")
		helpers.assert_eq(lines[3], "see {clipboard}")
	end)

	--- A session that records how it settled.
	local function opened()
		local settled = {}
		local session = Session.new({ lines = { "a", "b" }, keys = function() return { modifier = "ctrl" } end,
			chosen = function(index) settled[#settled + 1] = index end,
			cancelled = function() settled[#settled + 1] = "cancelled" end })
		return session, settled
	end

	helpers.it("(template-draws) the list offers its rows in order and answers once", function()
		local session, settled = opened()
		local state = session:handle("ready")
		helpers.assert_eq(state.mode, "choose")
		helpers.assert_eq(state.entries, { { id = "r1", output = "a" }, { id = "r2", output = "b" } })
		for _, foreign in ipairs({ { action = "insert", session = "other", id = "r1" }, { action = "insert", session = state.session, id = "r3" },
			{ action = "insert", session = state.session, id = "h1" }, { action = "copy", session = state.session, id = "r1" } }) do
			helpers.assert_eq(select(2, session:handle(foreign)), false, "an answer it did not offer is ignored")
		end
		helpers.assert_eq(select(2, session:handle({ action = "insert", session = state.session, id = "r2" })), true)
		session:handle({ action = "cancel", session = state.session })
		session:close()
		helpers.assert_eq(settled, { 2 })
	end)

	helpers.it("(template-draws) a cancellation and a window closed by the system settle once", function()
		local session, settled = opened()
		helpers.assert_eq(select(2, session:handle({ action = "cancel", session = "" })), true, "before its rows arrived")
		session:close()
		helpers.assert_eq(settled, { "cancelled" })
		local closed, also = opened()
		closed:close()
		closed:close()
		helpers.assert_eq(also, { "cancelled" })
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
--- @param registry_path string Absolute path of template_variables.json.
--- @param vocabulary_path string Absolute path of send_keys.json.
function M.register(helpers, registry_path, vocabulary_path)
	local handle = assert(io.open(vocabulary_path, "rb"))
	local vocabulary = require("core.text.engine.json").decode(handle:read("*a"))
	handle:close()
	helpers.describe("hotstring draws and choices (template-draws)", function()
		draw_cases(helpers, vocabulary)
		choice_cases(helpers, registry_path)
	end)
end

return M
