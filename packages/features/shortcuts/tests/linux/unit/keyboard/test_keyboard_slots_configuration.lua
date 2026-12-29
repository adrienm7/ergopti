--- tests/unit/shortcuts/keyboard/test_keyboard_slots_configuration.lua

--- ==============================================================================
--- MODULE: Keyboard Slots, Configuration Owner And Claims (Linux)
--- DESCRIPTION:
--- What a candidate configuration resolves to, what an owner can snapshot and
--- apply, which paths and bindings belong to the slots, and the claims the
--- slots report to the other key owners.
--- ==============================================================================

local helpers = require("tests.helpers")
local claim_swaps = require("tests.support.shortcuts.claim_swaps_fixture")
local Fixture = require("tests.support.shortcuts.keyboard_slots_fixture")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Writer = require("core.text.engine.toml_codec.writer")
local Assignment = require("shortcuts.engine.assignment")
local Outdated = require("settings.engine.migration.outdated")


local function document(rows) return { shortcuts = { keyboard = rows } } end

local function refusal(expected, ...)
	local ok, err = pcall(...)
	helpers.assert_eq(ok, false, expected)
	helpers.assert_true(tostring(err):find(expected, 1, true) ~= nil, tostring(err))
end
local toml = Fixture.toml
local with_module = Fixture.with_module
local without_catalogue = Fixture.without_catalogue

helpers.describe("keyboard slots: a candidate configuration", function()
	helpers.it("keyboard-config: resolves defaults, choices, None and retired actions", function()
		local defaults = { primary_a = "select_line", primary_b = "none", primary_c = "select_line",
			primary_d = "select_line" }
		with_module(nil, defaults, function(Shortcuts)
			local state = Shortcuts.configuration_candidate(document({ primary_c = "none", primary_d = "retired",
				primary_e = "script_reload" }))
			helpers.assert_eq(state.assignments, { primary_a = "select_line", primary_e = "script_reload" })
			helpers.assert_eq(state.explicit_assignments,
				{ primary_c = "none", primary_d = "none", primary_e = "script_reload" })
		end)
	end)

	helpers.it("keyboard-config: what a scope wrote must be assignable, and the defaults too", function()
		with_module(nil, {}, function(Shortcuts, seen)
			for _, value in ipairs({ "retired", 3 }) do
				refusal("invalid keyboard assignment: primary_a", Shortcuts.configuration_candidate,
					document({ primary_a = value }), true)
			end
			for _, value in ipairs({ "none", "select_line" }) do
				helpers.assert_eq(Shortcuts.configuration_candidate(document({ primary_a = value }), true)
					.explicit_assignments.primary_a, value)
			end
			without_catalogue(seen, function()
				refusal("keyboard action catalogue is unavailable", Shortcuts.configuration_candidate, {})
			end)
		end)
		for _, default in ipairs({ "retired", 3 }) do
			with_module(nil, { primary_a = default }, function(Shortcuts)
				refusal("invalid keyboard default", Shortcuts.configuration_candidate, {})
			end)
		end
	end)

	helpers.it("keyboard-config: lists the paths of the document and of what is live", function()
		with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts)
			Shortcuts.get_assignments()
			local paths = Shortcuts.configuration_paths(document({ primary_b = "none" }))
			table.sort(paths)
			helpers.assert_eq(paths, { "shortcuts.keyboard.primary_a", "shortcuts.keyboard.primary_b" })
		end)
	end)

	helpers.it("keyboard-config: only an owned slot's binding belongs to the keyboard", function()
		with_module(nil, {}, function(Shortcuts)
			helpers.assert_eq(Shortcuts.binding_id("primary_a"), "keyboard__primary_a")
			helpers.assert_eq(Shortcuts.configuration_domain("keyboard__primary_a"), "keyboard")
			helpers.assert_eq(Shortcuts.configuration_domain("keyboard__meta_star"), "keyboard")
			helpers.assert_eq(Shortcuts.configuration_domain("keyboard__physical_ctrl_KeyA"), "keyboard")
			for _, binding in ipairs({ "keyboard__bogus", "keyboard__primary_zz", "tap_key__primary_a",
				"keyboard__", 3 }) do
				helpers.assert_eq(Shortcuts.configuration_domain(binding), nil, tostring(binding))
			end
		end)
	end)
end)

helpers.describe("keyboard slots: the configuration owner", function()
	helpers.it("keyboard-config: only the owner gets a detached snapshot", function()
		with_module(toml({ primary_a = "select_line", primary_b = "none" }), {}, function(Shortcuts)
			local owner = {}
			helpers.assert_eq(Shortcuts.configuration_snapshot(owner), nil)
			Shortcuts.acquire_configuration(owner)
			helpers.assert_eq(Shortcuts.configuration_snapshot({}), nil)
			local state = Shortcuts.configuration_snapshot(owner)
			helpers.assert_eq(state.assignments, { primary_a = "select_line" })
			helpers.assert_eq(state.explicit_assignments, { primary_a = "select_line", primary_b = "none" })
			state.explicit_assignments.primary_a = "none"
			helpers.assert_eq(Shortcuts.configuration_snapshot(owner).explicit_assignments.primary_a, "select_line")
		end)
	end)

	helpers.it("keyboard-config: a map with anything unknown is not applied", function()
		with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
			Shortcuts.get_assignments()
			local owner = {}
			helpers.assert_eq(Shortcuts.apply_configuration(owner, { assignments = {} }), false, "no owner")
			Shortcuts.acquire_configuration(owner)
			local refused = {
				["no state"] = "state", ["no map"] = {}, ["map not a table"] = { assignments = 3 },
				["explicit not a table"] = { assignments = {}, explicit_assignments = 3 },
				["unknown slot"] = { assignments = { bogus = "select_line" } },
				["unknown action"] = { assignments = { primary_a = "retired" } },
				["not a text"] = { assignments = { primary_a = 3 } },
				["unknown explicit slot"] = { assignments = {}, explicit_assignments = { bogus = "none" } },
				["unknown explicit action"] = { assignments = {}, explicit_assignments = { primary_a = "retired" } },
				["explicit not a text"] = { assignments = {}, explicit_assignments = { primary_a = false } },
			}
			for name, state in pairs(refused) do
				helpers.assert_eq(Shortcuts.apply_configuration(owner, state), false, name)
			end
			without_catalogue(seen, function()
				helpers.assert_eq(Shortcuts.apply_configuration(owner, { assignments = {} }), false)
			end)
			helpers.assert_eq(Shortcuts.configuration_snapshot(owner).assignments, { primary_a = "select_line" })
		end)
	end)
end)

helpers.describe("keyboard slots: an applied configuration", function()
	helpers.it("keyboard-config: an applied map replaces the live one without writing", function()
		with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
			local owner = {}
			Shortcuts.acquire_configuration(owner)
			helpers.assert_eq(Shortcuts.apply_configuration(owner, { assignments = { primary_b = "script_reload" } }), true)
			local state = Shortcuts.configuration_snapshot(owner)
			helpers.assert_eq(state.assignments, { primary_b = "script_reload" })
			helpers.assert_eq(state.explicit_assignments, { primary_b = "script_reload" })
			helpers.assert_eq(Shortcuts.apply_configuration(owner, { assignments = { primary_b = "select_line" },
				explicit_assignments = { primary_c = "none" } }), true)
			helpers.assert_eq(Shortcuts.configuration_snapshot(owner).explicit_assignments, { primary_c = "none" })
			helpers.assert_eq(Sandbox.read_bytes(seen.path), toml({ primary_a = "select_line" }))
		end)
	end)

	helpers.it("keyboard-config: an applied map ends a held read failure", function()
		with_module("[shortcuts.keyboard\n", {}, function(Shortcuts, seen)
			local Activity = require("core.events.input_activity")
			local now = require("core.logger.engine.monotonic").now_ms()
			helpers.assert_eq(pcall(Shortcuts.get_assignments), false)
			local owner = {}
			Shortcuts.acquire_configuration(owner)
			helpers.assert_eq(Shortcuts.apply_configuration(owner, { assignments = { primary_b = "select_line" } }), true)
			Shortcuts.release_configuration(owner)
			Sandbox.write_bytes(seen.path, toml({ primary_a = "select_line" }))
			Activity._reset()
			helpers.assert_eq(Shortcuts.retry_failed_load(now + 3600000), false)
			helpers.assert_eq(Shortcuts.get_assignments(), { primary_b = "select_line" })
		end)
	end)

	helpers.it("keyboard-config: a reset forgets the assignments and a held failure", function()
		with_module("[shortcuts.keyboard\n", {}, function(Shortcuts, seen)
			helpers.assert_eq(pcall(Shortcuts.get_assignments), false)
			Sandbox.write_bytes(seen.path, toml({ primary_a = "select_line" }))
			Shortcuts._reset()
			helpers.assert_eq(Shortcuts.get_assignments(), { primary_a = "select_line" })
			os.remove(seen.path)
			Shortcuts._reset()
			helpers.assert_eq(Shortcuts.get_assignments(), {})
		end)
	end)
end)

helpers.describe("keyboard slots: claimed chords", function()
	local ROWS = { primary_shift_p = "select_line", meta_space = "script_reload", meta_star = "select_line",
		physical_ctrl_alt_KeyA = "select_line", alt_b = "none" }

	local function by_binding(frame)
		local out = {}
		for _, claim in ipairs(frame.claims) do out[claim.binding] = claim end
		return out
	end

	helpers.it("keyboard-config: every chosen chord is claimed, None included, the ★ slot not", function()
		with_module(toml(ROWS), { primary_d = "select_line" }, function(Shortcuts, seen)
			local frame = Shortcuts.capture_collision_inventory()
			local claims = by_binding(frame)
			local none = { ctrl = false, alt = false, shift = false, super = false }
			local function mods(set)
				local out = {}
				for key, value in pairs(none) do out[key] = set[key] or value end
				return out
			end
			helpers.assert_eq(#frame.claims, 5)
			helpers.assert_eq(claims.keyboard__primary_shift_p, { kind = "logical",
				binding = "keyboard__primary_shift_p", key = "p", mods = mods({ ctrl = true, shift = true }) })
			helpers.assert_eq(claims.keyboard__meta_space.key, "space")
			helpers.assert_eq(claims.keyboard__meta_space.mods, mods({ super = true }))
			helpers.assert_eq(claims.keyboard__alt_b.mods, mods({ alt = true }))
			helpers.assert_eq(claims.keyboard__primary_d.mods, mods({ ctrl = true }))
			local physical = claims.keyboard__physical_ctrl_alt_KeyA
			helpers.assert_eq(physical.kind, "chord")
			helpers.assert_eq(physical.code, 30)
			helpers.assert_eq(physical.mods.ctrl, true)
			helpers.assert_eq(claims.keyboard__meta_star, nil)
			helpers.assert_eq(frame.path, seen.path)
			helpers.assert_eq(frame.status, "ok")
			helpers.assert_eq(frame.content, toml(ROWS))
			helpers.assert_eq(frame.current(), true)
			helpers.assert_eq(frame.sealed(), true)
		end)
		with_module(nil, {}, function(Shortcuts)
			local frame = Shortcuts.capture_collision_inventory()
			helpers.assert_eq(frame.claims, {})
			helpers.assert_eq(frame.status, "absent")
			helpers.assert_eq(frame.current(), true)
		end)
	end)

	helpers.it("keyboard-config: no frame from an unreadable, stale or owned configuration", function()
		with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
			Shortcuts.get_assignments()
			Sandbox.write_bytes(seen.path, toml({ primary_a = "script_reload" }))
			helpers.assert_eq(Shortcuts.capture_collision_inventory(), nil, "the file and the dispatch disagree")
			Sandbox.write_bytes(seen.path, toml({ primary_a = "select_line" }))
			local read, reads = Writer.read_classified, 0
			Shortcuts.acquire_configuration({})
			Writer.read_classified = function(...) reads = reads + 1 return read(...) end
			helpers.assert_eq(Shortcuts.capture_collision_inventory(), nil, "owned")
			helpers.assert_eq(reads, 0, "an owned configuration is not read")
		end)
		with_module(nil, {}, function(Shortcuts)
			Shortcuts.get_assignments()
			local read = Writer.read_classified
			Writer.read_classified = function() return nil, "error", "EACCES" end
			local frame = Shortcuts.capture_collision_inventory()
			Writer.read_classified = read
			helpers.assert_eq(frame, nil, "unreadable")
		end)
	end)
end)

helpers.describe("keyboard slots: how long a claim lasts", function()
	helpers.it("keyboard-config: a frame expires with anything it was read from", function()
		local changes = {
			["file content"] = function(_, seen) Sandbox.write_bytes(seen.path, toml({}) ) end,
			["configuration route"] = function(_, seen) seen.route = seen.path .. ".moved" end,
			["an edit"] = function(Shortcuts) Shortcuts.set_action("primary_b", "select_line") end,
			["an owner"] = function(Shortcuts) Shortcuts.acquire_configuration({}) end,
		}
		for name, change in pairs(claim_swaps("shortcuts.engine.keyboard_shortcuts")) do changes[name] = change end
		for name, change in pairs(changes) do
			with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
				local frame = Shortcuts.capture_collision_inventory()
				helpers.assert_eq(frame.current(), true, name)
				change(Shortcuts, seen)
				helpers.assert_eq(frame.current(), false, name)
			end)
		end
	end)

	helpers.it("keyboard-config: a change during the capture's own reads yields no frame", function()
		for _, at in ipairs({ 2, 3 }) do
			with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
				Shortcuts.get_assignments()
				local read, count = Writer.read_classified, 0
				Writer.read_classified = function(path, ...)
					if path == seen.path then
						count = count + 1
						if count == at then Sandbox.write_bytes(seen.path, toml({})) end
					end
					return read(path, ...)
				end
				helpers.assert_eq(Shortcuts.capture_collision_inventory(), nil, "read " .. at)
			end)
		end
	end)
end)
