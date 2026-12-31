--- common/tests/lua/clipboard_history_edges_contract.lua

--- ==============================================================================
--- MODULE: Clipboard History Edges Contract
--- DESCRIPTION:
--- What the patterns of clipboard.json may hold beyond today's rules, and what
--- the window says when there is no history to show or when a paste fails.
--- ==============================================================================

local M = {}

local HistoryWindow = require("clipboard.engine.history_window")
local Pattern = require("clipboard.engine.pattern")

local SECRET = "a sentence nobody else may read"

local function register_patterns(helpers)
	helpers.describe("clipboard history: what a pattern may hold", function()
		for _, case in ipairs({
			{ "a\\sb", "a\tb", "a\194\160b" },
			{ "\\u0041\\u00e9\\u20AC", "Aé€", "Ae€" },
			{ "\\.\\n", ".\n", "a\n" },
			{ "(?i)[b-d]+", "bCD", "bCe" },
			{ "[b-d]+", "bcd", "bCd" },
			{ "[b-d]", "c", "é" },
			{ "(?=ab)..", "ab", "cb" },
			{ "(?!ab)..", "cb", "ab" },
			{ ".(?<=a)b", "ab", "cb" },
			{ ".(?<!a)b", "cb", "ab" },
			{ ".", "é", "\n" },
		}) do
			helpers.it(("takes %q as the phones do"):format(case[1]), function()
				local whole = Pattern.compile(case[1])
				helpers.assert_eq({ whole(case[2]), whole(case[3]) }, { true, false })
			end)
		end

		helpers.it("refuses a code point that is no number", function()
			local ok, why = pcall(Pattern.compile, "\\u00zz")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(why, "\\u00zz")
		end)
	end)
end

--- The window's ports over one copy; the log lines and the timers are kept.
local function window_world()
	local w = { said = {}, timers = {}, away = false }
	local logger = {}
	for _, level in ipairs({ "start", "success", "warn", "error" }) do
		logger[level] = function(_, text) w.said[#w.said + 1] = level .. " " .. text end
	end
	local clip = { id = 1, at = 1, text = SECRET }
	w.service = { history = { clips = { clip }, find = function(_, id) return id == clip.id and clip or nil end }, undo = {},
		usage = function() return { count = 1 } end, unlock = function() end, tidy = function() end, settle = function() end }
	w.ports = {
		window = { open = function(_, create) w.owner = create() return true end, send = function() end },
		owner = { service = function() return w.service, { partsUpTo = 100 }, true end, is_away = function() return w.away end,
			observe = function() end },
		logger = logger, later = function(_, fn) w.timers[#w.timers + 1] = fn return w.armed ~= false end,
		destination = function() return "editor" end, insert = function() return true end, copy = function() return true end,
		keys = function() return {} end, base64 = function(bytes) return bytes end, close = function() end,
	}
	--- Opens the window and pastes the copy.
	function w.paste()
		HistoryWindow.opener(w.ports)()
		local state = w.owner.session:handle("ready")
		w.said = {}
		w.owner.session:handle({ action = "paste", session = state.session, items = { { id = clip.id } }, join = "" })
		for _, fn in ipairs(w.timers) do fn() end
	end
	return w
end

local function register_window(helpers)
	helpers.describe("clipboard history: a window that has nothing to give", function()
		helpers.it("does not open when the history did not start, and says so", function()
			local w = window_world()
			w.service = nil
			helpers.assert_eq(HistoryWindow.opener(w.ports)(), false)
			helpers.assert_nil(w.owner)
			helpers.assert_eq(#w.said, 1)
			helpers.assert_contains(w.said[1], "error ")
		end)

		helpers.it("says that a paste failed, never what was to be pasted", function()
			for _, insert in ipairs({ function() return false end, function(content) error("refused: " .. content.text) end }) do
				local w = window_world()
				w.ports.insert = insert
				w.paste()
				helpers.assert_eq(#w.said, 2, "a start and its end")
				helpers.assert_contains(w.said[2], "warn ")
				helpers.assert_nil(table.concat(w.said):find(SECRET, 1, true))
			end
		end)
	end)
end

--- Registers the checks in a driver's test.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	register_patterns(helpers)
	register_window(helpers)
end

return M
