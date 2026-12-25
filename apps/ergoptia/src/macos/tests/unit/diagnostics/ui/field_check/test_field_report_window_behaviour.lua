--- tests/unit/diagnostics/ui/field_check/test_field_report_window_behaviour.lua

--- ==============================================================================
--- MODULE: Field Report Window Host Behaviour (macOS)
--- DESCRIPTION:
--- The refusals of diagnostics/ui/field_check/field_report_window.lua beyond
--- test_field_report_window.lua: each failing native step is logged and leaves
--- no window, a push is only true when the page took it, and a stale callback
--- or close handle never touches the current window.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "diagnostics.ui.field_check.field_report_window", "core.logger.engine.logger", "core.ui.ui.builder",
	"core.ui.adapters.webview_channel", "core.timing.engine.deferred_work", "core.fs.engine.paths" }

--- Records the window factory, its webview and the focus helper.
local function install_builder(world)
	package.loaded["core.ui.ui.builder"] = {
		get_app_geometry = function()
			if world.setup.no_geometry then return nil end
			return { width = 11, height = 22 }
		end,
		get_centered_frame = function(w, h) return { w = w, h = h } end,
		show_webview = function(opts)
			world.opts[#world.opts + 1] = opts
			if world.setup.during then world.setup.during(opts) end
			if world.setup.factory_error then error("factory broke", 0) end
			local view = { scripts = {}, deleted = 0 }
			function view:evaluateJavaScript(code, callback)
				self.scripts[#self.scripts + 1] = code
				if world.setup.on_script then return world.setup.on_script(callback) end
				return self
			end
			function view:delete()
				self.deleted = self.deleted + 1
				if world.setup.delete_error then error("delete refused", 0) end
			end
			world.views[#world.views + 1] = view
			world.created_answer = opts.on_webview_created(view)
			if world.setup.after_create then world.setup.after_create() end
			if world.setup.other_view then return {} end
			return view
		end,
		force_focus = function(view, flag, options)
			world.focus = { view = view, flag = flag, current = options.is_current }
			return world.setup.focus_answer
		end,
	}
end

--- Loads the host over a recording factory.
--- @param body function(Host, world, owner_factory)
local function with_host(body)
	helpers.with_fresh_modules(MODULES, function()
		local world = { errors = {}, warnings = {}, callbacks = {}, releases = 0, views = {}, opts = {},
			setup = {}, focus = {} }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, message, ...) world.errors[#world.errors + 1] = string.format(message, ...) end
		world.lines = {}
		for _, level in ipairs({ "start", "success" }) do
			logger[level] = function(_, message) world.lines[#world.lines + 1] = message end
		end
		logger.warn = function(_, message, ...) world.warnings[#world.warnings + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared = function(relative) return "/shared/" .. relative end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, callback, label)
			world.deferred = { delay, callback, label }
			return "scheduled"
		end }
		package.loaded["core.ui.adapters.webview_channel"] = {
			new = function(name)
				world.channel_name = name
				if world.setup.no_channel then return nil, "channel refused" end
				local usercontent = {}
				function usercontent:setCallback(fn)
					if fn == nil then
						world.releases = world.releases + 1
						if world.setup.release_error then error("release refused", 0) end
						return self
					end
					world.callbacks[#world.callbacks + 1] = fn
					if world.setup.no_binding then return nil end
					return self
				end
				world.usercontent = usercontent
				return usercontent
			end,
			resizable_style = function() return "resizable" end,
		}
		install_builder(world)
		local Host = require("diagnostics.ui.field_check.field_report_window")
		local function owner()
			local value = { events = {} }
			function value.bind(window) value.window = window end
			function value.on_ready() value.events[#value.events + 1] = "ready" end
			function value.on_action(name) value.events[#value.events + 1] = "action:" .. tostring(name) end
			function value.on_closed() value.events[#value.events + 1] = "closed" end
			function value.detach() value.events[#value.events + 1] = "detached" end
			return value
		end
		body(Host, world, owner)
	end)
end

helpers.describe("field report window host behaviour", function()
	helpers.it("refuses to open without a controller", function()
		with_host(function(Host, world)
			for _, candidate in ipairs({ false, {}, { bind = true } }) do
				local ok, err = pcall(Host.open, candidate)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "field report window: no controller")
			end
			helpers.assert_eq(#world.opts, 0)
		end)
	end)

	helpers.it("asks the factory for exactly its window", function()
		with_host(function(Host, world, owner)
			helpers.assert_eq(Host.open(owner()), true)
			local opts = world.opts[1]
			helpers.assert_eq(world.channel_name, "field_report")
			helpers.assert_eq(opts.frame, { w = 11, h = 22 })
			helpers.assert_eq(opts.style_masks, "resizable")
			helpers.assert_eq(opts.usercontent, world.usercontent)
			helpers.assert_eq(opts.allow_new_windows, false)
			helpers.assert_eq(opts.assets_dir, "/shared/ui/field_report/")
			helpers.assert_eq(world.created_answer, true)
			local noop = function() end
			helpers.assert_eq(opts.schedule_after(3, noop, "mine"), "scheduled")
			helpers.assert_eq(world.deferred, { 3, noop, "mine" })
			opts.schedule_after(4, noop)
			helpers.assert_eq(world.deferred[3], "field_report.webview")
			helpers.assert_eq(opts.is_current(), true)
			Host._reset()
			helpers.assert_eq(opts.is_current(), false)
			helpers.assert_eq(Host.is_open(), false)
		end)
	end)

	for _, case in ipairs({
		{ "no_geometry", "No geometry for 'field_report' in apps.manifest.json; the window cannot open." },
		{ "no_channel", "The field report window message channel could not be created: channel refused." },
		{ "no_binding", "The field report window callback binding did not commit: nil." },
	}) do
		helpers.it("opens nothing on " .. case[1], function()
			with_host(function(Host, world, owner)
				world.setup[case[1]] = true
				helpers.assert_eq(Host.open(owner()), false)
				helpers.assert_eq(world.errors, { case[2] })
				helpers.assert_eq(#world.opts, 0)
				helpers.assert_eq(world.releases, case[1] == "no_binding" and 1 or 0)
			end)
		end)
	end

	for _, case in ipairs({ "factory_error", "other_view" }) do
		helpers.it("detaches and releases after " .. case, function()
			with_host(function(Host, world, owner)
				world.setup[case] = true
				local controller = owner()
				helpers.assert_eq(Host.open(controller), false)
				helpers.assert_eq(controller.events, { "detached" })
				helpers.assert_eq(world.releases, 1)
				helpers.assert_eq(Host.is_open(), false)
				helpers.assert_contains(world.errors[1], "The field report window could not be created: ")
				if case == "other_view" then helpers.assert_eq(world.views[1].deleted, 1) end
			end)
		end)
	end
end)

helpers.describe("field report window host behaviour (continued)", function()

	helpers.it("ignores a message sent before the window exists, and non-table messages", function()
		with_host(function(Host, world, owner)
			world.setup.during = function() world.callbacks[1]({ body = "ready" }) end
			local controller = owner()
			Host.open(controller)
			helpers.assert_eq(controller.events, {})
			world.callbacks[1]("ready")
			helpers.assert_eq(controller.events, {})
			helpers.assert_eq(world.warnings,
				{ "Refused a field report window message that is not one of its actions." })
			world.callbacks[1]({ body = {} })
			helpers.assert_eq(controller.events, { "action:nil" })
		end)
	end)

	helpers.it("answers a push true only when the page took the script", function()
		with_host(function(Host, world, owner)
			local controller = owner()
			Host.open(controller)
			local view = world.views[1]
			helpers.assert_eq(controller.window.push({ n = 1 }), true)
			helpers.assert_eq(view.scripts[1], 'if(window.receiveFieldReport)window.receiveFieldReport({"n":1})')
			world.setup.on_script = function(callback) callback(nil, { code = 0 }); return view end
			helpers.assert_eq(controller.window.push({ n = 2 }), true, "code zero is a success")
			helpers.assert_eq(#world.errors, 0)
			world.setup.on_script = function(callback)
				callback(nil, { code = 4 })
				callback(nil, { code = 4 })
				return view
			end
			helpers.assert_eq(controller.window.push({ n = 3 }), false)
			helpers.assert_eq(world.errors, { "Field report window JavaScript execution failed." })
			world.setup.on_script = function() return nil end
			helpers.assert_eq(controller.window.push({ n = 4 }), false)
			world.setup.on_script = function() error("broken", 0) end
			helpers.assert_eq(controller.window.push({ n = 5 }), false)
			helpers.assert_eq(world.errors[2], "A field report window script was refused.")
			helpers.assert_eq(world.errors[3], "A field report window script was refused.")
			world.setup.on_script = function() Host._reset(); return view end
			helpers.assert_eq(controller.window.push({ n = 6 }), false, "the window went away meanwhile")
		end)
	end)

	helpers.it("sends nothing for a message that cannot be encoded", function()
		with_host(function(Host, world, owner)
			local controller = owner()
			Host.open(controller)
			helpers.assert_eq(controller.window.push({ bad = function() end }), false)
			helpers.assert_eq(#world.views[1].scripts, 0)
			helpers.assert_eq(world.errors, { "A field report window message could not be encoded." })
		end)
	end)
end)

helpers.describe("field report window host behaviour (continued again)", function()

	helpers.it("closes through its handle, logging a refused delete or release", function()
		with_host(function(Host, world, owner)
			local first = owner()
			Host.open(first)
			local stale = first.window
			world.setup.delete_error, world.setup.release_error = true, true
			stale.close()
			helpers.assert_eq(first.events, { "closed" })
			helpers.assert_eq(world.views[1].deleted, 1)
			helpers.assert_eq(world.releases, 1)
			helpers.assert_eq(world.errors, { "The field report window did not close: delete refused.",
				"The field report window callback could not be released: release refused." })
			world.setup.delete_error, world.setup.release_error = false, false
			local second = owner()
			Host.open(second)
			stale.close()
			helpers.assert_eq(Host.is_open(), true, "a stale handle closes nothing")
			helpers.assert_eq(world.views[2].deleted, 0)
			helpers.assert_eq(stale.push({ n = 1 }), false)
			helpers.assert_eq(#world.views[1].scripts, 0, "a stale window evaluates nothing")
			world.opts[1].on_close()
			helpers.assert_eq(second.events, {}, "the first window's close box is inert")
			helpers.assert_eq(Host.is_open(), true)
		end)
	end)

	helpers.it("releases a window's channel once", function()
		with_host(function(Host, world, owner)
			local controller = owner()
			Host.open(controller)
			world.opts[1].on_close()
			helpers.assert_eq(world.releases, 1)
		end)
		with_host(function(Host, world, owner)
			local controller = owner()
			world.setup.after_create = function() controller.window.close(); error("late", 0) end
			helpers.assert_eq(Host.open(controller), false)
			helpers.assert_eq(world.releases, 1)
		end)
	end)

	helpers.it("ignores the first window's message after the same controller reopened", function()
		with_host(function(Host, world, owner)
			local controller = owner()
			Host.open(controller)
			Host.open(controller)
			world.callbacks[1]({ body = "ready" })
			helpers.assert_eq(controller.events, { "closed" })
		end)
	end)

	helpers.it("logs the opening of its window", function()
		with_host(function(Host, world, owner)
			Host.open(owner())
			helpers.assert_eq(world.lines, { "Opening the field report window…", "Field report window opened." })
		end)
	end)

	helpers.it("brings only the open window to the front, without stealing a successor's focus", function()
		with_host(function(Host, world, owner)
			helpers.assert_eq(Host.bring_to_front(), false)
			helpers.assert_nil(world.focus.current)
			Host.open(owner())
			world.setup.focus_answer = true
			helpers.assert_eq(Host.bring_to_front(), true)
			helpers.assert_eq(world.focus.view, world.views[1])
			helpers.assert_eq(world.focus.flag, false)
			helpers.assert_eq(world.focus.current(), true)
			world.setup.focus_answer = "maybe"
			helpers.assert_eq(Host.bring_to_front(), false)
			local current = world.focus.current
			Host.open(owner())
			helpers.assert_eq(current(), false)
		end)
	end)
end)
