--- tests/unit/shortcuts/keyboard/test_accented_shortcuts_writes.lua

--- ==============================================================================
--- MODULE: Accented-Letter Shortcuts, Settings And Refusals (Linux)
--- DESCRIPTION:
--- What the letter picker answers when config.toml cannot be read or written,
--- while another configuration change is pending or after an emulated layout
--- failed to reload, the letters an emulated layout sends, and the presses the
--- consumption decision leaves to the application.
--- ==============================================================================

local helpers = require("tests.helpers")
local logged = require("tests.support.logger_capture")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Json = require("core.text.engine.json")

local TAG = "shortcuts.engine.accented_shortcuts"
local THIS_FILE = "test_accented_shortcuts_writes.lua"

--- Runs a body over a fresh module reading a throwaway config.toml.
--- @param content string|nil Initial bytes; nil leaves the file absent.
--- @param replaced table Extra package.loaded replacements.
--- @param body function Receives (Accented, path).
local function with_module(content, replaced, body)
	local path = os.tmpname()
	if content then Sandbox.write_bytes(path, content) else os.remove(path) end
	local names = { "shortcuts.engine.accented_shortcuts", "settings.engine.paths",
		"layouts.engine.registry.emulation", "settings.engine.scope.registry",
		"core.fs.engine.shared_json" }
	local restore = helpers.keep_loaded(names)
	package.loaded["settings.engine.paths"] = { config = function() return path end }
	package.loaded["layouts.engine.registry.emulation"] = nil
	for name, value in pairs(replaced or {}) do package.loaded[name] = value end
	package.loaded["shortcuts.engine.accented_shortcuts"] = nil
	local ok, err = pcall(function() body(require("shortcuts.engine.accented_shortcuts"), path) end)
	restore()
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(err, 0) end
end

--- The one ERROR line of a list, or nil.
local function errors_of(lines)
	local out = {}
	for _, line in ipairs(lines) do
		if line:sub(1, 6) == "error " then out[#out + 1] = line end
	end
	return out
end

local BASE = { [3] = { text = "é" } }
local SETTINGS = { e_acute = { letter = "c" } }

--- The options of on_key over queued work and recorded presses.
local function options(seen)
	return {
		active = function() return true end,
		emulating = function() return false end,
		defer = function(fn) seen.queue[#seen.queue + 1] = fn return seen.accept end,
		press = function(combo) seen.pressed[#seen.pressed + 1] = combo return seen.press_ok end,
		base_symbol = function(code) return BASE[code] end,
		number_row_mode = function() return "symbols" end,
		settings = function() return SETTINGS end,
	}
end

local PRESS = { code = 3, value = 1, mods = { ctrl = true } }

helpers.describe("linux accented shortcuts: the letter picker", function()
	helpers.it("accented-writes: an absent file gives no letter, an unreadable one no settings", function()
		with_module(nil, nil, function(Accented, path)
			helpers.assert_eq(Accented.settings().e_acute, {})
			local Writer = require("core.text.engine.toml_codec.writer")
			local real = Writer.read_classified
			Writer.read_classified = function(asked, ...)
				if asked == path then return nil, "error", "EACCES" end
				return real(asked, ...)
			end
			local ran, settings = pcall(Accented.settings)
			Writer.read_classified = real
			helpers.assert_true(ran, tostring(settings))
			helpers.assert_eq(settings, nil, "unknown settings must not pass for unset ones")
		end)
	end)

	helpers.it("accented-writes: a malformed file is refused, named and left as it is", function()
		local broken = "[shortcuts.e_acute\n"
		with_module(broken, nil, function(Accented, path)
			local answered
			local lines = logged(function() answered = Accented.set("e_acute", "q") end)
			helpers.assert_eq(answered, false)
			helpers.assert_eq(Sandbox.read_bytes(path), broken)
			local errors = errors_of(lines)
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(errors[1]:find(TAG .. " Accented shortcut e_acute was not persisted", 1, true) ~= nil,
				errors[1])
			helpers.assert_true(errors[1]:find("unreadable or malformed", 1, true) ~= nil
				or errors[1]:find("malformed", 1, true) ~= nil, errors[1])
		end)
	end)

	helpers.it("accented-writes: a refused write says why", function()
		with_module("", nil, function(Accented, path)
			require("core.text.engine.toml_codec.writer").refuse_writes(path, "injected refusal of this write")
			local answered
			local lines = logged(function() answered = Accented.set("e_acute", "q") end)
			helpers.assert_eq(answered, false)
			helpers.assert_eq(Sandbox.read_bytes(path), "")
			local errors = errors_of(lines)
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(errors[1]:find("configuration writes remain refused", 1, true) ~= nil, errors[1])
		end)
	end)

	helpers.it("accented-writes: nothing is written while a configuration change is pending", function()
		with_module("", { ["settings.engine.scope.registry"] = { pending = function() return true end } },
			function(Accented, path)
				helpers.assert_eq(Accented.set("e_acute", "q"), false)
				helpers.assert_eq(Sandbox.read_bytes(path), "")
			end)
	end)
end)

helpers.describe("linux accented shortcuts: after a write", function()
	helpers.it("accented-writes: only a failed reload of the emulated layout is reported", function()
		for _, case in ipairs({ { reloaded = false, errors = 1 }, { reloaded = true, errors = 0 } }) do
			local calls = 0
			local emulation = { reload_if_started = function() calls = calls + 1 return case.reloaded end }
			with_module("", { ["layouts.engine.registry.emulation"] = emulation }, function(Accented)
				local answered
				local lines = logged(function() answered = Accented.set("e_acute", "q") end)
				helpers.assert_eq(answered, true, "the letter is stored either way")
				helpers.assert_eq(calls, 1, "the emulation reads the new choice")
				helpers.assert_eq(#errors_of(lines), case.errors)
			end)
		end
	end)

	helpers.it("accented-writes: an unknown id is refused at the caller's line", function()
		with_module("", nil, function(Accented)
			local line
			local ok, err = pcall(function()
				line = debug.getinfo(1, "l").currentline + 1
				Accented.set("u_grave", "q")
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find(THIS_FILE .. ":" .. line .. ":", 1, true) ~= nil, tostring(err))
			helpers.assert_true(tostring(err):find("unknown id u_grave", 1, true) ~= nil, tostring(err))
		end)
	end)
end)

helpers.describe("linux accented shortcuts: what is reported and stored", function()
	--- Resolves a document and records the outdated reports.
	local function resolve(Accented, document)
		local Outdated = require("settings.engine.migration.outdated")
		local real, reports, marked = Outdated.report, {}, {}
		Outdated.report = function(path, reason) reports[#reports + 1] = { table.concat(path, "."), reason } end
		local ran, settings = pcall(Accented.resolve, document,
			function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
		Outdated.report = real
		helpers.assert_true(ran, tostring(settings))
		return settings, reports, marked
	end

	helpers.it("accented-writes: an unset or emptied letter is not outdated, a wrong one is named", function()
		with_module("", nil, function(Accented)
			local settings, reports = resolve(Accented, {})
			helpers.assert_eq(reports, {}, "nothing stored, nothing outdated")
			helpers.assert_eq(settings.e_acute, {})
			local emptied, none, marked = resolve(Accented, { shortcuts = { e_acute = { letter = "" } } })
			helpers.assert_eq(none, {})
			helpers.assert_eq(emptied.e_acute, {})
			helpers.assert_eq(marked, { "shortcuts.e_acute.letter" }, "an emptied letter is still read")
			local wrong, named = resolve(Accented, { shortcuts = { e_acute = { letter = "Q" } } })
			helpers.assert_eq(wrong.e_acute, {}, "a wrong letter is read as unset")
			helpers.assert_eq(named,
				{ { "shortcuts.e_acute.letter", "the value is not a letter from a to z" } })
		end)
	end)

	helpers.it("accented-writes: unsetting removes the stored letter, and each outcome is logged", function()
		with_module("", nil, function(Accented, path)
			local lines = logged(function() Accented.set("e_acute", "q") end)
			helpers.assert_true(lines[#lines]:find("Accented shortcut e_acute set to q.", 1, true) ~= nil, lines[#lines])
			lines = logged(function() Accented.set("e_acute", nil) end)
			helpers.assert_true(lines[#lines]:find("set to the layout's letter.", 1, true) ~= nil, lines[#lines])
			helpers.assert_eq(Sandbox.read_bytes(path):find("letter", 1, true), nil, "no letter stays stored")
			lines = logged(function() Accented.set("e_acute", "Q") end)
			helpers.assert_true(lines[1]:find("warn " .. TAG .. " Invalid letter 'Q' for e_acute refused.", 1, true) == 1,
				tostring(lines[1]))
		end)
	end)

	helpers.it("accented-writes: a pending configuration change is named", function()
		with_module("", { ["settings.engine.scope.registry"] = { pending = function() return true end } },
			function(Accented)
				local lines = logged(function() Accented.set("e_acute", "q") end)
				helpers.assert_eq(#errors_of(lines), 1)
				helpers.assert_true(errors_of(lines)[1]:find("still pending", 1, true) ~= nil)
			end)
	end)
end)

helpers.describe("linux accented shortcuts: what reaches the application", function()
	helpers.it("accented-writes: every accented letter and the star are recognized", function()
		with_module("", nil, function(Accented)
			local all = { e_grave = { letter = "z" }, e_circ = { letter = "x" }, e_acute = { letter = "c" },
				a_grave = { letter = "v" }, star = { letter = "s" } }
			local ports = options({ queue = {}, pressed = {} })
			ports.settings = function() return all end
			for text, letter in pairs({ ["è"] = "z", ["ê"] = "x", ["é"] = "c", ["à"] = "v", ["★"] = "s" }) do
				ports.base_symbol = function() return { text = text } end
				helpers.assert_eq(Accented.combo_for(PRESS, ports), "ctrl+" .. letter, text)
			end
		end)
	end)

	helpers.it("accented-writes: the settings are read for the accented keys only", function()
		with_module("", nil, function(Accented)
			local reads = 0
			local ports = options({ queue = {}, pressed = {} })
			ports.settings = function() reads = reads + 1 return nil end
			ports.base_symbol = function() return { text = "a" } end
			local lines = logged(function() helpers.assert_eq(Accented.combo_for(PRESS, ports), nil) end)
			helpers.assert_eq(reads, 0, "a plain letter's chord reads no configuration")
			helpers.assert_eq(#lines, 0)
			ports.base_symbol = function() return { text = "é" } end
			lines = logged(function() helpers.assert_eq(Accented.combo_for(PRESS, ports), nil) end)
			helpers.assert_eq(reads, 1)
			helpers.assert_eq(#errors_of(lines), 1, "an unreadable configuration is reported")
		end)
	end)

	helpers.it("accented-writes: without injected ports the daemon's keymap and number row decide", function()
		local names = { "layouts.adapters.keyboard_layout", "platform.input.keyboard_hook" }
		local restore = helpers.keep_loaded(names)
		local mode = "symbols"
		package.loaded[names[1]] = { base_symbol = function(code) return BASE[code] end }
		package.loaded[names[2]] = { number_row_mode = function() return mode end }
		local ok, err = pcall(function()
			with_module("", nil, function(Accented)
				local seen = { queue = {}, pressed = {}, accept = true, press_ok = true }
				local daemon = options(seen)
				daemon.base_symbol, daemon.number_row_mode = nil, nil
				helpers.assert_eq((Accented.on_key(PRESS, daemon)), true)
				mode = "digits"
				helpers.assert_eq(Accented.on_key(PRESS, daemon), false, "a digit-row key stays a digit")
				helpers.assert_eq(#seen.queue, 1)
			end)
		end)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("accented-writes: no chord is queued for a plain press, nor pressed once switched off", function()
		with_module("", nil, function(Accented)
			local seen = { queue = {}, pressed = {}, accept = true, press_ok = true }
			local opts, active = options(seen), true
			opts.active = function() return active end
			local consumed = Accented.on_key({ code = 3, value = 1, mods = {} }, opts)
			helpers.assert_eq(consumed, false)
			helpers.assert_eq(#seen.queue, 0)
			local lines = logged(function() Accented.on_key(PRESS, opts) end)
			helpers.assert_true(lines[1]:find("e_acute → ctrl+c", 1, true) ~= nil, tostring(lines[1]))
			active = false
			seen.queue[1]()
			helpers.assert_eq(seen.pressed, {}, "a pause between press and run presses nothing")
		end)
	end)
end)

helpers.describe("linux accented shortcuts: the emulated layout's letters", function()
	helpers.it("accented-writes: gives every accented key the shared file's letter", function()
		with_module("", nil, function(Accented)
			local path = helpers.driver_root() .. "/../_shared/layouts/data/ergopti_shortcut_letters.json"
			local expected = Json.decode(Sandbox.read_bytes(path)).letters
			local letters = Accented.layout_letters()
			for _, id in ipairs(Accented.IDS) do
				helpers.assert_true(Accented.valid_letter(letters[id]), id)
				helpers.assert_eq(letters[id], expected[id], id)
			end
		end)
	end)

	helpers.it("accented-writes: refuses a file that leaves a key without a letter", function()
		local roots = {
			{ "no table", function() return nil end },
			{ "no letters", function() return { letters = "zxcvs" } end },
			{ "one bad letter", function()
				return { letters = { e_grave = "z", e_circ = "X", e_acute = "c", a_grave = "v", star = "s" } }
			end },
		}
		for _, case in ipairs(roots) do
			local reader = { strict = function() return case[2] end }
			with_module("", { ["core.fs.engine.shared_json"] = reader }, function(Accented)
				local ok, err = pcall(Accented.layout_letters)
				helpers.assert_eq(ok, false, case[1])
				local key = case[1] == "one bad letter" and "e_circ" or "e_grave"
				helpers.assert_true(tostring(err):find("accented_shortcuts: layouts/data/ergopti_shortcut_letters.json gives "
					.. key .. " no letter from a to z", 1, true) ~= nil, case[1] .. ": " .. tostring(err))
			end)
		end
	end)
end)

helpers.describe("linux accented shortcuts: presses left to the application", function()
	helpers.it("accented-writes: an incomplete event or an unreadable key is not a chord", function()
		with_module("", nil, function(Accented)
			local ports = options({ queue = {}, pressed = {} })
			helpers.assert_eq(Accented.combo_for(nil, ports), nil)
			helpers.assert_eq(Accented.combo_for({ value = 1, mods = { ctrl = true } }, ports), nil)
			helpers.assert_eq(Accented.combo_for({ code = 3, value = 2, mods = { ctrl = true } }, ports), nil,
				"a repeat is decided by the press's owner only")
			helpers.assert_eq(Accented.combo_for({ code = 3, mods = { ctrl = true } }, ports), "ctrl+c")
			helpers.assert_eq(Accented.combo_for({ code = 3, value = 1 }, ports), nil, "no modifiers reported")
			for _, base in ipairs({ false, { text = 7 }, { text = "é", dead = true } }) do
				ports.base_symbol = function() return base or nil end
				helpers.assert_eq(Accented.combo_for(PRESS, ports), nil)
			end
		end)
	end)

	helpers.it("accented-writes: without its switch or its emulation answer nothing is claimed", function()
		with_module("", nil, function(Accented)
			local seen = { queue = {}, pressed = {}, accept = true, press_ok = true }
			local switchless = options(seen)
			switchless.active = nil
			helpers.assert_eq(Accented.on_key(PRESS, switchless), false)
			helpers.assert_eq(#seen.queue, 0)
			local line
			local ok, err = pcall(function()
				line = debug.getinfo(1, "l").currentline + 1
				Accented.on_key(PRESS, nil)
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find(THIS_FILE .. ":" .. line .. ":", 1, true) ~= nil, tostring(err))
			helpers.assert_true(tostring(err):find("layout emulation", 1, true) ~= nil, tostring(err))
		end)
	end)

	helpers.it("accented-writes: a chord that cannot be queued leaves the key to the application", function()
		with_module("", nil, function(Accented)
			local seen = { queue = {}, pressed = {}, accept = false, press_ok = true }
			local consumed, repeats
			local lines = logged(function() consumed, repeats = Accented.on_key(PRESS, options(seen)) end)
			helpers.assert_eq(consumed, false)
			helpers.assert_eq(repeats, nil, "no key is owned")
			local errors = errors_of(lines)
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(errors[1]:find("e_acute could not be queued", 1, true) ~= nil, errors[1])
		end)
	end)

	helpers.it("accented-writes: a chord the output refuses is reported, a pressed one is not", function()
		with_module("", nil, function(Accented)
			for _, case in ipairs({ { ok = false, errors = 1 }, { ok = true, errors = 0 } }) do
				local seen = { queue = {}, pressed = {}, accept = true, press_ok = case.ok }
				helpers.assert_eq((Accented.on_key(PRESS, options(seen))), true)
				local lines = logged(function() seen.queue[1]() end)
				helpers.assert_eq(seen.pressed, { "ctrl+c" })
				helpers.assert_eq(#errors_of(lines), case.errors)
			end
		end)
	end)

	helpers.it("accented-writes: a repeat without an event is not claimed", function()
		with_module("", nil, function(Accented)
			local seen = { queue = {}, pressed = {}, accept = true, press_ok = true }
			local _, repeats = Accented.on_key(PRESS, options(seen))
			helpers.assert_eq(repeats(nil), false)
			helpers.assert_eq(#seen.queue, 1)
		end)
	end)
end)
