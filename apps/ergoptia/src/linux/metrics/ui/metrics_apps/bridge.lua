--- metrics/ui/metrics_apps/bridge.lua

--- ==============================================================================
--- BRIDGE HANDLER: Metrics Apps Dashboard (per-app statistics)
--- Handles JS->Lua messages from common/ui/metrics_apps/.
--- Bridge name: "metrics_apps_bridge"
---
--- NOTE: This file replaces the formerly-named metrics_typing_bridge.lua
--- so that the module name matches the common/ui/ app directory convention
--- used by webview_manager._load_handler().
--- ==============================================================================

local M = {}
M.bridge_name = "metrics_apps_bridge"

local Logger = require("core.logger.engine.shim")
local LOG = "bridge.metrics_apps"
local Flush = require("metrics.ui.flush_bridge")

-- One category edit asks at a time: its two dialogs share one receipt.
local _editing = false

--- Asks one question of the edit. It suspends the edit's prompt sequence, never
--- the daemon: the grabbed keyboard, the layout emulation and the hotstrings
--- keep running in the dialog's own field.
local function native_category_prompt(title, text, initial)
	return require("core.ui.ui.text_prompt").await(title, require("core.ui.ui.native_dialog").plain_markup(text), initial)
end
M._category_prompt = native_category_prompt

local function default_push(payload, state, context)
	return Flush.push("metrics_apps", M.bridge_name, payload, state, context)
end
M._push = default_push
local Requests = Flush.new("metrics_apps", function(...) return M._push(...) end)

--- Builds the shared metrics payload expected by the browser dashboard.
--- @param state table Daemon state.
--- @return table
local function _build_initial_payload(state, include_prefetch)
	local keystats = state.keystats
	if keystats then
		local status = Flush.status(keystats)
		if not status or not status.read_safe or status.stopping
			or type(keystats.get_dashboard_payload) ~= "function" then return nil end
		return keystats.get_dashboard_payload({ include_prefetch = include_prefetch ~= false })
	end
	return {
		metrics_manifest = {},
		app_icons        = {},
		_prefetch_data   = { historical = {}, today = {} },
		driver_meta      = { os = "linux", heatmap_id = "kc" },
	}
end

--- Exposes the payload builder to the typing dashboard bridge.
--- @param state table Daemon state.
--- @return table Shared metrics payload.
function M.build_payload(state)
	return _build_initial_payload(state, true)
end

--- Answers with a full dashboard payload plus the action's outcome: the page
--- applies each reply as dashboard data, and a bare { saved = … } or
--- { supported = false } emptied it until the next poll.
--- @param state table Daemon state.
--- @param request table The admitted flush request.
--- @param fields table The outcome added to the payload.
--- @return table|nil
local function reply_with(state, request, fields)
	if not request.valid() then return nil end
	local reply = _build_initial_payload(state, false)
	if not reply then return nil end
	for key, value in pairs(fields) do reply[key] = value end
	return reply
end

--- Tells the user why an edit was refused and answers the page with it.
--- @param state table Daemon state.
--- @param request table The admitted flush request.
--- @param key string Locale key of the notice.
--- @param text string|nil Rendered detail.
--- @return table|nil
local function refuse_edit(state, request, key, text)
	if request.valid() and type(state.notify_error) == "function" then pcall(state.notify_error, key, text) end
	return reply_with(state, request, { saved = false })
end

--- Stores the answers of an edit's dialogs, once the store is readable again.
--- @param edit table What the first request captured (see begin_edit).
--- @param chosen string The typed category.
--- @param score_text string The typed score.
--- @param state table Daemon state.
--- @param request table The admitted flush request.
--- @return table|nil
local function commit_edit(edit, chosen, score_text, state, request)
	-- The shared value schema owns the range and its localized refusal.
	local score, refusal = require("metrics.engine.apps.category_store")
		.parse_score_entry(score_text, require("core.i18n.engine.i18n").get)
	if score == nil then
		Logger.warn(LOG, "Typed score for '%s' refused.", edit.app)
		return refuse_edit(state, request, "dialog.value_check.title", refusal)
	end
	if not chosen:find("%S") then return refuse_edit(state, request, "healthcheck.status.failed") end
	local stats = edit.stats
	if stats.capture_app_category_edit ~= edit.capture or stats.set_app_category ~= edit.setter then return nil end
	if edit.setter(edit.app, chosen, score, edit.receipt) ~= true then
		return refuse_edit(state, request, "healthcheck.status.failed")
	end
	return reply_with(state, request, { saved = true })
end

--- Asks for the category, then the score, then stores them. Statistics may be
--- written while a dialog is open, so the answers are stored by a request of
--- their own, admitted once that write has settled.
--- @param edit table What the first request captured (see begin_edit).
--- @param state table Daemon state.
--- @param request table The first request, whose page must stay current and gets the answer.
local function ask_edit(edit, state, request)
	local i18n = require("core.i18n.engine.i18n")
	local chosen = M._category_prompt(i18n.get("metrics_apps.new_category_title"),
		string.format(i18n.get("metrics_apps.new_category_prompt"), edit.app), edit.category)
	if chosen == nil or not request.owned() then return end
	local score_text = M._category_prompt(i18n.get("metrics_apps.score_title"),
		string.format(i18n.get("metrics_apps.score_prompt"), edit.app), tostring(edit.score))
	if score_text == nil or not request.owned() then return end
	Requests.run(state, request.context, function(admitted)
		return commit_edit(edit, chosen, score_text, state, admitted)
	end, true, true)
end

--- Starts an edit: captures the category file as it is now and opens the first
--- dialog. The page gets its answer once the dialogs are answered.
--- @param payload table The page's message.
--- @param state table Daemon state.
--- @param request table The admitted flush request.
--- @return table|nil reply Only when the edit is refused at once.
local function begin_edit(payload, state, request)
	local app, category, stats = tostring(payload.app or ""), tostring(payload.cat or ""), state.keystats
	if not stats or type(stats.set_app_category) ~= "function" then
		Logger.error(LOG, "Category edit for '%s' arrived but the keystats cannot store it.", app)
		return reply_with(state, request, { saved = false })
	end
	if _editing then
		Logger.info(LOG, "Category edit ignored: another one is waiting for its answer.")
		return nil
	end
	local capture = stats.capture_app_category_edit
	if type(capture) ~= "function" or app == "" then return refuse_edit(state, request, "healthcheck.status.failed") end
	local receipt = capture()
	if not request.valid() then return nil end
	if type(receipt) ~= "table" then return refuse_edit(state, request, "healthcheck.status.failed") end
	local edit = { app = app, category = category, score = payload.score or 0, stats = stats,
		capture = capture, setter = stats.set_app_category, receipt = receipt }
	_editing = true
	require("core.ui.ui.text_prompt").run(function()
		local ok, err = pcall(ask_edit, edit, state, request)
		_editing = false
		if not ok then error(err, 0) end
	end)
	return nil
end

--- Handles an incoming JS message.
--- @param payload any  String or table from host_bridge.js, of an action on_message admits.
--- @param state  table Daemon state { engine, keystats, config, llm, layout }.
--- @param request table The admitted flush request.
--- @return any|nil  Response to send back to JS.
local function handle(payload, state, request)
	if type(payload) == "string" then
		if payload == "ready" then
			Logger.info(LOG, "Metrics apps UI ready.")
			return _build_initial_payload(state, true)
		end
		if payload == "refresh" then
			return _build_initial_payload(state, false)
		end
		return nil
	end

	local action = payload.action
	if action == "ready" or action == "refresh" then
		return _build_initial_payload(state, action == "ready")
	end

	-- Not sent by the shared page today. Kept because the bridge is also the
	-- daemon's programmatic entry point and export_json does what its name says
	-- — unlike `app_detail`, which was removed: it called `get_app_detail`, a
	-- function that has never existed on this driver, behind a
	-- `type(…) == "function"` guard that turned the missing function into a
	-- silent nil.
	if action == "export" then
		if state.keystats and type(state.keystats.export_json) == "function" then
			local ok, json = pcall(state.keystats.export_json)
			local exported = ok and type(json) == "string"
			return reply_with(state, request, { exported = exported, json = exported and json or nil })
		end
		return reply_with(state, request, { exported = false })
	end

	-- The category editor. This is the one control on the page that writes
	-- anything, and it was unhandled: the user picked a category, the modal
	-- closed, and the choice went nowhere. `category` is a real column on
	-- agg_app_day and the dashboard groups by it, so the effect was a control
	-- that looked like it worked and silently discarded its input.
	if action == "edit" then
		if (payload.app ~= nil and type(payload.app) ~= "string")
			or (payload.cat ~= nil and type(payload.cat) ~= "string")
			or (payload.score ~= nil and not require("metrics.engine.apps.category_store").score_valid(payload.score)) then
			Logger.warn(LOG, "Application category edit refused invalid input.")
			return reply_with(state, request, { saved = false })
		end
		return begin_edit(payload, state, request)
	end

	-- The payload says the goal in use: the new one, or the former when it was refused.
	if action == "goal" then
		local saved = require("metrics.engine.minutes").set(require("settings.engine.keys").LEAF.GOAL_MINUTES, payload.minutes)
		if saved then return reply_with(state, request, { saved = true }) end
		return refuse_edit(state, request, "healthcheck.status.failed")
	end

	-- macOS answers this with a native chooser listing the known applications.
	-- Linux has no equivalent modal, and saying so is the honest answer: the
	-- page can fall back to its own list. Returning nil would be indistinguishable
	-- from a handler that crashed.
	Logger.info(LOG, "Application picker requested; this driver has no native chooser.")
	return reply_with(state, request, { supported = false })
end

--- Routes requests through the flush and native page owner before any action.
--- @param payload any
--- @param state table
--- @param context table|nil
--- @return table|nil
function M.on_message(payload, state, context)
	if type(payload) == "table" then
		payload = { action = payload.action, app = payload.app, cat = payload.cat, score = payload.score,
			minutes = payload.minutes }
	end
	local action = type(payload) == "table" and payload.action or payload
	if action ~= "ready" and action ~= "refresh" and action ~= "export"
		and action ~= "edit" and action ~= "pick" and action ~= "goal" then return nil end
	local read = action == "ready" or action == "refresh" or action == "pick" or action == "export"
	return Requests.run(state, context, function(request) return handle(payload, state, request) end, not read)
end

--- Revokes deferred actions from the exact page being retired.
--- @param epoch number
function M.on_window_closed(epoch) Requests.close(epoch) end

--- Restores test channels and revokes outstanding requests.
function M._reset()
	Requests.reset()
	M._push = default_push
	M._category_prompt = native_category_prompt
	_editing = false
end

return M
