--- tests/unit/platform/input/synthetic_input/batches/test_refused_emission_errors.lua

--- ==============================================================================
--- MODULE: What A Refused Emission Says
--- DESCRIPTION:
--- The error a producer gets opens with what was refused, in a callback as
--- outside one. When its transaction cannot even be canceled, the log names the
--- kind of output that stayed open.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local ADAPTER = "adapters.synthetic_input."
local BROKEN_TEXT = "a\xff"

local function raises(text) return function() error(text, 0) end end

--- Each refusal: the call, what its error opens with, the kind of output, and
--- the step that fails when the arguments are right.
local REFUSALS = {
	["a delay out of range"] = { name = "emit_key_stroke", args = { {}, "a", 5 }, kind = "key-stroke",
		opens = ADAPTER .. "emit_key_stroke: delay must be in" },
	["a loopback delay out of range"] = { name = "emit_loopback_key_stroke", args = { {}, "a", 5 },
		kind = "loopback key-stroke", opens = ADAPTER .. "emit_loopback_key_stroke: delay must be in" },
	["a key that is none"] = { name = "emit_key_stroke", args = { {}, {} }, kind = "key-stroke",
		opens = ADAPTER .. "keyStroke: key must be a string or number" },
	["a key nobody can queue"] = { name = "emit_key_stroke", args = { {}, "a" }, kind = "key-stroke",
		opens = "no queue", outside = true, step = "dispatch" },
	["a text that is none"] = { name = "emit_key_strokes", args = { 5 }, kind = "key-strokes",
		opens = ADAPTER .. "emit_key_strokes: value must be a string" },
	["a text nobody can build"] = { name = "emit_key_strokes", args = { "a" }, kind = "key-strokes",
		opens = "no text", step = "keyStrokes" },
	["a text nobody can queue"] = { name = "emit_key_strokes", args = { "a" }, kind = "key-strokes",
		opens = "no queue", outside = true, step = "dispatch" },
}

--- Makes one refused call, in a callback or outside.
--- @return boolean accepted
--- @return any failure
local function refuse(world, refusal, inside)
	if refusal.step then world.input[refusal.step] = raises(refusal.opens) end
	if inside then world.input.enter_callback() end
	local accepted, failure = pcall(world.input[refusal.name], table.unpack(refusal.args))
	if inside then world.input.abort_callback() end
	return accepted, failure
end

--- What an error says before a text, and how many source positions that is.
local function opening(failure, text)
	local at = tostring(failure):find(text, 1, true)
	local before = at and tostring(failure):sub(1, at - 1) or tostring(failure)
	local rest, positions = before:gsub("[^\n:]+:%d+: ", "")
	return rest, positions
end

--- Runs a case for every refusal, in a callback and outside.
local function each_refusal(check)
	for name, refusal in pairs(REFUSALS) do
		for _, inside in ipairs(refusal.outside and { false } or { false, true }) do
			Batches.run(function(world) check(world, refusal, inside, name .. (inside and ", in a callback" or "")) end)
		end
	end
end

helpers.describe("synthetic input batches: the error of a refused emission", function()
	helpers.it("opens with what was refused", function()
		each_refusal(function(world, refusal, inside, name)
			local accepted, failure = refuse(world, refusal, inside)
			helpers.assert_eq(accepted, false, name)
			local rest, positions = opening(failure, refusal.opens)
			helpers.assert_eq(rest, "", name)
			-- Lua may say where a refusal was raised; saying it again hides the text.
			helpers.assert_true(positions <= (refusal.step and 0 or 1), name .. ": " .. tostring(failure):sub(1, 200))
		end)
	end)
end)

helpers.describe("synthetic input batches: a refused emission that cannot be canceled", function()
	helpers.it("is named in the log by its kind of output", function()
		each_refusal(function(world, refusal, inside, name)
			world.input.cancel = raises("no cancel")
			refuse(world, refusal, inside)
			world.settle()
			world.assert_one_line("error", "Cannot cancel failed " .. refusal.kind .. " transaction - no cancel", name)
		end)
	end)

	helpers.it("is named as well when only its text was refused", function()
		Batches.run(function(world)
			world.input.cancel = raises("no cancel")
			helpers.assert_eq(world.input.emit_key_strokes(BROKEN_TEXT), false)
			world.settle()
			world.assert_one_line("error", "Cannot cancel failed key-strokes transaction - no cancel", "outside a callback")
		end)
	end)
end)
