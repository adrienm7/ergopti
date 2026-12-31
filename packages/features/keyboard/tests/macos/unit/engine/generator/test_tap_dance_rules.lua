--- tests/unit/keyboard/engine/generator/test_tap_dance_rules.lua

--- ==============================================================================
--- MODULE: Tap Dance In Generated Karabiner Rules
--- DESCRIPTION:
--- Generates the rules of a key with a tap dance, plays every scenario of the
--- cross-driver corpus on them through the pinned Karabiner model, and compares
--- what an application reads with what the shared decision machine decides at
--- the same instants: the same taps, in the same order around the other keys,
--- under the same held modifiers. What Karabiner decides at another instant is
--- pinned apart, in test_tap_dance_instants.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Corpus = require("tests.support.keyboard.engine.tap_dance_corpus")
local Rig = require("tests.support.keyboard.engine.tap_dance_rig")

helpers.describe("the macOS tap dance decides as the shared machine", function()
	Corpus.declare("tap-dance-rules", Rig.engine_of, "abcdef")
end)
