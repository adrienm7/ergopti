--- common/tests/fixtures/application_notification_titles.lua

--- ==============================================================================
--- MODULE: Application Notification Caption Evidence
--- DESCRIPTION:
--- Exercises actual native adapters over recording native boundaries. Expected
--- captions are independent literals; generic port semantics remain separately
--- asserted. The caller supplies the generated policy and test assertions.
--- ==============================================================================

local M = {}
-- The product name notify-send carries as its application name.
local APP = require("core.text._generated.identifiers").app.display_name




-- =======================================
-- =======================================
-- ======= 1/ Native Caption Evidence ====
-- =======================================
-- =======================================

--- Checks one actual application adapter over scoped native ports.
--- @param assert_eq function Exact test assertion.
--- @param driver string Native host module root.
--- @param compose function Generated shared title composer.
--- @param expected table Independent { default, named, decorated } captions.
--- @param bypass boolean|nil Causal control routes through the original generic port.
function M.run(assert_eq, driver, compose, expected, bypass)
	local names = { "platform.focus.application_notifier", "platform.system.notifier", "platform.focus.application_notifier_core",
		"core.ui._generated.window_titles", "core.process.adapters.shell_runner", "core.i18n.engine.i18n", "core.logger.engine.logger", "core.logger.engine.shim" }
	local previous, previous_hs = {}, _G.hs
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local commands, notes, native_mode = {}, {}, "accept"
	local native_callback
	local logger = { info = function() end, warn = function() end, error = function() end }
	package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
	package.loaded["core.i18n.engine.i18n"] = { get = function(key)
		return key == "common.warning" and "Warning" or "Error"
	end }
	package.loaded["core.ui._generated.window_titles"] = { compose = compose }
	package.loaded["core.process.adapters.shell_runner"] = {
		has_command = function() return native_mode ~= "unavailable" end,
		quote = function(value) return "'" .. tostring(value):gsub("'", "'\\''") .. "'" end,
		run = function() error("notify-send runs as an argv, never a shell line") end,
		-- Linux starts notify-send through run_async (NUI-003): options are
		-- rendered bare and operands quoted; "refuse" is a refused spawn.
		run_async = function(executable, args, _options, callback)
			local words = { executable }
			for index, arg in ipairs(args) do
				words[#words + 1] = index <= 4 and arg or ("'" .. tostring(arg):gsub("'", "'\\''") .. "'")
			end
			commands[#commands + 1] = table.concat(words, " ")
			if native_mode == "refuse" then return nil, "spawn refused" end
			callback({ ok = true, code = 0 })
			return { cancel = function() return true end, on_settled = function() return true end }
		end,
	}
	_G.hs = { notify = { new = function(first, properties)
		if native_mode == "throw" then error("owned native constructor refusal", 0) end
		local options = properties or first
		native_callback = properties and first or nil
		-- Hammerspoon 1.1.1 notifications have no release() (issue #104).
		local note = { properties = options }
		note.send = function()
			if native_mode == "refuse" then return false end
			return note
		end
		notes[#notes + 1] = note
		return note
	end } }
	package.loaded["platform.focus.application_notifier"] = nil
	package.loaded["platform.system.notifier"] = nil
	local ok, detail = xpcall(function()
		local generic = require("platform.system.notifier")
		local application = require("platform.focus.application_notifier")
		if bypass then application = generic end
		if driver == "macos" then
			assert_eq(generic.send("Literal title", { body = "Literal body" }), true)
			assert_eq(notes[#notes].properties.title, "Literal title")
			assert_eq(application.send(nil, { body = "Native body" }), true)
			assert_eq(notes[#notes].properties.title, expected.default)
			local options = { body = "Native body % ' — 😀", kind = "warn" }
			assert_eq(application.send("Bare label", options), true)
			assert_eq(notes[#notes].properties.title, expected.named)
			assert_eq(notes[#notes].properties.informativeText, options.body)
			assert_eq(notes[#notes].properties.subTitle, "⚠️ Warning")
			assert_eq(options.kind, "warn")
			local callback = function() end
			local properties = { title = "Bare label", informativeText = options.body,
				autoWithdraw = true, alwaysPresent = false, withdrawAfter = 5 }
			local note = application.new(callback, properties)
			assert_eq(note, notes[#notes])
			assert_eq(native_callback, callback)
			assert_eq(note.properties.title, expected.named)
			assert_eq(note.properties.informativeText, properties.informativeText)
			assert_eq(note.properties.autoWithdraw, true)
			assert_eq(note.properties.alwaysPresent, false)
			assert_eq(note.properties.withdrawAfter, 5)
			assert_eq(properties.title, "Bare label")
			native_mode = "refuse"
			assert_eq(application.send("Bare label", options), false)
			native_mode = "throw"
			assert_eq(application.send("Bare label", options), false)
		else
			assert_eq(generic.send("Literal body", { title = "Literal title", level = "warning" }), true)
			assert_eq(commands[#commands], "notify-send --app-name=" .. APP .. " --urgency=normal --expire-time=5000 -- '⚠ Literal title' 'Literal body'")
			assert_eq(generic.send("Literal body"), true)
			assert_eq(commands[#commands], "notify-send --app-name=" .. APP .. " --urgency=low --expire-time=5000 -- '" .. APP .. "' 'Literal body'")
			assert_eq(application.send("Native body"), true)
			assert_eq(commands[#commands], "notify-send --app-name=" .. APP .. " --urgency=low --expire-time=5000 -- '" .. expected.default .. "' 'Native body'")
			local options = { title = "Bare label", level = "warning", onClick = function() end }
			assert_eq(application.send("Native body", options), true)
			assert_eq(commands[#commands], "notify-send --app-name=" .. APP .. " --urgency=normal --expire-time=5000 -- '" .. expected.decorated .. "' 'Native body'")
			assert_eq(options.title, "Bare label")
			assert_eq(options.level, "warning")
			native_mode = "refuse"
			assert_eq(application.send("Native body", options), false)
			local count = #commands
			assert_eq(application.send("", options), false)
			assert_eq(#commands, count)
			package.loaded["platform.system.notifier"] = nil
			native_mode = "unavailable"
			assert_eq(application.send("Native body", options), false)
			assert_eq(#commands, count)
		end
	end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	_G.hs = previous_hs
	if not ok then error(detail, 0) end
end

return M
