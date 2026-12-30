--- tests/unit/shortcuts/lifecycle/test_scope_menu_reports.lua

--- ==============================================================================
--- MODULE: What a Shortcuts menu request reports and keeps (Linux)
--- DESCRIPTION:
--- The log says which request started and how it ended. A second request on the
--- same owner, an old assignment written as a single value and an owner that
--- refuses to be handed back are answered for what they are.
--- ==============================================================================

package.loaded["tests.support.settings.scope.shortcuts_scope_fixture"] = nil
local Fixture = require("tests.support.settings.scope.shortcuts_scope_fixture")
local helpers, Sandbox, Codec, with_scope = Fixture.helpers, Fixture.Sandbox, Fixture.Codec, Fixture.with_scope

local TAG = "shortcuts.engine.scope"

local function patch(owner, name, replacement)
	local original = owner[name]
	owner[name] = function(...) return replacement(original, ...) end
end

--- Records the lines the scope logs under its own tag.
local function logger(lines)
	package.loaded["core.logger.engine.shim"] = setmetatable({}, { __index = function(_, level)
		return function(tag, message, ...)
			if tag == TAG then lines[#lines + 1] = level .. ": " .. string.format(message, ...) end
		end
	end })
end

local function scope_on(controls, path, only)
	return require("shortcuts.engine.scope").new({ path = path, backup_path = path .. ".menu",
		files = controls.files, only = only })
end

helpers.describe("shortcut scope: the menu's log lines (Linux)", function()
	--- The lines of one menu request.
	--- @param blocked boolean Whether an owner refuses it.
	local function lines_of(blocked)
		local lines = {}
		with_scope(function(_, owners)
			logger(lines)
			package.loaded["shortcuts.engine.sequences"] = { reload = function() end }
			package.loaded["shortcuts.engine.scope"] = nil
			if blocked then owners.keyboard.acquire_configuration = function() return false end end
			helpers.assert_eq(require("shortcuts.engine.scope").apply("clear"), not blocked)
		end)
		return lines
	end

	helpers.it("(mutation-scope) a completed request says it started and completed", function()
		helpers.assert_eq(lines_of(false), { "start: Shortcut preference scope clear started.",
			"success: Shortcut preference scope clear completed." })
	end)

	helpers.it("(mutation-scope) a refused request says why and never claims completion", function()
		helpers.assert_eq(lines_of(true), { "start: Shortcut preference scope clear started.",
			"error: Shortcut preference scope clear refused: shortcut configuration acquisition refused." })
	end)
end)

helpers.describe("shortcut scope: a second request on one owner (Linux)", function()
	helpers.it("(mutation-scope) a file edited under it is judged as it now is, and the owners come back", function()
		with_scope(function(_, owners, controls, path)
			local scope = scope_on(controls, path)
			helpers.assert_eq({ scope.apply("recommended") }, { true, true })
			local edited
			controls.before_publish = function(target)
				if target ~= path or edited then return end
				edited = Sandbox.read_bytes(path) .. "# edited while publishing\n"
				local handle = assert(io.open(path, "wb"))
				handle:write(edited)
				handle:close()
			end
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(Sandbox.read_bytes(path), edited)
			helpers.assert_eq(scope.pending(), false)
			helpers.assert_true(owners.keyboard.set_action("primary_j", "enter"))
			os.remove(path .. ".menu")
		end)
	end)
end)

helpers.describe("shortcut scope: an assignment container from an older file (Linux)", function()
	local SOURCE = '[shortcuts]\nenabled = true\ntap_keys = "old"\n'

	helpers.it("(mutation-scope) a full clear keeps it and succeeds", function()
		with_scope(function(scope, _, _, path)
			helpers.assert_eq({ scope.apply("clear") }, { true, true })
			helpers.assert_eq(Codec.decode(Sandbox.read_bytes(path)).shortcuts.tap_keys, "old")
		end, SOURCE)
	end)

	helpers.it("(mutation-scope) a full clear over an older slot list says which one stops it", function()
		with_scope(function(scope, _, _, path)
			local source = Sandbox.read_bytes(path)
			local committed, detail = scope.apply("clear")
			helpers.assert_eq(committed, false)
			helpers.assert_true(tostring(detail):find("retained obsolete parent 'shortcuts.keyboard'", 1, true) ~= nil,
				tostring(detail))
			helpers.assert_eq(Sandbox.read_bytes(path), source)
		end, '[shortcuts]\nenabled = true\nkeyboard = "old"\n')
	end)

	helpers.it("(mutation-scope) a modifier group cannot write through it and says no", function()
		with_scope(function(_, _, controls, path)
			local scope = scope_on(controls, path, "keyboard_group:primary_")
			local source = Sandbox.read_bytes(path)
			helpers.assert_eq(scope.apply("recommended"), false)
			helpers.assert_eq(Sandbox.read_bytes(path), source)
		end, '[shortcuts]\nenabled = true\nkeyboard = "old"\n')
	end)
end)

helpers.describe("shortcut scope: what is pending and what is refused (Linux)", function()
	helpers.it("(mutation-scope) a request is pending from its first acquisition on", function()
		with_scope(function(_, owners, controls, path)
			local scope, seen
			patch(owners.combinations, "acquire_configuration", function(real, token)
				seen = seen == nil and scope.pending() or seen
				return real(token)
			end)
			scope = scope_on(controls, path)
			helpers.assert_eq({ scope.apply("clear") }, { true, true })
			helpers.assert_eq(seen, true)
			os.remove(path .. ".menu")
		end)
	end)

	helpers.it("(mutation-scope) an undo whose owners are not all handed back answers no", function()
		with_scope(function(_, owners, controls, path)
			local release, refused = owners.keyboard.release_configuration, false
			owners.keyboard.release_configuration = function(token)
				if refused then return false end
				return release(token)
			end
			local scope = scope_on(controls, path)
			helpers.assert_eq({ scope.apply("clear") }, { true, true })
			helpers.assert_eq(scope.revert(), true)
			helpers.assert_eq(scope.pending(), false, "a finished undo holds nothing")
			helpers.assert_eq({ scope.apply("clear") }, { true, true })
			refused = true
			helpers.assert_eq(scope.revert(), false)
			helpers.assert_eq(scope.pending(), true)
			refused = false
			helpers.assert_eq(scope.retry_restore(), true)
			os.remove(path .. ".menu")
		end)
	end)

	helpers.it("(mutation-scope) a page address nothing can open is never published by a full clear", function()
		with_scope(function(scope, owners, _, path)
			local asked
			patch(owners.url, "configuration_candidate", function(real, config, strict)
				asked = asked or {}
				asked[#asked + 1] = strict == true
				if strict then error("unusable address") end
				return real(config, strict)
			end)
			local source = Sandbox.read_bytes(path)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(asked, { false, true })
			helpers.assert_eq(Sandbox.read_bytes(path), source)
		end)
	end)
end)

helpers.describe("shortcut scope: the parameters a modifier group owns (Linux)", function()
	local SOURCE = '[shortcuts]\nenabled = true\n[shortcuts.keyboard]\nprimary_s = "open_url"\n'
		.. 'primary_shift_a = "open_url"\n[gesture_parameters]\nkeyboard__primary_s__open_url = "https://ctrl.example"\n'
		.. 'keyboard__primary_shift_a__open_url = "https://shift.example"\n'

	helpers.it("(mutation-scope) clearing Ctrl keeps the Ctrl+Shift slot whose name starts like a Ctrl one", function()
		with_scope(function(_, _, controls, path)
			helpers.assert_eq({ scope_on(controls, path, "keyboard_group:primary_").apply("clear") }, { true, true })
			local parameters = Codec.decode(Sandbox.read_bytes(path)).gesture_parameters
			helpers.assert_eq(parameters.keyboard__primary_s__open_url, nil)
			helpers.assert_eq(parameters.keyboard__primary_shift_a__open_url, "https://shift.example")
			os.remove(path .. ".menu")
		end, SOURCE)
	end)
end)
