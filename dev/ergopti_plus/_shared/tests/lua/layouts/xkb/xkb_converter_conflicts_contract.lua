--- _shared/tests/lua/layouts/xkb/xkb_converter_conflicts_contract.lua

--- ==============================================================================
--- MODULE: XKB Compose Conflicts Contract
--- DESCRIPTION:
--- What `layouts.engine.composer.xkb_converter` reports when two actions end one
--- Compose sequence, each conflict once however many keys send it, and the order of
--- the compositions of a state that holds many.
--- ==============================================================================

local M = {}

local Builder = require("tests.lua.layouts.xkb.xkb_layout_builder")

--- Converts `spec`, whose first key enters the state s of the sign ^.
local function convert(helpers, spec, count)
	local Converter = require("layouts.engine.composer.xkb_converter")
	local result, err = Converter.convert(Builder.layout(spec), Builder.options(count))
	helpers.assert_true(result ~= nil, "converts: " .. tostring(err))
	return result
end

local function describe_conflicts(helpers)
	-- The actions are named after another character, so only what their keys send ends the sequence.
	helpers.it("reports a conflict once when the action sits on two levels of its key", function()
		local result = convert(helpers, {
			maps = { [0] = { { "circ" }, { "p" }, { "q" } }, [2] = { [2] = { "p" }, [3] = { "q" } } },
			terminators = { s = "^" },
			actions = { { "circ", { "none", next = "s" } }, { "p", { "none", output = "a" }, { "s", output = "1" } },
				{ "q", { "none", output = "a" }, { "s", output = "2" } } },
		}, 3)
		helpers.assert_eq(result.conflicts, { { "<dead_circumflex> <a>", "1", "2" } })
	end)

	-- No key types "&", so the dead key of that sign sends the sign's own keysym: its base one.
	helpers.it("reports a conflict once when a dead key sends its sign's own keysym", function()
		local result = convert(helpers, {
			maps = { [0] = { { "circ" }, { "amp" } } }, terminators = { s = "^", t = "&" },
			actions = { { "circ", { "none", next = "s" } }, { "amp", { "none", next = "t" }, { "s", output = "2" } },
				{ "&", { "s", output = "1" } } },
		}, 2)
		helpers.assert_eq(result.conflicts, {})
		helpers.assert_contains(result.compose_text, '\n<dead_circumflex> <ampersand>\t: "2"\n')
		result = convert(helpers, {
			maps = { [0] = { { "circ" }, { "amp" } }, [2] = { [2] = { "amp" } } }, terminators = { s = "^", t = "&" },
			actions = { { "circ", { "none", next = "s" } },
				{ "amp", { "none", next = "t" }, { "s", output = "2" }, { "s", output = "1" } } },
		}, 2)
		helpers.assert_eq(result.conflicts, { { "<dead_circumflex> <ampersand>", "1", "2" } })
	end)
end

local function describe_base_levels(helpers)
	-- The key types "ab" at rest and its own name "k" on every other level: both compose.
	helpers.it("composes a base-level text and the character of its other levels alike", function()
		local spec = { maps = { [0] = { { "circ" }, { "k" } }, [2] = { [2] = { "k" } } }, terminators = { s = "^" },
			actions = { { "circ", { "none", next = "s" } }, { "k", { "none", output = "ab" }, { "s", output = "1" } } } }
		local Converter = require("layouts.engine.composer.xkb_converter")
		local result, err = Converter.convert(Builder.layout(spec), Builder.options(2, { hints = { base_level_only = { "ab" } } }))
		helpers.assert_true(result ~= nil, "converts: " .. tostring(err))
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC02"):match("^(%w+), %w+, (%w+)"), "fiveeighths")
		helpers.assert_contains(result.compose_text, '\n<dead_circumflex> <k>\t: "1"\n')
		helpers.assert_contains(result.compose_text, '\n<dead_circumflex> <fiveeighths>\t: "1"\n')
	end)
end

local function describe_order(helpers)
	helpers.it("lists the compositions of a state in action order, whatever the order they come in", function()
		local letters = "abcdefghijklmnop"
		for _, step in ipairs({ 1, 3, 5, 7, 9, 11, 13, 15 }) do
			local spec = { maps = { [0] = { { "circ" } } }, terminators = { s = "^" }, actions = { { "circ", { "none", next = "s" } } } }
			local expected = {}
			for index = 0, #letters - 1 do
				local at = index * step % #letters + 1
				local letter = letters:sub(at, at)
				spec.maps[0][index + 2] = { letter }
				spec.actions[index + 2] = { letter, { "none", output = letter }, { "s", output = letter:upper() } }
				expected[at] = letter
			end
			local found = {}
			local text = convert(helpers, spec, #letters + 1).compose_text
			for letter in text:gmatch("<dead_circumflex> <(%l)>") do found[#found + 1] = letter end
			helpers.assert_eq(found, expected, "step " .. step)
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("XKB Compose conflicts (shared contract)", function()
		describe_conflicts(helpers)
		describe_base_levels(helpers)
		describe_order(helpers)
	end)
end

return M
