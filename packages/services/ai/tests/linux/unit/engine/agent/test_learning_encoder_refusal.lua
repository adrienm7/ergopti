--- tests/unit/ai/engine/agent/test_learning_encoder_refusal.lua

--- ==============================================================================
--- MODULE: Agent Learning, An Encoder That Answers Nothing
--- DESCRIPTION:
--- A save whose map cannot be encoded writes nothing: the staging file it owns
--- is closed and removed without a write, and the saved file keeps every byte.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local Writer = require("core.fs.engine.regular_file_writer")

local MODULE, LOGGER = "ai.engine.agent.learning", "core.logger.engine.shim"
local SOURCE = '{"version":1,"apps":{"Mail":{"used":7,"thresholds":{"calendar":0.2}}}}'

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

helpers.describe("Agent learning encoder refusal", function()
	helpers.it("removes its staging file and keeps the saved one", function()
		local path = os.tmpname()
		local file = assert(io.open(path, "wb"))
		file:write(SOURCE)
		file:close()
		local previous, encode, logger = package.loaded[MODULE], Json.encode, package.loaded[LOGGER]
		local lines, open, closes = {}, Writer.open, 0
		package.loaded[LOGGER] = require("tests.support.ai.recording_logger").new(lines)
		package.loaded[MODULE] = nil
		local ok, err = pcall(function()
			local Learning = require(MODULE)
			Learning._reset_for_test({ path = path, scheduler = {
				after = function() return { armed = true } end, cancel = function() return true end,
			} })
			local config = assert(Json.decode_lossless(assert(read(helpers.driver_root() .. "/../_shared/ai/data/agent.json"))))
			Learning.record(config, "Mail", "calendar", true)
			Json.encode = function() return nil end
			-- An unclosed descriptor holds the removed file's room on the disk
			Writer.open = function(...)
				local answers = { open(...) }
				local handle = answers[1]
				answers[1] = { close = function() closes = closes + 1; return handle:close() end }
				return unpack(answers, 1, 6)
			end
			helpers.assert_eq(Learning.flush(), false)
			helpers.assert_eq(closes, 1, "the staging file is closed")
			helpers.assert_nil(read(path .. ".tmp"), "the staging file is gone")
			helpers.assert_eq(read(path), SOURCE)
			helpers.assert_eq(lines[#lines], "error " .. MODULE .. " The agent's learning could not be written.")
		end)
		Writer.open = open
		Json.encode, package.loaded[MODULE], package.loaded[LOGGER] = encode, previous, logger
		os.remove(path)
		os.remove(path .. ".tmp")
		assert(ok, err)
	end)
end)
