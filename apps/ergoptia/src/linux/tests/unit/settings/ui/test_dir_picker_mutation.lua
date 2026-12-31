--- tests/unit/settings/ui/test_dir_picker_mutation.lua

--- ==============================================================================
--- MODULE: Native Folder Picker Behaviour
--- DESCRIPTION:
--- Pins the folder normalization, the exact dialog command and the reading of
--- the dialog's answer, and the reload-refusal notification.
--- ==============================================================================

local helpers = require("tests.helpers")





-- ===========================
-- ===========================
-- ======= 1/ Fixtures =======
-- ===========================
-- ===========================

--- Runs `body` with package.loaded entries replaced, then restores them.
--- @param stubs table Module name -> double.
--- @param body function
local function with_modules(stubs, body)
	local saved = {}
	for name, value in pairs(stubs) do
		saved[name] = { package.loaded[name] }
		package.loaded[name] = value
	end
	local ok, err = pcall(body)
	for name, previous in pairs(saved) do package.loaded[name] = previous[1] end
	if not ok then error(err, 0) end
end

local Picker = helpers.fresh_module("settings.ui.dir_picker")

local function paths()
	return {
		default_config_dir = function() return "/default" end,
		get_config_dir = function() return "/configured" end,
	}
end

--- Runs one pick over a recorded shell and dialog.
--- @param answer table { completed, output }.
--- @param args table { config_paths, i18n, current, shell }.
--- @return table outcome { values = {selected, error}, commands, quoted, modal_runs }
local function pick(answer, args)
	args = args or {}
	local outcome = { commands = {}, modal_runs = 0 }
	local shell = args.shell or {
		quote = function(value) return "<" .. value .. ">" end,
		exec_checked = function(command)
			outcome.commands[#outcome.commands + 1] = command
			return answer[1], answer[2]
		end,
	}
	with_modules({
		["core.ui.ui.native_dialog"] = { command = function() return "DIALOG" end },
		["core.ui.ui.modal"] = { run = function(callback)
			outcome.modal_runs = outcome.modal_runs + 1
			return callback()
		end },
	}, function()
		local config_paths = args.config_paths
		if config_paths == nil then config_paths = paths() end
		outcome.values = { Picker.pick(shell, config_paths, args.i18n, args.current) }
	end)
	return outcome
end

local function command_for(title, filename)
	local composed = require("core.ui._generated.window_titles").compose(title)
	return "DIALOG --file-selection --directory --title=<" .. composed .. "> --filename=<" .. filename
		.. "> 2>/dev/null"
end





-- ================================
-- ================================
-- ======= 2/ Normalization =======
-- ================================
-- ================================

helpers.describe("folder picker: normalization (dir-picker-mutation)", function()
	helpers.it("refuses a missing or incomplete path authority", function()
		helpers.assert_eq(Picker.normalize(nil, "/a"), nil)
		helpers.assert_eq(Picker.normalize("paths", "/a"), nil)
		helpers.assert_eq(Picker.normalize({}, "/a"), nil)
		helpers.assert_eq(Picker.normalize({ default_config_dir = "/d" }, "/a"), nil)
	end)

	helpers.it("answers the default for nothing and refuses a non-string", function()
		helpers.assert_eq(Picker.normalize(paths(), nil), "/default")
		helpers.assert_eq(Picker.normalize(paths(), ""), "/default")
		helpers.assert_eq(Picker.normalize(paths(), 12), nil)
		helpers.assert_eq(Picker.normalize(paths(), false), nil)
		helpers.assert_eq(Picker.normalize(paths(), {}), nil)
	end)

	helpers.it("strips trailing slashes only and keeps the root", function()
		helpers.assert_eq(Picker.normalize(paths(), "/"), "/")
		helpers.assert_eq(Picker.normalize(paths(), "///"), "/")
		helpers.assert_eq(Picker.normalize(paths(), "/a//b///"), "/a//b")
		helpers.assert_eq(Picker.normalize(paths(), "/a b "), "/a b ")
		helpers.assert_eq(Picker.normalize(paths(), "relative/"), nil)
		helpers.assert_eq(Picker.normalize(paths(), " /a"), nil)
	end)
end)





-- =========================
-- =========================
-- ======= 3/ Dialog =======
-- =========================
-- =========================

helpers.describe("folder picker: dialog (dir-picker-mutation)", function()
	helpers.it("refuses an incomplete shell before any dialog", function()
		local quote = function(value) return value end
		for _, shell in ipairs({ "shell", { quote = quote }, { exec_checked = quote },
				{ quote = "q", exec_checked = quote }, { quote = quote, exec_checked = true } }) do
			local outcome = pick({ true, "/x\n" }, { shell = shell })
			helpers.assert_eq(outcome.values, { nil, "shell runner is unavailable" })
			helpers.assert_eq(outcome.modal_runs, 0)
		end
		helpers.assert_eq({ Picker.pick(nil, paths()) }, { nil, "shell runner is unavailable" })
	end)

	helpers.it("seeds the dialog with the current folder and the translated title", function()
		local keys = {}
		local outcome = pick({ true, "/chosen\n" }, { current = "/now//", i18n = { get = function(key)
			keys[#keys + 1] = key
			return "Choisir"
		end } })
		helpers.assert_eq(keys, { "dialog.config_folder.select_title" })
		helpers.assert_eq(outcome.commands, { command_for("Choisir", "/now/") })
		helpers.assert_eq(outcome.modal_runs, 1)
		helpers.assert_eq(outcome.values, { "/chosen" })
	end)

	helpers.it("falls back to an English title without a translator", function()
		for _, i18n in ipairs({ false, {}, { get = "x" }, { get = function() return nil end } }) do
			local outcome = pick({ true, "/c\n" }, { current = "/now", i18n = i18n or nil })
			helpers.assert_eq(outcome.commands, { command_for("Select configuration folder", "/now/") })
		end
	end)

	helpers.it("seeds an unusable current folder from the configured one", function()
		local outcome = pick({ true, "/c\n" }, { current = "relative" })
		helpers.assert_eq(outcome.commands, { command_for("Select configuration folder", "/configured/") })
		local default = pick({ true, "/c\n" }, {})
		helpers.assert_eq(default.commands, { command_for("Select configuration folder", "/default/") })
	end)

	helpers.it("refuses when no folder can seed the dialog", function()
		for _, config_paths in ipairs({ false, "paths", {}, { get_config_dir = "/x" },
				{ get_config_dir = function() return nil end } }) do
			local outcome = pick({ true, "/c\n" }, { config_paths = config_paths, current = "relative" })
			helpers.assert_eq(outcome.values, { nil, "configuration directory is unavailable" })
			helpers.assert_eq(outcome.modal_runs, 0)
		end
	end)

	helpers.it("never selects from a failed or silent command", function()
		for _, answer in ipairs({ { false, "/x\n" }, { "yes", "/x\n" }, { nil, "/x\n" }, { true, nil }, { true, 4 } }) do
			local outcome = pick(answer, { current = "/now" })
			helpers.assert_eq(outcome.values, { nil, "folder selection was canceled or refused" })
		end
	end)

	helpers.it("removes exactly the dialog's final line feed", function()
		local cases = { { "/x", "/x" }, { "/x\n", "/x" }, { "/x\n\n", "/x\n" }, { "/x\r\n", "/x\r" },
			{ "/x/\n", "/x" }, { "/a\nb\n", "/a\nb" } }
		for _, case in ipairs(cases) do
			helpers.assert_eq(pick({ true, case[1] }, { current = "/now" }).values, { case[2] })
		end
	end)

	helpers.it("treats an empty or relative answer as cancelled", function()
		for _, output in ipairs({ "", "\n", "rel\n" }) do
			local outcome = pick({ true, output }, { current = "/now" })
			helpers.assert_eq(outcome.values, { nil, "folder selection was canceled" })
		end
	end)
end)





-- =================================
-- =================================
-- ======= 4/ Reload Refusal =======
-- =================================
-- =================================

helpers.describe("reload refusal notice (dir-picker-mutation)", function()
	helpers.it("sends the translated error notice and returns the notifier's verdict", function()
		for _, verdict in ipairs({ true, false }) do
			local sent = {}
			with_modules({
				["core.i18n.engine.i18n"] = { get = function(key) return "T:" .. key end },
				["platform.system.notifier"] = { send = function(message, options)
					sent[#sent + 1] = { message, options }
					return verdict
				end },
			}, function()
				local Refusal = helpers.fresh_module("settings.ui.reload_refusal")
				helpers.assert_eq(Refusal.notify(), verdict)
			end)
			helpers.assert_eq(sent, { { "T:init.reload_refused_body",
				{ title = "T:init.reload_refused_title", level = "error" } } })
		end
	end)
end)
