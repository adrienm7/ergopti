--- tests/unit/keyboard/engine/generator/test_capsword_pair_setting.lua

--- ==============================================================================
--- MODULE: Generator CapsWord Follows the Pair's Setting
--- DESCRIPTION:
--- Left Command then Caps Lock, and right Command held as AltGr then Caps Lock,
--- are pairs the user assigns. capsword.json carried two fixed rules that turned
--- CapsWord on for any key holding the layer or right Option, ahead of every
--- pair: « none » never freed the key, and the recommended "delete the next
--- word" of right Command never ran. The pair's own setting decides now, and a
--- pair that deletes keeps CapsWord on. The real generator builds the rules
--- from the shipped catalogues and the Karabiner v16 model replays them.
--- ==============================================================================

local helpers        = require("tests.helpers")
local RealRules = require("tests.support.generator_real_rules")

--- How many times the engine posted a key code.
local function posted(engine, key_code)
	local count = 0
	for _, emission in ipairs(engine:emissions()) do
		if emission.key_code == key_code and emission.phase ~= "up" then count = count + 1 end
	end
	return count
end

local NONE = { combo = "none", tap = "none", hold = "none" }
-- The two pairs whose first key, held as shipped, met a fixed rule.
local PAIRS = { { id = "lcmd_caps", first = "left_command" }, { id = "rcmd_caps", first = "right_command" } }

helpers.describe("Generator: the pair's setting decides what Caps Lock does under its first key", function()
	helpers.it("(capsword-pair-setting) « none » starts no CapsWord", function()
		for _, pair in ipairs(PAIRS) do
			local engine = RealRules.engine({ [pair.id] = NONE })
			engine:down(pair.first)
			engine:down("caps_lock")
			helpers.assert_eq(engine:variable(RealRules.CAPSWORD) or 0, 0, pair.id)
		end
	end)

	helpers.it("(capsword-pair-setting) another action runs instead of CapsWord", function()
		for _, pair in ipairs(PAIRS) do
			local engine = RealRules.engine({ [pair.id] = { combo = "none", tap = "return", hold = "none" } })
			engine:down(pair.first)
			engine:clear()
			engine:down("caps_lock")
			helpers.assert_true(posted(engine, "return_or_enter") > 0, pair.id .. " runs its own tap")
			helpers.assert_eq(engine:variable(RealRules.CAPSWORD) or 0, 0, pair.id)
		end
	end)

	helpers.it("(capsword-pair-setting) the recommended pairs: left Command starts CapsWord, right Command deletes", function()
		local engine = RealRules.engine({})
		engine:down("left_command")
		engine:down("caps_lock")
		helpers.assert_eq(engine:variable(RealRules.CAPSWORD), 1, "left Command then Caps Lock")

		engine = RealRules.engine({})
		engine:down("right_command")
		engine:clear()
		engine:down("caps_lock")
		helpers.assert_true(posted(engine, "delete_forward") > 0, "right Command then Caps Lock deletes the next word")
		helpers.assert_eq(engine:variable(RealRules.CAPSWORD) or 0, 0, "and starts no CapsWord")
	end)

	helpers.it("(capsword-pair-setting) a pair that deletes works while CapsWord is on, and keeps it on", function()
		local engine = RealRules.engine({})
		engine:down("left_command")
		engine:down("caps_lock")
		engine:up("caps_lock", true)
		engine:up("left_command", false)
		helpers.assert_eq(engine:variable(RealRules.CAPSWORD), 1)
		engine:down("right_command")
		engine:clear()
		engine:down("caps_lock")
		helpers.assert_true(posted(engine, "delete_forward") > 0, "the deletion runs")
		helpers.assert_eq(engine:variable(RealRules.CAPSWORD), 1, "CapsWord stays on")
	end)
end)

helpers.describe("Generator: the pair's setting decides for every key that can hold", function()
	helpers.it("(capsword-pair-setting) Caps Lock alone, and the pair that starts CapsWord, still end it", function()
		for _, first in ipairs({ "", "left_command" }) do
			local engine = RealRules.engine({})
			engine:down("left_command")
			engine:down("caps_lock")
			engine:up("caps_lock", true)
			engine:up("left_command", false)
			helpers.assert_eq(engine:variable(RealRules.CAPSWORD), 1)
			if first ~= "" then engine:down(first) end
			engine:down("caps_lock")
			helpers.assert_eq(engine:variable(RealRules.CAPSWORD), 0, "ended by Caps Lock " .. first)
		end
	end)

	helpers.it("(capsword-pair-setting) the pair the migration gives native right Option starts CapsWord, « none » does not", function()
		-- v30_to_v31 writes it for a Mac without tap-holds, where the key is AltGr by itself.
		for tap, expected in pairs({ capsword = 1, none = 0 }) do
			local engine = RealRules.engine({ ropt_caps = { combo = "none", tap = tap, hold = "none" } }, nil, true)
			engine:down("right_option")
			engine:down("caps_lock")
			helpers.assert_eq(engine:variable(RealRules.CAPSWORD) or 0, expected, tap)
		end
	end)

	helpers.it("(capsword-pair-setting) a layer or AltGr the user moved to another key follows that key's pair", function()
		for _, hold in ipairs({ "layer", "altgr" }) do
			local engine = RealRules.engine({ lopt_caps = NONE }, { left_option = { tap = "none", hold = hold } })
			engine:down("left_option")
			engine:down("caps_lock")
			helpers.assert_eq(engine:variable(RealRules.CAPSWORD) or 0, 0, "left Option held as " .. hold)
		end
	end)
end)
