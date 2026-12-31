--- tests/unit/shortcuts/engine/physical/test_keystroke_reads_no_file.lua

--- ==============================================================================
--- MODULE: A Physical Shortcut Keystroke Reads No File
--- DESCRIPTION:
--- Drives the real keyboard-shortcuts owner and its native tap callback with a
--- counting file adapter and hs.fs, and checks that a keystroke, delivered or
--- not, makes no file-system call.
---
--- ROOT CAUSE ENCODED:
--- The physical-slot admission resolved ConfigTomlPath (a folder stat) and read
--- the whole config.toml (an ancestor walk plus the read) at each of its four
--- checks, for every key while a physical slot was assigned. With the
--- configuration folder on a network share each call is a round trip on the
--- thread that serves the event taps, and typing lagged (field report: the lag
--- went away once the folder left a Wi-Fi share). The disk custody is now an
--- in-memory proof the preferences owner revises off the keystroke.
--- ==============================================================================

local helpers = require("tests.helpers")

local CONFIG_PATH = "/config/hammerspoon/config.toml"
local SLOT = "physical_none_KeyJ"
-- Native keycode of KeyJ in the shared physical registry.
local KEY_J = 38
local KEY_OTHER = 0





-- ===================================
-- ===================================
-- ======= 1/ Counting Harness =======
-- ===================================
-- ===================================

--- Loads the real owner over counting file-system doubles.
--- @return table fixture { subject, tap(), counts, executed(), agreement }
local function load_owner()
	local counts = { fs = 0 }
	local fixture = { counts = counts, executed = 0, agreement = true }
	local Codec = require("core.text.engine.toml_codec")
	local source = Codec.encode({ shortcuts = { keyboard = { [SLOT] = "select_line" } } })
	local function counted(name, fn)
		return function(...)
			counts.fs = counts.fs + 1
			counts[name] = (counts[name] or 0) + 1
			return fn(...)
		end
	end
	local real_fs = hs.fs
	local fs_stub = setmetatable({}, { __index = function(_, name)
		local original = real_fs[name]
		if type(original) ~= "function" then return original end
		return counted("hs.fs." .. name, original)
	end })
	hs.fs = fs_stub
	fixture.restore_hs = function() hs.fs = real_fs end
	local files = {
		read = counted("read", function() return '{"keys":[{"id":"a","label":"A"}]}' end),
		read_with_status = counted("read_with_status", function() return source, "ok" end),
		exists = counted("exists", function() return true end),
	}
	package.loaded["core.fs.adapters.file_system"] = files
	package.loaded["core.fs.engine.paths"] = {
		shared = function(rel)
			if rel:find("physical_keys", 1, true) then return helpers.shared(rel) end
			return "catalogue.json"
		end,
	}
	-- The physical registry is real data: read it before counting starts.
	local registry = assert(io.open(helpers.shared("layouts/data/keycodes/physical_keys.json"), "rb"))
	local registry_json = registry:read("*a")
	registry:close()
	local read = files.read
	files.read = function(path, ...)
		if tostring(path):find("physical_keys", 1, true) then return registry_json end
		return read(path, ...)
	end
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["platform.input.hotkey_registrar"] = {
		bind = function() return "handle" end,
		unbind = function() return true end,
		setEnabled = function() return true end,
		replace_physical_claims = function() return true end,
		physical_identity = function(mods, key) return tostring(key) end,
		has_physical_conflict = function() return false end,
	}
	package.loaded["gestures.engine.actions"] = {
		is_assignable = function(action) return type(action) == "string" end,
		execute_single = function() fixture.executed = fixture.executed + 1; return true end,
		capture_parameter_delivery_guard = function() return function() return true end end,
	}
	package.loaded["settings.engine.paths"] = { get = function() return CONFIG_PATH end }
	-- The preferences owner's in-memory custody: an acknowledged source and the
	-- disk proof this test revokes.
	package.loaded["settings.engine.preferences.preferences"] = {
		source_snapshot = function() return { status = "ok", content = source } end,
		capture_source_delivery_guard = function() return function() return true end end,
		capture_disk_agreement_guard = function()
			return function() return fixture.agreement end
		end,
	}
	local provenance = { STATUS_FOREIGN = "foreign" }
	function provenance.classify_with_fence() return nil, "foreign", nil end
	package.loaded["diagnostics.adapters.event_provenance"] = provenance
	package.loaded["layouts.adapters.input_source_broker"] = {
		subscribe = function() return true end,
		unsubscribe = function() return true end,
	}
	package.loaded["shortcuts.engine.ai_actions"] = nil
	package.loaded["shortcuts.adapters.physical_shortcut_hook"] = nil
	package.loaded["shortcuts.engine.keyboard_shortcuts"] = nil
	local subject = require("shortcuts.engine.keyboard_shortcuts")
	fixture.subject = subject
	subject.start = require("tests.support.shortcuts.user_slots").only(subject.start)
	return fixture
end

--- The keyDown tap the physical owner installed.
--- @return table tap
local function physical_tap()
	local found
	for _, tap in ipairs(hs.eventtap.__taps or {}) do
		if tap.enabled then found = tap end
	end
	return found
end

--- A keyDown event at a native keycode, no modifiers.
--- @param code integer
--- @return table event
local function key_event(code)
	return { getKeyCode = function() return code end, getFlags = function() return {} end }
end





-- ================================
-- ================================
-- ======= 2/ The Keystroke =======
-- ================================
-- ================================

helpers.describe("a physical shortcut keystroke reads no file (physical-key-no-io)", function()
	helpers.it("delivers an assigned key and passes others with zero file-system calls", function()
		local fixture = load_owner()
		local ok, err = pcall(function()
			helpers.assert_eq(fixture.subject.start(), true, "the owner starts with one physical slot")
			local tap = physical_tap()
			helpers.assert_true(tap ~= nil and type(tap.fn) == "function", "the physical tap is installed")
			for key in pairs(fixture.counts) do fixture.counts[key] = 0 end
			for _ = 1, 5 do
				helpers.assert_eq((tap.fn(key_event(KEY_OTHER))), false, "an unassigned key passes through")
			end
			helpers.assert_eq((tap.fn(key_event(KEY_J))), true, "the assigned key is claimed")
			hs.timer.__fire_all()
			helpers.assert_eq(fixture.executed, 1, "the assigned key runs its action once")
			helpers.assert_eq(fixture.counts.fs, 0,
				"a keystroke must not touch the file system: each call is a round trip on a network share")
		end)
		fixture.subject.stop()
		fixture.restore_hs()
		if not ok then error(err, 0) end
	end)

	helpers.it("refuses the key while the disk proof is revoked, still without reading the file", function()
		local fixture = load_owner()
		local ok, err = pcall(function()
			helpers.assert_eq(fixture.subject.start(), true)
			local tap = physical_tap()
			for key in pairs(fixture.counts) do fixture.counts[key] = 0 end
			fixture.agreement = false
			helpers.assert_eq((tap.fn(key_event(KEY_J))), false, "a revoked proof leaves the key to the application")
			hs.timer.__fire_all()
			helpers.assert_eq(fixture.executed, 0, "no action without the disk proof")
			helpers.assert_eq(fixture.counts.fs, 0, "the refusal reads no file either")
		end)
		fixture.subject.stop()
		fixture.restore_hs()
		if not ok then error(err, 0) end
	end)
end)

return true
