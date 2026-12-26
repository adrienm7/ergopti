--- tests/unit/keyboard/test_typing_roll_proof.lua

--- ==============================================================================
--- MODULE: The Proof a Typing Roll Is Kept Under
--- DESCRIPTION:
--- A typing key with a hold keeps its press, and the next one, until their
--- releases say which came first. The engine may keep them only while the
--- configuration proves itself with the very functions it first gave. Without
--- that proof the key is typed at once, never kept; and a proof lost while a key
--- is kept gives every press back instead of deciding for the user.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.combination_engine_fixture")

local DOWN = 1
local KEY_A = 30

local function yes() return true end

--- A session with Space typed or held, whose owner proves itself with `capture`.
local function session(capture)
	local state
	local rolls = { current = yes, capture_tap = function() return nil end }
	rolls.capture_runtime = function() return capture(state) end
	state = Fixture.new({ tap_holds = { space = { hold_modifier = "shift", time_activation_seconds = 0.3 } },
		roll_keys = { "space" }, buffered = true })
	state.rolls = rolls
	state.native = state.module.new(state.base, state.options, state.buffered, nil, rolls)
	return state
end

--- What Space's press does: kept, or typed at once.
local function space(state)
	return (state:send("space", DOWN, 0)) == "" and "kept" or "typed"
end




helpers.describe("typing roll: a key is kept only under a proof", function()

	helpers.it("keeps the key under a proof that holds", function()
		helpers.assert_eq(space(session(function() return { current = yes, sealed = yes } end)), "kept")
	end)

	for name, capture in pairs({
		["no proof"] = function() return nil end,
		["a proof that is a text"] = function() return "proof" end,
		["a proof that is a number"] = function() return 1 end,
		["a proof thrown as an error"] = function() error({ current = yes, sealed = yes }) end,
		["a proof with no current state"] = function() return { sealed = yes } end,
		["a proof with no sealed state"] = function() return { current = yes } end,
		["a proof that is not current"] = function() return { current = function() return false end, sealed = yes } end,
		["a proof that answers something else"] = function() return { current = function() return 1 end, sealed = yes } end,
		["a proof that raises"] = function() return { current = function() error(true) end, sealed = yes } end,
	}) do
		helpers.it("types the key at once with " .. name, function()
			helpers.assert_eq(space(session(capture)), "typed")
		end)
	end

	for _, field in ipairs({ "current", "sealed" }) do
		helpers.it("types the key at once when asking the proof replaces its " .. field .. " function", function()
			helpers.assert_eq(space(session(function()
				local proof = { sealed = yes }
				proof.current = function()
					proof[field] = function() return true end
					return true
				end
				return proof
			end)), "typed")
		end)
	end

end)




helpers.describe("typing roll: a proof lost while a key is kept", function()

	--- Space kept, then the proof changed, then A struck. Returns whether the
	--- roll went on, and how many times the first functions were asked since.
	local function after(change)
		local proof, asked = nil, 0
		local state = session(function()
			proof = {}
			proof.current = function() asked = asked + 1; return true end
			proof.sealed = proof.current
			return proof
		end)
		assert(space(state) == "kept", "Space must be kept first")
		asked = 0
		change(proof)
		local text, _, frame = state:send(KEY_A, DOWN, 10)
		return frame == nil and text == "", asked, frame, state
	end

	helpers.it("goes on while the proof is the same", function()
		helpers.assert_true((after(function() end)))
	end)

	for _, field in ipairs({ "current", "sealed" }) do
		helpers.it("gives the presses back when the " .. field .. " function was replaced", function()
			local went_on, asked, frame, state = after(function(proof) proof[field] = function() return true end end)
			helpers.assert_eq(went_on, false)
			helpers.assert_eq(asked, 0, "a replaced proof is not asked")
			helpers.assert_true(frame.replay, "A is typed after them")
			helpers.assert_eq(#frame.orphans, 1)
			helpers.assert_eq(frame.orphans[1], state.tokens[1], "Space was the press it kept")
		end)

		helpers.it("does not let a replaced " .. field .. " function put itself back", function()
			local proof, armed = nil, false
			local state = session(function()
				proof = { sealed = yes }
				local originals
				proof.current = function()
					if armed then proof[field] = originals[field] end
					return true
				end
				originals = { current = proof.current, sealed = proof.sealed }
				return proof
			end)
			helpers.assert_eq(space(state), "kept")
			armed, proof[field] = true, function() return true end
			local _, _, frame = state:send(KEY_A, DOWN, 10)
			helpers.assert_true(frame ~= nil and frame.owned, "the roll is given up")
		end)
	end

end)
