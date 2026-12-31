--- tests/unit/diagnostics/ui/field_check/test_window.lua

--- ==============================================================================
--- MODULE: Field Check Window
--- DESCRIPTION:
--- The Debug menu rows of the one-click Mac checks:
--- 1. each manifest row maps to one check and every row is wired in the menu
---    builder, declared for macOS only with a reason, and translated;
--- 2. a click runs the check, shows the localized report and copies it on
---    request; the key accounting check announces that it watches the keys;
--- 3. a second click while a check runs only notifies.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.logger.engine.logger", "core.i18n.engine.i18n", "diagnostics.engine.field_check.field_check", "diagnostics.engine.field_check.checks", "diagnostics.ui.field_check" }

--- Loads the window over scripted services.
--- @param body function(Window, services, world)
local function with_window(body)
	helpers.with_stub_scope(MODULES, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		-- The label-value join is the locale's own template (common.label_value).
		package.loaded["core.i18n.engine.i18n"] = { get = function(key)
			if key == "common.label_value" then return "{1} : {2}" end
			return "[" .. key .. "]"
		end, has = function() return true end }
		package.loaded["diagnostics.engine.field_check.field_check"] = nil
		package.loaded["diagnostics.engine.field_check.checks"] = nil
		package.loaded["diagnostics.ui.field_check"] = nil
		local Window = require("diagnostics.ui.field_check")
		local world = { notes = {}, alerts = {}, copies = {}, click = nil, delayed = {}, now = 1000, banners = {},
			closed = 0, ticks = {}, cancelled = 0 }
		local services = {
			ports = function()
				return {
					path_exists = function() return false end,
					exec = function(_, _, _, callback) callback(1, "") end,
					home = function() return nil end,
					remap_facts = function() return { enabled = false, phase = "idle", guardian = "not_used" } end,
					keystats_facts = function() return { credit_source = "legacy", capture_loaded = false, ledger_drained = 0 } end,
					health_counts = function() return { lease = {} } end,
					count_keys = function(_, callback) world.finish_keys = callback end,
					now_ms = function() return world.now end,
				}
			end,
			notify = function(title, body_text, kind) world.notes[#world.notes + 1] = { title, body_text, kind } end,
			alert = function(title, text, copy, close)
				world.alerts[#world.alerts + 1] = { title = title, text = text }
				return world.click == "copy" and copy or close
			end,
			copy = function(text) world.copies[#world.copies + 1] = text; return true end,
			after = function(_, fn) fn() end,
			every = function(seconds, fn)
				world.ticks[#world.ticks + 1] = { seconds = seconds, fn = fn }
				return world.ticks[#world.ticks]
			end,
			cancel = function(handle)
				if handle == world.ticks[#world.ticks] then world.cancelled = world.cancelled + 1 end
				return true
			end,
			progress = {
				show = function(text) world.banners[#world.banners + 1] = text; return true end,
				close = function() world.closed = world.closed + 1 end,
			},
		}
		body(Window, services, world)
	end)
end

helpers.describe("field check menu rows", function()
	helpers.it("maps the three manifest rows to their checks", function()
		with_window(function(Window)
			helpers.assert_eq(Window.ROWS.field_check_lease.check, "lease")
			helpers.assert_eq(Window.ROWS.field_check_owned_runtime.check, "owned_runtime")
			helpers.assert_eq(Window.ROWS.field_check_key_accounting.check, "key_accounting")
		end)
	end)

	helpers.it("declares every Mac row once for macOS only, with a reason, and wires every row in the builder", function()
		local file = assert(io.open(helpers.shared("menu/_generated/menu_manifest.json"), "rb"))
		local manifest = hs.json.decode(file:read("*a"))
		file:close()
		local rows = {}
		for _, row in ipairs(manifest.debug_tests_menu) do
			if row.id and row.id:find("^field_check_") then rows[row.id] = row end
		end
		for _, row in ipairs(manifest.debug_menu) do
			helpers.assert_true(not (row.id and row.id:find("^field_check_")),
				"a field check hangs in the Tests submenu, not among the Debug rows")
		end
		-- The one unit that dispatches the field checks, found by its dispatch call
		-- rather than by its path.
		local builder = assert(helpers.read_driver_unit('require("diagnostics.ui.field_check").run('))
		with_window(function(Window)
			for id, entry in pairs(Window.ROWS) do
				local row = rows[id]
				helpers.assert_not_nil(row, "manifest row missing: " .. id)
				helpers.assert_eq(row.type, "command")
				helpers.assert_eq(row.i18n, entry.title)
				helpers.assert_eq(#row.platforms, 1)
				helpers.assert_eq(row.platforms[1], "hs")
				helpers.assert_type(row.reason_key, "string")
				helpers.assert_true(builder:find("[COMMAND." .. id:upper() .. "]", 1, true) ~= nil, "builder does not wire " .. id)
			end
			for id, entry in pairs(Window.SHARED_ROWS) do
				local row = rows[id]
				if id:find("^field_check_") then
					helpers.assert_not_nil(row, "manifest row missing: " .. id)
					helpers.assert_eq(row.i18n, entry.title)
					helpers.assert_nil(row.platforms, id .. " runs on every driver")
					helpers.assert_true(builder:find("[COMMAND." .. id:upper() .. "]", 1, true) ~= nil, "builder does not wire " .. id)
				end
			end
			for id in pairs(rows) do
				helpers.assert_true(Window.ROWS[id] ~= nil or Window.SHARED_ROWS[id] ~= nil, "row without a check: " .. id)
			end
		end)
	end)
end)

helpers.describe("field check window", function()
	helpers.it("shows the localized report and copies it on request", function()
		with_window(function(Window, services, world)
			world.click = "copy"
			helpers.assert_true(Window.run("field_check_lease", services))
			helpers.assert_eq(#world.alerts, 1)
			helpers.assert_eq(world.alerts[1].title, "[menu.debug.field_check_lease]")
			helpers.assert_contains(world.alerts[1].text, "[field_check.step.cli_present]")
			helpers.assert_eq(world.copies[1], world.alerts[1].text)
			helpers.assert_eq(world.notes[#world.notes][2], "[field_check.copied]")
		end)
	end)

	helpers.it("copies nothing when the user closes the report", function()
		with_window(function(Window, services, world)
			world.click = "close"
			Window.run("field_check_owned_runtime", services)
			helpers.assert_eq(#world.copies, 0)
		end)
	end)

	helpers.it("announces the key watch only for the key accounting check, and refuses a second click", function()
		with_window(function(Window, services, world)
			helpers.assert_true(Window.run("field_check_key_accounting", services))
			helpers.assert_eq(world.notes[1][2], "[field_check.keys_prompt]")
			helpers.assert_eq(#world.alerts, 0)
			helpers.assert_eq(Window.run("field_check_lease", services), false)
			helpers.assert_eq(world.notes[2][2], "[field_check.busy]")
			world.finish_keys({ tap_running = true, presses = 3 })
			helpers.assert_eq(#world.alerts, 1)
			helpers.assert_true(Window.run("field_check_lease", services))
		end)
	end)

	helpers.it("counts the key watch down in a banner and closes it with the report (test-progress-left)", function()
		with_window(function(Window, services, world)
			local Checks = require("diagnostics.engine.field_check.checks")
			local total = Checks.KEY_ACCOUNTING_SECONDS
			helpers.assert_true(Window.run("field_check_key_accounting", services))
			helpers.assert_eq(#world.banners, 1, "the banner opens with the run")
			helpers.assert_eq(world.banners[1], "[test_progress.left]")
			helpers.assert_eq(#world.ticks, 1, "one refresh timer")
			helpers.assert_eq(world.ticks[1].seconds,
				require("core.timing.engine.timings").sec("ui", "test_progress_refresh_ms"))
			world.now = world.now + 4500
			world.ticks[1].fn()
			helpers.assert_eq(#world.banners, 2, "each refresh redraws the line")
			helpers.assert_eq(world.closed, 0, "the banner stays while the keys are counted")
			world.finish_keys({ tap_running = true, presses = 3 })
			helpers.assert_eq(world.closed, 1, "the report closes the banner")
			helpers.assert_eq(world.cancelled, 1, "and stops its refresh")
			helpers.assert_eq(#world.alerts, 1)
			helpers.assert_true(total > 0)
		end)
	end)

	helpers.it("words the countdown from the plan the prompt announced (test-progress-left)", function()
		local Progress = require("diagnostics.engine.test_progress")
		local Checks = require("diagnostics.engine.field_check.checks")
		local plan = { Checks.KEY_ACCOUNTING_SECONDS * 1000 }
		local text = Progress.text(function() return "{1}" end, plan, 0, 4500)
		helpers.assert_eq(text, string.format("%d", math.ceil(Checks.KEY_ACCOUNTING_SECONDS - 4.5)))
		helpers.assert_eq(Progress.seconds_left(plan, 0, 0), Checks.KEY_ACCOUNTING_SECONDS)
	end)

	helpers.it("rejects an unknown row", function()
		with_window(function(Window, services)
			local ok, err = pcall(Window.run, "field_check_nope", services)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("unknown menu row", 1, true) ~= nil, tostring(err))
		end)
	end)
end)
