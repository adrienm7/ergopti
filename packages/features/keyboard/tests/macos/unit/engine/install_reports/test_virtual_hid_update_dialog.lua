--- tests/unit/keyboard/engine/install_reports/test_virtual_hid_update_dialog.lua

--- ==============================================================================
--- MODULE: Virtual Keyboard Driver Update Dialogs
--- DESCRIPTION:
--- Pins the question keyboard/ui/virtual_hid_update.lua asks, the sentence it
--- shows for each outcome, when it reloads, and the reasons it logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")
local REASON = require("keyboard.adapters.runtime.vhid_update").REASON

local TAG = "virtual_hid_update"
local KEY = "karabiner.vhid_update."
local MODULES = {
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"core.timing.engine.deferred_work",
	"core.ui.engine.dialog_util",
	"keyboard.ui.virtual_hid_update",
}

--- Runs a scenario over a recording dialog, scheduler and remap facade.
--- @param world table { answer, refuses_defer, refuses_dialog, refuses_update, version }.
--- @param run function fn(world, open, Update), where open() is one click on the row.
local function with_update(world, run)
	helpers.with_fresh_modules(MODULES, function()
		local logger
		logger, world.lines = Log.new()
		world.alerts, world.deferred, world.reloads = {}, {}, 0
		if world.version == nil then world.version = "8.5.0" end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return key end,
			format = function(key, ...) return table.concat({ key, ... }, "|") end,
		}
		package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
			world.alerts[#world.alerts + 1] = { ... }
			if world.refuses_dialog and #world.alerts > 1 then error("no screen", 0) end
			return world.answer or KEY .. "confirm"
		end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
			world.deferred[#world.deferred + 1] = { delay = delay, run = fn, label = label }
			return not world.refuses_defer
		end }
		local Update = require("keyboard.ui.virtual_hid_update")
		local remap = {
			owned_virtual_hid_version = function() return world.version end,
			update_virtual_hid_driver = function(on_done)
				world.settle = on_done
				return not world.refuses_update
			end,
		}
		run(world, function() return Update.open(remap, function() world.reloads = world.reloads + 1 end) end, Update)
	end)
end

helpers.describe("driver update dialog: the question", function()
	helpers.it("names the version and what changes before anything runs", function()
		with_update({}, function(world, open)
			helpers.assert_true(open())
			helpers.assert_eq(world.alerts, { { KEY .. "title", KEY .. "body|8.5.0", KEY .. "confirm", "common.later", "warning" } })
			helpers.assert_eq(type(world.settle), "function")
			helpers.assert_eq(world.lines,
				{ "info|" .. TAG .. "|VirtualHIDDevice driver update to 8.5.0 confirmed by the user." })
		end)
	end)

	helpers.it("runs nothing on « Later »", function()
		with_update({ answer = "common.later" }, function(world, open)
			helpers.assert_eq(open(), false)
			helpers.assert_nil(world.settle)
			helpers.assert_eq(world.lines, { "info|" .. TAG .. "|VirtualHIDDevice driver update to 8.5.0 postponed." })
		end)
	end)

	helpers.it("asks nothing without a pinned version", function()
		with_update({ version = false }, function(world, open)
			helpers.assert_eq(open(), false)
			helpers.assert_eq(world.alerts, {})
			helpers.assert_eq(world.lines,
				{ "error|" .. TAG .. "|No pinned driver version to offer; the update stays unavailable." })
		end)
	end)

	helpers.it("refuses a facade that cannot update, naming what it needs", function()
		with_update({}, function(world, _, Update)
			local function noop() end
			for _, remap in ipairs({ "x", { update_virtual_hid_driver = noop }, { owned_virtual_hid_version = noop } }) do
				local message = Log.raised(function() Update.open(remap, noop); return nil end)
				helpers.assert_true(message:find("virtual_hid_update: remap must provide update_virtual_hid_driver and "
					.. "owned_virtual_hid_version", 1, true) ~= nil, message)
				helpers.assert_true(message:find("test_virtual_hid_update_dialog.lua:", 1, true) ~= nil,
					"the error points at the caller: " .. message)
			end
			helpers.assert_eq(world.alerts, {})
		end)
	end)
end)

helpers.describe("driver update dialog: the outcome", function()
	helpers.it("shows the success after the task callback, then reloads", function()
		with_update({}, function(world, open)
			open()
			world.settle(true)
			helpers.assert_eq(#world.alerts, 1, "no modal inside the task callback")
			helpers.assert_eq(world.reloads, 0)
			helpers.assert_eq(world.deferred[1].delay, 0)
			helpers.assert_eq(world.deferred[1].label, "virtual_hid_update.report")
			world.deferred[1].run()
			helpers.assert_eq(world.alerts[2], { KEY .. "title", KEY .. "done", "common.ok" })
			helpers.assert_eq(world.reloads, 1)
			helpers.assert_eq(Log.level(world.lines, "error"), {})
		end)
	end)

	helpers.it("shows each refusal's own sentence and reloads nothing", function()
		local sentences = {
			STORE = "failed_download", DOWNLOAD = "failed_download", SIZE = "failed_download", DIGEST = "failed_download",
			SIGNATURE = "failed_signature", INSTALL = "failed_install", ACTIVATE = "failed_install",
			UNPINNED = "failed_unavailable", NOT_OFFERED = "failed_unavailable",
		}
		for name, reason in pairs(REASON) do
			with_update({}, function(world, open, Update)
				open()
				world.settle(false, reason)
				helpers.assert_eq(Update.FAILURE_MESSAGE[reason], sentences[name] and KEY .. sentences[name], name)
				if name == "CANCELLED" then
					helpers.assert_eq(#world.deferred, 0, "a closed administrator prompt shows nothing")
				else
					world.deferred[1].run()
					helpers.assert_eq(world.alerts[2], { KEY .. "title", KEY .. sentences[name], "common.ok" }, name)
				end
				helpers.assert_eq(world.reloads, 0)
				helpers.assert_eq(Log.level(world.lines, "error"), {}, name)
			end)
		end
	end)

	helpers.it("says the install failed for a refusal it does not know, and logs it", function()
		with_update({}, function(world, open)
			open()
			world.settle("yes", "mystery")
			world.deferred[1].run()
			helpers.assert_eq(world.alerts[2][2], KEY .. "failed_install")
			helpers.assert_eq(world.lines[2],
				"error|" .. TAG .. "|The driver update settled with an unknown refusal: mystery.")
		end)
	end)

	helpers.it("says the update is unavailable when it does not start", function()
		with_update({ refuses_update = true }, function(world, open)
			helpers.assert_eq(open(), false)
			world.deferred[1].run()
			helpers.assert_eq(world.alerts[2][2], KEY .. "failed_unavailable")
			helpers.assert_eq(world.reloads, 0)
		end)
	end)

	helpers.it("still reloads a new driver whose success could not be shown", function()
		for _, ok in ipairs({ true, false }) do
			with_update({ refuses_dialog = true }, function(world, open)
				open()
				world.settle(ok, REASON.INSTALL)
				world.deferred[1].run()
				helpers.assert_eq(world.reloads, ok and 1 or 0)
				helpers.assert_eq(world.lines[2], "error|" .. TAG .. "|The driver update result could not be shown: no screen.")
			end)
			with_update({ refuses_defer = true }, function(world, open)
				open()
				world.settle(ok, REASON.INSTALL)
				helpers.assert_eq(world.reloads, ok and 1 or 0)
				helpers.assert_eq(world.lines[2],
					"error|" .. TAG .. "|The driver update result could not be shown to the user.")
			end)
		end
	end)

	helpers.it("reloads the driver itself when no other reload is given", function()
		with_update({}, function(world, _, Update)
			local saved, reloads = _G.hs, 0
			_G.hs = { reload = function() reloads = reloads + 1 end }
			Update.open({
				owned_virtual_hid_version = function() return "8.5.0" end,
				update_virtual_hid_driver = function(on_done) on_done(true); return true end,
			})
			world.deferred[1].run()
			_G.hs = saved
			helpers.assert_eq(reloads, 1)
		end)
	end)

	helpers.it("does not load while a refusal has no sentence", function()
		helpers.with_fresh_modules({ "keyboard.adapters.runtime.vhid_update", "keyboard.ui.virtual_hid_update" }, function()
			local reasons = { MYSTERY = "mystery" }
			for name, reason in pairs(REASON) do reasons[name] = reason end
			package.loaded["keyboard.adapters.runtime.vhid_update"] = { REASON = reasons }
			local message = Log.raised(function() require("keyboard.ui.virtual_hid_update") end)
			helpers.assert_true(message:find("virtual_hid_update: the refusal MYSTERY has no message for the user", 1, true)
				~= nil, message)
		end)
	end)
end)
