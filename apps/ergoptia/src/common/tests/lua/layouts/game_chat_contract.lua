--- common/tests/lua/layouts/game_chat_contract.lua

--- ==============================================================================
--- MODULE: Game Chat Contract
--- DESCRIPTION:
--- Replays common/tests/corpus/layouts/game_chat_vectors.json against
--- `layouts.engine.emulation.game_chat`, which the Windows twin
--- (windows/layouts/engine/keylayout/game_chat.ahk) replays too, so the three
--- drivers read the same chat keys, switch between game mode and chat mode on
--- the same events and gate the app the same way. Both Lua drivers register it
--- with their own paths.
--- ==============================================================================

local M = {}

--- Reads a whole file.
local function read_all(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- A stable rendering of a value: lists in order, maps sorted by key.
local function render(value)
	if type(value) ~= "table" then return tostring(value) end
	if #value > 0 or next(value) == nil then
		local parts = {}
		for _, item in ipairs(value) do parts[#parts + 1] = render(item) end
		return "[" .. table.concat(parts, ",") .. "]"
	end
	local keys = {}
	for key in pairs(value) do keys[#keys + 1] = key end
	table.sort(keys)
	local parts = {}
	for _, key in ipairs(keys) do parts[#parts + 1] = key .. "=" .. render(value[key]) end
	return "{" .. table.concat(parts, ",") .. "}"
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param shared function Resolves a path under common.
function M.register(helpers, shared)
	local Json = require("core.text.engine.json")
	local GameChat = require("layouts.engine.emulation.game_chat")
	local ConfigKeys = require("settings._generated.keys")
	local default_for = require("menu.engine.manifest_reader").default_for
	local vectors = Json.decode(read_all(shared("tests/corpus/layouts/game_chat_vectors.json")))

	helpers.describe("game chat (shared vectors)", function()
		helpers.it("parses and shows the chat keys a person types (game-chat-parse)", function()
			for _, case in ipairs(vectors.parse) do
				local codes, bad = GameChat.parse(case.text)
				helpers.assert_eq(render(codes), render(case.codes), case.text)
				if case.codes == nil then helpers.assert_eq(bad, case.bad, case.text) end
			end
			for _, case in ipairs(vectors.format) do
				helpers.assert_eq(GameChat.format(case.codes), case.text)
			end
		end)

		helpers.it("resolves the stored chat settings (game-chat-resolve)", function()
			for _, case in ipairs(vectors.resolve) do
				local settings = GameChat.resolve({ layout = case.layout }, default_for)
				helpers.assert_eq(render(settings), render(case.expected), case.name)
			end
			local reported = {}
			GameChat.resolve({ layout = { game_chat_default_keys = "Enter", game_chat_keys = 3, game_chat_resync_key = "Ctrl" } },
				default_for, function(segments) reported[#reported + 1] = table.concat(segments, ".") end)
			helpers.assert_eq(table.concat(reported, " "),
				"layout.game_chat_default_keys layout.game_chat_keys layout.game_chat_resync_key")
		end)

		helpers.it("finds and writes a game's chat keys (game-chat-keys-for)", function()
			for _, case in ipairs(vectors.keys_for) do
				local codes, own = GameChat.keys_for(case.settings, case.platform, case.app)
				helpers.assert_eq(render(codes), render(case.expected.codes), case.name)
				helpers.assert_eq(own, case.expected.own, case.name)
			end
			for _, case in ipairs(vectors.write) do
				local values = GameChat.write_values(case.settings, case.platform, case.app, case.codes)
				helpers.assert_eq(render(values[ConfigKeys.KEY.LAYOUT_GAME_CHAT_KEYS]), render(case.expected), case.name)
			end
			for _, case in ipairs(vectors.listed) do
				helpers.assert_eq(GameChat.app_listed(case.list, case.platform, case.app), case.expected,
					tostring(case.app))
			end
		end)

		helpers.it("switches between game mode and chat mode (game-chat-sequences)", function()
			for _, sequence in ipairs(vectors.sequences) do
				local machine = GameChat.new()
				for index, step in ipairs(sequence.steps) do
					local name = sequence.name .. " #" .. index
					if step.focus then
						local changed = GameChat.focus(machine, step.focus.app, step.focus.game, step.focus.keys)
						helpers.assert_eq(changed, step.changed, name)
					elseif step.vision ~= nil then
						helpers.assert_eq(GameChat.vision(machine, step.vision), step.changed, name)
					elseif step.resync then
						helpers.assert_eq(GameChat.resync(machine), step.changed, name)
					else
						local mode, changed = GameChat.key(machine, step.key, step.down,
							{ shift = step.shift == true, ctrl = step.ctrl == true })
						helpers.assert_eq(mode, step.mode, name)
						helpers.assert_eq(changed, step.changed, name)
					end
					helpers.assert_eq(machine.state, step.state, name)
				end
			end
		end)

		helpers.it("gates Ergopti, the hotstrings and the layout per state (game-chat-gates)", function()
			for _, case in ipairs(vectors.gates) do
				local name = case.state .. " " .. case.app
				helpers.assert_eq(GameChat.ergopti_on(case.state), case.ergopti, name)
				helpers.assert_eq(GameChat.hotstrings_on(case.state, case.disabled_apps, "windows", case.app), case.hotstrings, name)
				helpers.assert_eq(GameChat.wants_qwerty(case.state), case.qwerty, name)
			end
		end)
	end)
end

return M
