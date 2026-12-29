--- tests/unit/shortcuts/keyboard/test_keyboard_slots_editing.lua

--- ==============================================================================
--- MODULE: Keyboard Slots, Loading, Editing And Configuration (Linux)
--- DESCRIPTION:
--- What the slots answer from config.toml, what an edit refuses, and what a
--- configuration change (candidate, snapshot, apply) reads and publishes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.keyboard_slots_fixture")
local logged = require("tests.support.logger_capture")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Writer = require("core.text.engine.toml_codec.writer")
local Codec = require("core.text.engine.toml_codec")
local Assignment = require("shortcuts.engine.assignment")
local Outdated = require("settings.engine.migration.outdated")


--- Answers every read of the file with a failure while body runs.
local function unreadable(body)
	local real = Writer.read_classified
	Writer.read_classified = function() return nil, "error", "EACCES" end
	local ok, err = pcall(body)
	Writer.read_classified = real
	if not ok then error(err, 0) end
end
local toml = Fixture.toml
local with_module = Fixture.with_module
local has = Fixture.has
local without_catalogue = Fixture.without_catalogue

helpers.describe("keyboard slots: what is loaded", function()
	helpers.it("keyboard-edit: stored choices lie over the defaults", function()
		local stored = { primary_a = "none", primary_b = "script_reload", primary_c = "retired" }
		local defaults = { primary_a = "select_line", primary_c = "select_line", primary_d = "select_line",
			primary_e = "none", primary_f = "not_shipped" }
		with_module(toml(stored), defaults, function(Shortcuts)
			local assignments
			local lines = logged(function() assignments = Shortcuts.get_assignments() end)
			helpers.assert_eq(assignments, { primary_b = "script_reload", primary_d = "select_line" })
			helpers.assert_true(has(lines, "error", "Manifest default 'not_shipped' for primary_f"),
				table.concat(lines, "\n"))
			helpers.assert_eq(has(lines, "error", "primary_e"), false)
			helpers.assert_true(has(lines, "warn", "'shortcuts.keyboard.primary_c' ignored"), table.concat(lines, "\n"))
			helpers.assert_true(has(lines, "info", "(2 bound)"), table.concat(lines, "\n"))
			assignments.primary_b = "none"
			helpers.assert_eq(Shortcuts.get_action("primary_b"), "script_reload", "the answer is a copy")
			helpers.assert_eq(Shortcuts.get_action("primary_a"), "none")
		end)
	end)

	helpers.it("keyboard-edit: an unreadable or malformed file raises with its cause", function()
		with_module(toml({ primary_a = "select_line" }), nil, function(Shortcuts)
			unreadable(function()
				local ok, err = pcall(Shortcuts.get_assignments)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("cannot read configuration: EACCES", 1, true) ~= nil,
					tostring(err))
			end)
		end)
		with_module("[shortcuts.keyboard\n", nil, function(Shortcuts)
			local lines = logged(function() Shortcuts.load_ahead() end)
			helpers.assert_true(has(lines, "error", "could not be loaded before the first key"),
				table.concat(lines, "\n"))
			helpers.assert_true(has(lines, "error", "malformed configuration"), table.concat(lines, "\n"))
		end)
		with_module(nil, {}, function(Shortcuts, seen)
			local lines = logged(function() Shortcuts.load_ahead() end)
			helpers.assert_eq(has(lines, "error", ""), false)
			helpers.assert_eq(seen.reads, 1, "loaded ahead of the first key")
			Shortcuts.get_action("primary_a")
			helpers.assert_eq(seen.reads, 1)
		end)
	end)
end)

helpers.describe("keyboard slots: what a group and the cleanup see", function()
	helpers.it("keyboard-edit: no load before the catalogue exists, and none is kept as failed", function()
		with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
			without_catalogue(seen, function()
				local ok, err = pcall(Shortcuts.get_assignments)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("no catalogue to check them against", 1, true) ~= nil,
					tostring(err))
				helpers.assert_eq(seen.reads, 0)
			end)
			helpers.assert_eq(Shortcuts.get_action("primary_a"), "select_line")
		end)
	end)

	helpers.it("keyboard-edit: a group lists only its own bound slots, in order", function()
		local rows = { primary_z = "select_line", primary_a = "select_line", primary_m = "select_line",
			alt_b = "select_line", primary_shift_c = "select_line" }
		with_module(toml(rows), {}, function(Shortcuts)
			helpers.assert_eq(Shortcuts.assigned_slots("primary_"),
				{ "primary_a", "primary_m", "primary_shift_c", "primary_z" })
			helpers.assert_eq(Shortcuts.assigned_slots("alt_"), { "alt_b" })
			helpers.assert_eq(Shortcuts.assigned_slots("meta_"), {})
		end)
	end)

	helpers.it("keyboard-edit: cleanup keeps what is read and offers the retired", function()
		local content = toml({ primary_a = "select_line", primary_b = "retired", primary_c = "none" })
		with_module(content, {}, function(Shortcuts, seen)
			local function marked()
				local out = {}
				Shortcuts.mark_config_reads(Codec.decode(content),
					function(...) out[#out + 1] = table.concat({ ... }, ".") end)
				table.sort(out)
				return out
			end
			helpers.assert_eq(marked(), { "shortcuts.keyboard.primary_a", "shortcuts.keyboard.primary_c" })
			without_catalogue(seen, function()
				helpers.assert_eq(#marked(), 3, "nothing can be proved outdated")
			end)
		end)
	end)
end)

helpers.describe("keyboard slots: editing", function()
	helpers.it("keyboard-edit: a bound slot is stored, logged and answered", function()
		with_module(nil, {}, function(Shortcuts, seen)
			local answered
			local lines = logged(function() answered = Shortcuts.set_action("primary_a", "select_line") end)
			helpers.assert_eq(answered, true)
			helpers.assert_true(has(lines, "info", "Bound Ctrl + A → select_line"), table.concat(lines, "\n"))
			helpers.assert_eq(Codec.decode(Sandbox.read_bytes(seen.path)).shortcuts.keyboard.primary_a, "select_line")
			helpers.assert_eq(Shortcuts.get_action("primary_a"), "select_line")
			for _, cleared in ipairs({ "", 3 }) do
				helpers.assert_eq(Shortcuts.set_action("primary_a", "select_line"), true)
				helpers.assert_eq(Shortcuts.set_action("primary_a", cleared), true)
				helpers.assert_eq(Shortcuts.get_action("primary_a"), "none")
				helpers.assert_eq(Shortcuts.configuration_candidate(Codec.decode(Sandbox.read_bytes(seen.path)))
					.explicit_assignments.primary_a, "none", "a chosen None is kept as a choice")
			end
		end)
	end)

	helpers.it("keyboard-edit: an unknown slot or action is refused and named", function()
		with_module(nil, {}, function(Shortcuts, seen)
			for _, slot in ipairs({ "primary_zz", "bogus", "primary_" }) do
				local lines = logged(function()
					helpers.assert_eq(Shortcuts.set_action(slot, "select_line"), false, slot)
				end)
				helpers.assert_true(has(lines, "error", "'" .. slot .. "' is not a slot"), table.concat(lines, "\n"))
			end
			local lines = logged(function()
				helpers.assert_eq(Shortcuts.set_action("primary_a", "retired"), false)
			end)
			helpers.assert_true(has(lines, "warn", "refusing unknown action 'retired'"), table.concat(lines, "\n"))
			Shortcuts.get_assignments()
			without_catalogue(seen, function()
				local refused = logged(function()
					helpers.assert_eq(Shortcuts.set_action("primary_a", "select_line"), false)
				end)
				helpers.assert_true(has(refused, "error", "without the action catalogue"), table.concat(refused, "\n"))
			end)
			helpers.assert_eq(Sandbox.read_bytes(seen.path), nil, "nothing was written")
		end)
	end)

	helpers.it("keyboard-edit: a physical key is bound only while it can be delivered", function()
		with_module(nil, {}, function(Shortcuts)
			local slot = "physical_ctrl_alt_KeyA"
			helpers.assert_eq(Shortcuts.set_action(slot, "select_line"), true)
			Shortcuts.physical_delivery_available = function() return false end
			helpers.assert_eq(Shortcuts.set_action(slot, "script_reload"), false)
			helpers.assert_eq(Shortcuts.get_action(slot), "select_line")
			helpers.assert_eq(Shortcuts.set_action(slot, "none"), true, "giving the key back needs no delivery")
			helpers.assert_eq(Shortcuts.set_action("primary_a", "select_line"), true, "a chord is not physical")
		end)
	end)

	helpers.it("keyboard-edit: an owned configuration refuses the edit without reading", function()
		with_module(nil, {}, function(Shortcuts, seen)
			local owner = {}
			helpers.assert_eq(Shortcuts.acquire_configuration("x"), false)
			helpers.assert_eq(Shortcuts.acquire_configuration(owner), true)
			helpers.assert_eq(Shortcuts.acquire_configuration({}), false)
			local lines = logged(function()
				helpers.assert_eq(Shortcuts.set_action("bogus", "select_line"), false)
				helpers.assert_eq(Shortcuts.set_action("primary_a", "select_line"), false)
			end)
			helpers.assert_eq(lines, {})
			helpers.assert_eq(seen.reads, 0)
			helpers.assert_eq(Shortcuts.release_configuration({}), false)
			helpers.assert_eq(Shortcuts.release_configuration(owner), true)
			helpers.assert_eq(Shortcuts.release_configuration(owner), false)
			Shortcuts.acquire_configuration(owner)
			Shortcuts._reset()
			helpers.assert_eq(Shortcuts.set_action("primary_a", "select_line"), true, "a reset drops the owner")
		end)
	end)
end)

helpers.describe("keyboard slots: an edit that must not write", function()
	helpers.it("keyboard-edit: a file that cannot be read or written keeps the live binding", function()
		with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
			Shortcuts.get_assignments()
			local before = Sandbox.read_bytes(seen.path)
			local lines = logged(function()
				unreadable(function()
					helpers.assert_eq(Shortcuts.set_action("primary_a", "script_reload"), false)
				end)
			end)
			helpers.assert_eq(has(lines, "warn", "changed externally"), false)
			Writer.refuse_writes(seen.path, "injected")
			lines = logged(function()
				helpers.assert_eq(Shortcuts.set_action("primary_a", "script_reload"), false)
			end)
			helpers.assert_true(has(lines, "error", "could not persist 'primary_a'"), table.concat(lines, "\n"))
			helpers.assert_true(has(lines, "error", "remain refused"), table.concat(lines, "\n"))
			helpers.assert_eq(Sandbox.read_bytes(seen.path), before)
			helpers.assert_eq(Shortcuts.get_action("primary_a"), "select_line")
		end)
	end)

	helpers.it("keyboard-edit: a file changed by hand is not overwritten", function()
		local changes = {
			["another action"] = { primary_a = "script_reload" },
			["a removed row"] = {},
			["an added row"] = { primary_a = "select_line", primary_b = "select_line" },
			["an added None"] = { primary_a = "select_line", primary_b = "none" },
			["a row turned None"] = { primary_a = "none" },
		}
		for name, rows in pairs(changes) do
			with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
				Shortcuts.get_assignments()
				Sandbox.write_bytes(seen.path, toml(rows))
				local lines = logged(function()
					helpers.assert_eq(Shortcuts.set_action("primary_c", "select_line"), false, name)
				end)
				helpers.assert_true(has(lines, "warn", "changed externally"), name)
				helpers.assert_eq(Sandbox.read_bytes(seen.path), toml(rows), name)
			end)
		end
	end)

	helpers.it("keyboard-edit: an owner taken while the file is read cancels the edit", function()
		with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
			Shortcuts.get_assignments()
			local read = Writer.read_classified
			Writer.read_classified = function(...)
				local owner = {}
				Shortcuts.acquire_configuration(owner)
				Shortcuts.release_configuration(owner)
				return read(...)
			end
			local ran, answered = pcall(Shortcuts.set_action, "primary_b", "select_line")
			Writer.read_classified = read
			helpers.assert_true(ran, tostring(answered))
			helpers.assert_eq(answered, false)
			helpers.assert_eq(Sandbox.read_bytes(seen.path), toml({ primary_a = "select_line" }))
		end)
	end)
end)
