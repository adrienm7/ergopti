--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_unexpected_answers.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcuts And Unexpected Port Answers
--- DESCRIPTION:
--- A manifest slot with no chord, a proof that is not a function, a proof that
--- fails once between two checks and an unreadable catalogue are each refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")
local ConfigKeys = require("settings._generated.keys")

local SLOT = "physical_ctrl_KeyJ"

local function gates(ctx)
	return {
		paused = function() return false end,
		inhibited = function()
			ctx.hook("inhibited")
			return false
		end,
	}
end

--- Starts one physical slot with the ★ gates configured.
local function armed(scenario)
	desk.run({ store = { [SLOT] = "copy" } }, function(subject, ctx)
		subject.configure_star_slot(gates(ctx))
		helpers.assert_eq(subject.start(), true)
		ctx.consulted, ctx.on = {}, {}
		scenario(subject, ctx, ctx.physical)
	end)
end





-- ===============================
-- ===============================
-- ======= 1/ Press proofs =======
-- ===============================
-- ===============================

helpers.describe("keyboard shortcuts: a proof that does not hold", function()
	helpers.it("refuses a receipt that is not one", function()
		armed(function(_, _, spec)
			helpers.assert_eq(spec.admitted(7), false)
		end)
	end)

	helpers.it("refuses a parameter proof that is not a function", function()
		armed(function(_, _, spec)
			package.loaded["gestures.engine.actions"].capture_parameter_delivery_guard = function()
				return setmetatable({}, { __call = function() return true end })
			end
			helpers.assert_eq(spec.admitted(), false)
		end)
	end)

	helpers.it("refuses a proof that fails once right after the inhibition gate", function()
		armed(function(_, ctx, spec)
			local fail = false
			ctx.on.inhibited = function() fail = true end
			ctx.on.parameters = function()
				ctx.parameters_answer = not fail
				fail = false
			end
			helpers.assert_eq(spec.admitted(), false)
		end)
	end)

	helpers.it("runs nothing when the last proof before the action fails", function()
		armed(function(_, ctx, spec)
			local _, receipt = spec.admitted()
			local proofs = 0
			ctx.on.parameters = function() proofs = proofs + 1 end
			helpers.assert_eq(spec.execute(SLOT, "copy", receipt), true)
			local last, seen = proofs, 0
			ctx.on.parameters = function()
				seen = seen + 1
				ctx.parameters_answer = seen ~= last
			end
			helpers.assert_eq(spec.execute(SLOT, "copy", receipt), false)
			helpers.assert_eq(#ctx.executed, 1)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Catalogue =======
-- ============================
-- ============================

helpers.describe("keyboard shortcuts: slots and catalogue that cannot be used", function()
	helpers.it("keeps a manifest slot with no chord waiting, never bound", function()
		desk.run(nil, function(subject, ctx)
			package.loaded["menu.engine.manifest_reader"].features = function()
				return { { section = ConfigKeys.KEY.SHORTCUTS_KEYBOARD, id = "mystery_a", default = "copy" } }
			end
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(subject.pending_slots(), { mystery_a = "it has no valid chord mapping" })
			helpers.assert_eq(#ctx.binds, 0)
			helpers.assert_true(desk.logged(ctx, "error: Slot 'mystery_a' has no valid chord mapping."))
		end)
	end)

	helpers.it("answers a modifier list and a key, both nil for an unknown slot", function()
		desk.run(nil, function(subject)
			helpers.assert_eq(select("#", subject.get_slot_chord(5)), 2)
			helpers.assert_eq(select("#", subject.get_slot_chord("mystery_a")), 2)
		end)
	end)

	for label, raw in pairs({ ["is missing"] = false, ["has no key list"] = "{\"x\":1}" }) do
		helpers.it("reports once a catalogue that " .. label .. ", with no decoder noise", function()
			helpers.with_fresh_modules({ "core.fs.adapters.json_codec" }, function()
				desk.run({ catalogue_raw = raw }, function(subject, ctx)
					helpers.assert_eq(pcall(subject.available_slots, "secondary_"), false)
					helpers.assert_true(desk.logged(ctx, "Shared key catalogue unreadable"))
					helpers.assert_eq(desk.logged(ctx, "decode() failed"), false)
				end)
			end)
		end)
	end
end)
