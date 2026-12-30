--- _shared/tests/lua/keyboard/emoji_picker_session_contract.lua

--- ==============================================================================
--- MODULE: Emoji Picker Session Contract
--- DESCRIPTION:
--- Pins keyboard/engine/emoji_picker_session.lua: what the page and the state
--- file may hold (the vectors the Windows host replays too), what each message
--- of the page does, when the window closes, and what a refused write or a
--- refused insertion leaves behind.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Session = require("keyboard.engine.emoji_picker_session")

local M = {}

--- A session over a state file held in memory.
--- @param overrides table|nil Ports to replace.
--- @return table env { session, file, typed }
local function open(overrides)
	local env = { file = nil, typed = {}, written = 0 }
	local ports = {
		read_state = function() return env.file end,
		write_state = function(text) env.written = env.written + 1; env.file = text; return true end,
		names = function() return "the names" end,
		insert = function(emoji) env.typed[#env.typed + 1] = emoji; return true end,
	}
	for name, port in pairs(overrides or {}) do ports[name] = port end
	env.session = Session.new(ports)
	function env.send(action, fields)
		local message = { action = action, session = env.session.token }
		for name, value in pairs(fields or {}) do message[name] = value end
		return env.session:handle(message)
	end
	return env
end

local function ignored(helpers, reply, close)
	helpers.assert_nil(reply)
	helpers.assert_eq(close, false)
end

local function vectors(helpers, path)
	local handle = assert(io.open(path, "rb"))
	local corpus = Json.decode(handle:read("*a"))
	handle:close()

	helpers.it("admits what has the shape of an emoji, and nothing else", function()
		helpers.assert_true(#corpus.emojis > 0, "the corpus holds emojis")
		for _, vector in ipairs(corpus.emojis) do
			helpers.assert_eq(Session.is_emoji(vector.text), vector.admitted, vector.id)
		end
		helpers.assert_eq(Session.is_emoji(nil), false)
	end)

	helpers.it("reads the state file, or starts without recent emojis", function()
		helpers.assert_true(#corpus.states > 0, "the corpus holds states")
		for _, vector in ipairs(corpus.states) do
			local state = Session.decode_state(vector.text)
			helpers.assert_eq(state.tone, vector.tone, vector.id)
			helpers.assert_eq(state.recents, vector.recents, vector.id)
			helpers.assert_eq(Session.decode_state(Session.encode_state(state)), state, vector.id .. " written then read")
		end
		helpers.assert_eq(Session.decode_state(nil), { recents = {}, tone = 0 })
	end)
end

local function messages(helpers)
	helpers.it("names the page it serves and needs each port", function()
		helpers.assert_eq(Session.APP_ID, "emoji_picker")
		helpers.assert_eq(Session.BRIDGE_NAME, "emoji_picker_bridge")
		helpers.assert_eq(pcall(Session.new, "x"), false)
		for _, name in ipairs({ "read_state", "write_state", "names", "insert" }) do
			local built, reason = pcall(open, { [name] = "x" })
			helpers.assert_eq(built, false)
			helpers.assert_contains(tostring(reason), "needs its " .. name .. " port")
		end
	end)

	helpers.it("answers ready with the state file and the names", function()
		local env = open()
		env.file = '{"version":1,"recents":["😀"],"tone":2}'
		local reply, close = env.session:handle("ready")
		helpers.assert_eq(close, false)
		helpers.assert_eq(reply, { session = env.session.token, recents = { "😀" }, tone = 2,
			most = Session.RECENTS_LIMIT, names = "the names" })
	end)

	helpers.it("types the emoji picked, keeps the recent ones and closes", function()
		local env = open()
		env.file = '{"version":1,"recents":["😀"],"tone":2}'
		env.session:handle("ready")
		local reply, close = env.send("pick", { emoji = "👋🏽", recents = { "👋🏽", "😀" } })
		helpers.assert_nil(reply)
		helpers.assert_eq(close, true)
		helpers.assert_eq(env.typed, { "👋🏽" })
		helpers.assert_eq(Session.decode_state(env.file), { recents = { "👋🏽", "😀" }, tone = 2 })
		ignored(helpers, env.send("pick", { emoji = "😀", recents = {} }))
		helpers.assert_eq(#env.typed, 1, "a closed session types nothing")
	end)

	helpers.it("ignores an early, stale, malformed or unknown message", function()
		local env = open()
		ignored(helpers, env.send("pick", { emoji = "😀", recents = {} }))
		env.session:handle("ready")
		ignored(helpers, env.send("pick", { emoji = "😀", recents = {}, session = "emoji-picker-0" }))
		ignored(helpers, env.send("pick", { emoji = "rm", recents = {} }))
		ignored(helpers, env.send("pick", { emoji = "😀", recents = { "rm" } }))
		ignored(helpers, env.send("pick", { emoji = "😀" }))
		local many = {}
		for index = 1, Session.RECENTS_LIMIT + 1 do many[index] = "😀" end
		ignored(helpers, env.send("pick", { emoji = "😀", recents = many }))
		ignored(helpers, env.send("other"))
		ignored(helpers, env.session:handle("chosen"))
		ignored(helpers, env.session:handle(4))
		helpers.assert_eq(#env.typed, 0)
		helpers.assert_eq(env.written, 0)
	end)

	helpers.it("keeps the skin tone, and nothing when it is none", function()
		local env = open()
		env.session:handle("ready")
		for _, tone in ipairs({ 6, -1, 1.5, "1" }) do ignored(helpers, env.send("tone", { tone = tone })) end
		helpers.assert_eq(env.written, 0)
		ignored(helpers, env.send("tone", { tone = 4 }))
		helpers.assert_eq(Session.decode_state(env.file).tone, 4)
		env.send("pick", { emoji = "😀", recents = { "😀" } })
		helpers.assert_eq(Session.decode_state(env.file), { recents = { "😀" }, tone = 4 }, "the pick keeps the tone")
	end)
end

local function refusals(helpers)
	helpers.it("says that an emoji was not typed, keeps the window and the recent ones", function()
		for _, committed in ipairs({ false, "yes" }) do
			local env = open({ insert = function() return committed end })
			env.session:handle("ready")
			local reply, close = env.send("pick", { emoji = "😀", recents = { "😀" } })
			helpers.assert_eq(close, false)
			helpers.assert_eq(reply.notice, "emoji_picker.refused")
			helpers.assert_eq(reply.recents, {})
			helpers.assert_eq(env.written, 0)
		end
	end)

	helpers.it("types the emoji even when the recent ones cannot be written", function()
		local env = open({ write_state = function() return false end })
		env.session:handle("ready")
		local _, close = env.send("pick", { emoji = "😀", recents = { "😀" } })
		helpers.assert_eq(close, true)
		helpers.assert_eq(env.typed, { "😀" })
	end)

	helpers.it("says that a skin tone was not kept and gives the former one back", function()
		local env = open({ write_state = function() return false end })
		env.session:handle("ready")
		local reply, close = env.send("tone", { tone = 4 })
		helpers.assert_eq(close, false)
		helpers.assert_eq(reply.notice, "emoji_picker.tone_refused")
		helpers.assert_eq(reply.tone, 0)
	end)

	helpers.it("raises a raised insertion and ignores what comes during one", function()
		local env, nested
		env = open({ insert = function()
			nested = { env.session:handle("ready") }
			error("no device", 0)
		end })
		env.session:handle("ready")
		local ok, failure = pcall(env.send, "pick", { emoji = "😀", recents = {} })
		helpers.assert_eq(ok, false)
		helpers.assert_eq(failure, "no device")
		ignored(helpers, nested[1], nested[2])
		helpers.assert_true(env.session:handle("ready") ~= nil, "the session answers again")
	end)

	helpers.it("closes for this window, or for a page with no token yet", function()
		local env = open()
		ignored(helpers, env.send("close", { session = "emoji-picker-0" }))
		local reply, close = env.send("close", { session = "" })
		helpers.assert_nil(reply)
		helpers.assert_eq(close, true)
		ignored(helpers, env.session:handle("ready"))
		local owned = open()
		owned.session:handle("ready")
		helpers.assert_eq(select(2, owned.send("close")), true)
		local ended = open()
		ended.session:close()
		ignored(helpers, ended.session:handle("ready"))
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
--- @param vectors_path string Path of session_vectors.json.
function M.register(helpers, vectors_path)
	helpers.describe("emoji picker session (shared contract)", function()
		vectors(helpers, vectors_path)
		messages(helpers)
		refusals(helpers)
	end)
end

return M
