--- tests/unit/layouts/engine/registry/test_emulation_source_keys.lua

--- ==============================================================================
--- MODULE: Layout Emulation, the keys of a layout source
--- DESCRIPTION:
--- The records of a layout source on the driver's side: the key a tap-hold
--- holds for the user joins every other press exactly as the hand's own would,
--- a callback of an earlier layout touches nothing of the next, and a reset or
--- a lost release leaves no modifier down. The table is the shared corpus'
--- emulation fixture (Tab holds Shift, Backslash Ctrl, Space a layer).
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.layouts.emulation_world")

local KEY, event = World.KEY, World.event

--- A running source with Tab held past its threshold.
local function under_shift(changes)
	local M, world = World.build_source(changes)
	local _, _, release = M.on_key(event("Tab"))
	world.now = 1000
	return M, world, release
end

local function virtual_cases()
	helpers.it("presses a key left to the system with the held modifier and the hand's own, in one order", function()
		local M, world = under_shift({ caps = true })
		helpers.assert_eq(M.on_key(event("F1", { altgr = true, meta = true, alt = true, ctrl = true })), true)
		helpers.assert_eq(world.take(), "key:alt+alt_right+control+meta+shift+F1", "Caps Lock is a lock, not a modifier")
		M.on_key(event("F1"))
		helpers.assert_eq(world.take(), "key:shift+F1")
	end)

	helpers.it("gives a chord and its shortcut letter the held Ctrl", function()
		local M, world = World.build_source()
		M.on_key(event("Backslash"))
		helpers.assert_eq(M.chord_key(event("KeyA")), nil, "no chord before the hold starts")
		helpers.assert_eq(M.owns_chord(event("KeyA")), false)
		world.now = 1000
		M.on_key(event("KeyA", { shift = true }))
		helpers.assert_eq(world.take(), "chord:ctrl+shift+a@30")
		helpers.assert_eq(M.chord_key(event("KeyA")), "a")
		helpers.assert_eq(M.owns_chord(event("KeyA")), true)
	end)

	helpers.it("types a character under the held Shift, never as a key the hand would hold", function()
		local M, world = under_shift({ steps = { A = { keycode = 30, mods = {} } } })
		local consumed, _, _, hold = M.on_key(event("KeyA"))
		helpers.assert_eq(consumed, true)
		helpers.assert_eq(hold, nil)
		helpers.assert_eq(world.take(), "type:A char:A@30")
	end)

	helpers.it("passes the key alone when it cannot be pressed under the held modifier", function()
		local M = under_shift({ pressable = false })
		local consumed, on_repeat = M.on_key(event("F1"))
		helpers.assert_eq(consumed, false)
		helpers.assert_eq(on_repeat, nil)
	end)

	helpers.it("repeats that key for itself alone, until a reload", function()
		local M, world = under_shift()
		local _, on_repeat = M.on_key(event("F1"))
		world.take()
		helpers.assert_eq(on_repeat(event("F1")), true)
		helpers.assert_eq(world.take(), "key:shift+F1")
		helpers.assert_eq(on_repeat(nil), false)
		helpers.assert_eq(on_repeat(event("KeyA")), false)
		world.active = false
		helpers.assert_eq(on_repeat(event("F1")), false, "a pause ends the repeats")
		world.active = true
		M.reload()
		helpers.assert_eq(on_repeat(event("F1")), false)
		helpers.assert_eq(world.take(), "")
	end)
end

local function hold_end_cases()
	helpers.it("holds the modifier through a dropped accent and leaves it up after a reset", function()
		for _, last in ipairs({ "reset", "reload" }) do
			local M, world = under_shift()
			M.on_key(event("F1"))
			world.take()
			helpers.assert_eq(M.drop_pending_dead_key(), false)
			helpers.assert_eq(M.on_key(event("F1")), true)
			M[last]()
			world.take()
			helpers.assert_eq(M.on_key(event("F1")), false, last)
			helpers.assert_eq(world.take(), "", last)
		end
	end)

	helpers.it("starts again with no modifier held", function()
		local M, world = under_shift()
		M.on_key(event("F1"))
		M._reset_for_test()
		M.init(World.deps(world))
		M.reload()
		world.take()
		helpers.assert_eq(M.on_key(event("F1")), false)
		helpers.assert_eq(world.take(), "")
	end)

	helpers.it("lifts the modifier with its key", function()
		local M, world, release = under_shift()
		M.on_key(event("F1"))
		helpers.assert_eq(release({ code = KEY.Tab, value = 0 }), true)
		world.take()
		helpers.assert_eq(M.on_key(event("F1")), false)
		helpers.assert_eq(M.on_key(event("KeyA")), true)
		helpers.assert_eq(world.take(), "type:a char:a@30")
	end)
end

local function output_cases()
	helpers.it("ends the layout's pending accent before a text of the source", function()
		local M, world = World.build_source()
		M.on_key(event("BracketLeft"))
		M.on_key(event("Insert"))
		helpers.assert_eq(M.on_key(event("KeyA")), true)
		helpers.assert_eq(world.take(), "type:^あ char:^@30 char:あ@30")
	end)

	helpers.it("drops the layout's pending accent when the source presses a key", function()
		local M, world = World.build_source()
		M.on_key(event("BracketLeft"))
		helpers.assert_eq(M.on_key(event("KeyX")), true)
		helpers.assert_eq(world.take(), "key:Escape")
		M.on_key(event("KeyA"))
		helpers.assert_eq(world.take(), "type:a char:a@30", "no circumflex lands on the next letter")
	end)

	helpers.it("lets a key through when its output fails, a text as a key", function()
		local M, world = World.build_source({ pressable = false, typable = false })
		local consumed, on_repeat, release = M.on_key(event("KeyX"))
		helpers.assert_eq({ consumed, on_repeat == nil, release == nil }, { false, true, true })
		helpers.assert_eq(world.errors, 1)
		M.on_key(event("Insert"))
		world.take()
		helpers.assert_eq(M.on_key(event("KeyA")), false)
		helpers.assert_eq(world.take(), "type:あ", "the character path hears of nothing")
	end)

	helpers.it("reads Caps Lock, so a layer that excludes it leaves the key to the keylayout", function()
		local M, world = World.build_source({ caps = true })
		M.on_key(event("KeyX"))
		helpers.assert_true(world.take():find("Escape", 1, true) == nil)
	end)

	helpers.it("reads the text typed before at each press and each repeat", function()
		local M, world = World.build_source({ source = World.composed("_generated/context_emulation.json"), before = "book" })
		local consumed, on_repeat = M.on_key(event("IntlBackslash"))
		helpers.assert_eq(consumed, true)
		world.before = "sea"
		helpers.assert_eq(on_repeat(event("IntlBackslash")), true)
		helpers.assert_eq(world.take(), "type:k char:k@86 type:a char:a@86")
	end)
end

local function repeat_cases()
	helpers.it("repeats a source key for itself alone, under what the hand now holds", function()
		local M, world = World.build_source()
		local _, on_repeat = M.on_key(event("Home"))
		helpers.assert_eq(world.take(), "key:End")
		helpers.assert_eq(on_repeat(event("Home", { shift = true })), true)
		helpers.assert_eq(on_repeat({ code = KEY.Home }), true, "a repeat that names no modifier has none")
		helpers.assert_eq(world.take(), "key:shift+End key:End")
		helpers.assert_eq(on_repeat(nil), false)
		helpers.assert_eq(on_repeat(event("KeyA")), false)
		world.pressable = false
		helpers.assert_eq(on_repeat(event("Home")), false, "a repeat that could not be pressed is no output")
		world.pressable = true
		world.take()
		M.reload()
		helpers.assert_eq(on_repeat(event("Home")), false)
		helpers.assert_eq(world.take(), "")
	end)

	helpers.it("repeats under a modifier a tap-hold started to hold since", function()
		local M, world = World.build_source()
		local _, on_repeat = M.on_key(event("Home"))
		M.on_key(event("Tab"))
		world.now = 1000
		M.on_key(event("F1"))
		world.take()
		helpers.assert_eq(on_repeat(event("Home")), true)
		helpers.assert_eq(world.take(), "key:shift+End")
	end)

	helpers.it("swallows the repeats of a tap-hold", function()
		local M, world = World.build_source()
		local _, on_repeat, release = M.on_key(event("Space"))
		helpers.assert_eq(on_repeat(event("Space")), true)
		helpers.assert_eq(world.take(), "")
		release({ code = KEY.Space })
		world.take()
		helpers.assert_eq(on_repeat(event("Space")), true, "one late repeat starts no new hold")
		world.now = 1000
		helpers.assert_eq(M.on_key(event("F1")), false)
	end)
end

local function release_cases()
	helpers.it("types a tap at its release, credited to the released key", function()
		local M, world = World.build_source()
		local consumed, _, release = M.on_key(event("Space"))
		helpers.assert_eq(consumed, true)
		world.now = 100
		helpers.assert_eq(release({ code = KEY.Space, value = 0 }), true)
		helpers.assert_eq(world.take(), "type:  char: @57")
		_, _, release = M.on_key(event("Space"))
		helpers.assert_eq(release(), true, "a release without a detail is the pressed key's")
		helpers.assert_eq(world.take(), "type:  char: @57")
	end)

	helpers.it("settles a release that never came before the next press of the key", function()
		local M, world = World.build_source()
		M.on_key(event("Space"))
		world.now = 100
		local _, _, release = M.on_key(event("Space"))
		helpers.assert_eq(world.take(), "type:  char: @57", "the lost tap")
		world.now = 150
		release({ code = KEY.Space })
		helpers.assert_eq(world.take(), "type:  char: @57", "and the new one")
	end)

	helpers.it("takes the release of a press made before a reload, without its output", function()
		local M, world = World.build_source()
		local _, _, release = M.on_key(event("Space"))
		M.reload()
		M.on_key(event("Space"))
		helpers.assert_eq(release({ code = KEY.Space }), true)
		helpers.assert_eq(world.take(), "")
	end)
end

local function modifier_key_cases()
	--- Neo 2's table holds Mod3 on Caps Lock and Mod4 on AltGr.
	local function neo() return World.build_source({ source = World.composed("_generated/neo2_emulation.json") }) end

	helpers.it("takes Caps Lock and AltGr only where the source holds a modifier on them", function()
		local M = neo()
		for _, code in ipairs({ "CapsLock", "AltRight" }) do
			helpers.assert_eq(M.holds_modifier_key(code), true, code)
			local receipt = M.on_held_modifier_key({ code = KEY[code] })
			helpers.assert_eq(receipt.consume, true, code)
			helpers.assert_eq(receipt.release_callback({ code = KEY[code] }), true, code)
		end
		helpers.assert_eq(M.holds_modifier_key("KeyA"), false)
		helpers.assert_eq(M.on_held_modifier_key(nil), nil)
		helpers.assert_eq(M.on_held_modifier_key(event("IntlBackslash")), nil, "the hook gives that key no role of its own")
		local plain = World.build_source()
		helpers.assert_eq(plain.holds_modifier_key("CapsLock"), false)
		helpers.assert_eq(plain.on_held_modifier_key(event("CapsLock")), nil)
		local without = World.build({ ergopti_base = true, ergopti_variant = "ergopti" })
		helpers.assert_eq(without.holds_modifier_key("CapsLock"), false)
		helpers.assert_eq(without.on_held_modifier_key(event("CapsLock")), nil)
	end)

	helpers.it("leaves them their role in a pause, but keeps one it already holds", function()
		local M, world = neo()
		world.active = false
		helpers.assert_eq(M.on_held_modifier_key(event("CapsLock")), nil)
		world.active = true
		M.on_held_modifier_key(event("CapsLock"))
		world.active = false
		helpers.assert_eq((M.on_held_modifier_key(event("CapsLock")) or {}).consume, true)
	end)
end

helpers.describe("layout emulation: a modifier a tap-hold holds", virtual_cases)
helpers.describe("layout emulation: the end of a held modifier", hold_end_cases)
helpers.describe("layout emulation: the outputs of a layout source", output_cases)
helpers.describe("layout emulation: the repeats of a source key", repeat_cases)
helpers.describe("layout emulation: the releases of a source key", release_cases)
helpers.describe("layout emulation: Caps Lock and AltGr of a layout source", modifier_key_cases)
