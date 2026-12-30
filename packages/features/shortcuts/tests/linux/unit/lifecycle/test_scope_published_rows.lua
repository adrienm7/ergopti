--- tests/unit/shortcuts/lifecycle/test_scope_published_rows.lua

--- ==============================================================================
--- MODULE: What a Shortcuts restore or clear leaves in the file (Linux)
--- DESCRIPTION:
--- Over the real owners: every stored pair, chord and legacy parameter of the
--- scope is cleared and nothing else; a second request on the same owner backs
--- up to its own file; the menu request names its backup by date, tells the
--- running sequences and reports a pending write to the quit guard.
--- ==============================================================================

package.loaded["tests.support.settings.scope.shortcuts_scope_fixture"] = nil
local Fixture = require("tests.support.settings.scope.shortcuts_scope_fixture")
local helpers, Sandbox, Codec, with_scope = Fixture.helpers, Fixture.Sandbox, Fixture.Codec, Fixture.with_scope

local SOURCE = '[shortcuts]\nenabled = true\n'
	.. '[shortcuts.key_combination_taps]\nalt_gr_then_backspace = "none"\nalt_gr_then_delete = "enter"\nfuture_then_pair = "keep"\n'
	.. '[shortcuts.key_combination_holds]\nalt_gr_then_enter = "none"\n'
	.. '[mod_combos.config.alt_gr_then_escape]\ncombo = "none"\nsibling = 1\n'
	.. '[mod_combos.config.alt_gr_then_left_alt]\ncombo = "enter"\n[mod_combos.config.alt_gr_then_left_ctrl]\ncombo = "tab"\n'
	.. '[linux.action_parameters]\nkeyboard__primary_k__open_url = "https://a.example"\n'
	.. 'keyboard__primary_j__open_url = "https://b.example"\ntap_3__open_url = "https://c.example"\n'

--- The document a clear of SOURCE leaves.
local CLEARED = {
	shortcuts = { key_combination_taps = { future_then_pair = "keep" }, key_combination_holds = {},
		keyboard = { meta_period = "none", meta_star = "none" },
		script_control = { script_altgr_backspace = "none", script_altgr_delete = "none",
			script_altgr_enter = "none", script_altgr_escape = "none" },
		sequences = { ["release-left_ctrl-left_shift"] = "none" } },
	mod_combos = { config = { alt_gr_then_escape = { sibling = 1 }, alt_gr_then_left_alt = {},
		alt_gr_then_left_ctrl = {} } },
	linux = { action_parameters = { tap_3__open_url = "https://c.example" } },
}

local function read(path) return Codec.decode(Sandbox.read_bytes(path)) end

--- Records the log lines of the scope module, which loads after this.
local function logger(lines)
	package.loaded["core.logger.engine.shim"] = setmetatable({}, { __index = function(_, level)
		return function(_, message, ...) lines[#lines + 1] = level .. ": " .. string.format(message, ...) end
	end })
end

helpers.describe("shortcut scope: the published file (Linux)", function()
	helpers.it("(mutation-scope) a clear empties every row it owns and keeps every other", function()
		with_scope(function(scope, _, _, path)
			helpers.assert_eq(scope.apply("clear"), true)
			helpers.assert_eq(read(path), CLEARED)
		end, SOURCE)
	end)

	helpers.it("(mutation-scope) a clear after a restore removes what the restore wrote, with its own backup", function()
		with_scope(function(scope, _, controls, path, backup)
			helpers.assert_eq(scope.apply("recommended"), true)
			local restored = read(path)
			helpers.assert_eq(restored.shortcuts.key_combination_taps.left_alt_then_caps_lock, "caps_word")
			helpers.assert_eq(restored.shortcuts.key_combination_taps.alt_gr_then_delete, nil)
			helpers.assert_eq(restored.mod_combos.config.alt_gr_then_escape, { sibling = 1 })
			helpers.assert_eq(scope.apply("clear"), true)
			helpers.assert_eq(read(path).shortcuts.key_combination_taps, { future_then_pair = "keep" })
			helpers.assert_eq(controls.backups, { backup, backup .. ".edit-1" })
			helpers.assert_eq(scope.release(), true)
			helpers.assert_eq(scope.revert(), false, "a released request keeps no inverse")
		end, SOURCE)
	end)

	helpers.it("(mutation-scope) a configuration file that does not exist yet can be cleared", function()
		with_scope(function(scope, _, _, path)
			os.remove(path)
			helpers.assert_eq(scope.apply("clear"), true)
			helpers.assert_eq(read(path).shortcuts.keyboard.meta_star, "none")
		end, "")
	end)

	helpers.it("(mutation-scope) a group with no slot is refused by name", function()
		with_scope(function(_, owners, controls, path)
			local keyboard = setmetatable({ available_slots = function() return {} end }, { __index = owners.keyboard })
			local ok, detail = pcall(require("shortcuts.engine.scope").new, { path = path, backup_path = path .. ".b",
				files = controls.files, keyboard = keyboard, only = "keyboard_group:primary_" })
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("keyboard group primary_ has no slot", 1, true) ~= nil, tostring(detail))
		end)
	end)
end)

helpers.describe("shortcut scope: publication refused and owners held (Linux)", function()
	helpers.it("(mutation-scope) the pause-proof manager is off while the other owners change", function()
		with_scope(function(scope, owners)
			local seen
			local apply = owners.taps.apply_configuration
			owners.taps.apply_configuration = function(...)
				seen = { owners.manager.is_enabled(), owners.manager.is_wrap_enabled and owners.manager.is_wrap_enabled() }
				return apply(...)
			end
			helpers.assert_eq(scope.apply("recommended"), true)
			helpers.assert_eq(seen[1], false)
			helpers.assert_eq(owners.manager.is_enabled(), true)
		end)
	end)

	helpers.it("(mutation-scope) a written chord value nothing can run is never published", function()
		with_scope(function(scope, _, controls, path)
			local Writer = require("core.text.engine.toml_codec.writer")
			local prepare, source = Writer.prepare_batch, Sandbox.read_bytes(path)
			Writer.prepare_batch = function(...)
				local ok, why, bytes, prior = prepare(...)
				return ok, why, bytes:gsub('script_altgr_enter = "none"', 'script_altgr_enter = "retired"'), prior
			end
			local called, committed = pcall(scope.apply, "clear")
			Writer.prepare_batch = prepare
			helpers.assert_true(called, tostring(committed))
			helpers.assert_eq(committed, false)
			helpers.assert_eq(Sandbox.read_bytes(path), source)
		end)
	end)

	helpers.it("(mutation-scope) an inventory without the pair lease is refused with that reason", function()
		with_scope(function(scope, owners)
			local snapshot = owners.combinations.configuration_snapshot
			owners.combinations.configuration_snapshot = function() return nil end
			local committed, detail = scope.apply("clear")
			owners.combinations.configuration_snapshot = snapshot
			helpers.assert_eq(committed, false)
			helpers.assert_true(tostring(detail):find("requires its exact lease", 1, true) ~= nil, tostring(detail))
		end)
	end)
end)

helpers.describe("shortcut scope: the menu request (Linux)", function()
	helpers.it("(mutation-scope) backs up by date and tells the running sequences", function()
		with_scope(function(_, _, controls, path)
			local lines, reloads = {}, 0
			logger(lines)
			package.loaded["shortcuts.engine.sequences"] = { reload = function() reloads = reloads + 1 end }
			package.loaded["shortcuts.engine.scope"] = nil
			local Scope = require("shortcuts.engine.scope")
			helpers.assert_eq(Scope.apply("nonsense"), false)
			helpers.assert_eq(Scope.apply("clear"), true)
			helpers.assert_eq(reloads, 1)
			local backup = controls.backups[#controls.backups]
			helpers.assert_eq(backup:sub(1, #path), path)
			helpers.assert_true(backup:sub(#path + 1):match("^%.shortcuts%-%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-1%.bak$") ~= nil,
				backup)
			for _, line in ipairs(lines) do
				helpers.assert_true(not line:find("could not follow", 1, true), line)
			end
			package.loaded["shortcuts.engine.sequences"] = { reload = function() error("no session", 0) end }
			helpers.assert_eq(Scope.apply("recommended"), true)
			local found = false
			for _, line in ipairs(lines) do
				found = found or line == "error: The shortcut sequences could not follow: no session."
			end
			helpers.assert_true(found)
		end)
	end)

	helpers.it("(mutation-scope) a retained refusal is pending for the quit guard until it settles", function()
		with_scope(function(_, owners)
			local release, blocked = owners.manager.release_configuration, true
			owners.manager.release_configuration = function(token)
				if blocked then return false end
				return release(token)
			end
			package.loaded["shortcuts.engine.scope"] = nil
			local Scope = require("shortcuts.engine.scope")
			local Registry = require("settings.engine.scope.registry")
			local function pending()
				for _, name in ipairs(Registry.pending_names()) do
					if name == "shortcuts_scope" then return true end
				end
				return false
			end
			helpers.assert_eq(pending(), false)
			helpers.assert_eq(Scope.apply("clear"), false)
			helpers.assert_eq(pending(), true)
			helpers.assert_eq(Scope.apply("clear"), false, "the debt is kept")
			blocked = false
			helpers.assert_eq(Scope.apply("clear"), true)
			helpers.assert_eq(pending(), false)
		end)
	end)

	helpers.it("(mutation-scope) takes part in a composed restore with its own inverse", function()
		with_scope(function(_, _, _, path)
			package.loaded["shortcuts.engine.scope"] = nil
			local source = Sandbox.read_bytes(path)
			local participant = require("shortcuts.engine.scope").participant()
			helpers.assert_eq(participant.pending(), false)
			local applied, reverted
			participant.apply("clear", function(ok) applied = ok end)
			helpers.assert_eq(applied, true)
			participant.revert(function(ok) reverted = ok end)
			helpers.assert_eq(reverted, true)
			helpers.assert_eq(read(path), Codec.decode(source))
		end)
	end)
end)
