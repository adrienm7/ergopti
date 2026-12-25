--- tests/unit/hotstrings/engine/catalogue/test_equals_triggers.lua

--- ==============================================================================
--- MODULE: Shipped Triggers That Hold An Equals Sign (Linux)
--- DESCRIPTION:
--- Types equals_trigger_vectors.json on the shipped catalogue, through the real
--- loader and the shared engine: « <=>★ » gives « ⇔ », and each operator roll its
--- operator, after a space or not.
--- ==============================================================================

package.loaded["tests.support.hotstrings.engine.ergopti_extension_hotstrings_fixture"] = nil
local Fixture = require("tests.support.hotstrings.engine.ergopti_extension_hotstrings_fixture")
local helpers, load = Fixture.helpers, Fixture.load
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local SharedEngine = require("hotstrings.engine.matcher")
local text_utils = require("core.text.engine.utils_core")

--- Types a text key by key and returns what the screen shows.
local function typed(engine, text)
	engine:reset()
	local screen = {}
	for _, key in ipairs(text_utils.utf8_chars(text)) do
		screen[#screen + 1] = key
		local result = engine:on_char(key)
		if result then
			for _ = 1, result.backspace_count do table.remove(screen) end
			for _, char in ipairs(text_utils.utf8_chars(result.replacement)) do screen[#screen + 1] = char end
			engine:apply_expansion(result)
		end
	end
	return table.concat(screen)
end

helpers.describe("shipped triggers that hold an equals sign (equals-triggers)", function()
	helpers.it("types each one as its section says", function()
		local handle = assert(io.open(Paths.shared("tests/corpus/hotstrings/equals_trigger_vectors.json"), "r"))
		local vectors = Json.decode(handle:read("*a")).vectors
		handle:close()
		helpers.assert_true(#vectors > 0)
		local mappings = load(true).mappings
		for _, vector in ipairs(vectors) do
			local section = {}
			for _, mapping in ipairs(mappings) do
				if mapping.group == vector.group and mapping.section == vector.section then section[#section + 1] = mapping end
			end
			local engine = SharedEngine.new()
			helpers.assert_true(engine:load_mappings(section))
			helpers.assert_eq(typed(engine, vector.typed), vector.expected, vector.typed)
		end
	end)
end)
