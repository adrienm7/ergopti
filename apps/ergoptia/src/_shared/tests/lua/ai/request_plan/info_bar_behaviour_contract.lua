--- _shared/tests/lua/ai/request_plan/info_bar_behaviour_contract.lua

--- ==============================================================================
--- MODULE: LLM Request Plan — Info Bar Contract
--- DESCRIPTION:
--- The promises of the line under the predictions: which pieces it carries, in
--- which order, how a prompt label is shortened and when there is no line.
--- ==============================================================================

local M = {}

local InfoBar = require("ai.engine.request_plan.info_bar")





-- ========================
-- ========================
-- ======= 1/ Cases =======
-- ========================
-- ========================

--- Asserts that a call raises, names the culprit and blames this file.
--- @param helpers table Driver assertions.
--- @param call function The offending call; it must not tail-call the module.
--- @param needle string Text the message must carry.
--- @param label string Case label.
local function assert_raises(helpers, call, needle, label)
	local ok, message = pcall(call)
	helpers.assert_eq(ok, false, label .. " raises")
	helpers.assert_contains(message, needle, label .. " names the culprit")
	helpers.assert_eq(message:match("^[^\n]-info_bar_behaviour_contract%.lua:%d+: ") ~= nil, true,
		label .. " blames the caller, got " .. message)
end

--- Registers the short form of a prompt label.
--- @param helpers table Driver assertions and case registration.
local function label_cases(helpers)
	local cases = {
		{ label = "cuts the long form at the dash", raw = "Basic — Simple prediction", short = "Basic" },
		{ label = "cuts at the first of several dashes", raw = "A — B — C", short = "A" },
		{ label = "cuts a dash written without spaces", raw = "Basic—Simple", short = "Basic" },
		{ label = "keeps a label without a dash", raw = "Advanced", short = "Advanced" },
		{ label = "trims a label without a dash", raw = "  Basic\t ", short = "Basic" },
		{ label = "drops a trailing dash", raw = "Basic —", short = "Basic" },
		{ label = "keeps a label that begins with the dash", raw = "— foo", short = "— foo" },
		{ label = "drops the trailing dash of such a label", raw = "— foo — ", short = "— foo" },
		{ label = "has nothing for a lone dash", raw = " — " },
		{ label = "has nothing for an empty label", raw = "" },
		{ label = "has nothing for blanks", raw = "   " },
		{ label = "has nothing without a label" },
		{ label = "has nothing for a number", raw = 42 },
		{ label = "has nothing for a table", raw = {} },
	}
	for _, case in ipairs(cases) do
		helpers.it(case.label, function()
			helpers.assert_eq(InfoBar.short_profile_label(case.raw), case.short)
		end)
	end
end

--- Registers the order and the presence of the pieces.
--- @param helpers table Driver assertions and case registration.
local function part_cases(helpers)
	local cases = {
		{ label = "model, backend, short name then position",
			spec = { model = "qwen", backend = "MLX", profile_label = "Basic — Simple",
				position = { index = 2, count = 3 } },
			parts = { "qwen", "MLX", "Basic", "2/3" } },
		{ label = "shows the position from two candidates", spec = { position = { index = 1, count = 2 } },
			parts = { "1/2" } },
		{ label = "hides the position of a single candidate",
			spec = { model = "m", position = { index = 1, count = 1 } }, parts = { "m" } },
		{ label = "hides the position without candidates",
			spec = { model = "m", position = { index = 0, count = 0 } }, parts = { "m" } },
		{ label = "names the backend alone", spec = { backend = "Ollama" }, parts = { "Ollama" } },
		{ label = "skips an empty model and backend", spec = { model = "", backend = "", profile_label = "P" },
			parts = { "P" } },
		{ label = "skips a model and backend that are not text",
			spec = { model = 7, backend = true, profile_label = "P" }, parts = { "P" } },
		{ label = "keeps the bar when the required model is there", spec = { model = "m", require_model = true },
			parts = { "m" } },
		{ label = "needs no model when the flag is false", spec = { backend = "MLX", require_model = false },
			parts = { "MLX" } },
		{ label = "only the boolean true requires a model", spec = { backend = "MLX", require_model = "no" },
			parts = { "MLX" } },
		{ label = "hides the whole bar without the required model",
			spec = { backend = "MLX", profile_label = "P", require_model = true } },
		{ label = "a model that is not text does not satisfy the requirement",
			spec = { model = 7, backend = "MLX", require_model = true } },
		{ label = "has no bar with nothing to show", spec = {} },
		{ label = "has no bar for blank pieces only", spec = { model = "", profile_label = " — " } },
	}
	for _, case in ipairs(cases) do
		helpers.it(case.label, function()
			helpers.assert_eq(InfoBar.parts(case.spec), case.parts)
		end)
	end

	helpers.it("rejects a spec that is not a table", function()
		assert_raises(helpers, function() local _ = InfoBar.parts(nil) end, "spec", "no spec")
		assert_raises(helpers, function() local _ = InfoBar.parts("qwen") end, "spec", "a string")
	end)

	helpers.it("rejects a malformed position", function()
		local positions = {
			{ label = "false", value = false },
			{ label = "a number", value = 2 },
			{ label = "a string", value = "1/2" },
			{ label = "no index", value = { count = 2 } },
			{ label = "no count", value = { index = 1 } },
			{ label = "text index", value = { index = "1", count = 2 } },
			{ label = "text count", value = { index = 1, count = "2" } },
		}
		for _, case in ipairs(positions) do
			assert_raises(helpers, function() local _ = InfoBar.parts({ model = "m", position = case.value }) end,
				"position", case.label)
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Request plan info bar: short prompt name", function() label_cases(helpers) end)
	helpers.describe("Request plan info bar: pieces", function() part_cases(helpers) end)
end

return M
