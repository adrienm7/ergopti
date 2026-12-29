--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_refusal_paths.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcut Early Refusals
--- DESCRIPTION:
--- A press already withdrawn is refused before any proof is asked for, a
--- malformed file is refused by name, and a chord follows the catalogue's key
--- name while an old one of a dropped slot runs nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local SLOT = "physical_ctrl_KeyJ"

local function gates()
	return { paused = function() return false end, inhibited = function() return false end }
end





-- ====================================
-- ====================================
-- ======= 1/ Withdrawn presses =======
-- ====================================
-- ====================================

helpers.describe("keyboard shortcuts: a press withdrawn before any proof", function()
	local function armed(scenario)
		desk.run({ store = { [SLOT] = "copy" } }, function(subject, ctx)
			subject.configure_star_slot(gates())
			helpers.assert_eq(subject.start(), true)
			local _, receipt = ctx.physical.admitted()
			ctx.consulted = {}
			scenario(subject, ctx, ctx.physical, receipt)
		end)
	end

	for label, withdraw in pairs({
		["a lifecycle reset"] = function(subject) subject.release_pause_admission() end,
		["a new configuration"] = function(subject) subject.configure_star_slot(gates()) end,
	}) do
		helpers.it("asks no proof for a receipt overtaken by " .. label, function()
			armed(function(subject, ctx, spec, receipt)
				withdraw(subject)
				ctx.consulted = {}
				helpers.assert_eq(spec.admitted(receipt), false)
				helpers.assert_eq(ctx.consulted, {})
			end)
		end)
	end

	helpers.it("asks nothing past the parameter capture while an assignment is saved", function()
		armed(function(subject, ctx, spec)
			local seen
			ctx.on.publish = function()
				ctx.consulted = {}
				local admitted = spec.admitted()
				seen = { admitted, ctx.consulted }
				ctx.consulted = {}
			end
			subject.set_action("secondary_a", "cut")
			helpers.assert_eq(seen, { false, { "capture_parameters" } })
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ File and keys =======
-- ================================
-- ================================

helpers.describe("keyboard shortcuts: file and key names", function()
	helpers.it("refuses a file it cannot parse, by name", function()
		desk.run(nil, function(subject)
			local Writer = require("core.text.engine.toml_codec.writer")
			local real = Writer.read_classified
			Writer.read_classified = function() return "[[[", "ok" end
			local ok, detail = pcall(subject.get_owned_config_paths)
			Writer.read_classified = real
			helpers.assert_eq(ok, false)
			desk.contains(tostring(detail), "keyboard configuration is malformed")
		end)
	end)

	helpers.it("claims several physical keys as one gapless list", function()
		desk.run({ store = { physical_ctrl_KeyJ = "copy", physical_alt_KeyQ = "cut" } }, function(subject, ctx)
			subject.configure_star_slot(gates())
			helpers.assert_eq(subject.start(), true)
			local seen = {}
			for index, row in ipairs(ctx.claims) do seen[index] = row.binding_id end
			table.sort(seen)
			helpers.assert_eq(seen, { "keyboard__physical_alt_KeyQ", "keyboard__physical_ctrl_KeyJ" })
		end)
	end)

	helpers.it("binds the chord name the catalogue gives a key", function()
		desk.run({ store = { alt_odd = "copy" }, keys = { { id = "odd", chord_key = "f13" } } },
			function(subject, ctx)
				helpers.assert_eq(subject.start(), true)
				helpers.assert_eq(ctx.binds[#ctx.binds].chord, "Alt+F13")
			end)
	end)

	helpers.it("runs nothing for an old chord of a slot the new file no longer assigns", function()
		desk.run({ store = { primary_odd_one = "copy" } }, function(subject, ctx)
			subject.start()
			local press = ctx.binds[1].callback
			subject.stop()
			helpers.assert_eq(subject.start({ shortcuts = { keyboard = {} } }), true)
			helpers.assert_eq(press(), false)
			helpers.assert_eq(#ctx.executed, 0)
		end)
	end)
end)

return true
