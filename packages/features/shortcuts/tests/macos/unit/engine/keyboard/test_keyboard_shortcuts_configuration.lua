--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_configuration.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcut Configuration Intake
--- DESCRIPTION:
--- What the file and a staged candidate are turned into: owned paths, intent
--- and claims, outdated entries named once, and a candidate with anything wrong
--- refused whole.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local function candidate(keyboard)
	return { shortcuts = { keyboard = keyboard } }
end

local function refusal(ctx)
	for _, line in ipairs(ctx.logs) do
		if line:find("^error: Keyboard candidate was refused: ") then return line end
	end
end





-- ==============================
-- ==============================
-- ======= 1/ A candidate =======
-- ==============================
-- ==============================

helpers.describe("keyboard shortcut candidate", function()
	helpers.it("replaces the live assignments without saving or binding", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
			helpers.assert_eq(subject.apply_configuration(candidate({ secondary_b = "paste" })), true)
			helpers.assert_eq(subject.get_action("secondary_b"), "paste")
			helpers.assert_eq(subject.get_action("secondary_a"), "none")
			helpers.assert_eq(subject.get_assignments().secondary_b, "paste")
			helpers.assert_eq(ctx.writes, 0)
			helpers.assert_eq(#ctx.binds, 0)
		end)
	end)

	for message, bad in pairs({
		["shortcuts must be a table"] = { shortcuts = 5 },
		["keyboard assignments must be a table"] = { shortcuts = { keyboard = "x" } },
		["keyboard candidate contains an invalid action"] = candidate({ secondary_a = "gone" }),
		["physical keyboard candidate contains an invalid slot"] = candidate({ physical_nowhere = "copy" }),
	}) do
		helpers.it("is refused whole: " .. message, function()
			desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
				helpers.assert_eq(subject.get_action("secondary_a"), "copy")
				helpers.assert_eq(subject.apply_configuration(bad), false)
				desk.contains(refusal(ctx), message)
				helpers.assert_eq(subject.get_action("secondary_a"), "copy")
				helpers.assert_eq(subject.apply_configuration(candidate({})), true, "not left locked")
			end)
		end)
	end

	helpers.it("accepts claims only for slots this driver owns", function()
		desk.run(nil, function(subject, ctx)
			for message, claims in pairs({
				["keyboard raw claims must be a table"] = 5,
				["keyboard raw claim is not owned"] = { secondary_nothing = true },
			}) do
				ctx.logs = {}
				helpers.assert_eq(subject.apply_configuration(candidate({}), claims), false)
				desk.contains(refusal(ctx), message)
			end
			ctx.logs = {}
			helpers.assert_eq(subject.apply_configuration(candidate({}), { secondary_b = "yes" }), false)
			desk.contains(refusal(ctx), "keyboard raw claim is not owned")
			helpers.assert_eq(subject.apply_configuration(candidate({ secondary_a = "copy" }),
				{ secondary_a = true, secondary_b = true }), true)
			local actions, claimed = subject.get_configuration_intent()
			helpers.assert_eq(actions, { secondary_a = "copy" })
			helpers.assert_eq(claimed, { secondary_a = true, secondary_b = true })
			actions.secondary_a = "changed"
			helpers.assert_eq(subject.get_action("secondary_a"), "copy", "the intent is a copy")
		end)
	end)
end)

helpers.describe("keyboard shortcut candidate, continued", function()
	helpers.it("is not staged while anything is live", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
			helpers.assert_eq(subject.apply_configuration("text"), false)
			subject.start()
			helpers.assert_eq(subject.apply_configuration(candidate({})), false)
			ctx.unbind_refuses = true
			subject.stop()
			helpers.assert_eq(subject.apply_configuration(candidate({})), false, "a held chord remains")
			ctx.unbind_refuses = false
			subject.stop()
			helpers.assert_eq(subject.apply_configuration(candidate({})), true)
		end)
	end)

	helpers.it("is not staged while a start is in progress", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
			local during
			ctx.on.config_path = function()
				ctx.on.config_path = nil
				during = subject.apply_configuration(candidate({}))
			end
			subject.start()
			helpers.assert_eq(during, false)
		end)
	end)

	for _, owner in ipairs({ "physical_stop_refuses", "star_stop_refuses" }) do
		helpers.it("is not staged while " .. owner, function()
			desk.run({ store = { physical_ctrl_KeyJ = "copy" } }, function(subject, ctx)
				subject.configure_star_slot({ paused = function() return false end,
					inhibited = function() return false end })
				subject.start()
				subject.stop()
				ctx[owner] = true
				helpers.assert_eq(subject.apply_configuration(candidate({})), false)
				ctx[owner] = false
				helpers.assert_eq(subject.apply_configuration(candidate({})), true)
			end)
		end)
	end

	helpers.it("waits for a registration in flight", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
			subject.start()
			subject.stop()
			local during
			ctx.on.bind = function()
				ctx.on.bind = nil
				subject.pause()
				during = subject.apply_configuration(candidate({}))
			end
			subject.start()
			helpers.assert_eq(during, false)
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ The file =======
-- ===========================
-- ===========================

helpers.describe("keyboard shortcut file intake", function()
	helpers.it("keeps the shipped action for a stored action that no longer exists, and names it", function()
		local Outdated = require("settings.engine.migration.outdated")
		Outdated.reset_for_tests()
		local reported = Outdated.collect_reports(function()
			desk.run({ store = { secondary_star = "gone_one", secondary_a = 4 } }, function(subject, ctx)
				helpers.assert_eq(subject.get_action("secondary_star"), "open_hotstrings_editor")
				helpers.assert_eq(subject.get_action("secondary_a"), "none")
				helpers.assert_true(desk.logged(ctx, "action 'gone_one' no longer exists"))
				local _, claims = subject.get_configuration_intent()
				helpers.assert_eq(claims, { secondary_star = true, secondary_a = true })
			end)
		end)
		helpers.assert_true(reported["shortcuts.keyboard.secondary_star"] == true)
	end)

	helpers.it("marks the slots it reads, and leaves a retired action for the cleanup", function()
		desk.run(nil, function(subject)
			local Preferences = require("settings.engine.preferences.preferences")
			Preferences.action_is_retired = function(action)
				return action == "old_one", "retired action"
			end
			local marked = {}
			subject.mark_config_reads(candidate({ secondary_a = "copy", secondary_b = "old_one",
				nothing_here = "copy" }), function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
			helpers.assert_eq(marked, { "shortcuts.keyboard.secondary_a" })
		end)
	end)

	helpers.it("lists the owned paths on disk and live, sorted, without the unset ones", function()
		desk.run({ store = { secondary_b = "copy", secondary_a = "none" } }, function(subject)
			helpers.assert_eq(subject.apply_configuration(candidate({ primary_a = "paste", primary_b = "none" })),
				true)
			helpers.assert_eq(subject.get_owned_config_paths(), {
				"shortcuts.keyboard.primary_a", "shortcuts.keyboard.secondary_a",
				"shortcuts.keyboard.secondary_b", "shortcuts.keyboard.secondary_star",
			})
		end)
	end)

	helpers.it("refuses an unreadable or malformed file, naming the cause", function()
		desk.run(nil, function(subject)
			local Writer = require("core.text.engine.toml_codec.writer")
			local real = Writer.read_classified
			Writer.read_classified = function() return nil, "error", "disk gone" end
			local ok, detail = pcall(subject.get_owned_config_paths)
			Writer.read_classified = function() return nil, "absent" end
			local absent = subject.get_owned_config_paths()
			Writer.read_classified = real
			helpers.assert_eq(ok, false)
			desk.contains(tostring(detail), "keyboard configuration unavailable: disk gone")
			helpers.assert_eq(absent, {})
		end)
	end)

	helpers.it("lists physical entries with their labels, explicit None included", function()
		desk.run({ store = { physical_alt_KeyQ = "none", physical_ctrl_KeyA = "copy", secondary_a = "cut" } },
			function(subject)
				helpers.assert_eq(subject.physical_assignments(), {
					{ id = "physical_alt_KeyQ", label = subject.get_slot_label("physical_alt_KeyQ"), action = "none" },
					{ id = "physical_ctrl_KeyA", label = subject.get_slot_label("physical_ctrl_KeyA"), action = "copy" },
				})
			end)
	end)
end)

return true
