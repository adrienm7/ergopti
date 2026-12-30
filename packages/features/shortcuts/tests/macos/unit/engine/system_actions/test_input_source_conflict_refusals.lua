--- tests/unit/shortcuts/engine/system_actions/test_input_source_conflict_refusals.lua

--- ==============================================================================
--- MODULE: Input-Source Conflict Inputs And Refusals
--- DESCRIPTION:
--- Which chords the input-source shortcuts can own, what the check reads, and
--- the line each refusal leaves: without it a Ctrl+Space binding that macOS
--- takes would again fail without a word.
--- ==============================================================================

local helpers = require("tests.helpers")

local SUBJECT = "shortcuts.engine.input_source_conflict"
local MODULES = { SUBJECT, "core.process.adapters.shell_runner", "core.fs.adapters.file_system",
	"core.logger.engine.logger" }
local HOME = "/Users/shortcut-test"

--- Runs `scenario` over the real module with a recorded logger and process port.
--- @param options table { home, status, starts }
--- @param scenario function(conflict, ctx)
local function with_subject(options, scenario)
	helpers.with_fresh_modules(MODULES, function()
		local ctx = { logs = {}, spawned = {}, inspected = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "error" }) do
			logger[level] = function(tag, template, ...)
				helpers.assert_eq(tag, "shortcuts.input_source_conflict")
				ctx.logs[#ctx.logs + 1] = level .. ": " .. string.format(template, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = {
			path_status = function(path)
				ctx.inspected[#ctx.inspected + 1] = path
				return options.status or "present"
			end,
		}
		package.loaded["core.process.adapters.shell_runner"] = {
			spawn = function(executable, args)
				ctx.spawned[#ctx.spawned + 1] = { executable = executable, args = args }
				return { start = function() return options.starts ~= false end }
			end,
		}
		local prior_hs = _G.hs
		local conflict = require(SUBJECT)
		local getenv = os.getenv
		os.getenv = function(name)
			if name == "HOME" then return options.home end
			return getenv(name)
		end
		local ok, err = xpcall(scenario, debug.traceback, conflict, ctx)
		os.getenv = getenv
		_G.hs = prior_hs
		if not ok then error(err, 0) end
	end)
end

--- The dictionary macOS writes when the user moves shortcut 60 to `flags`+Space.
local function moved_to(flags)
	return { ["60"] = { enabled = true, value = { parameters = { 32, 49, flags } } },
		["61"] = { enabled = false } }
end





-- ====================================
-- ====================================
-- ======= 1/ Which chords ============
-- ====================================
-- ====================================

helpers.describe("input-source conflict: chords", function()
	helpers.it("matches every modifier by the flag macOS records for it", function()
		with_subject({ home = HOME }, function(conflict)
			for _, case in ipairs({ { { "shift" }, 131072 }, { { "ctrl" }, 262144 }, { { "alt" }, 524288 },
				{ { "cmd" }, 1048576 }, { { "cmd", "shift" }, 1179648 } }) do
				helpers.assert_eq(conflict.conflicting_ids(moved_to(case[2]), case[1], "space"), { "60" },
					table.concat(case[1], "+"))
			end
		end)
	end)

	helpers.it("answers no conflict for a chord it cannot judge", function()
		with_subject({ home = HOME }, function(conflict)
			helpers.assert_eq(conflict.conflicting_ids(nil, { "ctrl", "hyper" }, "space"), {})
			helpers.assert_eq(conflict.conflicting_ids(nil, nil, "space"), {})
			helpers.assert_eq(conflict.conflicting_ids(nil, { "ctrl" }, "return"), {})
		end)
	end)

	helpers.it("offers the Keyboard settings pane to turn the shortcuts off", function()
		with_subject({ home = HOME }, function(conflict)
			helpers.assert_eq(conflict.SETTINGS_URL,
				"x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ The check ===============
-- ====================================
-- ====================================

local PREFERENCES = HOME .. "/Library/Preferences/com.apple.symbolichotkeys.plist"

helpers.describe("input-source conflict: the check", function()
	helpers.it("converts this account's preference file to standard output", function()
		with_subject({ home = HOME }, function(conflict, ctx)
			helpers.assert_eq(conflict.check({ "ctrl" }, "space", function() end), true)
			helpers.assert_eq(ctx.inspected, { PREFERENCES })
			helpers.assert_eq(ctx.spawned[1].args, { "-convert", "json", "-o", "-", PREFERENCES })
			helpers.assert_eq(ctx.logs, {})
		end)
	end)

	helpers.it("says that macOS defaults apply when there is no preference file", function()
		with_subject({ home = HOME, status = "absent" }, function(conflict, ctx)
			conflict.check({ "ctrl" }, "space", function() end)
			helpers.assert_eq(ctx.logs,
				{ "info: No input-source shortcut preference file — macOS defaults apply." })
		end)
	end)

	helpers.it("answers at once, as started, for a key no input-source shortcut uses", function()
		with_subject({ home = HOME }, function(conflict, ctx)
			local answered
			helpers.assert_eq(conflict.check({ "ctrl" }, "a", function(ids) answered = ids end), true)
			helpers.assert_eq(answered, {})
			helpers.assert_eq(ctx.inspected, {})
		end)
	end)

	helpers.it("refuses a check nobody waits for", function()
		with_subject({ home = HOME }, function(conflict, ctx)
			helpers.assert_eq(conflict.check({ "ctrl" }, "space", nil), false)
			helpers.assert_eq(ctx.logs, { "error: check(): a result callback is required." })
			helpers.assert_eq(#ctx.spawned, 0)
		end)
	end)

	for _, case in ipairs({ { label = "unset", home = nil }, { label = "empty", home = "" } }) do
		helpers.it("refuses to read preferences while HOME is " .. case.label, function()
			with_subject({ home = case.home }, function(conflict, ctx)
				local answered = false
				helpers.assert_eq(conflict.check({ "ctrl" }, "space", function() answered = true end), false)
				helpers.assert_eq(answered, false)
				helpers.assert_eq(ctx.inspected, {})
				helpers.assert_eq(ctx.logs,
					{ "error: check(): HOME is not set — the input-source shortcuts cannot be read." })
			end)
		end)
	end

	helpers.it("reports a converter that could not start", function()
		with_subject({ home = HOME, starts = false }, function(conflict, ctx)
			helpers.assert_eq(conflict.check({ "ctrl" }, "space", function() end), false)
			helpers.assert_eq(ctx.logs,
				{ "error: check(): plutil could not start — the conflict is not checked." })
		end)
	end)
end)

return true
