--- tests/unit/shortcuts/keyboard/test_keyboard_slots_identity.lua

--- ==============================================================================
--- MODULE: Keyboard Slots, What Counts As A Slot And A Configuration (Linux)
--- DESCRIPTION:
--- A queued chord stays retired whatever edits follow, a malformed catalogue
--- entry names no slot and no claim, only a key that types ★ takes its slot,
--- and a claim frame that expired reads nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.keyboard_slots_fixture")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Writer = require("core.text.engine.toml_codec.writer")

local toml, with_module = Fixture.toml, Fixture.with_module
local STAR_SOURCE = "shortcuts.engine.star_key_source"

--- Answers `content` for the shared key catalogue; the slot fixture restores the reader.
local function use_catalogue(content)
	local read = Writer.read_classified
	Writer.read_classified = function(path, ...)
		if path:find("modifier_chords.json", 1, true) then return content, "ok" end
		return read(path, ...)
	end
end

--- Runs a body while the ★ source reports `rows`.
local function with_star_rows(seen, rows, body)
	local known = seen.catalogue.is_assignable
	seen.catalogue.is_assignable = function(id) return id == "open_hotstrings_editor" or known(id) end
	local restore = helpers.keep_loaded({ STAR_SOURCE })
	package.loaded[STAR_SOURCE] = {
		source = function() return { generation = 1, status = "ready", candidates = rows } end,
		known_codes = function() return { KeyJ = true } end,
	}
	local ok, err = pcall(body)
	restore()
	if not ok then error(err, 0) end
end

--- One level of one physical key, as the native source lists it.
local function level(text, direct, dead)
	return { code = "KeyJ", native_code = 36, identity = "evdev:36", text = text, native_text = text,
		direct = direct, dead = dead }
end

local GATES = { master = true, paused = false, inhibited = false }

helpers.describe("keyboard slots: a retired chord", function()
	helpers.it("keyboard-identity: an edit then a hand-over do not revive a queued chord", function()
		with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
			local queue, fired = {}, {}
			seen.catalogue.execute_action = function(action) fired[#fired + 1] = action end
			local opts = { defer = function(fn) queue[#queue + 1] = fn return true end }
			helpers.assert_eq((Shortcuts.consume({ key = "a", mods = { ctrl = true } }, opts)), true)
			helpers.assert_eq(Shortcuts.set_action("primary_b", "select_line"), true)
			local owner = {}
			Shortcuts.acquire_configuration(owner)
			Shortcuts.release_configuration(owner)
			queue[1]()
			helpers.assert_eq(fired, {})
		end)
	end)
end)

helpers.describe("keyboard ★ slot: what names its configuration and its key", function()
	helpers.it("keyboard-identity: a ★ decision taken before an applied map no longer matches", function()
		with_module(nil, {}, function(Shortcuts, seen)
			with_star_rows(seen, { level("★", true, false) }, function()
				local owner = {}
				Shortcuts.acquire_configuration(owner)
				local before = Shortcuts.star_slot_decision(GATES)
				helpers.assert_eq(Shortcuts.apply_configuration(owner,
					{ assignments = { primary_a = "select_line" } }), true)
				local after = Shortcuts.star_slot_decision(GATES)
				helpers.assert_true(before.configuration_generation ~= after.configuration_generation)
			end)
		end)
	end)

	helpers.it("keyboard-identity: a chord on another level of the ★ key does not take its slot", function()
		for name, other in pairs({ shifted = level("Q", false, false), dead = level("q", true, true) }) do
			with_module(toml({ meta_q = "select_line" }), {}, function(Shortcuts, seen)
				with_star_rows(seen, { level("★", true, false), other }, function()
					helpers.assert_eq(Shortcuts.star_slot_decision(GATES).active, true, name)
				end)
			end)
		end
	end)
end)

helpers.describe("keyboard slots: a malformed catalogue entry", function()
	helpers.it("keyboard-identity: an entry without an id makes no unknown slot bindable", function()
		with_module(nil, {}, function(Shortcuts, seen)
			use_catalogue('{"keys":[{"label":"X"}]}')
			helpers.assert_eq(Shortcuts.set_action("bogus", "select_line"), false)
			helpers.assert_eq(Shortcuts.configuration_domain("keyboard__bogus"), nil)
			helpers.assert_eq(Sandbox.read_bytes(seen.path), nil)
		end)
	end)

	helpers.it("keyboard-identity: an entry with an empty id yields no claim frame", function()
		with_module(toml({ primary_ = "select_line" }), {}, function(Shortcuts)
			use_catalogue('{"keys":[{"id":"","label":"X"}]}')
			helpers.assert_eq(Shortcuts.get_action("primary_"), "select_line")
			helpers.assert_eq(Shortcuts.capture_collision_inventory(), nil)
		end)
	end)
end)

helpers.describe("keyboard slots: an expired claim frame", function()
	helpers.it("keyboard-identity: a frame whose owner or route moved reads nothing", function()
		local changes = {
			owned = function(Shortcuts) Shortcuts.acquire_configuration({}) end,
			["route moved"] = function(_, seen) seen.route = seen.path .. ".moved" end,
		}
		for name, change in pairs(changes) do
			with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
				local frame = Shortcuts.capture_collision_inventory()
				helpers.assert_eq(frame.current(), true, name)
				change(Shortcuts, seen)
				local before = seen.reads
				helpers.assert_eq(frame.current(), false, name)
				helpers.assert_eq(seen.reads, before, name)
			end)
		end
	end)
end)
