--- tests/unit/keyboard/engine/enable_transaction/test_recommended_refusals.lua

--- ==============================================================================
--- MODULE: Recommended Keys, When They Cannot Be Imported Or Saved
--- DESCRIPTION:
--- The first-run wizard imports the shipped recommendation over a settings file
--- it first reads and backs up. Each request it cannot carry out is refused with
--- its cause before the file changes, and a save that touched the file without
--- completing keeps the debt until the file is settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

local KEYS = { { id = "left_shift" }, { id = "caps_lock" } }
local PATH, BACKUP = "/wizard/tap_hold.toml", "/wizard/backup"
local SOURCE = "[tap_holds]\nenabled = false\n"

--- Loads a bridge that knows two recommended keys over an in-memory disk.
--- @param options table World options.
--- @param body function Receives the world, the disk and the mutable settings read.
local function with_wizard(options, body)
	World.with_world(options, function(world)
		package.loaded["keyboard.engine.runtime.defaults"].tap_hold = {
			left_shift = { "copy", "shift" }, caps_lock = { "return", "cmd" },
		}
		world.config.load_tap_hold_keys = function() return KEYS end
		for index, key in ipairs(KEYS) do world.remap.TAP_HOLD_KEYS[index] = key end
		local settings = { state = { enabled = true, tap_holds_enabled = true, tap_hold_config = {},
			mod_combos_config = {} }, status = "ok" }
		world.config.load_user_config = function(_, _, path)
			settings.path = path
			return settings.state, settings.status, settings.source
		end
		local disk = { [PATH] = SOURCE }
		local files = require("core.fs.adapters.file_system")
		files.read_with_status = function(path) return disk[path], disk[path] and "ok" or "absent" end
		files.write_if_unchanged = function(path, bytes, expected)
			if disk.refuses then return false, "disk full", disk.cleanup end
			if (disk[path] ~= nil) == (expected.status == "absent") then return false, "changed" end
			disk[path] = bytes
			return true
		end
		body(world, disk, settings)
	end)
end

--- A save request, with some fields replaced.
local function request(changes)
	local out = { keys = { "caps_lock" }, path = PATH, backup_path = BACKUP }
	for key, value in pairs(changes or {}) do out[key] = value end
	return out
end

helpers.describe("the wizard's view of a settings file", function()
	helpers.it("needs a path, the data files and a safe file, and says which is missing", function()
		with_wizard({}, function(world, _, settings)
			for _, path in ipairs({ "", 12, false }) do
				helpers.assert_eq({ world.remap.recommended_key_report(path) }, { nil, "no settings file to read" })
			end
			settings.state.tap_holds_enabled = false
			helpers.assert_eq(world.remap.recommended_key_report(PATH), { enabled = false, keys = {} })
			helpers.assert_eq(settings.path, PATH)
			settings.status = "error"
			helpers.assert_eq({ world.remap.recommended_key_report(PATH) }, { nil, "'" .. PATH .. "' is unsafe" })
			settings.status, settings.state = "ok", nil
			helpers.assert_eq({ world.remap.recommended_key_report(PATH) }, { nil, "'" .. PATH .. "' is unsafe" })
			for _, loader in ipairs({ "load_mod_combos", "load_tap_hold_keys" }) do
				local load = world.config[loader]
				world.config[loader] = function() return nil end
				helpers.assert_eq({ world.remap.recommended_key_report(PATH) },
					{ nil, "the remap data files are unreadable" })
				helpers.assert_eq({ world.remap.save_recommended_keys(request()) },
					{ false, "the remap data files are unreadable" })
				world.config[loader] = load
			end
		end)
	end)
end)

helpers.describe("importing the recommended keys into the running bridge", function()
	helpers.it("is refused before the bridge starts, naming the import", function()
		with_wizard({ skip_init = true }, function(world)
			local on_done, answers = World.recorder()
			helpers.assert_eq(world.remap.import_recommended_keys(request(), on_done), false)
			helpers.assert_eq(answers, { { false, "not-initialized", 0 } })
			helpers.assert_eq(world.logged("error", "'Recommended tap-hold import' called before"), 1)
		end)
	end)

	helpers.it("refuses what it cannot import exactly and logs the cause", function()
		with_wizard({}, function(world)
			local cases = {
				{ "caps_lock", "no key to import" },
				{ { backup_path = BACKUP }, "no key to import" },
				{ { keys = { "hyper" }, backup_path = BACKUP }, "unknown tap-hold key 'hyper'" },
				{ { keys = { "caps_lock" } }, "no backup path" },
				{ { keys = { "caps_lock" }, backup_path = "" }, "no backup path" },
				{ { keys = { "caps_lock" }, backup_path = 12 }, "no backup path" },
			}
			for index, case in ipairs(cases) do
				local on_done, answers = World.recorder()
				local lines = world.logged("error", "import refused: " .. case[2])
				helpers.assert_eq(world.remap.import_recommended_keys(case[1], on_done), false, "case " .. index)
				helpers.assert_eq(answers, { { false, "invalid-keys", 0 } }, "case " .. index)
				helpers.assert_eq(world.logged("error", "import refused: " .. case[2]), lines + 1, "case " .. index)
			end
			helpers.assert_eq(world.calls.save, 0)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
		end)
	end)

	helpers.it("answers with the number of keys and turns the tap-holds on", function()
		with_wizard({}, function(world, disk)
			world.remap.set_tap_holds_enabled(false)
			disk["missing-config.toml"] = SOURCE
			world.remap.regenerate = function(on_done) on_done(true, "ready"); return true end
			local on_done, answers = World.recorder()
			local both = { keys = { "caps_lock", "left_shift" }, backup_path = BACKUP }
			helpers.assert_eq(world.remap.import_recommended_keys(both, on_done), true)
			helpers.assert_eq(answers, { { true, "ready", 2 } })
			helpers.assert_eq(disk[BACKUP], SOURCE)
			helpers.assert_eq(world.remap.get_tap_holds_enabled(), true)
			helpers.assert_eq(world.remap.get_tap_action("caps_lock"), "return")
			helpers.assert_eq(world.remap.get_hold_action("left_shift"), "shift")
		end)
	end)
end)

helpers.describe("saving the recommended keys to another folder", function()
	helpers.it("needs a settings file and a backup", function()
		with_wizard({}, function(world, disk)
			local cases = { "caps_lock", request({ path = "" }), request({ path = 12 }), request({ backup_path = "" }),
				request({ backup_path = 12 }) }
			for index, case in ipairs(cases) do
				helpers.assert_eq({ world.remap.save_recommended_keys(case) },
					{ false, "no settings file or backup to save with" }, "case " .. index)
			end
			helpers.assert_eq(world.calls.save, 0)
			helpers.assert_nil(disk[BACKUP])
		end)
	end)

	helpers.it("names an unsafe file, a refused key and a refused backup, and writes nothing", function()
		with_wizard({}, function(world, disk, settings)
			helpers.assert_eq({ world.remap.save_recommended_keys(request({ keys = { "hyper" } })) },
				{ false, "unknown tap-hold key 'hyper'" })
			helpers.assert_eq(world.logged("error", "save refused: unknown tap-hold key 'hyper'"), 1)
			helpers.assert_eq({ world.remap.save_recommended_keys({ path = PATH, backup_path = BACKUP }) },
				{ false, "no key to import" })
			settings.status = "error"
			helpers.assert_eq({ world.remap.save_recommended_keys(request()) }, { false, "'" .. PATH .. "' is unsafe" })
			helpers.assert_eq(world.logged("error", "'" .. PATH .. "' is unsafe"), 1)
			settings.status = "ok"
			local state = settings.state
			settings.state = nil
			helpers.assert_eq({ world.remap.save_recommended_keys(request()) }, { false, "'" .. PATH .. "' is unsafe" })
			settings.state = state
			disk.refuses = true
			helpers.assert_eq({ world.remap.save_recommended_keys(request()) }, { false, "backup refused: disk full" })
			helpers.assert_eq(world.logged("error", "before any write: backup refused: disk full"), 1)
			helpers.assert_eq(world.calls.save, 0)
			helpers.assert_eq(disk[PATH], SOURCE)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
		end)
	end)
end)

helpers.describe("a save of the recommended keys that did not complete", function()
	helpers.it("names a file that was not written, and owes nothing when it is untouched", function()
		with_wizard({}, function(world)
			world.script_saves({ { false } })
			helpers.assert_eq({ world.remap.save_recommended_keys(request()) },
				{ false, "'" .. PATH .. "' was not written" })
			helpers.assert_eq(world.logged("error", "'" .. PATH .. "' was not written"), 1)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
		end)
	end)

	helpers.it("a failed save that touched the file owes it back before the next one", function()
		with_wizard({}, function(world, disk)
			local cleanup = { settled = false, calls = 0 }
			local file = { path = PATH, candidate = "HALF", source = { status = "ok", content = SOURCE },
				publication_cleanup = function()
					cleanup.calls = cleanup.calls + 1
					return cleanup.settled, nil, false
				end }
			package.loaded["settings.engine.migration.file_inverse"] = nil
			world.script_saves({ { false, file }, { true } })
			helpers.assert_eq(world.remap.save_recommended_keys(request()), false)
			helpers.assert_eq(cleanup.calls, 1, "settled at once when it can be")
			helpers.assert_eq(world.remap.has_pending_settings_save(), true)
			local saved, reason = world.remap.save_recommended_keys(request({ backup_path = BACKUP .. "-2" }))
			helpers.assert_eq({ saved, reason }, { false, "the running bridge still owes a settings save" })
			helpers.assert_eq(world.logged("error", "still owes a settings save that would overwrite '" .. PATH), 1)
			helpers.assert_eq(cleanup.calls, 2, "the debt is taken up before the refusal")
			helpers.assert_nil(disk[BACKUP .. "-2"])
			cleanup.settled = true
			helpers.assert_eq({ world.remap.save_recommended_keys(request({ backup_path = BACKUP .. "-3" })) }, { true })
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
			helpers.assert_eq(disk[BACKUP .. "-3"], SOURCE)
			helpers.assert_eq(world.saved, { "undecided", "undecided" })
		end)
	end)

	helpers.it("a refused backup that left something behind owes its cleanup", function()
		with_wizard({}, function(world, disk)
			local settled = false
			disk.refuses = true
			disk.cleanup = function() return settled, nil, false end
			local saved, reason = world.remap.save_recommended_keys(request())
			helpers.assert_eq({ saved, reason }, { false, "backup refused: disk full" })
			helpers.assert_eq(world.remap.has_pending_settings_save(), true)
			settled, disk.refuses = true, false
			helpers.assert_eq(world.remap.retry_settings_recovery(), true)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
			helpers.assert_eq(world.calls.save, 0)
		end)
	end)

	helpers.it("a refused backup whose cleanup settles at once owes nothing", function()
		with_wizard({}, function(world, disk)
			disk.refuses = true
			disk.cleanup = function() return true, nil, false end
			helpers.assert_eq(world.remap.save_recommended_keys(request()), false)
			helpers.assert_eq(world.remap.has_pending_settings_save(), false)
		end)
	end)

	helpers.it("leaves a debt of the running bridge to the running bridge", function()
		with_wizard({}, function(world)
			world.script_saves({ { false, { path = "/remap/tap_hold.toml", candidate = "NEW",
				source = { status = "ok", content = "OLD" } } } })
			helpers.assert_eq(world.remap.set_tap_action("left_shift", "escape"), false)
			local attempts = world.inverse.attempts
			helpers.assert_eq(world.remap.save_recommended_keys(request()), false)
			helpers.assert_eq(world.inverse.attempts, attempts)
			helpers.assert_eq(world.remap.has_pending_settings_save(), true)
		end)
	end)
end)
