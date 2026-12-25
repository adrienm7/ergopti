--- tests/unit/keyboard/engine/config/test_tap_hold_shared_file.lua

--- ==============================================================================
--- MODULE: The Shared Tap-Hold File On macOS
--- DESCRIPTION:
--- macOS keeps its remap keys in the shared tap_hold.toml
--- (_shared/tap_hold/data/SCHEMA.md) and the manifest's tap-hold rows (the switch,
--- the one-shot and lone-tap timings, the key combinations) in the config.toml
--- beside it. The writer's pair is pinned by the cross-driver corpus
--- (_shared/tests/corpus/tap_hold_shared_file): tap_hold.toml byte for byte,
--- config.toml as values. The macOS reader reads every driver's pair as
--- expected.toml says, a macOS save over the Linux pair keeps every leaf macOS
--- does not own, and an old config_karabiner.toml is carried over once, its
--- rows moved on into config.toml by the v22 config migration.
--- ==============================================================================

local helpers = require("tests.helpers")

local CORPUS = helpers.shared() .. "/tests/corpus/tap_hold_shared_file/"
-- The pairs of the corpus, each <name>.toml and <name>.config.toml.
local PAIRS = { "macos_written", "linux_written", "windows_written" }

require("tests.lua.keyboard.tap_hold_shared_file_contract").register(helpers, { driver = "macos", shared_root = helpers.shared() })

local Fixture = require("tests.support.keyboard.engine.tap_hold_file_fixture")
local read, write, decode, with_folder = Fixture.read, Fixture.write, Fixture.decode, Fixture.with_folder
local STAMP = Fixture.STAMP

--- The state the corpus's macOS writer case saves.
local function corpus_state(f)
	local state = f.config.build_default_state(f.keys, f.combos)
	state.enabled = false
	state.tap_holds_enabled = true
	state.tap_hold_timeout_ms = 250
	state.sticky_timeout_ms = 1500
	state.lone_modifier_tap_max_ms = 0
	state.tap_hold_config.caps_lock = { tap = "backspace", hold = "ctrl" }
	state.tap_hold_config.left_shift = { tap = "copy", hold = "shift", timeout_ms = 300 }
	state.tap_hold_config.tab = { tap = "none", hold = "layer" }
	state.tap_hold_config.left_control = { tap = "none", hold = "cmd_shift" }
	state.simultaneous_threshold_ms = 80
	state.combo_symmetric = true
	state.mod_combos_config.esc_tab = { combo = "copy", tap = "none", hold = "none" }
	return state
end

--- A decoded config.toml without its version stamp.
local function config_rows(text)
	local document = decode(text or "")
	document._meta = nil
	return document
end

--- Asserts that a loaded state matches an expected.toml `hs` table.
local function assert_reads(state, expected)
	for field, value in pairs(expected) do
		if field ~= "tap_hold_config" and field ~= "mod_combos_config" then
			helpers.assert_eq(state[field], value, field)
		end
	end
	for _, field in ipairs({ "tap_hold_config", "mod_combos_config" }) do
		for id, binding in pairs(expected[field] or {}) do
			for slot, value in pairs(binding) do
				helpers.assert_eq(state[field][id][slot], value, field .. "." .. id .. "." .. slot)
			end
		end
	end
end

-- Action ids and thumb keys a driver spells its own way (TCL-002, TCL-004).
local SPELLINGS = helpers.shared() .. "/tests/corpus/tap_hold_spellings/"

helpers.describe("Spellings across drivers in the shared tap_hold.toml (tap-hold-spellings)", function()
	local expected = decode(assert(read(SPELLINGS .. "expected.toml"), "the spelling expectations are missing"))

	helpers.it("macOS reads PC action ids and thumb keys under its own (tap-hold-spellings)", function()
		with_folder(function(f)
			write(f.path, assert(read(SPELLINGS .. "pc_written.toml")))
			write(f.config_path, assert(read(SPELLINGS .. "pc_written.config.toml")))
			local state, status = f.load()
			helpers.assert_eq(status, "ok")
			assert_reads(state, expected.reads.pc_written.hs)
		end)
	end)

	helpers.it("macOS writes its action ids and thumb keys as the PC spells them (tap-hold-spellings)", function()
		with_folder(function(f)
			local state = f.config.build_default_state(f.keys, f.combos)
			for _, field in ipairs({ "tap_hold_config", "mod_combos_config" }) do
				for id, binding in pairs(expected.writes.hs.state[field]) do state[field][id] = binding end
			end
			helpers.assert_true(f.config.save_user_config(state, f.path), "the state is saved")
			local stored = decode(read(f.path))
			for key_id, entry in pairs(expected.writes.hs.file.tap_hold.keys) do
				helpers.assert_eq(stored.tap_hold.keys[key_id], entry, key_id)
			end
			for _, mac_id in ipairs({ "left_command", "right_option" }) do
				helpers.assert_nil(stored.tap_hold.keys[mac_id], "no Mac thumb id is written: " .. mac_id)
			end
			helpers.assert_eq(config_rows(read(f.config_path)).mod_combos.config.escape_then_tab,
				expected.writes.hs.config.mod_combos.config.escape_then_tab)
		end)
	end)

	helpers.it("a Mac thumb id loses to the PC key at its place and is named (tap-hold-spellings)", function()
		with_folder(function(f)
			write(f.path, assert(read(SPELLINGS .. "mac_thumb.toml")))
			local state = f.load()
			helpers.assert_eq(state.tap_hold_config.left_command.tap, "copy", "an old Mac id is still read")
			helpers.assert_eq(state.tap_hold_config.right_option.tap, "backspace")
			helpers.assert_eq(state.tap_hold_config.right_command.tap, "backspace", "the positional entry wins")
			local named = false
			for _, line in ipairs(f.warnings) do
				if line:find("tap_hold.keys.right_command", 1, true) then named = true end
			end
			helpers.assert_true(named, "the superseded Mac entry is named")
		end)
	end)
end)

-- TCL-007: every macOS save rendered tap_hold.toml afresh, dropping the user's
-- comments and the header the Linux writer puts on top.
helpers.describe("A macOS save edits tap_hold.toml line by line (tcl-007-keep-comments)", function()
	helpers.it("keeps the comments and the Linux header of the Linux pair (tcl-007-keep-comments)", function()
		with_folder(function(f)
			local source = assert(read(CORPUS .. "linux_written.toml"))
				.. "# My own note about the next key.\n[tap_hold.keys.escape]\ntap_action = \"copy\" # inline note\n"
			write(f.path, source)
			write(f.config_path, assert(read(CORPUS .. "linux_written.config.toml")))
			local state = f.load()
			state.tap_hold_config.escape = { tap = "paste", hold = "none" }
			helpers.assert_true(f.config.save_user_config(state, f.path))
			local text = read(f.path)
			helpers.assert_contains(text, "# tap_hold.toml — written by the Ergoptia tray menu.")
			helpers.assert_contains(text, "# My own note about the next key.")
			helpers.assert_eq(decode(text).tap_hold.keys.escape.tap_action, "paste")
			for _, line in ipairs(f.warnings) do
				helpers.assert_true(line:find("rewritten whole", 1, true) == nil, "the file is not rewritten: " .. line)
			end
		end)
	end)
end)

-- TCL-006: over a file laid on the shipped keys, a cleared tap or hold written as
-- an absent field read as the shipped one on Windows and Linux.
helpers.describe("Clearing a key over inherit_defaults (tcl-006-explicit-none)", function()
	helpers.it("a cleared tap and hold are written as nothing, not left out (tcl-006-explicit-none)", function()
		with_folder(function(f)
			write(f.path, '[_meta]\nschema_version = 1\n[tap_hold]\ninherit_defaults = true\n'
				.. '[tap_hold.keys.caps_lock]\ntap_action = "copy"\nhold_modifier = "ctrl"\n')
			local state = f.load()
			state.tap_hold_config.caps_lock = { tap = "none", hold = "none" }
			helpers.assert_true(f.config.save_user_config(state, f.path))
			helpers.assert_eq(decode(read(f.path)).tap_hold.keys.caps_lock, { tap_action = "none", hold_modifier = "" })
			local reloaded = f.load()
			helpers.assert_eq(reloaded.tap_hold_config.caps_lock, { tap = "none", hold = "none" }, "macOS reads it back as none")
		end)
	end)

	helpers.it("without inherit_defaults a cleared key is left out as before (tcl-006-explicit-none)", function()
		with_folder(function(f)
			write(f.path, '[_meta]\nschema_version = 1\n[tap_hold.keys.caps_lock]\ntap_action = "copy"\nhold_modifier = "ctrl"\n')
			local state = f.load()
			state.tap_hold_config.caps_lock = { tap = "none", hold = "none" }
			helpers.assert_true(f.config.save_user_config(state, f.path))
			helpers.assert_nil((decode(read(f.path)).tap_hold or {}).keys)
		end)
	end)
end)

-- TCL-005: SCHEMA.md bounds a delay to 0 < x <= 10 s; macOS took a longer global
-- delay and ran a key's delay <= 0 as the global without a word.
helpers.describe("Delays outside the bound in the shared tap_hold.toml (tcl-005-delay-bound)", function()
	helpers.it("a global delay above 10 s is named and not used (tcl-005-delay-bound)", function()
		with_folder(function(f)
			write(f.path, '[_meta]\nschema_version = 1\n[tap_hold]\ntime_activation_seconds = 12\n')
			local state = f.load()
			helpers.assert_eq(state.tap_hold_timeout_ms, f.config.build_default_state(f.keys, f.combos).tap_hold_timeout_ms)
			helpers.assert_true(table.concat(f.warnings, "\n"):find("tap_hold.time_activation_seconds", 1, true) ~= nil,
				"the warning names the file's leaf")
		end)
	end)

	for _, seconds in ipairs({ "0", "-0.5", "11" }) do
		helpers.it("a key's delay of " .. seconds .. " s is named, not silently replaced (tcl-005-delay-bound)", function()
			with_folder(function(f)
				write(f.path, '[_meta]\nschema_version = 1\n[tap_hold.keys.caps_lock]\ntap_action = "copy"\n'
					.. "time_activation_seconds = " .. seconds .. "\n")
				f.load()
				helpers.assert_true(table.concat(f.warnings, "\n"):find("tap_hold.keys.caps_lock.time_activation_seconds", 1, true)
					~= nil, "the warning names the key's delay: " .. table.concat(f.warnings, " | "))
			end)
		end)
	end
end)

helpers.describe("The shared tap_hold.toml on macOS (tap-hold-shared-file)", function()
	local expected = decode(assert(read(CORPUS .. "expected.toml"), "the corpus expectations are missing"))

	helpers.it("the macOS writer writes the corpus pair (tap-hold-shared-file)", function()
		with_folder(function(f)
			helpers.assert_true(f.config.save_user_config(corpus_state(f), f.path), "the corpus state is saved")
			helpers.assert_eq(read(f.path), read(CORPUS .. "macos_written.toml"), "tap_hold.toml byte for byte")
			helpers.assert_eq(config_rows(read(f.config_path)), config_rows(read(CORPUS .. "macos_written.config.toml")),
				"the config.toml rows as values")
		end)
	end)

	for _, name in ipairs(PAIRS) do
		helpers.it("the macOS reader reads the " .. name .. " pair as expected.toml says (tap-hold-shared-file)", function()
			with_folder(function(f)
				write(f.path, assert(read(CORPUS .. name .. ".toml")))
				write(f.config_path, assert(read(CORPUS .. name .. ".config.toml")))
				local state, status = f.load()
				helpers.assert_eq(status, "ok")
				assert_reads(state, expected.reads[name].hs)
			end)
		end)
	end

	helpers.it("a tap-hold row left in tap_hold.toml is named and not read (tap-hold-shared-file)", function()
		with_folder(function(f)
			write(f.path, '[_meta]\nschema_version = 1\n[tap_hold]\nenabled = true\nsticky_timeout_ms = 900\n')
			local state = f.load()
			helpers.assert_eq(state.sticky_timeout_ms, f.config.build_default_state(f.keys, f.combos).sticky_timeout_ms)
			local named = false
			for _, line in ipairs(f.warnings) do
				if line:find("tap_hold.sticky_timeout_ms", 1, true) and line:find("config.toml", 1, true) then named = true end
			end
			helpers.assert_true(named, "the warning names the leaf and its new home")
			state.tap_hold_config.tab = { tap = "copy", hold = "none" }
			helpers.assert_true(f.config.save_user_config(state, f.path))
			helpers.assert_eq(decode(read(f.path)).tap_hold.sticky_timeout_ms, 900, "the unread copy stays for the user")
		end)
	end)

	helpers.it("a macOS save over the Linux pair keeps every leaf macOS does not own (tap-hold-shared-file)", function()
		with_folder(function(f)
			local source = assert(read(CORPUS .. "linux_written.toml"))
			local config_source = assert(read(CORPUS .. "linux_written.config.toml"))
			write(f.path, source)
			write(f.config_path, config_source)
			local state = f.load()
			state.tap_hold_config.escape = { tap = "copy", hold = "none" }
			helpers.assert_true(f.config.save_user_config(state, f.path), "the change is saved")
			local before, after = decode(source), decode(read(f.path))
			after.tap_hold.keys.escape = nil
			-- The integration switch is macOS's own and always written.
			helpers.assert_eq(after.karabiner, { integration_enabled = true })
			after.karabiner = nil
			helpers.assert_eq(after, before, "only the escape key and macOS's own section changed")
			helpers.assert_eq(decode(read(f.path)).tap_hold.keys.escape, { tap_action = "copy" })
			helpers.assert_eq(read(f.config_path), config_source, "a save that changes no row leaves config.toml as it is")
		end)
	end)

	helpers.it("a macOS save and a macOS reset keep the keyboards set apart (keyboards-apart-file)", function()
		with_folder(function(f)
			local apart = '[keyboards.046d_c31c]\nname = "Pad"\n\n[keyboards.046d_c31c.keys.KeyA]\ntap_action = "copy"\n\n'
				.. '[keyboards.046d_c31c.chords]\nctrl_KeyA = "cut"\n'
			local source = assert(read(CORPUS .. "linux_written.toml")) .. "\n" .. apart
			write(f.path, source)
			local state = f.load()
			state.tap_hold_config.escape = { tap = "copy", hold = "none" }
			helpers.assert_true(f.config.save_user_config(state, f.path), "the change is saved")
			helpers.assert_eq(decode(read(f.path)).keyboards, decode(apart).keyboards, "after a save")
			local reset = f.config.build_default_state(f.keys, f.combos)
			helpers.assert_true(f.config.save_user_config(reset, f.path, true), "the reset is saved")
			helpers.assert_eq(decode(read(f.path)).keyboards, decode(apart).keyboards, "after a reset")
		end)
	end)

	helpers.it("reads the keys set apart as macOS binds them (keyboards-apart-read)", function()
		with_folder(function(f)
			write(f.path, '[tap_hold.keys.caps_lock]\ntap_action = "copy"\n\n'
				.. '[keyboards.046d_c31c.keys.CapsLock]\ntap_action = "enter"\nhold_modifier = "ctrl"\ntime_activation_seconds = 0.3\n\n'
				.. '[keyboards.046d_c31c.keys.AltLeft]\ntap_action = "copy"\n\n[keyboards.046d_c31c.keys.KeyA]\ntap_action = "copy"\n\n'
				.. '[keyboards.046d_c31c.keys.MediaPlayPause]\ntap_action = "cut"\n\n[keyboards.046d_c31c.keys.BrowserStop]\ntap_action = "cut"\n\n'
				.. '[keyboards.046d_c31c.chords]\nctrl_shift_KeyA = "enter"\nctrl_ShiftLeft = "copy"\nshift_ctrl_KeyB = "copy"\n\n'
				.. '[keyboards.built_in.keys.CapsLock]\nenabled = false\n\n[keyboards.desk.keys.CapsLock]\ntap_action = "cut"\n')
			local state = f.load()
			local caps_only = { optional = { "caps_lock" } }
			helpers.assert_eq(state.keyboards_apart["046d_c31c"], {
				keys = { caps_lock = { tap = "return", hold = "ctrl", timeout_ms = 300 }, left_option = { tap = "copy", hold = "none" },
					KeyA = { tap = "copy", hold = "none" }, MediaPlayPause = { tap = "cut", hold = "none" } },
				definitions = {
					{ id = "KeyA", label = "KeyA", added = true, typing = true, from = { key_code = "a", modifiers = caps_only } },
					{ id = "MediaPlayPause", label = "MediaPlayPause", added = true, typing = true,
						from = { consumer_key_code = "play_or_pause", modifiers = caps_only } } },
				chords = { { name = "ctrl_shift_KeyA", mods = { ctrl = true, shift = true }, tap = "return",
					from = { key_code = "a", modifiers = caps_only } } } })
			helpers.assert_eq(state.keyboards_apart.built_in, { keys = { caps_lock = { tap = "none", hold = "none" } }, definitions = {}, chords = {} })
			local all = require("tap_hold.engine.keyboards_apart").all_bindings(state)
			helpers.assert_eq(all.caps_lock.tap, "copy")
			helpers.assert_eq(all["tap_hold__046d_c31c__caps_lock"].tap, "return", "a reader of every binding meets it")
			helpers.assert_eq(all["tap_hold__046d_c31c__ctrl_shift_KeyA"].tap, "return", "a chord's too")
			local named = false
			for _, line in ipairs(f.warnings) do named = named or line:find("keyboards.desk", 1, true) ~= nil end
			helpers.assert_true(named, "a keyboard with no model name is named: " .. table.concat(f.warnings, " | ") .. " / " .. table.concat(f.errors, " | "))
			write(f.path, '[tap_hold.keys.caps_lock]\ntap_action = "copy"\n')
			state = f.load()
			helpers.assert_nil(state.keyboards_apart)
			helpers.assert_eq(require("tap_hold.engine.keyboards_apart").all_bindings(state), state.tap_hold_config)
		end)
	end)

	helpers.it("a delay refused on one keyboard is named and follows the global one (keyboards-apart-delay)", function()
		with_folder(function(f)
			write(f.path, '[keyboards.046d_c31c.keys.CapsLock]\ntap_action = "copy"\ntime_activation_seconds = 99\n')
			helpers.assert_eq(f.load().keyboards_apart["046d_c31c"].keys, { caps_lock = { tap = "copy", hold = "none" } })
			helpers.assert_contains(table.concat(f.warnings, "\n"), "keyboards.046d_c31c.keys.CapsLock.time_activation_seconds")
		end)
	end)

	helpers.it("a change of one keyboard's keys keeps every other line of the file (keyboards-editor-save)", function()
		with_folder(function(f)
			local rest = '# My keys\n[_meta]\nschema_version = 1\n\n[tap_hold.keys.caps_lock]\ntap_action = "copy" # the best one\n'
			write(f.path, rest .. '\n[keyboards.046d_c31c]\nname = "Pad"\n\n[keyboards.046d_c31c.keys.KeyA]\ntap_action = "copy"\n')
			local state = f.load()
			state.edit_keyboards = function(document)
				document.keyboards["046d_c31c"].keys.KeyB = { tap_action = "cut" }
				document.keyboards["046d_c31c"].keys.KeyA = nil
			end
			helpers.assert_eq(f.config.save_user_config(state, f.path), true)
			local saved = Fixture.read(f.path)
			helpers.assert_eq(saved:sub(1, #rest), rest, "the comments stay")
			helpers.assert_eq(Fixture.decode(saved).keyboards, { ["046d_c31c"] = { name = "Pad", keys = { KeyB = { tap_action = "cut" } } } })
			helpers.assert_eq(f.load().keyboards_apart["046d_c31c"].keys.KeyB, { tap = "cut", hold = "none" })
		end)
	end)

	helpers.it("a first change creates the file with that keyboard alone (keyboards-editor-save)", function()
		with_folder(function(f)
			local state = f.load()
			state.edit_keyboards = function(document) document.keyboards = { built_in = { chords = { ctrl_KeyA = "copy" } } } end
			helpers.assert_eq(f.config.save_user_config(state, f.path), true)
			helpers.assert_eq(Fixture.decode(Fixture.read(f.path)).keyboards, { built_in = { chords = { ctrl_KeyA = "copy" } } })
		end)
	end)

	helpers.it("a macOS reset replaces macOS's keys and keeps the Linux-only ones (tap-hold-shared-file)", function()
		with_folder(function(f)
			write(f.path, assert(read(CORPUS .. "linux_written.toml")))
			local state = f.config.build_default_state(f.keys, f.combos)
			helpers.assert_true(f.config.save_user_config(state, f.path, true), "the reset is saved")
			local stored = decode(read(f.path))
			helpers.assert_eq(stored.tap_hold.keys, { win = { hold_modifier = "ctrl+alt" } })
			helpers.assert_eq(stored._meta.schema_version, 1)
		end)
	end)

	helpers.it("a hold macOS cannot run is named in the file and kept (tap-hold-shared-file)", function()
		with_folder(function(f)
			write(f.path, '[_meta]\nschema_version = 1\n[tap_hold.keys.caps_lock]\ntap_action = "copy"\nhold_modifier = "win"\n')
			local state = f.load()
			helpers.assert_eq(state.tap_hold_config.caps_lock, { tap = "copy", hold = "none" })
			helpers.assert_true(#f.warnings > 0 and f.warnings[1]:find("tap_hold.keys.caps_lock.hold_modifier", 1, true) ~= nil,
				"the warning names the file's leaf")
			state.tap_hold_config.tab = { tap = "copy", hold = "none" }
			helpers.assert_true(f.config.save_user_config(state, f.path))
			helpers.assert_eq(decode(read(f.path)).tap_hold.keys.caps_lock.hold_modifier, "win")
		end)
	end)

	helpers.it("an old [tap_holds] section pasted into the file is kept and not read (tap-hold-shared-file)", function()
		with_folder(function(f)
			write(f.path, '[_meta]\nschema_version = 1\n[tap_holds.config.escape]\ntap = "copy"\n')
			local state = f.load()
			helpers.assert_eq(state.tap_hold_config.escape, { tap = "none", hold = "none" })
			state.tap_hold_config.tab = { tap = "copy", hold = "none" }
			helpers.assert_true(f.config.save_user_config(state, f.path))
			local stored = decode(read(f.path))
			helpers.assert_eq(stored.tap_holds, { config = { escape = { tap = "copy" } } })
			helpers.assert_eq(stored.tap_hold.keys, { tab = { tap_action = "copy" } })
		end)
	end)

	helpers.it("a file a newer build saved is read and never written (tap-hold-shared-file)", function()
		with_folder(function(f)
			local source = '[_meta]\nschema_version = 99\n[tap_hold.keys.caps_lock]\ntap_action = "copy"\n'
			write(f.path, source)
			local state = f.load()
			helpers.assert_eq(state.tap_hold_config.caps_lock.tap, "copy")
			state.tap_hold_timeout_ms = 300
			helpers.assert_eq(f.config.save_user_config(state, f.path), false)
			helpers.assert_eq(read(f.path), source)
		end)
	end)

	-- A hold written as the menu's label (« Maj », the French Shift) names no
	-- modifier on any driver: the user is told once, not the log alone (field
	-- report 2026-12-15). A modifier only another driver holds stays a log note.
	helpers.it("tells the user a hold that names no modifier (tap-hold-unknown-hold-notice)", function()
		with_folder(function(f)
			local TapHoldFile = require("tap_hold.engine.file")
			local real, told = TapHoldFile.notify_unknown_hold, {}
			TapHoldFile.notify_unknown_hold = function(key_id, value) told[#told + 1] = key_id .. "=" .. value end
			write(f.path, '[tap_hold.keys.caps_lock]\ntap_action = "copy"\nhold_modifier = "Maj"\n'
				.. '[tap_hold.keys.left_shift]\nhold_modifier = "win"\n')
			local ok, err = pcall(function()
				f.load()
				f.load()
			end)
			TapHoldFile.notify_unknown_hold = real
			assert(ok, tostring(err))
			helpers.assert_eq(told, { "caps_lock=Maj" }, "told once, and only for the value no driver knows")
		end)
	end)

	helpers.it("an old config_karabiner.toml is carried over once (tap-hold-shared-file)", function()
		with_folder(function(f)
			local legacy = f.dir .. "/config_karabiner.toml"
			local text = assert(read(CORPUS .. "macos_legacy.toml"))
			write(legacy, text)
			local TapHoldFile = require("tap_hold.engine.file")
			helpers.assert_eq({ TapHoldFile.import_legacy(f.path, f.files) }, { true, "imported" })
			-- The boot then versions config.toml: its v22 step moves the rows on.
			write(f.config_path, "[_meta]\nschema_version = 21\n")
			local Engine = require("settings.engine.migration.migrate")
			local registry = assert(Engine.validate_registry(decode(table.concat({
				"[registry]", "current_version = 22", "unstamped_version = 2", "oldest_version = 21",
				"[steps.v21_to_v22]", "from = 21", "to = 22", 'drivers = ["hs"]', 'reason = "Contract."', "ops = [",
				'{ op = "import_companion", file = "tap_hold.toml", section = "tap_hold", key = "enabled", to_section = "tap_holds" },',
				'{ op = "import_companion", file = "tap_hold.toml", section = "tap_hold", key = "lone_modifier_tap_max_ms", to_section = "tap_holds" },',
				'{ op = "import_companion", file = "tap_hold.toml", section = "tap_hold", key = "sticky_timeout_ms", to_section = "tap_holds" },',
				'{ op = "import_companion", file = "tap_hold.toml", section = "mod_combos", to_section = "mod_combos" },',
				"]" }, "\n"))))
			-- Through the native configuration owner, as the boot runs it: the
			-- engine refuses a substituted adapter, so the fixture's writer steps aside.
			local fixture_write = f.files.write_if_unchanged
			f.files.write_if_unchanged = f.native_write
			local called, result = pcall(Engine.run, { path = f.config_path, driver = "hs", registry = registry,
				stamp = STAMP, companions = { ["tap_hold.toml"] = f.path } })
			f.files.write_if_unchanged = fixture_write
			assert(called, tostring(result))
			helpers.assert_eq(result.status, "migrated", tostring(result.detail))
			helpers.assert_eq(decode(read(f.path)), decode(read(CORPUS .. "macos_written.toml")))
			helpers.assert_eq(config_rows(read(f.config_path)), config_rows(read(CORPUS .. "macos_written.config.toml")))
			helpers.assert_eq(read(legacy), nil, "the old file is no longer read")
			helpers.assert_eq(read(legacy .. ".migrated"), text, "the old file is kept as a backup")
			helpers.assert_eq({ TapHoldFile.import_legacy(f.path, f.files) }, { true, "none" })
			write(legacy, text)
			helpers.assert_eq({ TapHoldFile.import_legacy(f.path, f.files) }, { true, "kept" })
			helpers.assert_eq(read(legacy), text, "with both files present the old one is left alone")
		end)
	end)

	helpers.it("an unparseable config_karabiner.toml is refused, not carried over (tap-hold-shared-file)", function()
		with_folder(function(f)
			write(f.dir .. "/config_karabiner.toml", "[tap_holds\n")
			local TapHoldFile = require("tap_hold.engine.file")
			helpers.assert_eq({ TapHoldFile.import_legacy(f.path, f.files) }, { false, "unparseable" })
			helpers.assert_eq(read(f.path), nil)
		end)
	end)
end)

require("tests.lua.keyboard.tap_hold_keyboards_contract").register(helpers)
