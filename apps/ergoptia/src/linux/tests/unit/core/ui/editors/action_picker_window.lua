--- tests/unit/core/ui/editors/action_picker_window.lua

--- ==============================================================================
--- MODULE: Action Picker Window Fixture (Linux)
--- DESCRIPTION:
--- The action picker's bridge between a window manager's double, which records
--- what is shown, hidden and evaluated and closes as the user or the page asks,
--- and a program discovery whose owners count their retirements. A case drives
--- the page's messages and reads the picks, the pushes and the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

local BRIDGE = "shortcuts.ui.action_picker.bridge"
local MANAGER = "core.ui.ui.webview_manager"

--- The window manager's double. A case replaces any of its functions.
local function manager_double(fixture)
	local manager = {}
	function manager.show(app, locale, receipt)
		fixture.shows[#fixture.shows + 1] = { app = app, locale = locale, receipt = receipt }
		fixture.visible = true
		fixture.epoch = #fixture.shows
		return true
	end
	function manager.hide(app)
		fixture.hides[#fixture.hides + 1] = app
		fixture.visible = false
		return true
	end
	function manager.is_visible(app) return app == "action_picker" and fixture.visible end
	function manager.current_epoch(app) return app == "action_picker" and fixture.visible and fixture.epoch or nil end
	function manager.eval_js(app, script)
		fixture.scripts[#fixture.scripts + 1] = { app = app, script = script }
		return true
	end
	-- A declared title: its receipt is the table prepare gave, and fields and
	-- current answer for that receipt alone.
	function manager.prepare_app_contextual_title(id, suffix, opts)
		fixture.prepared = { id = id, suffix = suffix, opts = opts }
		return fixture.prepared
	end
	function manager.contextual_title_fields(receipt)
		return receipt == fixture.prepared and "Title " .. receipt.id .. " " .. receipt.suffix or nil
	end
	function manager.contextual_title_current(receipt)
		return receipt == fixture.prepared and fixture.title_withdrawn ~= true
	end
	return manager
end

--- A program discovery factory: every owner it made, and how often each retired.
local function providers_double(fixture)
	return { create = function()
		local owner = { retired = 0 }
		function owner.discover() return { choices = { { key = "choice-" .. #fixture.owners, label = "Program" } } } end
		function owner.resolve(key) return key == "choice-" .. owner.index and "resolved " .. key or nil end
		function owner.invalidate()
			owner.retired = owner.retired + 1
			return true
		end
		fixture.owners[#fixture.owners + 1] = owner
		owner.index = #fixture.owners
		return owner
	end }
end

--- Adds what a case does: open, post, and read the log.
local function add_gestures(fixture, bridge)
	--- Opens a picker whose picks are recorded under a name.
	function fixture.open(name, opts, on_cancel)
		return bridge.open(opts or { title = name, items = {} }, function(id, state, parameter)
			fixture.picks[#fixture.picks + 1] = { name = name, id = id, state = state, parameter = parameter }
			return fixture.answer
		end, on_cancel)
	end
	--- Posts a page message; the state is the daemon's.
	function fixture.post(message, context) return bridge.on_message(message, fixture.state, context) end
	--- The payload of the last init(…) push.
	function fixture.pushed()
		local last = fixture.scripts[#fixture.scripts]
		local encoded = last and last.script:match("^init%((.*)%)$")
		return encoded and Json.decode(encoded) or nil
	end
	--- How many lines of the log hold a text.
	function fixture.logged(text)
		local count = 0
		for _, line in ipairs(fixture.lines) do if line:find(text, 1, true) then count = count + 1 end end
		return count
	end
end

--- Runs one case over a fresh bridge, then puts every module back.
--- @param run function (bridge, fixture)
--- @param modules table|nil Module name -> double; false for one that cannot load.
function M.with_picker(run, modules)
	local fixture = { shows = {}, hides = {}, scripts = {}, owners = {}, picks = {}, lines = {}, visible = false,
		answer = true, state = { daemon = true } }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "start", "success", "info", "warn", "error" }) do
		logger[level] = function(source, format, ...)
			fixture.lines[#fixture.lines + 1] = level .. " " .. source .. " " .. string.format(format, ...)
		end
	end
	fixture.manager = manager_double(fixture)
	local doubles = {
		["core.logger.engine.shim"] = logger, [MANAGER] = fixture.manager,
		["core.process.adapters.program_providers"] = providers_double(fixture),
		["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end },
	}
	for name, double in pairs(modules or {}) do doubles[name] = double end
	local names = { BRIDGE, "apps.engine.program_provider_picker" }
	for name in pairs(doubles) do names[#names + 1] = name end
	local loaded, preloaded = {}, {}
	for _, name in ipairs(names) do
		loaded[name], preloaded[name] = package.loaded[name], package.preload[name]
		package.loaded[name] = doubles[name] or nil
		if doubles[name] == false then package.preload[name] = function() error("no such module") end end
	end
	local ok, failure = xpcall(function()
		local bridge = require(BRIDGE)
		add_gestures(fixture, bridge)
		run(bridge, fixture)
	end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name], package.preload[name] = loaded[name], preloaded[name] end
	if not ok then error(failure, 0) end
end

return M
