--- tests/unit/menu/ui/about/test_uninstall.lua

--- ==============================================================================
--- MODULE: Confirmed Uninstall Menu Tests
--- DESCRIPTION:
--- Exercises the native authorization protocol with inert tasks and dialogs.
--- No test launches a worker, exits the driver, or removes an application.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's names and folders come from the products manifest (the
-- generated app_dirs and repo_paths), so a rename needs no edit here.
local AppDirs = require("core.fs._generated.app_dirs")
local STEM = require("core.text._generated.repo_paths").products["app.file_stem"]
local SLUG = require("core.text._generated.repo_paths").products["app.slug"]

--- Fills a test text's {LOGS}, {CACHE}, {SUPPORT}, {CONFIG} (the macOS
--- folders), {STEM} and {SLUG} with the application's names.
--- @param text string
--- @return string
local function named(text)
	local values = {
		LOGS = AppDirs.macos.relative, CACHE = AppDirs.macos.cache_relative,
		SUPPORT = AppDirs.macos.support_relative, CONFIG = AppDirs.config.macos_relative,
		STEM = STEM, SLUG = SLUG,
	}
	return (text:gsub("{(%u+)}", values))
end

local function fixture(options)
	options = options or {}
	package.loaded["menu.ui.transactions.uninstall"] = nil
	local module = require("menu.ui.transactions.uninstall")
	local calls = { exits = 0, failures = 0, starts = 0, stops = 0, writes = {}, resolves = 0, dialogs = 0, texts = {} }
	local deps = {
		i18n = {
			get = function(key) return key end,
			format = function(key, ...) return key .. "|" .. table.concat({ ... }, "|") end,
		},
		getenv = function(name)
			helpers.assert_eq(name, "HOME")
			return "/Users/tester"
		end,
		paths = {
			get_config_dir = function() return options.config_dir or named("/Users/tester/{CONFIG}/") end,
			get_logs_dir = function() return named("/Users/tester/{LOGS}/") end,
			cache_dir = function() return named("/Users/tester/{CACHE}") end,
		},
		logger = { error = function() end, info = function() end },
		updater = { is_local_source = function() return options.source_run == true end },
		lifecycle = {
			is_pending = function() return options.pending == true end,
			request_user_exit = function(reason)
				helpers.assert_eq(reason, "menu_uninstall")
				calls.exits = calls.exits + 1
				return options.exit ~= false
			end,
		},
		resolver = { resolve = function()
			calls.resolves = calls.resolves + 1
			if options.source then return nil, "source tree" end
			return named("/Applications/{STEM}.app/Contents/MacOS/{STEM}"), nil, { identity = "exact" }
		end },
		dialog = {
			block_alert = function(_, text, _, _, style)
				calls.dialogs = calls.dialogs + 1
				calls.texts[#calls.texts + 1] = text
				if style == "critical" then calls.failures = calls.failures + 1; return end
				return options.cancel and "button.cancel" or "button.remove"
			end,
			choose = function(_, text, choices, cancel, ok)
				calls.dialogs = calls.dialogs + 1
				calls.texts[#calls.texts + 1] = text
				helpers.assert_eq(choices[1], "dialog.uninstall.keep_data", "keeping the data is the default")
				helpers.assert_eq(choices[2], "dialog.uninstall.erase_all")
				helpers.assert_eq(cancel, "button.cancel")
				helpers.assert_eq(ok, choices[1])
				if options.choice == "cancel" then return nil end
				return options.choice == "erase" and 2 or 1
			end,
		},
		shell = { spawn = function(_, args, done, chunk, environment)
			calls.args = args
			helpers.assert_eq(environment.identity, "exact")
			calls.done, calls.chunk = done, chunk
			return {
				start = function() calls.starts = calls.starts + 1; return options.start ~= false end,
				terminate = function() calls.stops = calls.stops + 1; return true end,
				set_input = function(data)
					calls.writes[#calls.writes + 1] = data
					return options.write ~= false
				end,
			}
		end },
	}
	return module, deps, calls
end

helpers.describe("macOS uninstall", function()
	helpers.it("names every data location before asking anything", function()
		local module, deps, calls = fixture({ cancel = true })
		helpers.assert_eq(module.run(deps), false)
		helpers.assert_eq(calls.texts[1], table.concat({ "dialog.uninstall.confirm_with_locations",
			named("/Users/tester/{CONFIG}"), named("/Users/tester/{LOGS}"),
			named("/Users/tester/{SUPPORT}\n/Users/tester/{CACHE}"),
			"dialog.uninstall.credentials_keychain" }, "|"))
		helpers.assert_eq(calls.starts, 0)
	end)
	helpers.it("keeps the personal data by default", function()
		local module, deps, calls = fixture()
		helpers.assert_true(module.run(deps))
		helpers.assert_eq(table.concat(calls.args, "|"), "--uninstall|menu.global.uninstall|dialog.uninstall.failed")
	end)
	helpers.it("hands every owned folder to the worker when erasing everything", function()
		local module, deps, calls = fixture({ choice = "erase", config_dir = named("/Users/tester/Sync/{SLUG}") })
		helpers.assert_true(module.run(deps))
		helpers.assert_eq(table.concat(calls.args, "|"), table.concat({ "--uninstall-erase-all",
			"menu.global.uninstall", "dialog.uninstall.failed", "dialog.uninstall.erase_incomplete",
			named("/Users/tester/Sync/{SLUG}"), named("/Users/tester/{LOGS}"),
			named("/Users/tester/{SUPPORT}"), named("/Users/tester/{CACHE}") }, "|"),
			"a custom configuration folder is named, each folder once")
	end)
	helpers.it("removes nothing when the data choice is cancelled", function()
		local options = { choice = "cancel" }
		local module, deps, calls = fixture(options)
		helpers.assert_eq(module.run(deps), false)
		helpers.assert_eq(calls.starts, 0)
		helpers.assert_eq(calls.failures, 0)
		options.choice = nil
		helpers.assert_true(module.run(deps), "the cancellation leaves no owner behind")
	end)
	helpers.it("refuses with the failure dialog when no home folder resolves", function()
		local module, deps, calls = fixture()
		deps.getenv = function() return nil end
		helpers.assert_eq(module.run(deps), false)
		helpers.assert_eq(calls.failures, 1)
		helpers.assert_eq(calls.starts, 0)
	end)
	helpers.it("requires native ACK before controlled quit", function()
		local module, deps, calls = fixture()
		helpers.assert_true(module.run(deps))
		helpers.assert_eq(module.run(deps), false)
		calls.chunk(nil, "REA")
		helpers.assert_eq(#calls.writes, 0)
		calls.chunk(nil, "DY\n")
		helpers.assert_eq(calls.writes[1], "COMMIT\n")
		helpers.assert_eq(calls.exits, 0)
		calls.chunk(nil, "ACK\n")
		helpers.assert_eq(calls.exits, 1)
	end)
	helpers.it("rejects source trees, cancellation and existing terminal owners", function()
		for _, option in ipairs({ "source", "cancel", "pending" }) do
			local module, deps, calls = fixture({ [option] = true })
			helpers.assert_eq(module.run(deps), false)
			helpers.assert_eq(calls.starts, 0)
			helpers.assert_eq(calls.exits, 0)
		end
	end)
	-- The About row is greyed on a source run; a click that still reaches the
	-- action must do nothing, not end in « could not be uninstalled ».
	helpers.it("does nothing on a local version run from source", function()
		local module, deps, calls = fixture({ source_run = true })
		helpers.assert_eq(module.run(deps), false)
		helpers.assert_eq(calls.resolves, 0, "no helper is looked for")
		helpers.assert_eq(calls.dialogs, 0, "no dialog is shown")
		helpers.assert_eq(calls.starts, 0)
		helpers.assert_eq(calls.exits, 0)
		deps.updater = { is_local_source = function() return false end }
		helpers.assert_true(module.run(deps), "the refusal leaves no owner behind")
	end)
	helpers.it("retains the application on failed start or authorization write", function()
		for _, option in ipairs({ "start", "write" }) do
			local module, deps, calls = fixture({ [option] = false })
			module.run(deps)
			if option == "write" then calls.chunk(nil, "READY\n") end
			helpers.assert_eq(calls.exits, 0)
			helpers.assert_eq(calls.failures, 1)
			helpers.assert_eq(calls.stops, 1)
		end
	end)
	helpers.it("revokes malformed and late protocol messages", function()
		local module, deps, calls = fixture()
		module.run(deps)
		calls.chunk(nil, "ACK\n")
		calls.chunk(nil, "READY\nACK\n")
		calls.done(70)
		helpers.assert_eq(calls.exits, 0)
		helpers.assert_eq(calls.failures, 1)
	end)
end)
