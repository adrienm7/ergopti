--- tests/unit/shortcuts/ui/test_user_workflows_refused_message.lua

--- ==============================================================================
--- MODULE: User Workflows Refused Message (macOS)
--- DESCRIPTION:
--- A message of the workflow editor's page that is not a JSON object is refused
--- once, by the reader of the channel: the editor host never receives it, so the
--- log names the one refusal and no message without an action.
--- ==============================================================================

local helpers = require("tests.helpers")

local WINDOW = "shortcuts.ui.menu.user_workflows"
local HOST = "shortcuts.engine.workflows.editor_host"

--- A logger stub that keeps the warnings.
--- @return table logger
--- @return table warnings
local function recording_logger()
	local logger, warnings = helpers.make_logger_stub(), {}
	logger.warn = function(_, message, ...) warnings[#warnings + 1] = string.format(message, ...) end
	return logger, warnings
end

--- Counts the warnings that contain a text.
--- @param warnings table Recorded lines.
--- @param text string Plain text to look for.
--- @return number count
local function count(warnings, text)
	local found = 0
	for _, line in ipairs(warnings) do
		if line:find(text, 1, true) then found = found + 1 end
	end
	return found
end

--- The modules the window loads, over a channel that hands its callback to the page.
--- @param page table Receives the channel callback.
--- @param logger table Recording logger.
--- @return table doubles Module name to double, false to load the real one again.
local function window_doubles(page, logger)
	local owner = { abort_all = function() end }
	local view = { delete = function() end, evaluateJavaScript = function() end }
	return {
		[WINDOW] = false,
		[HOST] = false,
		["core.ui.ui.builder"] = {
			show_webview = function(opts) return opts.on_webview_created(view) == true and view or nil end,
			get_app_frame = function() return {} end,
			get_app_geometry = function() return {} end,
		},
		["core.ui.adapters.webview_channel"] = {
			resizable_style = function() return 11 end,
			new = function()
				local channel = {}
				function channel.setCallback(self, callback) page.callback = callback; return self end
				return channel
			end,
		},
		["shortcuts.engine.workflows"] = { abort_all = owner.abort_all, owner = function() return owner end },
		["gestures.engine.actions"] = { menu_item_rows = function() return {} end,
			get_action_parameter_spec = function() end, get_sg_names = function() return {} end },
		["core.ui.adapters.file_panel"] = {},
		["core.fs.adapters.file_system"] = {},
		["core.i18n.engine.i18n"] = { get = function(key) return key end },
		["core.logger.engine.shim"] = logger,
		["core.logger.engine.logger"] = logger,
	}
end

--- Opens the window over doubles and hands the page's poster to the case.
--- @param run function Called with (post, warnings).
local function with_window(run)
	local logger, warnings = recording_logger()
	local page = {}
	local saved = {}
	for name, double in pairs(window_doubles(page, logger)) do
		saved[#saved + 1] = { name = name, module = package.loaded[name] }
		package.loaded[name] = double or nil
	end
	local ok, failure = xpcall(function()
		helpers.assert_eq(require(WINDOW).open(), true)
		run(function(body) page.callback({ body = body }) end, warnings)
	end, debug.traceback)
	for _, entry in ipairs(saved) do package.loaded[entry.name] = entry.module end
	if not ok then error(failure, 0) end
end





-- ==================================================
-- ==================================================
-- ======= 1/ A Message That Is Not An Object =======
-- ==================================================
-- ==================================================

helpers.describe("workflow editor window, a refused message (macOS)", function()
	for _, body in ipairs({ "ready", "[]", "null" }) do
		helpers.it("refuses " .. body .. " once, before the editor host", function()
			with_window(function(post, warnings)
				post(body)
				helpers.assert_eq(count(warnings, "not a JSON object"), 1)
				helpers.assert_eq(count(warnings, "without an action"), 0)
			end)
		end)
	end
end)
