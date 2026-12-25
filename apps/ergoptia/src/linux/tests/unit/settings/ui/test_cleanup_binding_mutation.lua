--- tests/unit/settings/ui/test_cleanup_binding_mutation.lua

--- ==============================================================================
--- MODULE: Cleanup Page Binding Behaviour
--- DESCRIPTION:
--- Pins the ownership of the configuration-cleanup page: which session answers
--- which native page epoch, when it is retired, and what reaches the page.
--- ==============================================================================

local helpers = require("tests.helpers")





-- ===========================
-- ===========================
-- ======= 1/ Fixtures =======
-- ===========================
-- ===========================

local STUBBED = { "core.logger.engine.shim", "core.ui.ui.webview_manager",
	"settings.engine.migration.cleanup_session", "core.text.engine.json", "settings.ui.cleanup" }

--- Runs `body` over a recording manager, session factory, logger and encoder.
--- @param body function Receives (bridge, context).
local function with_bridge(body)
	local context = { sessions = {}, scripts = {}, shows = {}, logs = {}, next_epoch = 0,
		encoded = '{"s":1}', asked = {} }
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "error", "warn", "debug" }) do
		logger[level] = function(_, message, ...)
			context.logs[#context.logs + 1] = level .. ": " .. string.format(message, ...)
		end
	end
	local manager = {
		current_epoch = function(app)
			context.asked[app] = true
			return context.epoch
		end,
		show = function(app)
			context.shows[#context.shows + 1] = app
			if context.on_show then return context.on_show() end
			if not context.epoch then
				context.next_epoch = context.next_epoch + 1
				context.epoch = context.next_epoch
			end
			return true
		end,
		eval_js = function(app, script) context.scripts[#context.scripts + 1] = { app, script }; return true end,
	}
	local stubs = {
		["core.logger.engine.shim"] = logger,
		["core.ui.ui.webview_manager"] = manager,
		["core.text.engine.json"] = { encode = function(value)
			context.encoded_value = value
			return context.encoded
		end },
		["settings.engine.migration.cleanup_session"] = { new = function(options)
			local session = { calls = {}, closed = 0, options = options }
			function session:handle(payload)
				self.calls[#self.calls + 1] = payload
				if context.on_handle then return context.on_handle(payload) end
				return context.result
			end
			function session:close() self.closed = self.closed + 1 end
			context.sessions[#context.sessions + 1] = session
			return session
		end },
	}
	local saved = {}
	for _, name in ipairs(STUBBED) do
		saved[name] = { package.loaded[name] }
		package.loaded[name] = stubs[name]
	end
	local ok, err = pcall(function() body(require("settings.ui.cleanup"), context) end)
	for _, name in ipairs(STUBBED) do package.loaded[name] = saved[name][1] end
	if not ok then error(err, 0) end
end

local function page(context)
	local epoch = context.epoch
	local result = { epoch = epoch, closes = 0 }
	result.close_owned_window = function()
		result.closes = result.closes + 1
		return true
	end
	return result
end

local function has_log(context, line)
	for _, logged in ipairs(context.logs) do
		if logged == line then return true end
	end
	return false
end

local SCRIPT_HEAD = "if(window.receiveConfigCleanup)window.receiveConfigCleanup("





-- ==========================
-- ==========================
-- ======= 2/ Opening =======
-- ==========================
-- ==========================

--- Showing the page and reusing its session.
local function opening_cases()
	helpers.it("shows its page once and hands the options to the session", function()
		with_bridge(function(bridge, context)
			local options = { path = "/c" }
			helpers.assert_eq(bridge.open(options), true)
			helpers.assert_eq(context.shows, { "config_cleanup" })
			helpers.assert_eq(context.asked, { config_cleanup = true })
			helpers.assert_true(context.sessions[1].options == options)
			helpers.assert_eq(context.sessions[1].closed, 0)
			helpers.assert_eq(context.logs, { "start: Opening configuration cleanup…",
				"success: Configuration cleanup window opened." })
		end)
	end)

	helpers.it("focuses its current page and reports the manager's strict answer", function()
		with_bridge(function(bridge, context)
			bridge.open({})
			helpers.assert_eq(bridge.open({}), true)
			context.on_show = function() return "shown" end
			helpers.assert_eq(bridge.open({}), false)
			context.on_show = function() return false end
			helpers.assert_eq(bridge.open({}), false)
			helpers.assert_eq(#context.sessions, 1)
			helpers.assert_eq(#context.shows, 4)
			helpers.assert_eq(context.sessions[1].closed, 0)
		end)
	end)

	helpers.it("retires a session whose page is gone before opening another", function()
		with_bridge(function(bridge, context)
			bridge.open({})
			context.epoch = nil
			helpers.assert_eq(bridge.open({}), true)
			helpers.assert_eq(#context.sessions, 2)
			helpers.assert_eq(context.sessions[1].closed, 1)
			helpers.assert_eq(context.sessions[2].closed, 0)
		end)
	end)

	helpers.it("refuses a reentrant open while the window is being built", function()
		with_bridge(function(bridge, context)
			local nested
			context.on_show = function()
				context.on_show = nil
				nested = bridge.open({})
				context.epoch = 7
				return true
			end
			helpers.assert_eq(bridge.open({}), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(#context.sessions, 1)
			helpers.assert_eq(#context.shows, 1)
		end)
	end)
end

--- A window that cannot be owned.
local function refused_window_cases()
	helpers.it("closes the session when the window cannot be shown", function()
		local refusals = {
			{ function() return false end, "false" },
			{ function() return "yes" end, "yes" },
			{ function() error("no display", 0) end, "no display" },
		}
		for _, refusal in ipairs(refusals) do
			with_bridge(function(bridge, context)
				context.on_show = refusal[1]
				helpers.assert_eq(bridge.open({}), false)
				helpers.assert_eq(context.sessions[1].closed, 1)
				helpers.assert_true(has_log(context,
					"error: Configuration cleanup window could not open: " .. refusal[2] .. "."))
				context.on_show = nil
				helpers.assert_eq(bridge.open({}), true)
				helpers.assert_eq(#context.sessions, 2)
			end)
		end
	end)

	helpers.it("closes a session once when its page closed and the show then failed", function()
		with_bridge(function(bridge, context)
			helpers.assert_eq(bridge.bridge_name, "config_cleanup_bridge")
			context.on_show = function()
				context.epoch = 3
				bridge.on_message({ action = "close", session = "" }, {}, page(context))
				return false
			end
			helpers.assert_eq(bridge.open({}), false)
			helpers.assert_eq(context.sessions[1].closed, 1)
		end)
	end)

	helpers.it("closes the session when the window has no native page", function()
		with_bridge(function(bridge, context)
			context.on_show = function() return true end
			helpers.assert_eq(bridge.open({}), false)
			helpers.assert_eq(context.sessions[1].closed, 1)
			helpers.assert_true(has_log(context, "error: Configuration cleanup has no native page ownership."))
		end)
	end)

	helpers.it("answers false when the page closed itself while being shown", function()
		with_bridge(function(bridge, context)
			context.on_show = function()
				context.epoch = 3
				bridge.on_message({ action = "close", session = "" }, {}, page(context))
				return true
			end
			helpers.assert_eq(bridge.open({}), false)
			helpers.assert_eq(context.sessions[1].closed, 1)
			helpers.assert_eq(context.logs, { "start: Opening configuration cleanup…" })
		end)
	end)
end

helpers.describe("cleanup binding: opening (cleanup-binding-mutation)", function()
	opening_cases()
	refused_window_cases()
end)





-- ===========================
-- ===========================
-- ======= 3/ Messages =======
-- ===========================
-- ===========================

--- Which page a message belongs to.
local function delivery_cases()
	helpers.it("ignores messages with no session, epoch or current page", function()
		with_bridge(function(bridge, context)
			helpers.assert_eq(bridge.on_message("ready", {}, { epoch = 1 }), nil)
			context.on_show = function()
				-- The native view is not there yet: neither side has an epoch.
				bridge.on_message("ready", {}, {})
				bridge.on_message("ready", {}, nil)
				bridge.on_message("ready", {}, "context")
				context.epoch = 4
				return true
			end
			bridge.open({})
			bridge.on_message("ready", {}, {})
			bridge.on_message("ready", {}, { epoch = 5 })
			helpers.assert_eq(context.sessions[1].calls, {})
			bridge.on_message("ready", {}, { epoch = 4 })
			helpers.assert_eq(context.sessions[1].calls, { "ready" })
		end)
	end)

	helpers.it("adopts the epoch of a message delivered during show", function()
		with_bridge(function(bridge, context)
			context.on_show = function()
				context.epoch = 2
				context.result = { session = "t" }
				bridge.on_message("ready", {}, { epoch = 2 })
				return true
			end
			helpers.assert_eq(bridge.open({}), true)
			helpers.assert_eq(context.sessions[1].calls, { "ready" })
			helpers.assert_eq(#context.scripts, 1)
		end)
	end)

	helpers.it("ignores a newer page the session does not own", function()
		with_bridge(function(bridge, context)
			bridge.open({})
			context.epoch = 9
			helpers.assert_eq(bridge.on_message("ready", {}, { epoch = 9 }), nil)
			helpers.assert_eq(context.sessions[1].calls, {})
		end)
	end)
end

--- What reaches the page.
local function push_cases()
	helpers.it("pushes the encoded state and writes an empty key list as an array", function()
		with_bridge(function(bridge, context)
			bridge.open({})
			local result = { session = "t", keys = {} }
			context.result = result
			context.encoded = '{"a":{"keys" : {} },"keys":{}}'
			helpers.assert_eq(bridge.on_message("ready", {}, page(context)), nil)
			helpers.assert_true(context.encoded_value == result)
			helpers.assert_eq(context.scripts,
				{ { "config_cleanup", SCRIPT_HEAD .. '{"a":{"keys":[] },"keys":{}})' } })
		end)
	end)

	helpers.it("leaves the encoding alone when keys are listed or absent", function()
		with_bridge(function(bridge, context)
			bridge.open({})
			context.encoded = '{"x":{"keys":{}}}'
			context.result = { keys = { "one" } }
			bridge.on_message("ready", {}, page(context))
			context.result = { status = "done" }
			bridge.on_message("ready", {}, page(context))
			helpers.assert_eq(context.scripts[1][2], SCRIPT_HEAD .. '{"x":{"keys":{}}})')
			helpers.assert_eq(context.scripts[2][2], SCRIPT_HEAD .. '{"x":{"keys":{}}})')
		end)
	end)

	helpers.it("pushes nothing for a silent session", function()
		with_bridge(function(bridge, context)
			bridge.open({})
			bridge.on_message("scan", {}, page(context))
			context.result = "text"
			bridge.on_message("scan", {}, page(context))
			helpers.assert_eq(context.scripts, {})
		end)
	end)

	helpers.it("raises when the state cannot be encoded", function()
		with_bridge(function(bridge, context)
			bridge.open({})
			context.result = { session = "t" }
			context.encoded = false
			local ok, err = pcall(bridge.on_message, "ready", {}, page(context))
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):match("cleanup state could not be encoded$") ~= nil, tostring(err))
			helpers.assert_eq(context.scripts, {})
		end)
	end)

	helpers.it("pushes nothing when the page closed or changed during the work", function()
		with_bridge(function(bridge, context)
			bridge.open({})
			context.on_handle = function()
				context.epoch = 99
				return { session = "t" }
			end
			helpers.assert_eq(bridge.on_message("scan", {}, { epoch = 1 }), nil)
			context.epoch = 1
			context.on_handle = function()
				bridge.on_window_closed(1)
				return { session = "t" }
			end
			bridge.on_message("scan", {}, { epoch = 1 })
			helpers.assert_eq(context.scripts, {})
		end)
	end)
end

helpers.describe("cleanup binding: messages (cleanup-binding-mutation)", function()
	delivery_cases()
	push_cases()
end)





-- ==========================
-- ==========================
-- ======= 4/ Closing =======
-- ==========================
-- ==========================

helpers.describe("cleanup binding: closing (cleanup-binding-mutation)", function()
	helpers.it("accepts an empty session before any token and retires once", function()
		with_bridge(function(bridge, context)
			bridge.open({})
			local current = page(context)
			helpers.assert_eq(bridge.on_message({ action = "close", session = "" }, {}, current), nil)
			helpers.assert_eq(current.closes, 1)
			helpers.assert_eq(context.sessions[1].closed, 1)
			helpers.assert_eq(context.sessions[1].calls, {})
			bridge.on_message("ready", {}, current)
			bridge.on_window_closed(1)
			helpers.assert_eq(context.sessions[1].calls, {})
			helpers.assert_eq(context.sessions[1].closed, 1)
		end)
	end)

	helpers.it("hands anything but its own close request to the session", function()
		with_bridge(function(bridge, context)
			bridge.open({})
			local current = page(context)
			-- No token yet: a close without a session names nothing.
			bridge.on_message({ action = "close" }, {}, current)
			bridge.on_message({ action = "scan", session = "" }, {}, current)
			context.result = { session = "tok" }
			bridge.on_message("ready", {}, current)
			context.result = nil
			bridge.on_message({ action = "close", session = "other" }, {}, current)
			bridge.on_message({ action = "close" }, {}, current)
			helpers.assert_eq(current.closes, 0)
			helpers.assert_eq(#context.sessions[1].calls, 5)
			bridge.on_message({ action = "close", session = "tok" }, {}, current)
			helpers.assert_eq(current.closes, 1)
			helpers.assert_eq(context.sessions[1].closed, 1)
		end)
	end)

	helpers.it("keeps the session when the window refuses to close", function()
		local warning = "warn: Configuration cleanup window close was refused; its session is retained."
		with_bridge(function(bridge, context)
			bridge.open({})
			bridge.on_message({ action = "close", session = "" }, {}, { epoch = 1 })
			helpers.assert_true(has_log(context, warning))
			context.logs = {}
			bridge.on_message({ action = "close", session = "" }, {},
				{ epoch = 1, close_owned_window = function() return "closed" end })
			helpers.assert_true(has_log(context, warning))
			helpers.assert_eq(context.sessions[1].closed, 0)
			helpers.assert_eq(context.sessions[1].calls, {})
		end)
	end)

	helpers.it("retires only on the closed page's own epoch", function()
		with_bridge(function(bridge, context)
			bridge.on_window_closed(1)
			bridge.open({})
			bridge.on_window_closed(2)
			helpers.assert_eq(context.sessions[1].closed, 0)
			bridge.on_window_closed(1)
			helpers.assert_eq(context.sessions[1].closed, 1)
		end)
	end)
end)
