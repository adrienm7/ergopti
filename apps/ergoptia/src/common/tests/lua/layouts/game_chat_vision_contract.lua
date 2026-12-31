--- common/tests/lua/layouts/game_chat_vision_contract.lua

--- ==============================================================================
--- MODULE: Game Chat Vision Contract
--- DESCRIPTION:
--- Replays common/tests/corpus/layouts/game_chat_vision_vectors.json against
--- `layouts.engine.emulation.game_chat_vision`, which the Windows twin
--- (windows/layouts/engine/keylayout/game_chat_vision.ahk) replays too, so the
--- three drivers read the same references, look at the same region, refuse
--- the same way and pace their looks alike. Both Lua drivers register it with
--- their own paths.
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
	local Vision = require("layouts.engine.emulation.game_chat_vision")
	local ConfigKeys = require("settings._generated.keys")
	local default_for = require("menu.engine.manifest_reader").default_for
	local vectors = Json.decode(read_all(shared("tests/corpus/layouts/game_chat_vision_vectors.json")))
	local limits = vectors.limits

	helpers.describe("game chat vision (shared vectors)", function()
		helpers.it("reads and writes the games' references (game-chat-vision-settings)", function()
			for index, case in ipairs(vectors.valid) do
				helpers.assert_eq(Vision.valid_ref(case.ref), case.expected, "valid #" .. index)
			end
			for _, case in ipairs(vectors.resolve) do
				helpers.assert_eq(render(Vision.resolve({ layout = case.layout }, default_for)), render(case.expected), case.name)
			end
			for _, case in ipairs(vectors.ref_for) do
				local ref = Vision.ref_for({ apps = case.apps }, case.platform, case.app)
				helpers.assert_eq(ref and ref.image or nil, case.expected, case.app)
			end
			for _, case in ipairs(vectors.write) do
				local apps = Vision.write_values({ apps = case.apps }, case.platform, case.app, case.ref)[ConfigKeys.KEY.LAYOUT_GAME_CHAT_VISION]
				local names = {}
				for name in pairs(apps) do names[#names + 1] = name end
				table.sort(names)
				helpers.assert_eq(render(names), render(case.expected), case.name)
			end
			for _, case in ipairs(vectors.image_name) do
				helpers.assert_eq(Vision.image_name(case.platform, case.app), case.expected, case.app)
			end
		end)

		helpers.it("looks only at the drawn region of the game window (game-chat-vision-region)", function()
			for _, case in ipairs(vectors.selection) do
				local ref, reason = Vision.ref_of_selection(case.selection, case.frame, "g.png")
				helpers.assert_eq(render(ref), render(case.expected), case.name)
				if case.expected == nil then helpers.assert_eq(reason, case.reason, case.name) end
			end
			for _, case in ipairs(vectors.region) do
				local rect, reason = Vision.region(case.ref, case.frame, limits)
				helpers.assert_eq(render(rect), render(case.expected), case.name)
				if case.expected == nil then helpers.assert_eq(reason, case.reason, case.name) end
			end
			for _, case in ipairs(vectors.reason_keys) do
				helpers.assert_eq(Vision.reason_key(case.reason), case.key, case.reason)
			end
			for index, case in ipairs(vectors.detector) do
				local ok, reason = Vision.detector_ok(case.ref)
				helpers.assert_eq(ok, case.ok, "detector #" .. index)
				helpers.assert_eq(reason, case.reason, "detector #" .. index)
			end
		end)

		helpers.it("confirms, waits out the grace, stops on a refusal and paces its looks (game-chat-vision-tracker)", function()
			for _, sequence in ipairs(vectors.trackers) do
				local tracker = Vision.new(sequence.interval)
				for index, step in ipairs(sequence.steps) do
					local name = sequence.name .. " #" .. index
					if step.key_changed ~= nil then
						Vision.key_changed(tracker, step.key_changed, limits)
					elseif step.delay ~= nil then
						helpers.assert_eq(Vision.next_delay(tracker, step.delay, limits), step.expected, name)
					else
						helpers.assert_eq(render(Vision.observe(tracker, step.state, step.look, step.now, limits)),
							render(step.expected), name)
					end
				end
			end
		end)
	end)
end

return M
