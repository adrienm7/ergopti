--- tests/support/core/ui/declared_title_fixture.lua

--- ==============================================================================
--- MODULE: Webview Factory over Replaceable Title Modules
--- DESCRIPTION:
--- Runs the real webview factory (core/ui/ui/builder.lua) with every module its
--- declared titles come from replaced by a recorded one, and lists the changes
--- that must end a title. Every replaced module and `hs` are restored afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local BUILDER, TITLES = "core.ui.ui.builder", "core.ui._generated.window_titles"
local PAGES, I18N = "core.ui.engine.webview.presentation", "core.i18n.engine.i18n"
local LOCALE, CORE = "core.i18n.engine.locale", "core.i18n.engine.core"
local OWNERS = { BUILDER, TITLES, PAGES, I18N, LOCALE, CORE, "core.ui.ui.webview_close_owner",
	"core.logger.engine.logger", "core.fs.engine.paths", "core.timing.engine.deferred_work",
	"core.ui.adapters.first_paint", "core.events.timer_scheduler", "core.fs.adapters.json_codec",
	"core.ui.adapters.own_window", "core.ui.ui.reading_views" }
--- Each way to prepare a receipt: its API, the policy function behind it and
--- whether its page also has a label.
M.KINDS = {
	{ api = "prepare_app_presentation", policy = "prepare", label = "Label" },
	{ api = "prepare_app_window_title", policy = "prepare_window_title" },
	{ api = "prepare_app_contextual_title", policy = "prepare_contextual_title", suffix = "Suffix" },
}


--- Loads the real builder over replaceable title modules and a recorded webview.
--- @param given table { without? = "module.function" absent when the builder loads }
--- @param callback function Receives the builder and the record.
function M.with_builder(given, callback)
	return helpers.with_fresh_modules(OWNERS, function()
		local record = { events = {}, logs = {}, live = true, prepared = {} }
		local function event(text)
			record.events[#record.events + 1] = text
			if record.on then record.on(text) end
		end
		local logger = helpers.make_logger_stub()
		logger.error = function(owner, format, ...)
			record.logs[#record.logs + 1] = owner .. ": " .. string.format(format, ...)
		end
		logger.info = function(_, format, ...) record.info = string.format(format, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared = function(path) return "/Shared/" .. path end }
		package.loaded["core.events.timer_scheduler"] = { now_ns = function() return 0 end }
		package.loaded["core.ui.adapters.first_paint"] = { hold = function() event("hold") end }
		package.loaded["core.ui.ui.reading_views"] = { track = function() event("track") end }
		for _, name in ipairs({ "core.timing.engine.deferred_work", "core.fs.adapters.json_codec",
			"core.ui.adapters.own_window" }) do package.loaded[name] = {} end
		package.loaded["core.ui.ui.webview_close_owner"] = { new = function()
			return { retry_cleanup = function() return true end }
		end }
		local modules = {
			[TITLES] = {
				key_for_app = function(app) event("key"); return "key." .. app end,
				compose = function(text) event("compose"); return "Brand — " .. text end,
				presentation_for_app = function() end,
			},
			[I18N] = { get = function(key) event("translate"); return "text of " .. key end },
			[LOCALE] = { get = function() end, current_locale = function() end },
			[CORE] = { get = function() end, current_locale = function() end },
			[PAGES] = {},
		}
		for _, kind in ipairs(M.KINDS) do
			modules[PAGES][kind.policy] = function(...)
				local arguments = table.pack(...)
				record.prepared[#record.prepared + 1] = { kind.policy, arguments }
				if record.prepare then return record.prepare(arguments) end
				return { title = "Title", label = kind.label, caption = "Caption",
					current = function()
						if record.current then return record.current() end
						return record.live
					end }
			end
		end
		for name, module in pairs(modules) do package.loaded[name] = module end
		if given.without then
			local name, field = given.without:match("^(.*):(.*)$")
			modules[name][field] = nil
		end
		local previous = _G.hs
		_G.hs = {
			webview = { windowMasks = {}, new = function()
				event("new")
				local methods = {}
				for _, method in ipairs({ "windowTitle", "windowStyle", "shadow", "level", "allowTextEntry", "allowGestures",
					"navigationCallback", "html", "show" }) do
					methods[method] = function(_, value)
						event(method .. (method == "windowTitle" and " " .. value or ""))
					end
				end
				function methods.allowNewWindows(self, state) if state == nil then return false end; return self end
				function methods.delete(self) event("delete"); setmetatable(self, nil) end
				return setmetatable({}, { __index = methods })
			end },
			drawing = { windowLevels = { normal = 0 } },
		}
		local ok, err = xpcall(function() callback(require(BUILDER), record) end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

--- Prepares one receipt of a kind.
function M.prepare(Builder, kind) return Builder[kind.api]("the_app", "the_context", kind.suffix) end

--- Every module or function the factory answers for, as a replacement and its undo.
--- @param Builder table The real factory.
--- @return table tampers Array of { name, apply, undo }.
function M.tampers(Builder)
	local list = {}
	local function add(name, apply, undo) list[#list + 1] = { name = name, apply = apply, undo = undo } end
	for _, name in ipairs({ TITLES, PAGES, I18N, LOCALE, CORE }) do
		local module = package.loaded[name]
		add("metatable of " .. name, function() setmetatable(module, {}) end, function() setmetatable(module, nil) end)
	end
	for _, name in ipairs({ BUILDER, TITLES, PAGES, I18N, LOCALE, CORE }) do
		local module = package.loaded[name]
		add("module " .. name, function() package.loaded[name] = {} end, function() package.loaded[name] = module end)
	end
	local fields = {
		[TITLES] = { "presentation_for_app", "compose" }, [PAGES] = { "prepare", "prepare_window_title", "prepare_contextual_title" },
		[I18N] = { "get" }, [LOCALE] = { "get", "current_locale" }, [CORE] = { "get", "current_locale" },
		[BUILDER] = { "prepare_app_presentation", "prepare_app_window_title", "prepare_app_contextual_title",
			"presentation_fields", "presentation_current", "show_webview" },
	}
	for name, names in pairs(fields) do
		local module = name == BUILDER and Builder or package.loaded[name]
		for _, field in ipairs(names) do
			local original = module[field]
			add(name .. "." .. field, function() module[field] = function() end end, function() module[field] = original end)
		end
	end
	assert(#list == 5 + 6 + 16, "one case per dependency")
	return list
end

return M
