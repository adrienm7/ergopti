--- tests/unit/settings/scope/test_script_scope_mutation.lua

--- ==============================================================================
--- MODULE: Script Scope Edits
--- DESCRIPTION:
--- One changed script row, through the real config.toml, store and native
--- owners: what commits, what a refusal leaves behind, and which rollback copies
--- remain.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.scope.script_scope_fixture")
local Doubles = require("tests.support.settings.module_doubles")

-- Each row: a value that is not its default, and its neutral value.
local ROWS = {
	["script.locale"] = { chosen = "fr" },
	["script.log_level"] = { chosen = "ERROR", neutral = "INFO" },
	["script.show_error_dialog"] = { chosen = false, neutral = true },
	["script.reading_font"] = { chosen = "dyslexic", neutral = "default" },
	["script.reading_spacing"] = { chosen = "wide", neutral = "default" },
	["script.confirm_quit"] = { chosen = true, neutral = false },
}
local LIVE = { ["script.locale"] = "get_locale", ["script.log_level"] = "current", ["script.show_error_dialog"] = "is_enabled" }
local STAMP = Fixture.STAMP

--- The value a row's native owner answers with now.
local function live(fixture, key) return fixture.native[key][LIVE[key] or "get"]() end

helpers.describe("script scope edits: every row", function()
	for key, values in pairs(ROWS) do
		helpers.it("writes a chosen " .. key .. " into the file, the store and its owner", function()
			Fixture.run({ config = "[other]\nkeep = 1\n" }, function(fixture)
				helpers.assert_eq(fixture.scope.edit_setting(key, values.chosen), true)
				Fixture.assert_row(fixture, key, values.chosen, values.chosen)
				helpers.assert_eq(live(fixture, key), values.chosen)
				helpers.assert_eq(fixture.document().other, { keep = 1 })
				helpers.assert_eq(fixture.files(), { "config.toml" }, "no rollback copy outlives a released edit")
				helpers.assert_eq(fixture.logs, {})
				helpers.assert_eq(require("settings.engine.scope.registry").pending_names(), {})
			end)
		end)
		if values.neutral ~= nil then
			helpers.it("replaces a held " .. key .. " set back to its default", function()
				Fixture.run({ config = "[other]\nkeep = 1\n" }, function(fixture)
					assert(fixture.scope.edit_setting(key, values.chosen))
					helpers.assert_eq(fixture.scope.edit_setting(key, values.neutral), true)
					helpers.assert_eq(live(fixture, key), values.neutral)
					helpers.assert_eq({ fixture.storage.get(key) }, { values.neutral })
					-- The next start must not bring the earlier choice back.
					helpers.assert_true(fixture.scope.adopt_configured() ~= nil)
					local kept = fixture.storage.get(key)
					helpers.assert_true(kept == nil or kept == values.neutral, "the file no longer states the earlier choice")
				end)
			end)
		end
	end

	helpers.it("creates no file for a default nobody held", function()
		Fixture.run({}, function(fixture)
			helpers.assert_eq(fixture.scope.edit_setting("script.log_level", "INFO"), true)
			helpers.assert_eq(fixture.files(), {})
			helpers.assert_eq(fixture.storage.get("script.log_level"), "INFO")
		end)
	end)

	helpers.it("creates config.toml for a value the absent file lacks", function()
		Fixture.run({}, function(fixture)
			helpers.assert_eq(fixture.scope.edit_setting("script.log_level", "DEBUG"), true)
			Fixture.assert_row(fixture, "script.log_level", "DEBUG", "DEBUG")
			helpers.assert_eq({ fixture.files(), fixture.logs }, { { "config.toml" }, {} })
		end)
	end)

	helpers.it("repairs a held value of the wrong kind", function()
		Fixture.run({ config = "[script]\nlog_level = 2\n", storage = '{"script.log_level":7}' }, function(fixture)
			helpers.assert_eq(fixture.scope.edit_setting("script.log_level", "ERROR"), true)
			Fixture.assert_row(fixture, "script.log_level", "ERROR", "ERROR")
		end)
	end)
end)

helpers.describe("script scope edits: the default folder", function()
	helpers.it("creates it for a chosen locale only", function()
		Fixture.run({ no_folder = true }, function(fixture)
			helpers.assert_eq(fixture.scope.edit_locale("fr"), true)
			Fixture.assert_row(fixture, "script.locale", "fr", "fr")
		end)
		Fixture.run({ no_folder = true }, function(fixture)
			local prepared = 0
			local Paths = require("settings.engine.paths")
			Paths.prepare_default_config_dir = function() prepared = prepared + 1; return true end
			fixture.scope.edit_setting("script.log_level", "INFO")
			helpers.assert_eq(prepared, 0, "no other row prepares the folder")
		end)
	end)

	helpers.it("refuses the locale when the folder cannot be made", function()
		Fixture.run({ config = "[other]\nkeep = 1\n" }, function(fixture)
			require("settings.engine.paths").prepare_default_config_dir = function() return false end
			helpers.assert_eq(fixture.scope.edit_locale("fr"), false)
			helpers.assert_eq(fixture.read(), "[other]\nkeep = 1\n")
			helpers.assert_eq(fixture.storage.get("locale"), nil)
			helpers.assert_eq(fixture.scope.edit_setting("script.log_level", "DEBUG"), true, "the other rows do not need it")
		end)
	end)
end)

helpers.describe("script scope edits: refusals", function()
	helpers.it("knows no other row", function()
		Fixture.run({}, function(fixture)
			helpers.assert_eq(fixture.scope.edit_setting("script.prepared_reload", true), false)
			helpers.assert_eq(fixture.files(), {})
		end)
	end)

	helpers.it("leaves a file it cannot read as it is", function()
		for _, config in ipairs({ "[script\nlog_level = ", "script = 3\n", 'script = "text"\n' }) do
			Fixture.run({ config = config }, function(fixture)
				helpers.assert_eq(fixture.scope.edit_setting("script.log_level", "ERROR"), false)
				helpers.assert_eq(fixture.scope.edit_setting("script.log_level", "INFO"), false, "not even for a default")
				helpers.assert_eq(fixture.read(), config)
				helpers.assert_eq(fixture.storage.get("script.log_level"), nil)
				helpers.assert_eq(fixture.scope.retry_edit("script.log_level"), true, "a refused preparation leaves no debt")
			end)
		end
		Fixture.run({}, function(fixture)
			assert(os.execute("mkdir -- '" .. fixture.config .. "'"))
			helpers.assert_eq(fixture.scope.edit_setting("script.log_level", "INFO"), false, "a folder is not an absent file")
			helpers.assert_eq(fixture.storage.get("script.log_level"), nil)
		end)
	end)

	helpers.it("refuses a value the row does not declare", function()
		Fixture.run({ config = "[other]\nkeep = 1\n" }, function(fixture)
			helpers.assert_eq(fixture.scope.edit_setting("script.log_level", "LOUD"), false)
			helpers.assert_eq(fixture.scope.edit_setting("script.log_level", true), false)
			helpers.assert_eq(fixture.scope.edit_setting("script.confirm_quit", "yes"), false)
			helpers.assert_eq(fixture.read(), "[other]\nkeep = 1\n")
		end)
	end)

	helpers.it("retains a refused inverse, blocks the row and settles it before the next edit", function()
		Fixture.run({ config = '[script]\nreading_font = "hyperlegible"\n' }, function(fixture)
			local key = "script.reading_font"
			local admit_apply, admit_restore = fixture.refuse(key, "scope_apply"), fixture.refuse(key, "scope_restore")
			helpers.assert_eq(fixture.scope.edit_setting(key, "dyslexic"), false)
			local Registry = require("settings.engine.scope.registry")
			helpers.assert_eq(Registry.pending_names(), { "script_scope" })
			helpers.assert_eq(fixture.scope.retry_edit(key), false)
			helpers.assert_eq(fixture.scope.retry_edit("script.reading_spacing"), true, "another row owes nothing")
			admit_apply()
			helpers.assert_eq(fixture.scope.edit_setting(key, "dyslexic"), false, "the debt comes first")
			admit_restore()
			helpers.assert_eq(fixture.scope.retry_edit(key), true)
			helpers.assert_eq(Registry.pending_names(), {})
			helpers.assert_eq(fixture.read(), '[script]\nreading_font = "hyperlegible"\n')
			helpers.assert_eq(fixture.scope.edit_setting(key, "dyslexic"), true)
			Fixture.assert_row(fixture, key, "dyslexic", "dyslexic")
		end)
	end)

	helpers.it("retries the locale row alone under its own name", function()
		Fixture.run({ config = "" }, function(fixture)
			helpers.assert_eq(fixture.scope.retry_locale(), true)
			fixture.refuse("script.locale", "scope_apply")
			local admit = fixture.refuse("script.locale", "scope_restore")
			helpers.assert_eq(fixture.scope.edit_locale("fr"), false)
			helpers.assert_eq(fixture.scope.retry_locale(), false)
			admit()
			helpers.assert_eq(fixture.scope.retry_locale(), true)
		end)
	end)

	helpers.it("does not acknowledge an edit whose inverse was not released", function()
		Fixture.run({ config = "" }, function(fixture)
			local key = "script.confirm_quit"
			local admit = fixture.refuse(key, "scope_forget")
			helpers.assert_eq(fixture.scope.edit_setting(key, true), false)
			helpers.assert_eq(fixture.scope.edit_setting(key, false), false, "the retained inverse is released first")
			Fixture.assert_row(fixture, key, true, true)
			admit()
			helpers.assert_eq(fixture.scope.edit_setting(key, false), true)
			helpers.assert_eq({ fixture.storage.get(key), live(fixture, key) }, { false, false })
		end)
	end)
end)

helpers.describe("script scope edits: rollback copies", function()
	local SOURCE, STORE = '[script]\nconfirm_quit = true\n', '{"script.confirm_quit":true}'

	--- The two copies of the nth edit.
	local function copies(fixture, index)
		return { fixture.config .. ".edit-" .. STAMP .. "-" .. index .. ".bak",
			fixture.folder .. "/storage.edit-" .. STAMP .. "-" .. index .. ".bak" }
	end

	helpers.it("copies both files under one name of the edit, then removes both", function()
		Fixture.run({ config = SOURCE, storage = STORE }, function(fixture)
			local remove, removed = os.remove, {}
			os.remove = function(path)
				if path:find("%.bak$") then removed[#removed + 1] = { path, fixture.read(path) } end
				return remove(path)
			end
			local ok, failure = pcall(function()
				helpers.assert_eq(fixture.scope.edit_setting("script.confirm_quit", false), true)
				helpers.assert_eq(fixture.scope.edit_setting("script.confirm_quit", true), true)
			end)
			os.remove = remove
			if not ok then error(failure, 0) end
			local first, second = copies(fixture, 1), copies(fixture, 2)
			helpers.assert_eq({ removed[1], removed[2] }, { { first[1], SOURCE }, { first[2], removed[2][2] } })
			helpers.assert_eq(require("core.text.engine.json").decode(removed[2][2]).source.content, STORE)
			helpers.assert_eq({ removed[3][1], removed[4][1], #removed }, { second[1], second[2], 4 })
			helpers.assert_eq({ fixture.files(), fixture.logs }, { { "config.toml" }, {} })
		end)
	end)

	helpers.it("names a copy that stays and still commits", function()
		Fixture.run({ config = SOURCE, storage = STORE }, function(fixture)
			local remove, open, closed = os.remove, io.open, 0
			local expected = copies(fixture, 1)
			os.remove = function(path)
				if path == expected[1] or path == expected[2] then return nil, "denied", 13 end
				return remove(path)
			end
			local ok, failure = pcall(function()
				local committed = false
				-- Only the check after the refused removal opens a copy to read it alone.
				io.open = function(path, mode)
					local handle, detail, code = open(path, mode)
					if handle and committed and path:find("%.bak$") then
						return { close = function() closed = closed + 1; return handle:close() end }
					end
					return handle, detail, code
				end
				local forget = fixture.storage.forget_owned
				fixture.storage.forget_owned = function(...) committed = true; return forget(...) end
				helpers.assert_eq(fixture.scope.edit_setting("script.confirm_quit", false), true)
			end)
			os.remove, io.open = remove, open
			if not ok then error(failure, 0) end
			helpers.assert_eq(closed, 2)
			helpers.assert_eq(fixture.logs, {
				"warn: An edit's rollback copy could not be removed (" .. expected[1] .. "): denied.",
				"warn: An edit's rollback copy could not be removed (" .. expected[2] .. "): denied." })
			helpers.assert_eq(fixture.read(expected[1]), SOURCE)
		end)
	end)
end)

helpers.describe("script scope edits: the row's own checks", function()
	helpers.it("refuses to rewrite a row it does not own", function()
		Fixture.run({}, function(fixture)
			for _, name in ipairs({ "rewrite_configured", "rewrite_configured_owned" }) do
				helpers.assert_eq(Doubles.refusal(fixture.scope[name], "script.prepared_reload", true),
					"not a native script row: script.prepared_reload")
			end
		end)
	end)
end)
