--- _shared/tests/lua/hotstrings/editor/palette_session_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Palette Session Contract
--- DESCRIPTION:
--- Holds the macOS and Linux hosts of the hotstring palette to one page
--- contract (_shared/hotstrings/engine/catalogue/palette_session.lua): the catalogue on
--- ready, an action admitted only for an offered id and the session's token,
--- one action at a time, a pause bounded in minutes, a new hotstring refused
--- with its notice, the history kept only when well formed, and the « Share »
--- line of _shared/tests/corpus/hotstring_palette/share_vectors.json, which the
--- Windows suite replays too. Registered by both Lua drivers.
--- ==============================================================================

local M = {}

--- Reads and decodes a JSON file.
--- @param path string
--- @return table
local function read_json(path)
	local handle = assert(io.open(path, "rb"))
	local decoded = assert(require("core.text.engine.json").decode(handle:read("*a")))
	handle:close()
	return decoded
end

--- A session over recording ports.
--- @param overrides table|nil Ports to replace.
--- @return table session, table calls
local function session(overrides)
	local Session = require("hotstrings.engine.catalogue.palette_session")
	local calls = {}
	local function record(name, result)
		return function(...)
			calls[#calls + 1] = { name = name, args = { ... } }
			return result
		end
	end
	local ports = {
		entries = function()
			return {
				{ id = "p1", trigger = ",sig", output = "Best regards", category = "personal",
					category_label = "Personal", personal = true },
				{ id = "s1", trigger = "cv★", output = "ça va", category = "magickey", category_label = "Magic key" },
			}
		end,
		categories = function() return { { id = "magickey", label = "Magic key" } } end,
		keys = function() return { modifier = "meta", modifier_label = "⌘" } end,
		clipboard = function() return { concealed = true } end,
		history = function() return { "sig" } end,
		remember = record("remember"),
		insert = record("insert", true),
		copy = record("copy", true),
		edit = record("edit", true),
		share = record("share", true),
		create = record("create", true),
		pause = record("pause", true),
		cancel = record("cancel"),
	}
	for name, port in pairs(overrides or {}) do ports[name] = port end
	return Session.new(ports), calls
end

--- The catalogue on ready, and one action on an offered entry.
local function offered_entries(helpers)
	helpers.describe("hotstring palette session (shared contract): offered entries", function()
		helpers.it("sends the catalogue, the history and the opening filter on ready", function()
			local s = session({ query = "#personal " })
			local state = s:handle("ready")
			helpers.assert_eq(state.session, s.token)
			helpers.assert_eq(#state.entries, 2)
			helpers.assert_eq(state.history, { "sig" })
			helpers.assert_eq(state.query, "#personal ")
			helpers.assert_eq(state.keys.modifier, "meta")
			helpers.assert_true(state.clipboard.concealed == true, "the concealed flag reaches the page")
		end)

		helpers.it("inserts an offered entry once and closes", function()
			local s, calls = session()
			s:handle("ready")
			local reply, close = s:handle({ action = "insert", session = s.token, id = "s1", history = { "cv" } })
			helpers.assert_eq(reply, nil)
			helpers.assert_true(close, "an insertion closes the window")
			helpers.assert_eq(calls[1].name, "remember")
			helpers.assert_eq(calls[1].args[1], { "cv" })
			helpers.assert_eq(calls[2].name, "insert")
			helpers.assert_eq(calls[2].args[1].trigger, "cv★")
			local _, again = s:handle({ action = "insert", session = s.token, id = "s1" })
			helpers.assert_true(not again, "a closed session refuses a second action")
		end)

		helpers.it("refuses an id it did not offer and a stale token", function()
			local s, calls = session()
			s:handle("ready")
			local _, close = s:handle({ action = "insert", session = s.token, id = "forged" })
			helpers.assert_true(not close, "a forged id is refused")
			_, close = s:handle({ action = "edit", session = "hotstring-palette-0", id = "s1" })
			helpers.assert_true(not close, "a stale token is refused")
			helpers.assert_eq(#calls, 0)
		end)

		helpers.it("keeps the window and says so when the host refuses an action", function()
			local s = session({ copy = function() return false end })
			s:handle("ready")
			local reply, close = s:handle({ action = "copy", session = s.token, id = "p1" })
			helpers.assert_true(not close, "a refused copy keeps the window")
			helpers.assert_eq(reply.notice, "hotstring_palette.refused")
		end)

		helpers.it("shares the entry as its TOML line", function()
			local s, calls = session()
			s:handle("ready")
			s:handle({ action = "share", session = s.token, id = "s1" })
			helpers.assert_eq(calls[1].args[1], '"cv★" = { output = "ça va" }')
		end)
	end)
end

--- The pause, the new hotstring and the way out.
local function other_requests(helpers, Session)
	helpers.describe("hotstring palette session (shared contract): pause, creation and history", function()
		helpers.it("pauses for whole minutes within the page's bound only", function()
			local s, calls = session()
			s:handle("ready")
			for _, minutes in ipairs({ 0, 1.5, require("shortcuts.engine.timed_pause").MAX_MINUTES + 1, "15" }) do
				local _, close = s:handle({ action = "pause", session = s.token, minutes = minutes })
				helpers.assert_true(not close, tostring(minutes) .. " is refused")
			end
			helpers.assert_eq(#calls, 0)
			local _, close = s:handle({ action = "pause", session = s.token, minutes = 15 })
			helpers.assert_true(close, "a valid pause closes the window")
			helpers.assert_eq(calls[1].args[1], 15)
		end)

		helpers.it("hands a new hotstring to the editor, trimmed, and closes", function()
			local s, calls = session()
			s:handle("ready")
			local _, refused = s:handle({ action = "create", session = s.token, trigger = " ", output = "x" })
			helpers.assert_true(not refused, "a blank trigger is refused")
			_, refused = s:handle({ action = "create", session = s.token, trigger = "brb", output = "  " })
			helpers.assert_true(not refused, "a blank text is refused")
			helpers.assert_eq(#calls, 0)
			local reply, close = s:handle({ action = "create", session = s.token, trigger = "  brb ", output = "be right back" })
			helpers.assert_eq(reply, nil)
			helpers.assert_true(close, "the editor takes over")
			helpers.assert_eq(calls[1].args, { "brb", "be right back" })
		end)

		helpers.it("names the host's reason when a creation is refused", function()
			local s = session({ create = function() return false, "hotstring_palette.new.refused" end })
			s:handle("ready")
			local reply = s:handle({ action = "create", session = s.token, trigger = "brb", output = "x" })
			helpers.assert_eq(reply.notice, "hotstring_palette.new.refused")
		end)

		helpers.it("cancels before or after the catalogue and keeps a well-formed history only", function()
			local s, calls = session()
			local _, close = s:handle({ action = "cancel", session = "", history = { 1 } })
			helpers.assert_true(close, "a page without its token may close")
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq(calls[1].name, "cancel")
			local long = {}
			for index = 1, Session.HISTORY_LIMIT + 1 do long[index] = "q" .. index end
			helpers.assert_eq(Session.admitted_history(long), nil)
			helpers.assert_eq(Session.admitted_history({ string.rep("x", Session.HISTORY_ENTRY_MAX_BYTES + 1) }), nil)
			helpers.assert_eq(Session.admitted_history({ "a", "b" }), { "a", "b" })
		end)

		helpers.it("refuses a port missing at construction", function()
			local ok = pcall(Session.new, { entries = function() end })
			helpers.assert_true(not ok, "an incomplete host is refused")
		end)
	end)
end

--- The rows a host builds, and the line it shares.
local function catalogue_rows(helpers, Session, vectors_path)
	helpers.describe("hotstring palette session (shared contract): rows and « Share »", function()
		helpers.it("lists each hotstring once, masks a private output and leaves out what types no text", function()
			local Catalogue = require("hotstrings.engine.catalogue.palette_catalogue")
			local asked = 0
			local entries, records = Catalogue.build({
				{ trigger = "brb", output = "be right back", group = "personal", section = "main", personal = true },
				{ trigger = "Brb", output = "Be right back", group = "personal", section = "main", personal = true },
				{ trigger = "BRB", output = "BE RIGHT BACK", group = "personal", section = "main", personal = true },
				{ trigger = "a\194\160b", output = "x", group = "magickey", section = "s" },
				{ trigger = "a b", output = "x", group = "magickey", section = "s" },
				{ trigger = "@iban", output = "FR76 0000", group = "personal_info", is_private = true },
				{ trigger = "run", output = "", group = "magickey", kind = "action" },
				{ trigger = "date", output = "{date}", group = "magickey", kind = "template" },
				{ trigger = "go", output = "{Left}", group = "magickey", kind = "keys" },
			}, function(group) asked = asked + 1; return "label:" .. group end)
			local triggers = {}
			for _, entry in ipairs(entries) do triggers[#triggers + 1] = entry.trigger end
			helpers.assert_eq(triggers, { "brb", "a\194\160b", "@iban", "go" })
			helpers.assert_eq(entries[1].personal, true)
			helpers.assert_eq(entries[3].output, Catalogue.PRIVATE_MASK)
			helpers.assert_eq(records[entries[3].id].output, "FR76 0000", "the record keeps the text to type")
			helpers.assert_eq(entries[2].category_label, "label:magickey")
			helpers.assert_eq(asked, 3, "each category is named once")
			helpers.assert_eq(Catalogue.categories(entries), {
				{ id = "personal", label = "label:personal" },
				{ id = "magickey", label = "label:magickey" },
				{ id = "personal_info", label = "label:personal_info" },
			})
		end)

		helpers.it("replays the shared « Share » vectors", function()
			local decoded = read_json(vectors_path)
			helpers.assert_true(#decoded.vectors > 0, "the corpus holds vectors")
			for _, vector in ipairs(decoded.vectors) do
				helpers.assert_eq(Session.share_line(vector.trigger, vector.output), vector.line, vector.id)
			end
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param vectors_path string Path of share_vectors.json.
function M.register(helpers, vectors_path)
	local Session = require("hotstrings.engine.catalogue.palette_session")
	offered_entries(helpers)
	other_requests(helpers, Session)
	catalogue_rows(helpers, Session, vectors_path)
end

return M
