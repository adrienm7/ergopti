--- tests/unit/core/ui/engine/test_dock_icon_transitions.lua

--- ==============================================================================
--- MODULE: Dock Icon Transitions and Refusals
--- DESCRIPTION:
--- Each change of the Dock icon as the ordered list of native calls it makes,
--- with a Dock or a timer that refuses at every step. An icon shown without its
--- follow timer would stay for the whole session, and one whose removal failed
--- must not be believed gone twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.ui.window_ports")

local OWNERS = { "core.ui.engine.dock_icon", "core.ui.adapters.dock_tile", "core.fs.adapters.storage",
	"core.events.timer_scheduler", "core.timing.engine.timings", "core.logger.engine.logger",
	"settings.engine.scope.script_scope" }
local KEY = "script.dock_icon_with_windows"

--- Runs a callback on the real module over a recorded Dock.
--- @param ports table { on?, show?, hide?, visible?, after_every?, click?, activate?, present? }
--- @param callback function Receives the module and the record.
local function with_dock(ports, callback)
	return helpers.with_fresh_modules(OWNERS, function()
		local record, event = Ports.start_record({ timers = {}, on = ports.on ~= false })
		package.loaded["core.ui.adapters.dock_tile"] = {
			show = function() event("show"); if ports.show then ports.show() end end,
			hide = function() event("hide"); if ports.hide then ports.hide() end end,
			visible = function() return ports.visible == true end,
			on_click = function(work) if ports.click then ports.click() end; record.click = work end,
			activate = function() event("activate") end,
			is_open = function(view) if view.deleted then error("deleted webview", 0) end; return view.open end,
			present = function(view) event("present " .. view.name); if view.stuck then error("stuck", 0) end end,
		}
		package.loaded["core.events.timer_scheduler"] = {
			every = ports.every or function(seconds, tick)
				local timer = { seconds = seconds, tick = tick }
				record.timers[#record.timers + 1] = timer
				event("timer")
				return timer, true
			end,
			cancel = function(timer) event("cancel"); record.cancelled = timer; return true end,
		}
		package.loaded["core.fs.adapters.storage"] = {
			get = function(key, default) if key == KEY then return record.on end; return default end,
			set = function(key, value) event("store " .. key .. " " .. tostring(value)); return true end,
		}
		package.loaded["settings.engine.scope.script_scope"] = { rewrite_configured = function(key, value)
			event("rewrite " .. key .. " " .. tostring(value))
			return true
		end }
		return callback(require("core.ui.engine.dock_icon"), record)
	end)
end

local function view(name, open) return { name = name, open = open ~= false } end

--- A window list that a test edits in place.
local function listing(...)
	local views = { ... }
	return function() return views end, views
end

helpers.describe("dock_icon.follow", function()
	helpers.it("shows the icon with its timer, then removes both after the last window", function()
		with_dock({}, function(Dock, record)
			local list, views = listing(view("a"))
			Dock.follow(list)
			helpers.assert_eq(record.events, { "show", "timer" })
			helpers.assert_eq(record.timers[1].seconds, 1)
			helpers.assert_eq(record.logs, { { "info", "ui.dock_icon", "Dock icon shown: a window is open." } })
			Dock.follow(list)
			record.timers[1].tick()
			helpers.assert_eq(#record.events, 2, "nothing changes while a window stays open")
			views[1].open = false
			record.timers[1].tick()
			helpers.assert_eq(record.events, { "show", "timer", "cancel", "hide" })
			helpers.assert_true(rawequal(record.cancelled, record.timers[1]), "its own timer stops")
			helpers.assert_eq(record.logs[2],
				{ "info", "ui.dock_icon", "Dock icon removed: no window is open, or the setting is off." })
			Dock.follow(list)
			helpers.assert_eq(#record.events, 4, "and it is gone once")
			views[1].open = true
			Dock.follow(list)
			helpers.assert_eq(#record.timers, 2, "a later window brings it back")
		end)
	end)

	helpers.it("needs the setting and a window that is still open", function()
		for _, case in ipairs({
			{ on = false, views = { view("a") } }, { views = {} }, { views = { view("a", false) } },
			{ views = { { name = "gone", deleted = true } } },
		}) do
			with_dock({ on = case.on }, function(Dock, record)
				Dock.follow(function() return case.views end)
				helpers.assert_eq(record.events, {})
				helpers.assert_eq(record.logs, {})
			end)
		end
		with_dock({}, function(Dock, record)
			Dock.follow(function() return { { name = "gone", deleted = true }, view("a") } end)
			helpers.assert_eq(record.events, { "show", "timer" }, "a closed window does not hide an open one")
		end)
	end)

	helpers.it("arms no timer when the Dock refuses the icon, and tries again at the next window", function()
		local refuse = true
		with_dock({ show = function() if refuse then error("no Dock", 0) end end }, function(Dock, record)
			local list = listing(view("a"))
			Dock.follow(list)
			helpers.assert_eq(record.events, { "show" })
			helpers.assert_eq(record.logs, { { "error", "ui.dock_icon", "The Dock icon could not be shown: no Dock." } })
			refuse = false
			Dock.follow(list)
			helpers.assert_eq(record.events, { "show", "show", "timer" })
		end)
	end)

	helpers.it("takes the icon back when its timer does not start, even if the Dock refuses that", function()
		for _, committed in ipairs({ false, 1 }) do
			with_dock({ every = function() return {}, committed end, hide = function() error("no Dock", 0) end },
				function(Dock, record)
					Dock.follow(listing(view("a")))
					helpers.assert_eq(record.events, { "show", "hide" })
					helpers.assert_eq(record.logs, { { "error", "ui.dock_icon",
						"The Dock icon is not shown: its follow timer did not start." } })
				end)
		end
	end)

	helpers.it("reports a refused removal, without claiming it", function()
		with_dock({ hide = function() error("no Dock", 0) end }, function(Dock, record)
			local list, views = listing(view("a"))
			Dock.follow(list)
			views[1].open = false
			record.timers[1].tick()
			helpers.assert_eq(record.events, { "show", "timer", "cancel", "hide" })
			helpers.assert_eq({ #record.logs, record.logs[2] },
				{ 2, { "error", "ui.dock_icon", "The Dock icon could not be removed: no Dock." } })
		end)
	end)
end)

helpers.describe("dock_icon setting", function()
	helpers.it("is stored under its own key through the driver's settings", function()
		with_dock({ on = false }, function(Dock, record)
			helpers.assert_eq(Dock.get(), false)
			helpers.assert_eq(Dock.set("yes"), false)
			helpers.assert_eq(Dock.set(true), true)
			helpers.assert_eq(record.events, { "rewrite " .. KEY .. " true", "store " .. KEY .. " true" })
			helpers.assert_eq(Dock.get(), true)
		end)
	end)
end)

helpers.describe("dock_icon in a profile change", function()
	helpers.it("takes the profile's choice and gives the previous one back", function()
		-- The transaction only admits the module published under its own name, so
		-- a wrong name would leave the setting out of every profile change.
		with_dock({ on = false }, function(Dock)
			local owner = { pending = function() return false end }
			helpers.assert_eq(Dock.scope_acquire(owner), true)
			local receipt = Dock.scope_capture(owner)
			helpers.assert_eq(Dock.scope_apply(owner, receipt, true), true)
			helpers.assert_eq(Dock.get(), true)
			helpers.assert_eq(Dock.scope_restore(owner, receipt), true)
			helpers.assert_eq(Dock.get(), false)
			helpers.assert_eq(Dock.scope_release(owner), true)
		end)
	end)
end)

helpers.describe("dock_icon.start", function()
	helpers.it("takes over the clicks and removes only a leftover icon", function()
		with_dock({ visible = true }, function(Dock, record)
			Dock.start()
			helpers.assert_eq(record.events, { "hide" })
			helpers.assert_eq(record.logs, { { "info", "ui.dock_icon", "Dock icon of the previous run removed." } })
			helpers.assert_type(record.click, "function")
		end)
		with_dock({}, function(Dock, record)
			Dock.start()
			helpers.assert_eq(record.events, {})
			helpers.assert_eq(record.logs, {})
		end)
	end)

	helpers.it("keeps the icon of a window opened before the start", function()
		with_dock({ visible = true }, function(Dock, record)
			Dock.follow(listing(view("a")))
			Dock.start()
			helpers.assert_eq(record.events, { "show", "timer" })
		end)
	end)

	helpers.it("reports a Dock that refuses the clicks, without stopping the start", function()
		with_dock({ visible = true, click = function() error("no Dock", 0) end }, function(Dock, record)
			Dock.start()
			helpers.assert_eq(record.events, {})
			helpers.assert_eq(record.logs, { { "error", "ui.dock_icon",
				"The Dock icon could not be prepared: no Dock." } })
		end)
	end)

	helpers.it("activates the app and presents every open window on a click, past one that refuses", function()
		with_dock({}, function(Dock, record)
			Dock.start()
			record.click()
			helpers.assert_eq(record.events, { "activate" }, "no window has been reported yet")
			local first, second = view("a"), view("b")
			first.stuck = true
			Dock.follow(listing(first, view("closed", false), second))
			record.events, record.logs = {}, {}
			record.click()
			helpers.assert_eq(record.events, { "activate", "present a", "present b" })
			helpers.assert_eq(record.logs, { { "warn", "ui.dock_icon", "A window did not come in front: stuck." } })
		end)
	end)
end)

return true
