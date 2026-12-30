--- tests/unit/hotstrings/engine/common/palette/test_palette_session_edges.lua

--- The hotstring palette's page contract: one token per window, one action at a
--- time, and only rows the page was offered.
local helpers = require("tests.helpers")
local Session = require("hotstrings.engine.catalogue.palette_session")

local function ports(overrides)
	local calls = {}
	local value = {
		entries = function() return { { id = "h1", trigger = 'a"', output = "b\n" } } end,
		categories = function() return { "c" } end, keys = function() return "k" end,
		clipboard = function() return "clip" end, history = function() return { "old" } end, query = "q",
		remember = function(history) calls[#calls + 1] = { "remember", history } end,
		cancel = function() calls[#calls + 1] = { "cancel" } end,
	}
	for _, name in ipairs({ "insert", "copy", "edit", "share", "create", "pause" }) do
		value[name] = function(a, b)
			calls[#calls + 1] = { name, a, b }
			return true
		end
	end
	for key, field in pairs(overrides or {}) do value[key] = field end
	return value, calls
end

local function open(overrides)
	local value, calls = ports(overrides)
	local session = Session.new(value)
	local state = session:handle("ready")
	local function send(payload)
		payload.session = payload.session or session.token
		return session:handle(payload)
	end
	return session, send, calls, state
end

helpers.describe("common palette session: the state", function()
	helpers.it("sends the past searches and the filter with the first state only", function()
		local session, _, _, state = open()
		helpers.assert_eq({ state.session, state.categories, state.keys, state.clipboard, state.history, state.query },
			{ session.token, { "c" }, "k", "clip", { "old" }, "q" })
		helpers.assert_eq(state.entries[1].id, "h1")
		local again, close = session:handle("ready")
		helpers.assert_eq(close, false)
		helpers.assert_nil(again.history)
		helpers.assert_nil(again.query)
	end)

	helpers.it("gives every window its own token", function()
		local first, second = open(), open()
		helpers.assert_true(first.token ~= second.token, first.token)
	end)

	helpers.it("requires every port and a textual filter", function()
		helpers.assert_throws(function() Session.new(nil) end)
		for _, name in ipairs({ "entries", "categories", "keys", "clipboard", "history", "remember", "insert",
			"copy", "edit", "share", "create", "pause", "cancel" }) do
			local value = ports()
			value[name] = nil
			helpers.assert_contains(helpers.assert_throws(function() Session.new(value) end), name .. " port")
		end
		helpers.assert_contains(helpers.assert_throws(function() Session.new((ports({ query = 1 }))) end), "filter")
	end)
end)

helpers.describe("common palette session: actions", function()
	helpers.it("runs an action on an offered row and closes", function()
		for _, action in ipairs({ "insert", "copy", "edit" }) do
			local session, send, calls = open()
			local reply, close = send({ action = action, id = "h1" })
			helpers.assert_nil(reply)
			helpers.assert_eq(close, true)
			helpers.assert_eq({ calls[1][1], calls[1][2].id }, { action, "h1" })
			helpers.assert_eq({ send({ action = action, id = "h1" }) }, { nil, false })
			helpers.assert_eq(session.closed, true)
		end
		local _, send, calls = open()
		send({ action = "share", id = "h1" })
		helpers.assert_eq(calls[1][2], '"a\\"" = { output = "b\\n" }')
	end)

	helpers.it("refuses another token, an unknown action and a row never offered", function()
		local session, send, calls = open()
		for _, payload in ipairs({ { action = "insert", id = "h1", session = "other" },
			{ action = "launch", id = "h1" }, { action = "insert", id = "h9" }, { action = "insert" },
			{ action = "insert", id = 1 } }) do
			helpers.assert_eq({ send(payload) }, { nil, false })
		end
		helpers.assert_eq({ session:handle("insert") }, { nil, false })
		helpers.assert_eq(#calls, 0)
		local fresh = Session.new((ports()))
		helpers.assert_eq({ fresh:handle({ action = "pause", minutes = 5, session = fresh.token }) }, { nil, false })
		helpers.assert_nil(fresh:entry("h1"))
	end)

	helpers.it("stays open with a notice when the host refuses", function()
		local _, send = open({ insert = function() return "yes" end })
		local reply, close = send({ action = "insert", id = "h1" })
		helpers.assert_eq({ reply.notice, close }, { "hotstring_palette.refused", false })
	end)

	helpers.it("ignores messages while a port runs, and passes a raised error on", function()
		local session, during
		session = open({ insert = function()
			during = { session:handle("ready") }
			error("broken port")
		end })
		local ok, err = pcall(session.handle, session, { action = "insert", id = "h1", session = session.token })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "broken port")
		helpers.assert_eq(during, { nil, false })
		helpers.assert_not_nil((session:handle("ready")))
	end)
end)

helpers.describe("common palette session: pauses, creations and cancellations", function()
	helpers.it("pauses only for admitted minutes", function()
		local _, send, calls = open()
		helpers.assert_eq({ send({ action = "pause", minutes = 0 }) }, { nil, false })
		local _, close = send({ action = "pause", minutes = 5 })
		helpers.assert_eq(close, true)
		helpers.assert_eq(calls, { { "pause", 5 } })
	end)

	helpers.it("creates from a trimmed trigger and keeps the host's notice", function()
		local _, send, calls = open({})
		for _, payload in ipairs({ { trigger = " ", output = "o" }, { trigger = "t", output = " \n" },
			{ trigger = 1, output = "o" }, { trigger = "t" } }) do
			payload.action = "create"
			helpers.assert_eq({ send(payload) }, { nil, false })
		end
		send({ action = "create", trigger = " t ", output = " o " })
		helpers.assert_eq(calls, { { "create", "t", " o " } })
		local _, refuse = open({ create = function() return false end })
		helpers.assert_eq((refuse({ action = "create", trigger = "t", output = "o" })).notice,
			"hotstring_palette.new.refused")
		local _, explain = open({ create = function() return false, "why" end })
		helpers.assert_eq((explain({ action = "create", trigger = "t", output = "o" })).notice, "why")
	end)

	helpers.it("cancels with the token or before it arrived, keeping the searches", function()
		for _, token in ipairs({ "", false }) do
			local session, _, calls = open()
			local reply, close = session:handle({ action = "cancel", session = token or session.token,
				history = { "a" } })
			helpers.assert_nil(reply)
			helpers.assert_eq(close, true)
			helpers.assert_eq(calls, { { "remember", { "a" } }, { "cancel" } })
		end
		local session, send, calls = open()
		helpers.assert_eq({ send({ action = "cancel", session = "other" }) }, { nil, false })
		session:close()
		helpers.assert_eq({ session:handle("ready") }, { nil, false })
		helpers.assert_eq(#calls, 0)
	end)
end)

helpers.describe("common palette session: shared lines and history", function()
	helpers.it("keeps only a short list of short searches", function()
		local longest = string.rep("a", Session.HISTORY_ENTRY_MAX_BYTES)
		local full = {}
		for index = 1, Session.HISTORY_LIMIT do full[index] = longest end
		helpers.assert_eq(Session.admitted_history(full), full)
		full[#full + 1] = "a"
		helpers.assert_nil(Session.admitted_history(full))
		for _, history in ipairs({ "a", { longest .. "a" }, { "" }, { 1 } }) do
			helpers.assert_nil(Session.admitted_history(history))
		end
		helpers.assert_eq({ Session.HISTORY_LIMIT, Session.HISTORY_ENTRY_MAX_BYTES }, { 20, 200 })
	end)

	helpers.it("refuses a shared line without both texts", function()
		helpers.assert_eq(Session.share_line("a", "b"), '"a" = { output = "b" }')
		helpers.assert_throws(function() Session.share_line(1, "b") end)
		helpers.assert_throws(function() Session.share_line("a", nil) end)
	end)
end)
