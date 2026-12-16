--- tests/unit/keyboard/engine/config/test_sparse_load.lua

--- ==============================================================================
--- MODULE: Remap Configuration Sparse Loading
--- DESCRIPTION:
--- The remap writer persists only non-neutral leaves, so an absent table, key,
--- slot or timing is the neutral value and never a damaged save. Loading such a
--- file must yield the complete neutral runtime shape without a warning: the
--- daily errors file keeps every WARNING, and a sparse file is the normal case.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "keyboard.engine.runtime.config", "tap_hold.engine.file", "core.fs.adapters.file_system", "core.logger.engine.logger",
	"core.text.engine.toml.codec", "core.text.engine.toml_codec" }

--- Loads one remap configuration source through the real codec.
--- @param source string The source in the Karabiner model layout; the file
---   holds its shared tap_hold.toml text.
--- @return table state Loaded runtime state.
--- @return string status Load classification.
--- @return table warnings Every formatted WARNING line.
--- @return table config The loaded module.
local function load(source)
	local warnings, state, status, config = {}, nil, nil, nil
	helpers.with_stub_scope(MODULES, function()
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		config = helpers.load_with_stubs("keyboard.engine.runtime.config")
		local files = require("core.fs.adapters.file_system")
		local old_read = files.read_with_status
		local Text = require("tests.support.keyboard.tap_hold_file_text")
		local path = "sparse-remap-config.toml"
		local text, config_text = Text.file(source)
		-- The manifest rows are read from the config.toml beside the file.
		files.read_with_status = function(target)
			if target == Text.config_path(path) then return config_text, config_text and "ok" or "absent" end
			return text, "ok"
		end
		local ok, err = pcall(function()
			state, status = config.load_user_config({ { id = "escape" }, { id = "tab" } },
				{ { id = "esc_tab" } }, "sparse-remap-config.toml")
		end)
		files.read_with_status = old_read
		if not ok then error(err, 0) end
	end)
	return state, status, warnings, config
end

helpers.describe("Remap configuration sparse loading", function()
	helpers.it("reads an empty file as the complete neutral state without warnings", function()
		local state, status, warnings, config = load("")
		helpers.assert_eq(status, "ok")
		helpers.assert_eq(warnings, {})
		local neutral = config.build_default_state({ { id = "escape" }, { id = "tab" } }, { { id = "esc_tab" } })
		helpers.assert_eq(state.tap_holds_enabled, false)
		helpers.assert_eq(state.tap_hold_config, neutral.tap_hold_config)
		helpers.assert_eq(state.mod_combos_config, neutral.mod_combos_config)
		helpers.assert_eq(state.tap_hold_timeout_ms, neutral.tap_hold_timeout_ms)
		helpers.assert_eq(state.sticky_timeout_ms, neutral.sticky_timeout_ms)
		helpers.assert_eq(state.simultaneous_threshold_ms, neutral.simultaneous_threshold_ms)
		helpers.assert_eq(state.combo_symmetric, neutral.combo_symmetric)
	end)

	helpers.it("completes a partial binding with neutral slots and keeps unknown fields", function()
		local state, _, warnings = load('[tap_holds.config.escape]\ntap = "paste"\n'
			.. '[tap_holds.config.escape.custom]\nnote = "keep"\n'
			.. '[mod_combos.config.esc_tab]\nhold = "ctrl"\n')
		helpers.assert_eq(warnings, {})
		helpers.assert_eq(state.tap_hold_config.escape, { tap = "paste", hold = "none", custom = { note = "keep" } })
		helpers.assert_eq(state.tap_hold_config.tab, { tap = "none", hold = "none" })
		helpers.assert_eq(state.mod_combos_config.esc_tab, { tap = "none", hold = "ctrl", combo = "none" })
	end)

	helpers.it("uses safe defaults for invalid stored timings (remap-timing-load-invalid)", function()
		require("settings.engine.migration.outdated").reset_for_tests()
		local state, status, _, config = load('[tap_holds]\ntimeout_ms = 0\nsticky_timeout_ms = 0.5\n'
			.. '[mod_combos]\nsimultaneous_threshold_ms = -2\n')
		local neutral = config.build_default_state({ { id = "escape" }, { id = "tab" } }, { { id = "esc_tab" } })
		helpers.assert_eq(status, "ok")
		helpers.assert_eq(state.tap_hold_timeout_ms, neutral.tap_hold_timeout_ms)
		helpers.assert_eq(state.sticky_timeout_ms, neutral.sticky_timeout_ms)
		helpers.assert_eq(state.simultaneous_threshold_ms, neutral.simultaneous_threshold_ms)
		require("settings.engine.migration.outdated").reset_for_tests()
	end)

	helpers.it("reads a stored one-shot timeout of 0 as no time limit (one-shot-timeout-setting)", function()
		require("settings.engine.migration.outdated").reset_for_tests()
		local state, status = load('[tap_holds]\nsticky_timeout_ms = 0\n')
		helpers.assert_eq(status, "ok")
		helpers.assert_eq(state.sticky_timeout_ms, 0, "0 is kept, not replaced by the default")
		local negative, _, _, config = load('[tap_holds]\nsticky_timeout_ms = -5\n')
		local neutral = config.build_default_state({ { id = "escape" }, { id = "tab" } }, { { id = "esc_tab" } })
		helpers.assert_eq(negative.sticky_timeout_ms, neutral.sticky_timeout_ms, "a negative timeout keeps the default")
		require("settings.engine.migration.outdated").reset_for_tests()
	end)

	helpers.it("still warns about a present value of the wrong type", function()
		local state, _, warnings = load('[tap_holds]\nconfig = "opaque"\ntimeout_ms = "slow"\n')
		helpers.assert_eq(#warnings, 2, table.concat(warnings, " | "))
		helpers.assert_eq(state.tap_hold_config.escape, { tap = "none", hold = "none" })
	end)

	helpers.it("names outdated bindings once and never refuses a save over them (config-outdated-karabiner)", function()
		-- A retired key's scalar value reached the save, whose encoding asserted
		-- a table: every remap save failed with an ERROR. Retired entries were
		-- kept and re-saved in silence.
		-- The shared tap_hold.toml names a key no driver has, the config.toml
		-- beside it a combination no driver has; another driver's keys are not
		-- outdated here.
		local source = '[_meta]\nschema_version = 1\n[tap_hold.keys]\nretired_key = "legacy"\n'
			.. '[tap_hold.keys.escape]\ntap_action = "copy"\n'
		local config_source = '[mod_combos.config.retired_combo]\nhold = "ctrl"\n'
		helpers.with_stub_scope({ "keyboard.engine.runtime.config", "tap_hold.engine.file", "core.fs.adapters.file_system",
			"core.logger.engine.logger", "core.logger.engine.shim", "core.text.engine.toml.codec", "core.text.engine.toml_codec" }, function()
			local warnings, errors = {}, {}
			local logger = helpers.make_logger_stub()
			logger.warn = function(_, fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end
			logger.error = function(_, fmt, ...) errors[#errors + 1] = string.format(fmt, ...) end
			package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
			require("settings.engine.migration.outdated").reset_for_tests()
			local config = helpers.load_with_stubs("keyboard.engine.runtime.config")
			local files = require("core.fs.adapters.file_system")
			local old_read, old_write = files.read_with_status, files.write_if_unchanged
			local written
			local config_path = require("tests.support.keyboard.tap_hold_file_text").config_path("karabiner.toml")
			files.read_with_status = function(target)
				if target == config_path then return config_source, "ok" end
				return source, "ok"
			end
			files.write_if_unchanged = function(target, content)
				helpers.assert_true(target ~= config_path, "no config.toml row changes")
				written = content; return true
			end
			local ok, err = pcall(function()
				local keys, combos = { { id = "escape" }, { id = "tab" } }, { { id = "esc_tab" } }
				local state, status = config.load_user_config(keys, combos, "karabiner.toml")
				helpers.assert_eq(status, "ok")
				helpers.assert_nil(state.tap_hold_config.retired_key)
				helpers.assert_nil(state.mod_combos_config.retired_combo)
				helpers.assert_eq(state.tap_hold_config.escape, { tap = "copy", hold = "none" })
				local text = table.concat(warnings, "\n")
				helpers.assert_eq(#warnings, 2, text)
				for _, entry in ipairs({ { "tap_hold.keys.retired_key", "karabiner.toml" },
					{ "mod_combos.config.retired_combo", config_path } }) do
					helpers.assert_true(text:find("'" .. entry[1] .. "' in '" .. entry[2] .. "'", 1, true) ~= nil,
						entry[1] .. ": " .. text)
				end
				config.load_user_config(keys, combos, "karabiner.toml")
				helpers.assert_eq(#warnings, 2, "a reload does not name them again")
				state.tap_hold_config.tab = { tap = "paste", hold = "none" }
				helpers.assert_true(config.save_user_config(state, "karabiner.toml"), "the save is never refused")
				helpers.assert_eq(errors, {})
				local stored = require("core.text.engine.toml.codec").decode(written)
				helpers.assert_eq(stored.tap_hold.keys.tab.tap_action, "paste")
				helpers.assert_eq(stored.tap_hold.keys.retired_key, "legacy", "a retired entry stays for the user to fix")
				helpers.assert_nil(stored.mod_combos, "the combination stays in config.toml")
				source = '[_meta]\nschema_version = 1\n[tap_hold.keys]\ntab = "legacy"\n'
				local known = config.load_user_config(keys, combos, "karabiner.toml")
				helpers.assert_eq(known.tap_hold_config.tab, { tap = "none", hold = "none" }, "it runs as neutral")
				helpers.assert_true(table.concat(warnings, "\n"):find("'tap_hold.keys.tab' in 'karabiner.toml'", 1, true)
					~= nil, "a known key's unusable binding is named too")
			end)
			files.read_with_status, files.write_if_unchanged = old_read, old_write
			if not ok then error(err, 0) end
		end)
	end)
end)

-- Full-state saves do not prove an explicit intent to repair an obsolete leaf.
-- Keep its raw model when the carried value is the neutral read result.
helpers.describe("Remap obsolete scalar leaves", function()
	local leaves = {
		{ section = "tap_holds", key = "timeout_ms", state = "tap_hold_timeout_ms", literal = '"slow"', raw = "slow",
			file = "tap_hold.time_activation_seconds" },
		{ section = "tap_holds", key = "sticky_timeout_ms", state = "sticky_timeout_ms", literal = '"later"', raw = "later",
			file = "tap_holds.sticky_timeout_ms", config = true },
		{ section = "mod_combos", key = "simultaneous_threshold_ms", state = "simultaneous_threshold_ms", literal = '"soon"', raw = "soon",
			file = "mod_combos.simultaneous_threshold_ms", config = true },
		{ section = "mod_combos", key = "enabled", state = "mod_combos_enabled", literal = '"old"', raw = "old",
			file = "mod_combos.enabled", config = true },
		{ section = "tap_holds", key = "timeout_ms", state = "tap_hold_timeout_ms", literal = "0", raw = 0,
			file = "tap_hold.time_activation_seconds" },
		{ section = "tap_holds", key = "sticky_timeout_ms", state = "sticky_timeout_ms", literal = "0.5", raw = 0.5,
			file = "tap_holds.sticky_timeout_ms", config = true },
		{ section = "mod_combos", key = "simultaneous_threshold_ms", state = "simultaneous_threshold_ms", literal = "-2", raw = -2,
			file = "mod_combos.simultaneous_threshold_ms", config = true },
	}
	local function source(leaf)
		return '[' .. leaf.section .. ']\n' .. leaf.key .. ' = ' .. leaf.literal
			.. '\n[future]\nkeep = "independent"\n[tap_holds.config.escape.custom]\nnote = "keep"\n'
	end
	--- Runs body against one real file holding `original`, a source in the
	--- Karabiner model layout (written as its shared tap_hold.toml text,
	--- `f.original`), or the raw bytes when `raw` is set.
	local function with_file(original, body, raw)
		helpers.with_stub_scope({ "keyboard.engine.runtime.config", "tap_hold.engine.file", "core.fs.adapters.file_system",
			"core.logger.engine.logger", "core.logger.engine.shim", "core.text.engine.toml_codec", "core.text.engine.toml.codec" }, function()
			local warnings, errors = {}, {}
			local logger = helpers.make_logger_stub()
			logger.warn = function(_, fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end
			logger.error = function(_, fmt, ...) errors[#errors + 1] = string.format(fmt, ...) end
			package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
			require("settings.engine.migration.outdated").reset_for_tests()
			local config = helpers.load_with_stubs("keyboard.engine.runtime.config")
			local path = require("tests.support.keyboard.tap_hold_file_text").private_path()
			local function write(text)
				local file = assert(io.open(path, "wb")); assert(file:write(text)); assert(file:close())
			end
			local function read()
				local file = assert(io.open(path, "rb")); local text = assert(file:read("*a")); assert(file:close()); return text
			end
			local Text = require("tests.support.keyboard.tap_hold_file_text")
			local original_config
			if not raw then original, original_config = Text.file(original) end
			write(original)
			Text.write_config(path, original_config)
			local files = require("core.fs.adapters.file_system")
			local native_read, native_write = files.read_with_status, files.write_if_unchanged
			local controls = { writes = 0 }
			files.write_if_unchanged = function(destination, content, expected)
				-- The manifest rows publish to the config.toml beside it, counted apart.
				if destination == Text.config_path(path) then
					controls.config_writes = (controls.config_writes or 0) + 1
					return native_write(destination, content, expected)
				end
				controls.writes = controls.writes + 1
				helpers.assert_eq(destination, path)
				helpers.assert_eq(expected, { status = "ok", content = controls.expected or original })
				if controls.before_publish then controls.before_publish() end
				return native_write(destination, content, expected)
			end
			local function load()
				return config.load_user_config({ { id = "escape" } }, { { id = "esc_tab" } }, path)
			end
			local ok, err = pcall(body, { config = config, files = files, path = path, warnings = warnings,
				errors = errors, controls = controls, load = load, read = read, write = write,
				decode = function(text) return Text.model(text, Text.read_config(path)) end, file = function(text) local tap, rows = Text.file(text); Text.write_config(path, rows); return tap end, original = original, native_read = native_read })
			files.read_with_status, files.write_if_unchanged = native_read, native_write
			Text.remove_private(path)
			if not ok then error(err, 0) end
		end)
	end
	for _, leaf in ipairs(leaves) do
		local identity = leaf.section .. "." .. leaf.key
		helpers.it("keeps an obsolete leaf through unrelated ordinary saves: " .. identity, function()
			local original = source(leaf)
			with_file(original, function(f)
				local state, status = f.load()
				helpers.assert_eq(status, "ok")
				helpers.assert_eq(#f.warnings, 1)
				-- A config.toml row is named in the config.toml beside tap_hold.toml.
				local owner = leaf.config and require("tests.support.keyboard.tap_hold_file_text").config_path(f.path) or f.path
				helpers.assert_contains(f.warnings[1], "'" .. leaf.file .. "' in '" .. owner .. "'")
				f.load()
				helpers.assert_eq(#f.warnings, 1, "re-reading the same obsolete entry warns once")
				state.tap_hold_config.escape.tap = "paste"
				helpers.assert_true(f.config.save_user_config(state, f.path))
				local decoded = f.decode(f.read())
				helpers.assert_eq(decoded[leaf.section][leaf.key], leaf.raw)
				helpers.assert_eq(decoded.future.keep, "independent")
				helpers.assert_eq(decoded.tap_holds.config.escape.custom.note, "keep")
				helpers.assert_eq(decoded.tap_holds.config.escape.tap, "paste")
				helpers.assert_eq(f.errors, {}, "an obsolete read is not a native or persistence error")
				helpers.assert_eq(#f.warnings, 1)
				local reloaded = f.load()
				helpers.assert_eq(reloaded[leaf.state], state[leaf.state], "the runtime still uses its neutral read result")
			end)
		end)
		helpers.it("refuses an unowned repair and permits retry after manual repair: " .. identity, function()
			local original = source(leaf)
			with_file(original, function(f)
				local state = f.load()
				if leaf.key == "enabled" then state[leaf.state] = false else state[leaf.state] = state[leaf.state] + 13 end
				helpers.assert_eq(f.config.save_user_config(state, f.path), false)
				helpers.assert_eq(f.read(), f.original)
				helpers.assert_eq(f.controls.writes, 0)
				helpers.assert_contains(f.errors[1], f.path)
				helpers.assert_contains(f.errors[1], identity)
				local repaired = f.file((original:gsub(leaf.literal, leaf.key == "enabled" and "true" or "217", 1)))
				f.write(repaired); f.controls.expected = repaired
				helpers.assert_true(f.config.save_user_config(state, f.path))
				local decoded = f.decode(f.read())
				helpers.assert_eq(decoded[leaf.section][leaf.key], state[leaf.state])
				helpers.assert_eq(decoded.future.keep, "independent")
			end)
		end)
		helpers.it("does not mistake an externally changed leaf for an explicit repair: " .. identity, function()
			local original = '[' .. leaf.section .. ']\n' .. leaf.key .. ' = '
				.. (leaf.key == "enabled" and "false" or "217") .. '\n[future]\nkeep = "independent"\n'
			with_file(original, function(f)
				local state = f.load()
				local external = f.file(source(leaf))
				f.write(external)
				helpers.assert_eq(f.config.save_user_config(state, f.path), false)
				helpers.assert_eq(f.read(), external)
				helpers.assert_eq(f.controls.writes, 0)
				helpers.assert_eq(#f.warnings, 1)
			end)
		end)
	end

	helpers.it("retains the existing publication source fence for preserved obsolete leaves", function()
		local original = source(leaves[1])
		with_file(original, function(f)
			local state = f.load()
			state.tap_hold_config.escape.tap = "paste"
			local external = f.original .. '\n[foreign_writer]\nkeep = "new"\n'
			f.controls.before_publish = function() f.write(external) end
			helpers.assert_eq(f.config.save_user_config(state, f.path), false)
			helpers.assert_eq(f.read(), external)
			helpers.assert_eq(f.controls.writes, 1)
		end)
	end)

	helpers.it("retains malformed-file refusal and writes no candidate", function()
		local original = "[tap_holds\ntimeout_ms = broken ]]\n"
		with_file(original, function(f)
			local state, status = f.load()
			helpers.assert_nil(state)
			helpers.assert_eq(status, "error")
			local neutral = f.config.build_default_state({ { id = "escape" } }, { { id = "esc_tab" } })
			helpers.assert_eq(f.config.save_user_config(neutral, f.path), false)
			helpers.assert_eq(f.read(), original)
			helpers.assert_eq(f.controls.writes, 0)
		end, true)
	end)
end)

return true
