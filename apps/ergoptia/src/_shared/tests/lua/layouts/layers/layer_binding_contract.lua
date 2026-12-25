--- _shared/tests/lua/layouts/layers/layer_binding_contract.lua

--- ==============================================================================
--- MODULE: Layer Binding Contract
--- DESCRIPTION:
--- What one binding of a layer resolves to on each system, why it is refused,
--- and the canonical text of a resolution and of an error.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.layouts.layers.layer_fixture")

local PREFIX = "layouts.engine.layers.layers: "

--- @return table resolution A chord list; each chord is { "mod", …, "Key" }.
local function keys(chords, action, repeatable)
	local list = {}
	for i, chord in ipairs(chords) do
		local mods = {}
		for j = 1, #chord - 1 do mods[j] = chord[j] end
		list[i] = { mods = mods, key = chord[#chord] }
	end
	return { kind = "keystroke", chords = list, action = action, repeatable = repeatable == true }
end

local function register_resolutions(helpers, Layers)
	helpers.describe("layer binding: resolutions", function()
		local rows = {
			-- { value, os, resolution }
			{ "once", "linux", keys({ { "End" } }, "once") },
			{ "loose", "linux", keys({ { "End" } }, "loose") },
			{ "go_end", "linux", keys({ { "ctrl", "End" } }, "go_end", true) },
			{ "go_end", "macos", keys({ { "shift", "meta", "KeyB" }, { "KeyC" } }, "go_end", true) },
			{ "nothing", "linux", { kind = "none", action = "nothing", repeatable = false } },
			{ "zoom", "macos", { kind = "call", handler = "zoom", action = "zoom", repeatable = true } },
			{ "repeat_count:2", "macos", { kind = "repeat_count", count = 2 } },
			{ "repeat_count:5", "windows", { kind = "repeat_count", count = 5 } },
			{ "repeat_count:0003", "windows", { kind = "repeat_count", count = 3 } },
			{ "keystroke:KeyB", "linux", keys({ { "KeyB" } }) },
			{ "keystroke:meta+shift+ctrl+KeyB,primary+End", "linux",
				keys({ { "ctrl", "shift", "meta", "KeyB" }, { "ctrl", "End" } }) },
			{ "keystroke:primary+meta+KeyB", "macos", keys({ { "meta", "KeyB" } }) },
			{ "keystroke:fn+KeyB", "macos", keys({ { "fn", "KeyB" } }) },
		}
		for _, row in ipairs(rows) do
			helpers.it(row[1] .. " on " .. row[2], function()
				helpers.assert_eq(Fixture.load_nav(Layers, row[2], { all = { KeyA = row[1] } }),
					{ ok = true, errors = {}, layers = { nav = { KeyA = row[3] } }, written = { nav = { KeyA = row[1] } } })
			end)
		end

		helpers.it("needs no table of restricted modifiers", function()
			local vocabulary = Fixture.vocabulary()
			vocabulary.modifiers = nil
			local result = Fixture.load_nav(Layers, "linux", { all = { KeyA = "keystroke:fn+KeyB" } },
				Layers.new_context(Fixture.registry(), vocabulary))
			helpers.assert_eq(result.layers.nav.KeyA, keys({ { "fn", "KeyB" } }))
		end)
	end)
end

local function register_refusals(helpers, Layers)
	helpers.describe("layer binding: refused values", function()
		local count = "repeat_count takes an integer from 2 to 5"
		local rows = {
			-- { value, code, detail, reason_key }
			{ 3, "invalid_value_type", "a binding must be a string" },
			{ "missing", "unknown_action", '"missing" is not a layer action' },
			{ "_hidden", "unknown_action", '"_hidden" is not a layer action' },
			{ "not_a_table", "unknown_action", '"not_a_table" is not a layer action' },
			{ "press:KeyB", "unknown_action", '"press:" is not a binding form' },
			{ ":KeyB", "unknown_action", '":" is not a binding form' },
			{ "repeat_count:1", "invalid_parameter", count }, { "repeat_count:6", "invalid_parameter", count },
			{ "repeat_count:", "invalid_parameter", count }, { "repeat_count:3x", "invalid_parameter", count },
			{ "repeat_count:x3", "invalid_parameter", count }, { "repeat_count: 3", "invalid_parameter", count },
			{ "keystroke:", "invalid_keystroke", 'empty chord in ""' },
			{ "keystroke:KeyB,,End", "invalid_keystroke", 'empty chord in "KeyB,,End"' },
			{ "keystroke:ctrl+", "invalid_keystroke", 'empty chord in "ctrl+"' },
			{ "keystroke:Nope", "invalid_keystroke", '"Nope" is not a keyboard key in the physical-key registry' },
			{ "keystroke:Broken", "invalid_keystroke", '"Broken" is not a keyboard key in the physical-key registry' },
			{ "keystroke:WheelUp", "invalid_keystroke", '"WheelUp" is not a keyboard key in the physical-key registry' },
			{ "keystroke:hyper+KeyB", "invalid_keystroke", 'unknown modifier "hyper"' },
			{ "keystroke:+KeyB", "invalid_keystroke", 'unknown modifier ""' },
			{ "keystroke:ctrl+ctrl+KeyB", "invalid_keystroke", 'modifier "ctrl" named twice' },
			{ "keystroke:primary+primary+KeyB", "invalid_keystroke", 'modifier "primary" named twice' },
			{ "keystroke:KeyB,fn+KeyB", "unavailable_on_os", 'modifier "fn" does not exist on linux', "why.fn" },
			{ "repeat_count:3", "unavailable_on_os", "repeat_count does not exist on linux", "why.count" },
			{ "zoom", "unavailable_on_os", 'action "zoom" has no resolution on linux', "why.zoom" },
		}
		for _, row in ipairs(rows) do
			helpers.it(tostring(row[1]) .. " → " .. row[3], function()
				-- KeyB proves a refused entry takes only itself away.
				local result = Fixture.load_nav(Layers, "linux", { all = { KeyA = row[1], KeyB = "once" } })
				helpers.assert_eq(result.errors, { { code = row[2], layer = "nav", section = "all", key = "KeyA",
					detail = row[3], reason_key = row[4] } })
				helpers.assert_eq({ result.ok, result.written, result.layers },
					{ false, { nav = { KeyB = "once" } }, { nav = { KeyB = keys({ { "End" } }, "once") } } })
			end)
		end

		helpers.it("a key missing from the registry, or a broken record of it", function()
			local result = Fixture.load_nav(Layers, "linux", { all = { Broken = "once" } })
			helpers.assert_eq(result.errors, { { code = "unknown_key", layer = "nav", section = "all", key = "Broken",
				detail = '"Broken" is not in the physical-key registry' } })
		end)
		helpers.it("an input the system cannot take as a layer key", function()
			local nav = { all = { WheelUp = "once", MouseBack = "once" } }
			local result = Fixture.load_nav(Layers, "linux", nav)
			helpers.assert_eq(result.errors, { { code = "unavailable_on_os", layer = "nav", section = "all", key = "WheelUp",
				detail = "a wheel input cannot be a layer key on linux", reason_key = "why.wheel" } })
			helpers.assert_eq(result.written, { nav = { MouseBack = "once" } })
			helpers.assert_eq(Fixture.load_nav(Layers, "windows", nav).written, { nav = nav.all })
		end)
	end)

	helpers.describe("layer binding: a broken vocabulary action raises", function()
		for action, message in pairs({
			undeclared = "call:zoom is not declared for %s",
			bad_chord = 'vocabulary resolution "keystroke:Nope": "Nope" is not a keyboard key in the physical-key registry',
			bad_form = 'vocabulary resolution "press:End" is not keystroke:, call: or none',
			mac_only_chord = 'vocabulary action "mac_only_chord" uses an unavailable modifier on %s',
		}) do
			for _, os_name in ipairs({ "windows", "linux" }) do
				helpers.it(action .. " on " .. os_name, function()
					Fixture.assert_blames(helpers, function()
						Fixture.load_nav(Layers, os_name, { all = { KeyA = action } })
					end, "layers.lua", PREFIX .. message:gsub("%%s", os_name))
				end)
			end
		end
	end)
end

local function register_overrides(helpers, Layers)
	helpers.describe("layer binding: a system's own entry", function()
		local nav = {
			all = { KeyA = "once", KeyB = "once", KeyC = "missing" },
			linux = { KeyA = "nothing", KeyB = "missing", KeyC = "zoom" },
			macos = { KeyA = "zoom" },
		}
		local missing = '"missing" is not a layer action'
		helpers.it("replaces the common one, even when it is refused", function()
			local result = Fixture.load_nav(Layers, "linux", nav)
			helpers.assert_eq(result.written, { nav = { KeyA = "nothing" } })
			helpers.assert_eq(result.layers.nav, { KeyA = { kind = "none", action = "nothing", repeatable = false } })
			helpers.assert_eq(result.errors, {
				{ code = "unknown_action", layer = "nav", section = "all", key = "KeyC", detail = missing },
				{ code = "unknown_action", layer = "nav", section = "linux", key = "KeyB", detail = missing },
				{ code = "unavailable_on_os", layer = "nav", section = "linux", key = "KeyC",
					detail = 'action "zoom" has no resolution on linux', reason_key = "why.zoom" },
			})
		end)
		helpers.it("changes nothing elsewhere", function()
			helpers.assert_eq(Fixture.load_nav(Layers, "windows", nav).written, { nav = { KeyA = "once", KeyB = "once" } })
		end)
	end)
end

local function register_text_forms(helpers, Layers)
	helpers.describe("layer binding: canonical text", function()
		for text, resolution in pairs({
			["none"] = { kind = "none", repeatable = false },
			["repeat_count:3"] = { kind = "repeat_count", count = 3 },
			["call:zoom"] = { kind = "call", handler = "zoom", repeatable = false },
			["call:zoom@repeat"] = { kind = "call", handler = "zoom", repeatable = true },
			["keystroke:End"] = keys({ { "End" } }),
			["keystroke:ctrl+shift+End,KeyB@repeat"] = keys({ { "ctrl", "shift", "End" }, { "KeyB" } }, "x", true),
		}) do
			helpers.it(text, function() helpers.assert_eq(Layers.format_resolution(resolution), text) end)
		end
		helpers.it("identifies an error by its five fields, the detail left out", function()
			helpers.assert_eq(Layers.error_signature({ code = "c", layer = "l", section = "s", key = "k", detail = "d", reason_key = "r" }),
				"c|l|s|k|r")
			helpers.assert_eq(Layers.error_signature({ code = "c", key = 3, detail = "d" }), "c|||3|")
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Layers = require("layouts.engine.layers.layers")
	register_resolutions(helpers, Layers)
	register_refusals(helpers, Layers)
	register_overrides(helpers, Layers)
	register_text_forms(helpers, Layers)
end

return M
