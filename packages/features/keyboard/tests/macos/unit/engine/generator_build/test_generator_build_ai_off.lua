--- tests/unit/keyboard/engine/generator_build/test_generator_build_ai_off.lua

--- ==============================================================================
--- MODULE: Keys Bound To An AI Action While The AI Is Off
--- DESCRIPTION:
--- A key or a chord of one keyboard may run an AI action. While the AI is off
--- nothing can run it, so the binding must be built as if it were not there and
--- the key reaches the application, as on Linux and Windows.
---
--- ROOT CAUSE ENCODED:
--- The rules were built whatever the switch said: the key typed the number of an
--- action that was then refused, and the application never saw the key.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

local FIELDS = require("keyboard.engine.runtime.defaults").tap_dance_fields
local SECOND, HOLD_AFTER = FIELDS.taps[2], FIELDS.holds[1] or FIELDS.holds[2]
local ENGINE, GATE = "ai.engine.prediction.engine", "shortcuts.engine.ai_actions"
local AI, PLAY = "llm_generate_prediction", "track_play"
local KEYS = { World.key("caps_lock", "Caps"), World.key("tab", "Tab key"), World.key("right_command", "Right Option") }
local PAD = "046d_c31c"
local ON_PAD = '{identifiers={{is_keyboard=true,product_id=49948,vendor_id=1133}},type="device_if"}'
-- What the first and the third of the relayed actions below type.
local NUMBER_0 = "left_control+left_option+f17 {repeat=false}, left_control+left_option+f17 {repeat=false}, left_control+left_option+f17 {repeat=false}"
local NUMBER_2 = "left_control+left_option+f17 {repeat=false}, left_control+left_option+f17 {repeat=false}, left_option+left_shift+f17 {repeat=false}"

--- The rules built for the pad, Tab and Caps Lock being a pair.
--- @param keys table Key id -> binding on the pad.
--- @param chords table|nil The pad's chords.
--- @param engine table|nil The prediction engine, nil while it never loaded.
--- @param spoil function|nil Called once the modules are fresh, before the build.
--- @return table lines
--- @return string logs
local function built(keys, chords, engine, spoil)
	local lines, logs = {}, nil
	helpers.with_fresh_modules({ ENGINE, GATE }, function()
		World.with(function(world)
			package.loaded[ENGINE] = engine
			require("keyboard.engine.runtime.relayed_actions").provide(function()
				return { get_hotstring_action_choices = function() return { { value = PLAY }, { value = AI }, { value = "screenshot" } } end }
			end)
			if spoil then spoil() end
			local result = world.build({ keys = KEYS, pairs = { World.pair("Pair", "tab", "caps_lock") }, state = World.state({
				tap_hold_config = { tab = { tap = "escape", hold = "cmd" }, caps_lock = { tap = "tab", hold = "layer" } },
				mod_combos_config = { Pair = { tap = "escape", combo = "tab" } },
				keyboards_apart = { [PAD] = { keys = keys, definitions = { World.key("pad_1", "Pad 1") }, chords = chords or {} } } }) })
			assert(result.rules, tostring(result.err))
			lines, logs = World.lines(result.rules), table.concat(world.logs, "\n")
		end)
	end)
	return lines, logs
end

--- The prediction engine with its switch.
local function ai(on) return { get_llm_enabled = function() return on end } end

--- One chord of the pad, Control and Tab.
local function chord(tap, name) return { name = name or "Ctrl+Tab", key_id = "tab", tap = tap, mods = { ctrl = true }, from = { key_code = "tab" } } end

--- The lines whose description starts with a name.
local function named(lines, name)
	local found = {}
	for _, line in ipairs(lines) do if line:sub(1, #name) == name then found[#found + 1] = line end end
	return found
end

helpers.describe("a key of one keyboard bound to an AI action, the AI off (karabiner-ai-off)", function()
	helpers.it("is built as the same key with nothing in that slot", function()
		for name, case in pairs({
			tap = { { tap = AI, hold = "shift" }, { tap = "none", hold = "shift" } },
			hold = { { tap = "copy", hold = AI }, { tap = "copy", hold = "none" } },
			both = { { tap = AI, hold = AI }, { tap = "none", hold = "none" } },
			["second tap"] = { { tap = "copy", hold = "none", [SECOND] = AI }, { tap = "copy", hold = "none" } },
			["hold after a tap"] = { { tap = "copy", hold = "none", [HOLD_AFTER] = AI }, { tap = "copy", hold = "none" } },
			["own delay"] = { { tap = AI, hold = "shift", timeout_ms = 350 }, { tap = "none", hold = "shift", timeout_ms = 350 } },
		}) do
			for _, key_id in ipairs({ "tab", "pad_1" }) do
				local off, logs = built({ [key_id] = case[1] }, nil, ai(false))
				helpers.assert_eq(off, (built({ [key_id] = case[2] }, nil, ai(false))), name .. " of " .. key_id)
				helpers.assert_true(logs:find(AI, 1, true) == nil, "a binding that waits for the AI is no mistake: " .. logs)
			end
		end
	end)

	helpers.it("types the key itself", function()
		World.expect(named(built({ tab = { tap = AI, hold = "none" } }, nil, ai(false)), "Tab key: passthrough"), {
			"Tab key: passthrough (variable tracked) [046d_c31c]\n  tab [any?] if " .. ON_PAD .. " -> @tab=1, tab | up: @tab=0",
		})
	end)

	helpers.it("adds no rule for a chord, which would take the keys and type nothing", function()
		local without = built({}, {}, ai(false))
		helpers.assert_eq((built({}, { chord(AI) }, ai(false))), without)
		local kept = built({}, { chord(AI), chord("copy", "Ctrl+Copy"), chord(AI, "Ctrl+Last") }, ai(false))
		helpers.assert_eq(kept, (built({}, { chord("copy", "Ctrl+Copy") }, ai(false))))
		helpers.assert_eq(#kept, #without + 1)
	end)

	helpers.it("is off too when no prediction engine ever loaded", function()
		helpers.assert_eq((built({ tab = { tap = AI, hold = "none" } }, { chord(AI) }, nil)),
			(built({ tab = { tap = "none", hold = "none" } }, {}, nil)))
	end)
end)

helpers.describe("what the AI switch leaves alone (karabiner-ai-off-others)", function()
	helpers.it("types the action's number while the AI is on", function()
		local lines = built({}, { chord(AI) }, ai(true))
		World.expect(named(lines, "Ctrl+Tab"), {
			"Ctrl+Tab: " .. AI .. " [046d_c31c]\n  tab [control! caps_lock?] if " .. ON_PAD .. " -> log(tab), " .. NUMBER_0 .. " | up: log(U:tab)",
		})
	end)

	helpers.it("keeps the number of every other action, on and off", function()
		for _, on in ipairs({ true, false }) do
			World.expect(named(built({}, { chord(AI), chord(PLAY, "Ctrl+Play") }, ai(on)), "Ctrl+Play"), {
				"Ctrl+Play: " .. PLAY .. " [046d_c31c]\n  tab [control! caps_lock?] if " .. ON_PAD .. " -> log(tab), " .. NUMBER_2 .. " | up: log(U:tab)",
			})
		end
	end)

	helpers.it("takes no binding away when the switch cannot be read, and says so", function()
		local keys, chords = { tab = { tap = AI, hold = "shift" } }, { chord(AI) }
		local on = built(keys, chords, ai(true))
		local raising, raised = built(keys, chords, { get_llm_enabled = function() error("no switch") end })
		helpers.assert_eq(raising, on)
		helpers.assert_contains(raised, "error karabiner.relayed_actions: The AI switch could not be read")
		local missing, unread = built(keys, chords, ai(false), function()
			package.preload[GATE] = function() error("no gate") end
		end)
		package.preload[GATE] = nil
		helpers.assert_eq(missing, on)
		helpers.assert_contains(unread, "error karabiner.relayed_actions: The AI switch could not be read")
	end)
end)
