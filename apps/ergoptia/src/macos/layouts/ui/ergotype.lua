--- layouts/ui/ergotype.lua

--- ==============================================================================
--- MODULE: Typing Trainer Window (macOS host)
--- DESCRIPTION:
--- Opens the shared typing trainer page (_shared/ui/ergotype, bridge
--- "ergotype_bridge") from its top-level menu row and its open_typing_trainer
--- action, and answers the page: the layout the app emulates (initData) and
--- the built-in corpora, through the Studio window's own messages and answers.
---
--- FEATURES & RATIONALE:
--- 1. One window: a second open focuses it; a message or a push of a window
---    that is no longer the open one is ignored.
--- 2. The corpus answers are the Studio's (_shared/layouts/engine/manager_bridge.lua
---    handle_studio and handle_corpus_text), so the page reads one shape on
---    every host.
--- 3. initData follows the page's ready and every finished navigation, as the
---    layout manager does: a ready posted before the channel listened is not
---    lost. The page takes the first initData and ignores the others.
--- 4. No OS call here: the channel comes from core/ui/adapters/webview_channel.lua,
---    the window from ui_builder.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.logger")
local Paths = require("core.fs.engine.paths")
local DeferredWork = require("core.timing.engine.deferred_work")
local ManagerBridge = require("layouts.engine.manager_bridge")

local LOG = "ergotype"
-- The page's id in apps.manifest.json, which names its folder under _shared/ui;
-- the page posts to the bridge named after it.
local APP_ID = require("core.ui.engine.window_titles").APP.ERGOTYPE
local BRIDGE = APP_ID .. "_bridge"

-- The open window and its message channel; nil while closed.
local _webview, _channel = nil, nil





-- ================================
-- ================================
-- ======= 1/ Page plumbing =======
-- ================================
-- ================================

--- Calls window.<function_name>(payload) in the exact open window.
--- @param view userdata The window the push is meant for.
--- @param function_name string
--- @param payload table
--- @return boolean pushed
local function push(view, function_name, payload)
	if view == nil or view ~= _webview then return false end
	local ok, encoded = pcall(Json.encode, payload)
	if not ok or type(encoded) ~= "string" then
		Logger.error(LOG, "The typing trainer %s payload could not be encoded.", function_name)
		return false
	end
	local submitted = pcall(function()
		view:evaluateJavaScript("if(window." .. function_name .. ")window." .. function_name .. "(" .. encoded .. ")")
	end)
	if not submitted then Logger.error(LOG, "The typing trainer %s push was refused.", function_name) end
	return submitted
end

--- Sends the page the layout the app emulates and the corpus loaders it offers.
--- @param view userdata
local function push_init(view)
	local status = require("layouts.engine.registry.emulation").status()
	local layout = (status.active == true and type(status.id) == "string") and status.id or ""
	push(view, "initData", { layout = layout, corpus_text = true })
end

--- The Studio collaborators the corpus answers use, bound to one window.
--- @param view userdata
--- @return table deps
local function studio_deps(view)
	return {
		registry = require("layouts.engine.registry.registry"),
		push = function(function_name, payload) return push(view, function_name, payload) end,
		-- WKWebView runs a corpus's generated tables before the push that follows.
		run_script = function(text)
			if view == nil or view ~= _webview then return false end
			local submitted = pcall(function() view:evaluateJavaScript(text) end)
			if not submitted then Logger.error(LOG, "The typing trainer corpus script was refused.") end
			return submitted
		end,
		-- Deferred, so the page's message returns before the read.
		read_corpus_text = function(payload, on_done)
			DeferredWork.after(0, function()
				require("layouts.engine.registry.registry").studio_corpus_text(payload, on_done)
			end, "ergotype.read_corpus_text")
		end,
		log = function(level, message, ...) Logger[level](LOG, message, ...) end,
	}
end

--- Answers one page message of the exact open window.
--- @param view userdata
--- @param body any The message body: "ready" or { action, ... }.
--- @return boolean handled
local function on_message(view, body)
	if view == nil or view ~= _webview then return false end
	local action = body
	if type(body) == "table" then action = body.action end
	if action == "ready" then
		push_init(view)
		return true
	end
	if type(body) == "table" and action == "studio_corpus" then
		return ManagerBridge.handle_studio(studio_deps(view), "studio_corpus", body)
	end
	if type(body) == "table" and action == "studio_corpus_text" then
		return ManagerBridge.handle_corpus_text(studio_deps(view), body)
	end
	Logger.warn(LOG, "Refused a typing trainer message with the unknown action '%s'.", tostring(action))
	return false
end





-- =============================
-- =============================
-- ======= 2/ Public API =======
-- =============================
-- =============================

--- Closes the open window, for ui/window_toggle and a failed open.
--- @return boolean closed
function M.close()
	local view, channel = _webview, _channel
	_webview, _channel = nil, nil
	if view then pcall(function() view:delete() end) end
	if channel then pcall(function() channel:setCallback(nil) end) end
	if view then Logger.info(LOG, "Typing trainer window closed.") end
	return true
end

--- Opens the window, or focuses the open one (the top-level menu row and the
--- open_typing_trainer action).
--- @return boolean opened
function M.open()
	local ui_builder = require("core.ui.ui.builder")
	if _webview ~= nil then
		local view = _webview
		return ui_builder.force_focus(view, false, { is_current = function() return rawequal(_webview, view) end }) ~= false
	end
	Logger.start(LOG, "Opening the typing trainer…")
	local assets = Paths.shared("ui/" .. APP_ID)
	if type(assets) ~= "string" or assets == "" then
		Logger.error(LOG, "The typing trainer cannot open: its page folder is not resolvable.")
		return false
	end
	local geo = ui_builder.get_app_geometry("ergotype")
	if not geo then
		Logger.error(LOG, "The typing trainer cannot open: its window geometry is not declared.")
		return false
	end
	local Channel = require("core.ui.adapters.webview_channel")
	local channel, refusal = Channel.new(BRIDGE)
	if not channel then
		Logger.error(LOG, "The typing trainer message channel could not be created: %s.", tostring(refusal))
		return false
	end
	local candidate = nil
	channel:setCallback(function(message)
		if candidate == nil or candidate ~= _webview or message == nil then return end
		on_message(candidate, message.body)
	end)
	_channel = channel
	local view = ui_builder.show_webview({
		delete_on_close = true,
		frame = ui_builder.get_app_frame(geo),
		app_id = APP_ID,
		style_masks = Channel.resizable_style(),
		usercontent = channel,
		assets_dir = assets .. "/",
		on_close = function()
			if candidate ~= nil and _webview == candidate then
				_webview, _channel = nil, nil
				Logger.info(LOG, "Typing trainer window closed.")
			end
		end,
		on_navigation = function(action)
			if action == "didFinishNavigation" and candidate ~= nil and candidate == _webview then
				DeferredWork.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), function()
					if candidate ~= nil and candidate == _webview then push_init(candidate) end
				end, "ergotype.navigation")
			end
			return true
		end,
		on_webview_created = function(owned)
			if _webview ~= nil then return false end
			candidate = owned
			_webview = owned
			return true
		end,
		is_current = function() return candidate ~= nil and _webview == candidate end,
	})
	if view == nil or view ~= candidate then
		Logger.error(LOG, "The typing trainer window could not be created.")
		M.close()
		return false
	end
	Logger.success(LOG, "The typing trainer opened.")
	return true
end

--- The open window, for ui/window_toggle (nil when closed).
--- @return userdata|nil view
function M.window() return _webview end

--- Builds the top-level menu command: opens the window after the menu closes.
--- @return function
function M.menu_command()
	return function()
		DeferredWork.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), M.open, "ergotype.open")
	end
end

return M
