--- tests/unit/shortcuts/engine/star_slot/test_keyboard_transaction.lua

--- ==============================================================================
--- MODULE: The ★ Key Slot's Keyboard Transaction
--- DESCRIPTION:
--- Verifies that the ordinary keyboard preference owner admits the ★ key slot's
--- source owner before exact publication, restores its old intent on refusal,
--- fences a candidate callback until the canonical assignment commits, and
--- lists Ctrl+★ as an ordinary row of the Ctrl group.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULES = {
	"core.fs.adapters.file_system", "platform.input.hotkey_registrar", "core.fs.engine.paths", "core.logger.engine.logger",
	"settings.engine.preferences.preferences", "settings.engine.paths", "menu.engine.manifest_reader", "core.text.engine.toml_codec.writer",
	"gestures.engine.actions", "shortcuts.engine.star_slot",
	"shortcuts.engine.keyboard_shortcuts",
}

local function with_subject(assignments, scenario)
	return helpers.with_stub_scope(MODULES, function()
		local observed = { specs = {}, actions = {}, claims = {}, writes = 0, binds = 0 }
		local controls = { admission_refuses = false, publication_refuses = false, stop_refuses = false }
		local file = assert(io.open("../_shared/shortcuts/data/actions/modifier_chords.json", "rb"))
		local catalogue = Json.decode(file:read("*a"))
		file:close()
		catalogue.keys = { { id = "c", label = "C" } }
		package.loaded["core.fs.adapters.file_system"] = {
			read = function() return Json.encode(catalogue) end,
		}
		package.loaded["core.fs.engine.paths"] = { shared = function() return "modifier-chords.json" end }
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["menu.engine.manifest_reader"] = nil
		package.loaded["gestures.engine.actions"] = {
			is_assignable = function(action) return type(action) == "string" end,
			execute_single = function(action) observed.actions[#observed.actions + 1] = action; return true end,
		}
		package.loaded["platform.input.hotkey_registrar"] = {
			bind = function() observed.binds = observed.binds + 1; return "ordinary-handle" end,
			unbind = function() return true end,
			setEnabled = function() return true end,
			-- Every key resolves in this double's layout.
			layout_key_refusal = function() return nil end,
			replace_physical_claims = function(_, rows) observed.claims = rows; return true end,
		}
		package.loaded["shortcuts.engine.star_slot"] = {
			start = function(spec)
				observed.specs[#observed.specs + 1] = spec
				observed.latest = spec
				return not controls.admission_refuses
			end,
			stop = function() return not controls.stop_refuses end,
			reason = function() return nil end,
		}
		require("tests.support.layouts.keyboard_config_fixture").install(assignments, function()
			observed.writes = observed.writes + 1
			observed.callback_during_write = observed.latest.execute(observed.latest.action, "keyboard__secondary_star")
			if controls.publication_refuses then error("owned publication refused") end
		end)
		require("core.text.engine.toml_codec.writer").set_sparse_defaults("keyboard-fixture-config", require("menu.engine.manifest_reader"))
		package.loaded["shortcuts.engine.keyboard_shortcuts"] = nil
		local subject = require("shortcuts.engine.keyboard_shortcuts")
		local context = {
			paused = function() return false end,
			inhibited = function() return false end,
		}
		helpers.assert_eq(subject.configure_star_slot(context), true)
		helpers.assert_eq(subject.start(), true)
		scenario(subject, observed, controls)
		controls.stop_refuses = false
		helpers.assert_eq(subject.stop(), true)
	end)
end
with_subject = require("tests.support.shortcuts.user_slots").only(with_subject)

helpers.describe("★ key slot: ordinary persistence owner", function()
	helpers.it("owns one editable logical slot and preserves physical explicit none", function()
		with_subject({ secondary_c = "none" }, function(subject, observed)
			helpers.assert_eq(subject.get_action("secondary_star"), "open_hotstrings_editor")
			local listed = subject.available_slots("secondary_")
			helpers.assert_eq(listed[#listed].id, "secondary_star", "Ctrl+★ is a row of the Ctrl group")
			local assigned = subject.assigned_slots("secondary_")
			helpers.assert_eq(assigned[#assigned].id, "secondary_star")
			helpers.assert_eq(assigned[#assigned].action, "open_hotstrings_editor", "the editor is its default")
			for _, slot in ipairs(subject.available_slots("secondary_shift_")) do
				helpers.assert_true(slot.id ~= "secondary_star", "the ★ slot belongs to Ctrl alone")
			end
			helpers.assert_eq(observed.latest.action, nil, "canonical absence remains the shared conditional default")
			helpers.assert_eq(observed.binds, 0, "the logical slot never binds a displayed glyph")
			helpers.assert_eq(observed.claims, {
				{ chord = "Ctrl+C", action = "none", binding_id = "keyboard__secondary_c" },
			})
		end)
	end)

	helpers.it("fences explicit logical actions until exact publication", function()
		local assignments = {}
		with_subject(assignments, function(subject, observed)
			helpers.assert_eq(subject.set_action("secondary_star", "script_pause_toggle"), true)
			helpers.assert_eq(observed.callback_during_write, false)
			helpers.assert_eq(#observed.actions, 0)
			helpers.assert_eq(assignments.secondary_star, "script_pause_toggle")
			helpers.assert_eq(observed.latest.execute("script_pause_toggle", "keyboard__secondary_star"), true)
			helpers.assert_eq(observed.actions, { "script_pause_toggle" })
			helpers.assert_eq(subject.set_action("secondary_star", "none"), true)
			helpers.assert_eq(assignments.secondary_star, "none")
			helpers.assert_eq(subject.set_action("secondary_star", "open_hotstrings_editor"), true)
			helpers.assert_eq(assignments.secondary_star, "open_hotstrings_editor")
			helpers.assert_eq(observed.latest.action, "open_hotstrings_editor")
		end)
	end)

	helpers.it("persists a user-selected physical none through real sparse normalization and restart", function()
		local assignments = { secondary_c = "script_pause_toggle" }
		with_subject(assignments, function(subject, observed)
			helpers.assert_eq(subject.set_action("secondary_c", "none"), true)
			helpers.assert_eq(assignments.secondary_c, "none", "explicit None remains durable personal intent")
			local actions, claims = subject.get_configuration_intent()
			helpers.assert_eq(actions.secondary_c, "none")
			helpers.assert_eq(claims.secondary_c, true)
			helpers.assert_eq(subject.stop(), true)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(observed.claims, {
				{ chord = "Ctrl+C", action = "none", binding_id = "keyboard__secondary_c" },
			})
		end)
	end)

	helpers.it("restores the prior conditional intent and bytes after publication refusal", function()
		local assignments = { secondary_star = "none" }
		with_subject(assignments, function(subject, observed, controls)
			controls.publication_refuses = true
			helpers.assert_eq(subject.set_action("secondary_star", "script_pause_toggle"), false)
			helpers.assert_eq(assignments.secondary_star, "none")
			helpers.assert_eq(subject.get_action("secondary_star"), "none")
			helpers.assert_eq(observed.latest.action, "none")
			helpers.assert_eq(observed.callback_during_write, false)
			helpers.assert_eq(#observed.actions, 0)
		end)
	end)

	helpers.it("does not publish before conditional admission or stage across cleanup debt", function()
		with_subject({}, function(subject, observed, controls)
			controls.admission_refuses = true
			helpers.assert_eq(subject.set_action("secondary_star", "none"), false)
			helpers.assert_eq(observed.writes, 0)
			helpers.assert_eq(subject.get_action("secondary_star"), "open_hotstrings_editor")
			controls.stop_refuses = true
			helpers.assert_eq(subject.stop(), false)
			helpers.assert_eq(subject.apply_configuration({ shortcuts = { keyboard = { secondary_star = "none" } } }), false)
		end)
	end)
end)


helpers.describe("★ key slot: logger-bound source rejoin", function()
	helpers.it("refuses a source revoked inside the actual parent logger callback", function()
		with_subject({}, function(_, observed)
			local logger = package.loaded["core.logger.engine.logger"]
			local original_callback, source_current, logger_entries, rechecks = logger.callback, true, 0, 0
			logger.callback = function(log, name, callback, ...)
				logger_entries = logger_entries + 1
				source_current = false
				return original_callback(log, name, callback, ...)
			end
			local accepted = observed.latest.execute("open_hotstrings_editor", "keyboard__secondary_star", function()
				rechecks = rechecks + 1
				return source_current
			end)
			logger.callback = original_callback
			helpers.assert_eq(logger_entries, 1, "the actual parent's logging boundary must execute")
			helpers.assert_eq(rechecks, 1, "source admission is observed after that callback")
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(observed.actions, {}, "a stale conditional action must never enter the executor")
		end)
	end)

	helpers.it("delivers an unchanged live source exactly once after logging", function()
		with_subject({}, function(_, observed)
			local rechecks = 0
			local accepted = observed.latest.execute("open_hotstrings_editor", "keyboard__secondary_star", function()
				rechecks = rechecks + 1
				return true
			end)
			helpers.assert_eq(rechecks, 1)
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(observed.actions, { "open_hotstrings_editor" })
		end)
	end)

	helpers.it("rejoins parent lifecycle after the source recheck callback", function()
		with_subject({}, function(subject, observed)
			local rechecks = 0
			local accepted = observed.latest.execute("open_hotstrings_editor", "keyboard__secondary_star", function()
				rechecks = rechecks + 1
				subject.stop()
				return true
			end)
			helpers.assert_eq(rechecks, 1)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(observed.actions, {})
		end)
	end)
end)

return true
