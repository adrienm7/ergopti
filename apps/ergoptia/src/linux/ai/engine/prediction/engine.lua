--- ai/engine/prediction/engine.lua

--- ==============================================================================
--- MODULE: LLM Prediction Engine (Linux)
--- DESCRIPTION:
--- Debounces ordinary typing, handles explicit and word-end triggers, applies
--- privacy gates, and presents parsed Ollama completions for an explicit user
--- commit. Model output never reaches the focused application before acceptance,
--- except for the tone actions, which the user fires on a selection precisely
--- to have it replaced (ai/engine/prediction/tone.lua). The screen actions (ai/engine/prediction/vision.lua) offer
--- answers to what is on the screen through the same tooltip and acceptance.
--- The translation action (ai/engine/prediction/translate.lua) offers the selection translated;
--- accepting it replaces the selection the way a tone step does.
--- Live mode (llm_live_prompt_toggle) redirects the automatic typing trigger to
--- a chosen prompt, so a rewrite prompt shows the sentence translated or
--- rewritten as it is typed; Tab accepts it. It owns no second pipeline.
--- The AI agent (ai/engine/agent/agent.lua) offers actions as candidates of the same
--- tooltip: System 2 reads the selection, a typed command or, in the automatic
--- mode, the sentence System 1 flagged after a typing pause. Accepting one runs
--- its connector (ai/engine/agent/connectors.lua); nothing is typed.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local ConfigOutdated = require("settings.engine.migration.outdated")
local HttpBridge = require("ai.engine.bridge")
local PromptBuilder = require("ai.engine.prediction.prompt_builder_core")
local ProfileSelector = require("ai.engine.settings.profile_selector")
local Parser = require("ai.engine.api.parser_core")
local Rewrite = require("ai.engine.prediction.rewrite")
local PromptAction = require("ai.engine.prediction.prompt_action")
local Tone = require("ai.engine.prediction.tone")
local Vision = require("ai.engine.prediction.vision")
local Translate = require("ai.engine.prediction.translate")
local Agent = require("ai.engine.agent.agent")
local AgentPlan = require("ai.engine.request_plan.agent")
local Settings = require("ai.engine.settings.settings")
local TriggerSettings = require("ai.engine.settings.trigger_settings")
local DisplaySettings = require("ai.engine.settings.display_settings")
local ProfileSettings = require("ai.engine.settings.profile_settings")
local VisionRequest = require("ai.engine.prediction.vision_request")
local LocalModelOffer = require("ai.engine.ollama.local_model_offer")
local LocalModelPolicy = require("ai.engine.ollama.local_model_policy")
local Translation = require("ai.engine.prediction.translation")
local AgentSettings = require("ai.engine.settings.agent_settings")
local AgentConnectors = require("ai.engine.agent.connectors")
local AgentLearning = require("ai.engine.agent.learning")
local NavigationSettings = require("ai.engine.settings.navigation_settings")
local TimerScheduler = require("core.events.timer_scheduler")
local Inference = require("ai.engine.local_servers.inference")
local Monotonic = require("core.logger.engine.monotonic")
local DisplayBudget = require("ai.engine.prediction.display_budget")
local i18n = require("core.i18n.engine.i18n")
local Base64 = require("core.lifecycle.engine.compat.base64")
local Json = require("core.text.engine.json")
local EvdevCodes = require("platform.input.evdev_codes")

local LOG = "ai.engine.prediction.engine"

local _enabled = true
local _predicting = false
local _engine = nil
-- The AI typing context (ai/engine/api/context.lua): the text every prediction
-- completes. Nil on a driver without one, which then offers no typing completion.
local _context = nil
local _overlay = nil
local _apply_prediction = nil
local _on_output = nil
-- The observers: offer(context, count), dismiss(context, shown), generation(context, info)
-- for the metrics; live(live) and agent_mode(mode) for the tray. One table: the
-- main chunk is at the interpreter's limit of 200 locals.
local _observers = {}
local _offer_notified = false
local _suggestions = {}
local _suggestion_context = nil
local _pending_trigger = nil
local _scheduler = TimerScheduler
local _triggers = { "//", ";;", "--" }
local _max_tokens = nil
local _scope_owner = nil
local _enable_admission = nil
local _enable_generation = 0
local _runtime_app_epoch = 0
local _runtime_responses = setmetatable({}, { __mode = "k" })
local _runtime_response_ports = nil
local _runtime_closed = false
local _runtime_owner, _runtime_request = nil, nil
local retire_runtime_request, stop_runtime_app
local _request_epoch = 0
local Collision = { navigation = NavigationSettings.capture_collision_configuration,
	api_selections = setmetatable({}, { __mode = "k" }), inventory = {} }

-- Injected by init(): whether the daemon is paused, and how a manual request
-- tells the user it was refused (a desktop notification in the daemon).
local function NEVER_PAUSED() return false end
local _is_paused = NEVER_PAUSED
local _notify = nil
local _privacy_guard = nil
local _privacy_context = nil

-- Injected by init() for the tone actions: how the selection is read, how it is
-- replaced (typed over, then selected back), and which window has the focus.
local _read_selection = nil
local _replace_selection = nil
local _cancel_selection = nil
local _focus_id = nil
local _buffer_focus = nil
local current_focus

-- The tone actions' state. The generation drops a stale answer: a newer tone
-- step, typing, a cancel or a pause make the one in flight obsolete. The memory
-- ties the rewrite left selected to its original text (ai/engine/prediction/tone.lua).
local _tone_generation = 0
local _tone_memory = nil

-- Injected by init() for the screen actions: how the screen is captured
-- (platform/system/screen_capture.lua in the daemon).
local _capture_screen = nil

-- The screen actions' state. The generation drops a stale capture or reading:
-- a newer screen action, typing, Escape or a pause make it obsolete. The flow
-- holds the capture and the vision request in flight, until the answers are
-- requested; from then on they are an ordinary offer (_request_epoch).
local _vision_generation = 0
local _vision_flow = nil
-- Whether the session was already told that screenshots go out unscaled
local _vision_unscaled_logged = false

-- Live mode (llm_live_prompt_toggle and the AI menu's live submenu): nil when
-- off, else { profile_id, num_predictions } the automatic typing trigger runs
-- with instead of the menu's. Never persisted: off at every start.
local _live = nil
-- The decoded live.json, loaded on the first activation
local _live_config = nil

-- Injected by init() for the AI agent: the focused window's application and
-- title (the request's context), a native text dialog (llm_agent_command), the
-- clock and the system time zone.
local _focused_window = nil
local _ask_text = nil
-- The llm_agent_command dialog waiting for its answer, one at a time.
local _agent_command = nil
local function SYSTEM_CLOCK() return os.time() end
local _now = SYSTEM_CLOCK
local _timezone = AgentSettings.timezone
-- The automatic mode's state. The pause timer runs after every keystroke; the
-- generation, bumped by every keystroke, drops a stale triage; the triage in
-- flight is withdrawn by the next keystroke. The sentences already triaged are
-- never triaged again (a ring of the last AGENT_TRIAGED_MEMORY).
local _agent_timer = nil
local _agent_generation = 0
local _model_consent_owner = nil
local _modal_resync_owner = nil
local _enable_modal_resync_owner = nil
local _agent_triage = nil
local _agent_triaged = {}
-- The application the user last typed in, for the menu's exclusion row
local _agent_last_app = nil
-- Arms the automatic mode's pause timer; defined in the agent section below,
-- declared here so on_char, above it, binds this local and not a nil global.
local arm_agent

-- The reasons a manual request is refused, each with the locale key of the
-- notice that tells the user. manual_refusal checks them in this order: a pause
-- outranks everything, then the AI switch, then the backend, then the typed
-- context. Windows and macOS declare the same four
-- (tools/test/test-manual-prediction-refusals-single-source.cjs).
local MANUAL_REFUSAL_KEYS = {
	paused            = "llm.manual_prediction.paused",
	disabled          = "llm.manual_prediction.disabled",
	backend_not_ready = "llm.manual_prediction.backend_not_ready",
	empty_context     = "llm.manual_prediction.empty_context",
}

-- The notice of a prompt action whose binding names a prompt that no longer
-- exists (a deleted custom prompt). Kept apart from MANUAL_REFUSAL_KEYS, which
-- the three drivers declare identically.
local UNKNOWN_PROMPT_KEY = "llm.prompt_prediction.unknown_prompt"
local TEXT_TARGET_UNAVAILABLE_KEY = "llm.text_target_unavailable"

-- The screen actions, each with the capture mode it runs and the vision.json
-- list of answers it offers, in that order; and their notices
local VISION_ACTIONS = {
	llm_screen_region = { mode = "region", answers = "answers" },
	llm_screen_full   = { mode = "full", answers = "answers" },
	llm_screen_error  = { mode = "region", answers = "error_answers" },
}
local VISION_NO_MODEL_KEY = "llm.vision.no_model"
local VISION_READ_FAILED_KEY = "llm.vision.read_failed"
local VISION_CAPTURE_FAILED_KEY = "llm.vision.capture_failed"

-- The translation action and its notices
local TRANSLATE_ACTION = "llm_translate_selection"
local TRANSLATE_NO_SELECTION_KEY = "llm.translate.no_selection"
local TRANSLATE_FAILED_KEY = "llm.translate.failed"

-- The agent's actions, their notices, and the notice of each connector's success
local AGENT_SELECTION_ACTION = "llm_agent_selection"
local AGENT_COMMAND_ACTION = "llm_agent_command"
local AGENT_AUTO_ACTION = "llm_agent_auto_toggle"
local AGENT_KEYS = {
	off = "llm.agent.off_notice",
	no_system1 = "llm.agent.no_system1",
	no_system2 = "llm.agent.no_system2",
	no_selection = "llm.agent.no_selection",
	no_action = "llm.agent.no_action",
	failed = "llm.agent.failed",
	connector_failed = "llm.agent.connector_failed",
	auto_on = "llm.agent.auto_on",
	auto_off = "llm.agent.auto_off",
}
local AGENT_DONE_KEYS = {
	calendar = "llm.agent.done_calendar",
	reminder = "llm.agent.done_reminder",
	mail = "llm.agent.done_mail",
	shortcut = "llm.agent.done_shortcut",
}
-- How many triaged sentences the automatic mode remembers
local AGENT_TRIAGED_MEMORY = 32
-- What the request's context names a time zone the system does not give
local UNKNOWN_TIMEZONE = "unknown"

-- The live mode's action, its notices and its shipped timing
local LIVE_ACTION = "llm_live_prompt_toggle"
local LIVE_ON_KEY = "llm.live.on"
local LIVE_OFF_KEY = "llm.live.off"
local LIVE_CONFIG_FILE = "ai/data/live.json"

-- The ready-made prompt actions: one per built-in profile, named after it
-- (tools/test/test-llm-prompt-actions-single-source.cjs pins the catalogue side).
local PRESET_ACTION_PREFIX = "llm_predict_"

-- The tone actions, one per direction and flavour: llm_tone_more_formal,
-- llm_tone_more_familiar and their _cycle variants, which wrap around at the
-- ends of the ladder instead of stopping with the direction's notice.
local TONE_ACTION_PREFIX = "llm_tone_"
local TONE_CYCLE_SUFFIX = "_cycle"
local TONE_DIRECTIONS = {
	{ name = "more_formal", direction = Tone.MORE_FORMAL, end_key = "llm.tone.most_formal" },
	{ name = "more_familiar", direction = Tone.MORE_FAMILIAR, end_key = "llm.tone.most_familiar" },
}

local function get_ollama()
	local ok, module = pcall(require, "ai.engine.api.api_ollama")
	return ok and module or nil
end

local function get_remote()
	local ok, module = pcall(require, "ai.engine.api.api_remote")
	return ok and module or nil
end

local function get_api_entries()
	local ok, module = pcall(require, "ai.engine.settings.api_entries")
	return ok and module or nil
end

-- Which backend answers: "ollama" (local) or "api" (a remote provider). The
-- manifest declares the key and its default for every driver.
local BACKEND_KEY = require("settings.engine.keys").KEY.LLM_MODELS_SELECTED
local BACKENDS = { ollama = true, api = true }

-- The backend module serving the request in flight, so dismiss cancels it.
local _inflight_backend = nil
-- The timer holding a request back until its backend's minimum interval has
-- passed. When each backend was last sent a request is the plan's state.
local _rate_timer = nil
local _clock_ms = Monotonic.now_ms
-- The debounce and rate-floor decisions (common/ai/engine/request_plan): this
-- engine feeds it events and the clock, and owns the timers and the requests.
-- (one table, not locals: this chunk is at Lua's limit of 200 local variables).
local _debounce = {
	-- How long an automatic request that found its backend busy waits to ask again.
	busy_recheck_ms = require("core.timing.engine.timings").ms("llm", "backend_busy_recheck_ms"),
	plan = require("ai.engine.request_plan.debounce").new(function() return TriggerSettings.get(require("settings.engine.keys").LEAF.MIN_REQUEST_INTERVAL_MS) end),
	retired = {}, timer_cancel = {}, retiring = {},
}

--- Asks the plan what pressing an explicit shortcut does while its previous
--- request may be in flight: the new request is never delayed, the one in flight
--- under the same shortcut is superseded.
--- @param key string The shortcut's identity.
--- @param in_flight boolean Whether the engine still has a request of that shortcut running.
--- @return boolean superseded True when the caller must cancel the request in flight.
function _debounce.supersedes(key, in_flight)
	local decisions = _debounce.plan:on_explicit({ key = key, in_flight = in_flight })
	if decisions[1].action ~= "supersede" then return false end
	Logger.info(LOG, "Shortcut '%s' pressed again: the request in flight is superseded.", key)
	return true
end

-- Retain every refused timer with the scheduler that originally owned it.
function _debounce.own(timer, cancel)
	if type(timer) == "table" then _debounce.timer_cancel[timer] = cancel end
end
function _debounce.retire(timer)
	if not timer then return true end
	if _debounce.retiring[timer] then return false end
	local cancel = _debounce.timer_cancel[timer] or _scheduler.cancel
	_debounce.retiring[timer] = true
	local ok, closed = pcall(cancel, timer)
	_debounce.retiring[timer] = nil
	if ok and closed == true then
		_debounce.retired[timer], _debounce.timer_cancel[timer] = nil, nil
		return true
	end
	_debounce.retired[timer] = cancel
	return false
end
function _debounce.drain_retired()
	local pending = {}
	for timer in pairs(_debounce.retired) do pending[#pending + 1] = timer end
	for _, timer in ipairs(pending) do _debounce.retire(timer) end
	return next(_debounce.retired) == nil
end

--- Cancels the native debounce timer and withdraws it from the plan.
function _debounce.cancel()
	local timer = _pending_trigger
	_pending_trigger = nil
	_debounce.plan:on_cancel()
	if timer then _debounce.retire(timer) end
end

local function get_profiles()
	local ok, module = pcall(require, "ai.engine.settings.profiles")
	return ok and module or nil
end

local function get_secure_field_detector()
	local ok, module = pcall(require, "platform.focus.secure_field_detector")
	return ok and module or nil
end

-- The stored setting is the only source: an in-memory override set at boot
-- once shadowed the menu's choice for the whole session.
local function max_context_chars()
	return Settings.get(require("settings.engine.keys").LEAF.CONTEXT_LENGTH) or HttpBridge.DEFAULT_CONTEXT_LENGTH
end

--- Validates native application identities without accepting labels as a fallback.
--- @param app_id any
--- @return boolean
local function known_app_id(app_id)
	return type(app_id) == "string" and app_id:find("%S") ~= nil and not app_id:find("\0", 1, true)
end

--- Rechecks the daemon's resident privacy owner without probing per streamed token.
--- Cancellation during a barrier revokes the original request even if the new
--- owner becomes ordinary before that barrier returns.
--- @return boolean blocked
--- @return string|nil app_id Application metadata joined to the same native owner.
local function global_privacy_blocks()
	local epoch, guard, context = _request_epoch, _privacy_guard, _privacy_context
	if guard ~= nil then
		local ok, blocked = pcall(guard)
		if not ok or blocked ~= false then return true end
	end
	if epoch ~= _request_epoch or guard ~= _privacy_guard or context ~= _privacy_context then return true end
	if context ~= nil then
		local ok, current = pcall(context)
		if not ok or type(current) ~= "table" or not known_app_id(rawget(current, "app_id"))
			or type(rawget(current, "title")) ~= "string" or not known_app_id(rawget(current, "native_identity"))
			or epoch ~= _request_epoch or guard ~= _privacy_guard or context ~= _privacy_context then return true end
		return false, rawget(current, "app_id")
	end
	return false
end

--- Whether the focused application is one the user excluded from the AI
--- (llm.trigger.disabled_apps). A selection step refuses there before the
--- selection is read, as Windows' tone and translation actions do
--- (_LLM_Engine_ShouldSuppressForDisabledApps, AIX-001).
--- A field, not a local: this chunk is at Lua's limit of 200 locals.
--- @return boolean excluded
function M._focused_app_excluded()
	local blocked, app_id = global_privacy_blocks()
	if blocked then return false end
	if app_id == nil then
		local ok_app
		ok_app, app_id = pcall(function()
			local lifecycle = require("core.process.adapters.lifecycle")
			local foreground = lifecycle and lifecycle.getForegroundApp and lifecycle.getForegroundApp()
			return type(foreground) == "table" and rawget(foreground, "appId") or nil
		end)
		if not ok_app or not known_app_id(app_id) then return false end
	end
	return TriggerSettings.is_app_disabled(app_id, false) == true
end

local function _is_secure_context()
	local blocked, app_id = global_privacy_blocks()
	if blocked then return true end
	local secure_enabled = TriggerSettings.get(require("settings.engine.keys").LEAF.SECURE_FILTER_ENABLED)
	local url_enabled = TriggerSettings.get(require("settings.engine.keys").LEAF.URL_BAR_FILTER_ENABLED)
	if secure_enabled == nil then secure_enabled = HttpBridge.DEFAULT_DISABLE_PASSWORD_FIELDS end
	if url_enabled == nil then url_enabled = HttpBridge.DEFAULT_DISABLE_URL_BARS end
	if not secure_enabled and not url_enabled then return false end

	local detector = get_secure_field_detector()
	if not detector then return secure_enabled == true or url_enabled == true end
	if secure_enabled then
		local ok, secure = pcall(detector.isSecureField)
		if not ok or secure then return true end
	end
	if url_enabled then
		if app_id == nil then
			local ok_app
			ok_app, app_id = pcall(function()
				local lifecycle = require("core.process.adapters.lifecycle")
				local foreground = lifecycle and lifecycle.getForegroundApp and lifecycle.getForegroundApp()
				return type(foreground) == "table" and rawget(foreground, "appId") or nil
			end)
			if not ok_app or not known_app_id(app_id) then return true end
		end
		local ok_url, is_url = pcall(detector.isUrlBar, app_id)
		if not ok_url or is_url then return true end
	end
	return false
end

local function hide_overlay()
	if _overlay and type(_overlay.hide) == "function" then _overlay.hide() end
end

local function clear_offer(defer_hide)
	local offered, context, notified = _suggestions, _suggestion_context, _offer_notified
	-- Revoke the old offer before the observer or a native hide callback can publish a successor.
	-- Accepted output defers that callback until its transport has been retired.
	_suggestions = {}
	_suggestion_context = nil
	_offer_notified = false
	if not defer_hide then hide_overlay() end
	-- An offer that was shown and not taken is a dismissal for the metrics.
	if _observers.dismiss and notified and #offered > 0 and context and context.acceptance == nil and context.agent == nil then
		local shown = {}
		for index, candidate in ipairs(offered) do shown[index] = candidate.to_type end
		local ok, err = pcall(_observers.dismiss, context, shown)
		if not ok then Logger.warn(LOG, "Prediction dismissal observer failed: %s", require("ai.engine.settings.error_log").describe(err)) end
	end
end

local function show_candidates(candidates, meta)
	_suggestions = type(candidates) == "table" and candidates or {}
	if #_suggestions > 0 and not _offer_notified then
		_offer_notified = true
		if _observers.offer then
			local ok, err = pcall(_observers.offer, _suggestion_context, #_suggestions)
			if not ok then Logger.warn(LOG, "Prediction offer observer failed: %s", require("ai.engine.settings.error_log").describe(err)) end
		end
	end
	if not _overlay or type(_overlay.show) ~= "function" then return false end
	return _overlay.show(_suggestions, meta) == true
end

local function context_without_trigger(context, input_chars)
	local TextUtils = require("core.text.engine.utils_core")
	local count = math.max(0, math.floor(tonumber(input_chars) or 0))
	if count == 0 or count > #context then return context, 0 end
	-- Prompt slicing uses bytes; deletion and metrics use the suffix characters.
	return context:sub(1, #context - count), TextUtils.utf8_len(context:sub(-count))
end

local function append_unique(target, candidate, extra_deletes)
	if type(candidate) ~= "table" or type(candidate.to_type) ~= "string"
		or candidate.to_type == "" then return end
	candidate.deletes = math.max(0, math.floor(tonumber(candidate.deletes) or 0)) + extra_deletes
	for _, existing in ipairs(target) do
		if existing.deletes == candidate.deletes and existing.to_type == candidate.to_type then return end
	end
	target[#target + 1] = candidate
end

--- Whether the typed text ends at a word boundary, the shared rule every
--- driver feeds the plan: an automatic prediction never fires inside a word.
--- @param text string
--- @return boolean
local function ends_word(text)
	return require("ai.engine.request_plan.debounce").ends_at_word_boundary(text)
end

--- Parses live.json. Exposed for tests.
--- @param text string|nil The file's content.
--- @return table|nil config { debounce_ms, min_words }, string|nil reason
function M.parse_live_config(text)
	local ok, root = pcall(function() return type(text) == "string" and Json.decode(text) or nil end)
	return require("ai.engine.request_plan.live").config(ok and root or nil)
end

--- The shipped live.json. A missing or malformed file is an installation
--- fault: live mode refuses to start, and the reason is logged.
--- @return table|nil config
local function live_config()
	if _live_config then return _live_config end
	local path = require("core.fs.engine.paths").shared(LIVE_CONFIG_FILE)
	local text, status
	if path then text, status = require("core.text.engine.toml_codec.writer").read_classified(path) end
	if status ~= "ok" then text = nil end
	local config, reason = M.parse_live_config(text)
	if not config then
		Logger.error(LOG, "Live mode unavailable: %s.", tostring(reason))
		return nil
	end
	_live_config = config
	return _live_config
end

--- The request a live keystroke runs, resolved when its timer fires: the live
--- prompt by exact id, its count, and live.json's minimum word count. A prompt
--- deleted while live mode ran turns live mode off, never falls back.
--- @return table|nil override for predict(), nil when live mode is off.
--- Resolves a binding profile at dispatch without mutating menu settings.
--- @param prompt table Parsed binding receipt.
--- @return table|nil profile
local function binding_profile(prompt)
	if prompt.translation_target == nil then return ProfileSettings.resolve_id(prompt.profile_id) end
	local data = Translation.data()
	if not data then return nil end
	return Translate.prediction_profile(prompt.translation_target, data.config, data.names, require("core.i18n.engine.i18n").get_locale())
end

local function live_override()
	if not _live then return nil end
	-- Loaded when live mode started, which refuses without it: never nil here.
	local config = live_config()
	local decision = require("ai.engine.request_plan.live").decide(
		config, _live, ProfileSettings.get(require("settings.engine.keys").LEAF.NUM_PREDICTIONS) or 1, binding_profile(_live))
	if decision.action == "stop" then
		Logger.warn(LOG, "Live mode stopped: the prompt '%s' no longer exists.", _live.profile_id)
		M.stop_live(decision.cause, false)
		return nil
	end
	return {
		profile = decision.profile,
		num_predictions = decision.num_predictions,
		min_words = decision.min_words,
		live = true,
	}
end

--- Feeds the plan the settings read at this keystroke, then one input event.
--- @param event table The plan's input event.
--- @return table decisions What the plan answers.
function _debounce.input(event)
	local live_config_now = _live and live_config() or nil
	_debounce.plan:configure({
		enabled = _enabled,
		debounce_ms = TriggerSettings.get(require("settings.engine.keys").LEAF.DEBOUNCE_MS),
		instant_on_word_end = TriggerSettings.get(require("settings.engine.keys").LEAF.INSTANT_ON_WORD_END) == true,
		live_debounce_ms = live_config_now and live_config_now.debounce_ms or false,
	})
	return _debounce.plan:on_input(event)
end

--- Whether suggestions are drawn together with the hotstring rows: the
--- llm.trigger.while_hotstring_tooltip value "both" (the manifest owns the list).
--- @return boolean
function M.shows_with_hotstring_rows()
	return TriggerSettings.get(require("settings.engine.keys").LEAF.WHILE_HOTSTRING_TOOLTIP) == "both"
end

--- Whether an automatic or live suggestion must leave the window to the
--- hotstring preview shown now. Covering it would hide a hotstring that can
--- still expand, so every such request waits unless the user chose to see
--- both; a live one always waits, its tooltip following every keystroke.
--- @param live boolean
--- @return boolean
function _debounce.preview_holds(live)
	-- Injected by init(): whether a hotstring preview that can still expand holds
	-- the shared tooltip window (core/ui/ui/tooltip/preview.lua is_showing).
	local provider = _debounce.preview_showing
	if type(provider) ~= "function" then return false end
	local ok, showing = pcall(provider)
	if not ok or showing ~= true then return false end
	return live == true or not M.shows_with_hotstring_rows()
end

--- What a request keeps of the context it was asked from.
--- @param output_context table|nil { app_id, input_chars, explicit }
--- @param live boolean|nil Whether live mode asks.
--- @param asked boolean|nil True for a shortcut, which always asks explicitly.
--- @return table context
function _debounce.request_context(output_context, live, asked)
	local given = type(output_context) == "table" and output_context or {}
	-- A shortcut or a typed trigger is the user asking: the minimum interval
	-- between two requests never holds it back.
	local explicit = asked == true or given.explicit == true
	return {
		app_id = given.app_id,
		input_chars = given.input_chars or 0,
		explicit = explicit,
		-- Typing asked for nothing (no trigger typed, no live prompt): the
		-- automatic agent may replace this offer.
		automatic = not live and not explicit,
	}
end

local function schedule(context, output_context, event, live)
	if type(context) ~= "string" or context == "" then
		Logger.debug(LOG, "No prediction armed: the typing context is empty.")
		return false
	end
	if not _debounce.drain_retired() or _runtime_closed or _scope_owner then return false end
	local decisions = _debounce.input(event)
	local arm
	for _, decision in ipairs(decisions) do
		if decision.action == "cancel" and _pending_trigger then
			local previous = _pending_trigger
			_pending_trigger = nil
			_debounce.retire(previous)
		elseif decision.action == "arm" then
			arm = decision
		end
	end
	if not arm then
		Logger.debug(LOG, "No prediction armed for this %s: the debounce plan decided none.",
			type(event) == "table" and tostring(event.cause) or "event")
		return false
	end
	if not _debounce.drain_retired() or _runtime_closed or _scope_owner then return false end
	local captured = _debounce.request_context(output_context, live)
	local handle, fired_early
	local cancel_timer = _scheduler.cancel
	handle = _scheduler.after(arm.delay_ms / 1000, function()
		if handle == nil then fired_early = true; return end
		if _pending_trigger ~= handle then
			_debounce.retire(handle)
			return
		end
		_pending_trigger = nil
		_debounce.retire(handle)
		if _runtime_closed or _scope_owner then return end
		-- A timer a newer keystroke or a cancel already superseded sends nothing.
		if _debounce.plan:on_timer(arm.token)[1].action ~= "fire" then return end
		-- A preview drawn since the timer was armed keeps the window; its
		-- expiry asks again (on_hotstring_expired).
		if (captured.automatic or live) and _debounce.preview_holds(live) then
			Logger.debug(LOG, "%s prediction deferred: a hotstring tooltip is shown.", live and "Live" or "Automatic")
			return
		end
		if not live then
			M.predict(context, captured, nil, true)
			return
		end
		-- A pause or the AI switch turn live mode off; checked again here, since
		-- the timer may have been armed just before.
		if _is_paused() or not _enabled then return end
		local override = live_override()
		if override then M.predict(context, captured, override, true) end
	end)
	if fired_early or type(handle) ~= "table" or handle.armed ~= true then
		if type(handle) == "table" then _debounce.own(handle, cancel_timer); _debounce.retire(handle) end
		_pending_trigger = nil
		_debounce.plan:on_cancel()
		Logger.error(LOG, "%s prediction could not be scheduled: timer unavailable.", arm.why)
		return false
	end
	_debounce.own(handle, cancel_timer)
	_pending_trigger = handle
	Logger.debug(LOG, "%s prediction scheduled in %d ms.", arm.why, math.max(0, arm.delay_ms))
	return true
end

local function advance_request_epoch(resync_owner)
	_request_epoch = _request_epoch + 1
	local owner = _model_consent_owner
	if not owner then return end
	if owner == resync_owner and owner == _modal_resync_owner and not owner.reset_claimed then
		owner.reset_claimed = true
		owner.epoch = _request_epoch
		owner.vision_generation = _vision_generation
		owner.agent_generation = _agent_generation
		owner.tone_generation = _tone_generation
	else
		_model_consent_owner = nil
	end
end

--- Initialises the engine and its explicit side-effect seams.
--- @param opts table|nil Optional privacy_guard returns false only for admitted
--- ownership; privacy_context returns its joined { app_id, title, native_identity }.
--- apply_prediction acknowledges committed output with true; false, "dry_run"
--- refuses diagnostic output without treating it as a transport failure.
function M.init(opts)
	if _runtime_closed or _scope_owner then return false end
	_debounce.cancel()
	M.drop_agent_triage("engine reinitialised")
	if _rate_timer then
		local timer = _rate_timer
		_rate_timer = nil
		_debounce.retire(timer)
	end
	if not _debounce.drain_retired() then return false end
	Collision.construction = nil
	if stop_runtime_app and not stop_runtime_app() then return false end
	if _runtime_closed or _scope_owner then return false end
	_runtime_owner, _runtime_response_ports = nil, nil
	if _enable_admission and _enable_admission.cancel() ~= true then return false end
	if _runtime_closed or _scope_owner then return false end
	_enable_generation = _enable_generation + 1
	local collision_revision, collision_construction = _enable_generation
	local options = type(opts) == "table" and opts or {}
	local on_models_changed = type(options.on_models_changed) == "function" and options.on_models_changed or nil
	_engine = options.engine
	_context = type(options.context) == "table" and options.context or nil
	_overlay = type(options.overlay) == "table" and options.overlay or nil
	_apply_prediction = type(options.apply_prediction) == "function" and options.apply_prediction or nil
	-- Capture actual capabilities before later constructor collaborators run.
	if _overlay == nil or getmetatable(_overlay) == nil then
		collision_construction = { overlay = _overlay, apply = _apply_prediction,
			move = _overlay and rawget(_overlay, "move"), showing = _overlay and rawget(_overlay, "is_showing"),
			active = _overlay and rawget(_overlay, "active_index") }
	end
	_on_output = type(options.on_output) == "function" and options.on_output or nil
	_observers = {
		offer = type(options.on_offer) == "function" and options.on_offer or nil,
		dismiss = type(options.on_dismiss) == "function" and options.on_dismiss or nil,
		generation = type(options.on_generation) == "function" and options.on_generation or nil,
		live = type(options.on_live_change) == "function" and options.on_live_change or nil,
		agent_mode = type(options.on_agent_mode_change) == "function" and options.on_agent_mode_change or nil,
	}
	_is_paused = type(options.is_paused) == "function" and options.is_paused or NEVER_PAUSED
	_notify = type(options.notify) == "function" and options.notify or nil
	_privacy_guard, _privacy_context = options.privacy_guard, options.privacy_context
	_debounce.preview_showing = type(options.hotstring_preview_showing) == "function"
		and options.hotstring_preview_showing or nil
	_read_selection = type(options.read_selection) == "function" and options.read_selection or nil
	_replace_selection = type(options.replace_selection) == "function" and options.replace_selection or nil
	_cancel_selection = type(options.cancel_selection) == "function" and options.cancel_selection or nil
	_focus_id = type(options.focus_id) == "function" and options.focus_id or nil
	_buffer_focus = nil
	_capture_screen = type(options.capture_screen) == "function" and options.capture_screen or nil
	_focused_window = type(options.focused_window) == "function" and options.focused_window or nil
	_ask_text = type(options.ask_text) == "function" and options.ask_text or nil
	_agent_command = nil
	_now = type(options.now) == "function" and options.now or SYSTEM_CLOCK
	_timezone = type(options.timezone) == "function" and options.timezone or AgentSettings.timezone
	-- Live mode is a session state: every start begins with it off.
	_live = nil
	M.drop_vision("engine initialised")
	_tone_generation = _tone_generation + 1
	_tone_memory = nil
	_debounce.tone_inflight = nil
	_offer_notified = false
	if type(options.triggers) == "table" then _triggers = options.triggers end
	_debounce.cancel()
	M.drop_agent_triage("engine initialised")
	_agent_triaged = {}
	_agent_last_app = nil
	-- The three ports are checked once, here, so a missing method fails at wiring and
	-- not inside a timer or a network callback (llm.request_plan.ports).
	local Ports = require("ai.engine.request_plan.ports")
	_scheduler = Ports.check("TimerScheduler", options.scheduler or TimerScheduler)
	-- Without one, the remote client keeps the adapter (and an injected client stays: init runs
	-- once per process; tests reload the module).
	if options.http_client ~= nil then
		require("ai.engine.api.api_remote").set_inference_client(Ports.check("HttpClient", options.http_client))
	end
	if _overlay ~= nil then Ports.check("TooltipRenderer", _overlay) end
	-- The pacing clock must be the scheduler's: a test's virtual timers would
	-- otherwise be measured against real time.
	_clock_ms = type(options.clock_ms) == "function" and options.clock_ms or Monotonic.now_ms
	_debounce.plan:reset()
	_pending_trigger = nil
	advance_request_epoch()
	_predicting = false
	clear_offer()

	local profiles = get_profiles()
	if profiles then
		if profiles.init({ port = HttpBridge.OLLAMA_OWNED_PORT, on_models_changed = on_models_changed }) == false then return false end
		Collision.inventory.profiles, Collision.inventory.cancel, Collision.inventory.pending =
			profiles, profiles.cancel_model_inventory, profiles.model_inventory_pending
		if _runtime_closed or _scope_owner then return false end
		if type(profiles.is_enabled) == "function" then
			local enabled = profiles.is_enabled()
			if _runtime_closed or _scope_owner then return false end
			_enabled = enabled
		end
	end
	Logger.success(LOG, "Prediction engine initialised (triggers=%d, max_context=%d).",
		#_triggers, max_context_chars())
	-- A nested initialization cannot lend its revision to the interrupted caller.
	Collision.construction = collision_revision == _enable_generation and collision_construction or nil
end

--- Processes one physical character after the hotstring buffer recorded it.
function M.on_char(ch, buffer, output_context)
	if _runtime_closed or _scope_owner then return false end
	if type(ch) ~= "string" or type(buffer) ~= "string" then return end
	-- A keystroke withdraws the agent's triage in flight and restarts its pause.
	-- With the AI switched off nothing of it runs, the automatic agent included:
	-- arm_agent arms no pause then, so a keystroke only withdraws what is left.
	M.drop_agent_triage("typing")
	if not _enabled then
		-- Typing over an agent's offer dismisses it.
		if _predicting or #_suggestions > 0 then M.dismiss() end
		Logger.debug(LOG, "No prediction asked for this keystroke: the AI is switched off.")
		return
	end
	-- Retain the first character's native target across debounce/manual requests.
	-- The caller passes the target its admission of this very key proved: a
	-- second native barrier here raced the application handling that key, and
	-- its inconclusive answer left the whole word without a target.
	if _buffer_focus == nil then
		local admitted = type(output_context) == "table" and output_context.focus or nil
		_buffer_focus = (type(admitted) == "string" and admitted ~= "") and admitted or current_focus()
	end
	-- Typing replaced the selection a tone step was about to rewrite.
	M.drop_tone("typing")
	-- The user went on typing: the screen answers would be dismissed at once.
	M.drop_vision("typing")
	if _predicting or #_suggestions > 0 then M.dismiss() end
	_debounce.cancel()
	arm_agent(buffer, output_context)
	for _, trigger in ipairs(_triggers) do
		if buffer:sub(-#trigger) == trigger then
			schedule(buffer, {
				app_id = type(output_context) == "table" and output_context.app_id or nil,
				input_chars = #trigger,
				explicit = true,
			}, { cause = "explicit_trigger" })
			return
		end
	end
	-- While a hotstring preview is on screen, the AI tooltip waits for it to go:
	-- always in live mode, whose tooltip would otherwise cover it at every
	-- keystroke; unless the suggestions are shown together with it otherwise
	-- (llm.trigger.while_hotstring_tooltip). The preview's expiry asks again
	-- when llm.trigger.after_hotstring is on.
	if type(output_context) == "table" and output_context.hotstring_preview_visible == true
		and (_live or not M.shows_with_hotstring_rows()) then
		Logger.debug(LOG, "%s prediction held for this keystroke: a hotstring preview is shown.",
			_live and "Live" or "Typing")
		return
	end
	if _live then
		-- The live prompt, count and debounce replace the menu's; a new keystroke
		-- has already withdrawn the request in flight above.
		local config = live_config()
		if config then schedule(buffer, output_context, { cause = "typing", ends_word = ends_word(buffer) }, true)
		else Logger.debug(LOG, "No live prediction asked for this keystroke: live mode has no usable configuration.") end
		return
	end
	schedule(buffer, output_context, { cause = "typing", ends_word = ends_word(buffer) })
end

--- Fires immediately after the current hotstring preview expires.
--- @param context string
--- @param output_context table|nil
--- @return boolean
function M.on_hotstring_expired(context, output_context)
	if _runtime_closed or _scope_owner then return false end
	-- The automatic agent held its pause back while the preview was shown
	-- (on_char); arm_agent arms nothing while the AI is switched off.
	arm_agent(context, output_context)
	if not _enabled then
		Logger.debug(LOG, "No prediction asked at the preview's expiry: the AI is switched off.")
		return false
	end
	-- Live mode held its request back while the preview was shown (on_char).
	if not _live and TriggerSettings.get(require("settings.engine.keys").LEAF.AFTER_HOTSTRING) ~= true then
		Logger.debug(LOG, "No prediction asked at the preview's expiry: llm.trigger.after_hotstring is off.")
		return false
	end
	-- Shown together, the keystroke's own request already ran beside the preview.
	if not _live and M.shows_with_hotstring_rows() then
		Logger.debug(LOG, "No prediction asked at the preview's expiry: it was asked beside the preview.")
		return false
	end
	if _predicting or #_suggestions > 0 then M.dismiss() end
	-- A preview shown inside a word expires inside it: the plan arms nothing there.
	local event = { cause = "expiry", ends_word = type(context) == "string" and ends_word(context) }
	if _live then return schedule(context, output_context, event, true) end
	return schedule(context, output_context, event)
end

-- What {max_words} reads when the user chose no maximum (0). The built-in
-- prompts are English, and Windows writes the same word; a literal 0 asked the
-- model for "between 3 and 0 words".
local UNLIMITED_WORDS = "unlimited"

--- The locale the model falls back to when the text's language is ambiguous:
--- the interface's, as on macOS, not always French.
--- @return string
local function prompt_language()
	local ok, I18n = pcall(require, "core.i18n.engine.i18n")
	local locale = ok and type(I18n.get_locale) == "function" and I18n.get_locale() or nil
	if type(locale) == "string" and locale ~= "" then return locale end
	-- The absent locale's own fallback (the manifest default is "", the system language).
	return require("core.text.engine.identifiers").locales.system_fallback
end

--- The profile's name as the menu shows it, for the suggestions' info bar:
--- a user profile's own label, a built-in's translated name. The bar showed
--- the internal id, so a custom prompt read "user_1727…_3".
--- @param profile table
--- @return string
local function profile_display_name(profile)
	-- User profile ids are "user_…" by construction (profile_settings).
	if (profile.id == "translate" or tostring(profile.id):match("^user_")) and type(profile.label) == "string" and profile.label ~= "" then
		return profile.label
	end
	local ok, I18n = pcall(require, "core.i18n.engine.i18n")
	local key = "llm.profile." .. tostring(profile.id) .. ".label"
	-- Probed: a profile id without a catalogue label shows its id, not a miss.
	local label = ok and type(I18n.has) == "function" and I18n.has(key) and I18n.get(key) or nil
	if type(label) ~= "string" or label == "" or label == key then return tostring(profile.id) end
	-- The menu's long form is "●○○ Basic — Simple prediction"; the bar keeps
	-- the name.
	return require("ai.engine.request_plan.info_bar").short_profile_label(label) or tostring(profile.id)
end

local function resolve_system_prompt(profile, params, count)
	-- The context is left empty here and sent once, by build_messages.
	local max_words = tonumber(params.max_words) or 0
	local resolved = ProfileSelector.resolve_system_prompt(profile, {
		context = "",
		tail = "",
		min_words = params.min_words,
		max_words = max_words > 0 and max_words or UNLIMITED_WORDS,
		n = count,
		language = params.language,
	})
	return resolved and resolved.system or nil
end

--- Starts a prediction from the given context buffer.
---
--- A rewrite profile (ai/engine/prediction/rewrite.lua) asks for the current sentence rewritten,
--- whatever triggered the request: its tail is that sentence, the context is
--- widened to hold all of it when the menu's cap would cut it, and its token
--- budget grows with it. The parser then erases exactly that span.
--- @param context string
--- @param output_context table|nil
--- @param override table|nil { profile, num_predictions?, min_words?, live? } for
---   a request that names its own prompt: that profile and count (and live
---   mode's minimum word count), instead of the menu's profile (and its
---   automatic choice), count and minimum, which stay unchanged. `live` marks
---   the offer as live mode's, the one Tab accepts.
--- @param automatic boolean|nil True when the typing trigger scheduled this request.
--- @return string|nil refusal A MANUAL_REFUSAL_KEYS reason the user should be
---   told, when the request was refused for one.
function M.predict(context, output_context, override, automatic)
	if _runtime_closed or _scope_owner then return false end
	-- The secure-field gate comes before any work, the settings reads and the
	-- retirement of a changed request included: a gate consulted after the
	-- request is not a gate.
	if _is_secure_context() then
		Logger.debug(LOG, "Prediction suppressed: secure field or excluded context.")
		return false
	end
	local RequestSettings = require("ai.engine.settings.request_settings")
	--- What a prediction is sent with: the backend and, under the API backend,
	--- the active entry's id, provider, model, endpoint and key; under Ollama
	--- its server address (a model change already retires through set_model).
	--- @return table snapshot
	local function settings_now()
		local kind = M.get_backend()
		if kind ~= "api" then
			local profiles = get_profiles()
			return RequestSettings.snapshot({ backend = kind, endpoint = profiles and profiles.get_base_url() or nil })
		end
		local entries = get_api_entries()
		local entry = entries and entries.active() or nil
		if not entry then return RequestSettings.snapshot({ backend = kind }) end
		return RequestSettings.snapshot({ backend = kind, entry = entry.id, provider = entry.provider,
			model = entry.model, endpoint = entry.base_url, key = entry.token })
	end
	-- A request sent with settings changed since is retired, not waited for
	-- (maintainer decision AID-3, llm.request_settings).
	local inflight = _predicting and type(_suggestion_context) == "table" and _suggestion_context.settings or nil
	local changed = inflight and RequestSettings.change(inflight, settings_now()) or nil
	if changed then
		Logger.info(LOG, "Prediction in flight retired: its %s changed.", changed)
		M.dismiss()
		if _runtime_closed or _scope_owner then return false end
	end
	if _predicting or type(context) ~= "string" or context == "" then return end
	local request, app_epoch, engine, owner = _request_epoch, _runtime_app_epoch, _engine, _runtime_owner
	-- The applications the user switched the trigger off in (llm.trigger.disabled_apps)
	if TriggerSettings.is_app_disabled(type(output_context) == "table" and output_context.app_id or nil, automatic) then
		Logger.debug(LOG, "Prediction suppressed: the application is excluded.")
		return false
	end
	local function admission_current()
		return not _runtime_closed and _scope_owner == nil and not _predicting
			and request == _request_epoch and app_epoch == _runtime_app_epoch
			and engine == _engine and owner == _runtime_owner
	end

	if not admission_current() then return false end
	local focus = _buffer_focus or current_focus()
	if not admission_current() then return false end
	local observed_focus = focus ~= "" and current_focus() or ""
	-- A native admission barrier may dispatch cancellation or a newer request
	-- even when it returns the same field. The older admission owns no cleanup.
	if not admission_current() then return false end
	if focus == "" or observed_focus ~= focus then
		Logger.info(LOG, "Prediction suppressed: the native typing target is unavailable or changed.")
		return false
	end
	local backend, target, model, runtime_response = M.resolve_backend()
	if not admission_current() then return false end
	if not backend then return end
	local settings = settings_now()

	local clean_context, trigger_chars = context_without_trigger(context,
		type(output_context) == "table" and output_context.input_chars or 0)
	local requested = override and override.num_predictions or ProfileSettings.get(require("settings.engine.keys").LEAF.NUM_PREDICTIONS) or 1
	-- Inline mode types the finished prediction instead of offering it, as
	-- Windows does: one variant, since typing several would be chaos. Live
	-- mode keeps its offer (it rewrites what is typed).
	local inline = TriggerSettings.get(require("settings.engine.keys").LEAF.INLINE_AUTOTYPE) == true
		and not (override ~= nil and override.live == true)
	if inline then requested = 1 end
	-- A request naming its own prompt keeps it; otherwise the profile the user mapped
	-- to the application typed in wins over the menu's.
	local profile = override and override.profile
		or ProfileSettings.resolve_for_app(type(output_context) == "table" and output_context.app_id or nil)
		or ProfileSettings.resolve(model)
	if not profile then Logger.error(LOG, "Prediction profile catalogue is unavailable."); return end
	local params = PromptBuilder.build_params(clean_context, {
		max_words = Settings.get(require("settings.engine.keys").LEAF.MAX_WORDS),
		min_words = override and override.min_words or Settings.get(require("settings.engine.keys").LEAF.MIN_WORDS),
		num_predictions = requested,
		temperature = Settings.get("temperature"),
		auto_raise_temp = Settings.get(require("settings.engine.keys").LEAF.AUTO_RAISE_TEMP),
		language = prompt_language(),
		context_window_chars = max_context_chars(),
	})
	local rewrite = Rewrite.is_rewrite_profile(profile)
	if rewrite then
		local sentence = Rewrite.sentence_span(clean_context)
		if sentence == "" then
			Logger.debug(LOG, "Rewrite suppressed: no sentence is being typed.")
			return "empty_context"
		end
		-- Both are suffixes of the typed text, so the longer one holds the other.
		if #sentence > #params.context then params.context = sentence end
		params.context_tail = Rewrite.sentence_span(params.context)
		params.max_tokens = Rewrite.max_tokens(params.context_tail)
	end
	-- llm.generation.sequential_mode and the backend are plan inputs on every
	-- driver (PPT-03, inference.json candidates): Ollama receives every
	-- candidate's request at once, so they decode together on its parallel slots
	-- over the shared cached prompt; the API backend, a batch and sequential
	-- mode keep one request after another.
	local Batching = require("ai.engine.request_plan.batching")
	local batching = Batching.plan(profile.batch == true, requested,
		Settings.get(require("settings.engine.keys").LEAF.SEQUENTIAL_MODE),
		Batching.backend_overlaps(Inference.candidates(), M.get_backend() == "api" and "remote" or "ollama"))
	local is_batch = batching.mode == "batch"
	-- Concurrent candidates: the requests still running, the partial each one
	-- streams (by attempt index), whether any answered, and whether a refused
	-- key stopped the refills. The group token tells the transport which
	-- requests belong to this prediction and may run together.
	local concurrent = { on = batching.concurrent, inflight = 0, streaming = {}, answered = false,
		stopped = false, group = {} }
	local base_temperature = Settings.get("temperature")
	local auto_raise = Settings.get(require("settings.engine.keys").LEAF.AUTO_RAISE_TEMP) == true
	local system_prompt = resolve_system_prompt(profile, params, batching.per_call)
	-- Empty is valid: the raw profile is its context alone, sent as the user turn.
	if type(system_prompt) ~= "string" then
		Logger.error(LOG, "Prediction profile '%s' has no usable system prompt.", tostring(profile.id))
		return
	end

	local messages = PromptBuilder.build_messages(system_prompt, params.context, params.context_tail)
	local candidates = {}
	local request_index = 0
	-- Sequential variants share the retry policy of inference.json: failed,
	-- empty and duplicate answers spend attempts until the requested count is
	-- filled or the budget is gone. A batch asks once, as before.
	local max_attempts = is_batch and batching.calls or Inference.max_attempts(requested)
	-- The budget the next attempt uses after a failed or empty one, or nil
	local retry_call = nil
	-- The token counts the backend reported, summed over this prediction's variants
	local tokens = {}
	local meta = {
		model = model,
		profile = profile_display_name(profile),
		loading = true,
		validation_modifiers = NavigationSettings.get(),
	}
	if not admission_current() then return false end
	_suggestion_context = {
		app_id = type(output_context) == "table" and output_context.app_id or nil,
		input_chars = trigger_chars,
		model = model,
		profile = profile.id,
		focus = focus,
		live = override ~= nil and override.live == true,
		automatic = type(output_context) == "table" and output_context.automatic == true,
		settings = settings,
	}
	_offer_notified = false
	_predicting = true
	advance_request_epoch()
	local epoch = _request_epoch
	show_candidates({}, meta)
	Logger.info(LOG, "Sending %sprediction request (backend=%s, model=%s, profile=%s, count=%d, context=%d chars).",
		_suggestion_context.live and "live " or "", M.get_backend(), model, tostring(profile.id), requested,
		#params.context)
	-- The first candidates drawn are judged against [budgets] prediction_display_ms.
	local display_chain = DisplayBudget.start(DisplayBudget.production_ports())

	local function parse_response(raw, batch, extra_deletes)
		local parsed = {}
		for _, block in ipairs(batch and Parser.split_blocks(raw) or { raw }) do
			local candidate = Parser.process_prediction(params.context, params.context_tail, block, {
				min_words = params.min_words,
				max_words = params.max_words,
			})
			append_unique(parsed, candidate, extra_deletes)
		end
		return parsed
	end

	local function publish(partial)
		local visible = {}
		for index, candidate in ipairs(candidates) do visible[index] = candidate end
		if partial then append_unique(visible, partial, 0) end
		-- Concurrent candidates each stream into their own row, in sending order.
		for index = 1, request_index do
			if concurrent.streaming[index] then append_unique(visible, concurrent.streaming[index], 0) end
		end
		meta.loading = _predicting
		-- A preview shown meanwhile keeps the window: nothing is offered, and its
		-- expiry asks again.
		local ctx = _suggestion_context
		if type(ctx) == "table" and (ctx.automatic or ctx.live) and _debounce.preview_holds(ctx.live) then
			Logger.debug(LOG, "Prediction not shown: a hotstring tooltip is shown.")
			return
		end
		if #visible > 0 or meta.loading then
			-- Without an overlay nothing was drawn, so there is no display to judge.
			if show_candidates(visible, meta) and #visible > 0 and _overlay then display_chain.shown() end
		end
	end

	local function request_current(verify_focus)
		if _runtime_closed or _scope_owner or epoch ~= _request_epoch then return false end
		local changed_field = RequestSettings.change(settings, settings_now())
		if changed_field then
			Logger.info(LOG, "Prediction retired: its %s changed while it was in flight.", changed_field)
			M.dismiss()
			return false
		end
		if verify_focus then
			local blocked = global_privacy_blocks()
			if _runtime_closed or _scope_owner or epoch ~= _request_epoch then return false end
			if not blocked then blocked = current_focus() ~= focus end
			-- Native focus and privacy barriers can dispatch cancellation, a scope
			-- change or a successor request. Only this request may be withdrawn.
			if _runtime_closed or _scope_owner or epoch ~= _request_epoch then return false end
			if blocked then
				Logger.info(LOG, "Prediction withdrawn: another native window took the focus.")
				M.dismiss()
				return false
			end
		end
		return true
	end

	--- Ends the request once its last call settled with at least one answer:
	--- reports the generation, then offers the candidates (or types the first).
	local function finish_answered()
		_predicting = false
		if _observers.generation then
			local reported = tokens.prompt ~= nil and {
				prompt_tokens = tokens.prompt, completion_tokens = tokens.completion,
				total_tokens = tokens.prompt + tokens.completion, est_cost_usd = tokens.cost } or {}
			reported.count = #candidates
			local observed, observe_err = pcall(_observers.generation, _suggestion_context, reported)
			if not observed then Logger.warn(LOG, "Prediction generation observer failed: %s", require("ai.engine.settings.error_log").describe(observe_err)) end
		end
		if #candidates > 0 then
			publish()
			-- Inline mode: the finished prediction goes through the same
			-- acceptance as Tab, which rechecks the request, the focus, the
			-- pause and privacy. A rewrite, or a correction that erases what
			-- the user typed, keeps its offer: it is never applied without
			-- the user's own accept.
			local first = candidates[1]
			if inline and not rewrite and (first.deletes or 0) <= trigger_chars and request_current(false) then
				Logger.info(LOG, "Inline mode: typing the finished prediction (%d byte(s)).", #first.to_type)
				M.accept(1)
			elseif inline then
				Logger.info(LOG, "Inline mode leaves an erasing prediction to the offer.")
			end
		else clear_offer() end
	end

	--- Ends the request after its last call failed: what arrived stays on offer.
	local function finish_failed()
		_predicting = false
		if #candidates > 0 then publish() else clear_offer() end
	end

	local dispatch
	--- Sends the next call. Concurrent candidates go out together from the first
	--- call; a refill (a retry or the replacement of a duplicate) goes alone.
	--- @param retry table|nil The retry policy's { tokens, temperature } for a concurrent retry.
	--- @param refill boolean|nil True when the call replaces a settled concurrent candidate.
	dispatch = function(retry, refill)
		if not request_current(true) then return end
		local kind = M.get_backend()
		local now = _clock_ms()
		local verdict = _debounce.plan:on_dispatch({
			-- A live keystroke carries an override too but is automatic: only the
			-- shortcut, the typed trigger and a prompt action are explicit, and
			-- the variants of one request are part of it and never held.
			explicit = (override ~= nil and override.live ~= true)
				or (type(output_context) == "table" and output_context.explicit == true),
			variant = request_index + 1,
		}, now)[1]
		if verdict.action == "defer" then
			-- Only a request's first call is ever held (RequestPlan.debounce), so
			-- giving it up leaves no candidate to keep on offer.
			local timers_closed = _debounce.drain_retired()
			if not request_current(false) then return end
			if not timers_closed then
				_predicting = false
				clear_offer()
				return
			end
			local timer, cancel_timer, fired_early
			cancel_timer = _scheduler.cancel
			timer = _scheduler.after(verdict.delay_ms / 1000, function()
				if timer == nil then fired_early = true; return end
				if _rate_timer ~= timer then
					_debounce.retire(timer)
					return
				end
				_rate_timer = nil
				_debounce.retire(timer)
				if _runtime_closed or _scope_owner then return end
				dispatch()
			end)
			_debounce.own(timer, cancel_timer)
			_rate_timer = timer
			if fired_early or type(_rate_timer) ~= "table" or _rate_timer.armed ~= true then
				if _rate_timer then _debounce.retire(_rate_timer) end
				_rate_timer = nil
				_predicting = false
				Logger.error(LOG, "Prediction could not be paced: timer unavailable.")
				clear_offer()
			end
			return
		end
		_debounce.plan:on_sent(now)
		request_index = request_index + 1
		local think_filter = Parser.new_thinking_filter()
		local streamed = ""
		-- The backend serves one request at a time: sending would silently
		-- cancel the agent's request on it, so that one is withdrawn first.
		if _agent_triage and _agent_triage.chat.module == backend then
			M.drop_agent_triage("a prediction needs the backend")
		end
		_inflight_backend = backend
		local dispatch_index, terminal_seen = request_index, false
		-- A batch asks once, at the builder's temperature. Sequential variants
		-- each start from the user's own temperature and, when "raise the
		-- temperature" is on, get a little warmer so they differ. Warming the
		-- builder's already-raised value heated them twice, and warming with
		-- the switch off made the switch do nothing.
		local sent_temperature = is_batch and params.temperature
			or Inference.candidate_temperature(base_temperature, request_index, auto_raise == true)
		-- A rewrite's budget follows its sentence; the continuation override
		-- would truncate it and erase text it could not retype.
		local sent_tokens = require("ai.engine.request_plan.token_budget").for_call(
			rewrite and params.max_tokens or _max_tokens or params.max_tokens, batching.per_call)
		-- A retry is not streamed, as on Windows (DispatchVariant) and macOS.
		local retrying = retry_call ~= nil or retry ~= nil
		local budget = retry or retry_call
		if budget then
			sent_tokens, sent_temperature = budget.tokens, budget.temperature
			retry_call = nil
		end
		--- Gives the next attempt the retry policy's room after this one yielded nothing.
		local function arm_retry()
			local tokens, temperature = Inference.retry_budget(sent_tokens, sent_temperature)
			retry_call = { tokens = tokens, temperature = temperature }
		end
		--- Whether another sequential attempt may still fill the requested count.
		local function attempts_remain()
			return not is_batch and #candidates < requested and request_index < max_attempts
		end
		if concurrent.on then concurrent.inflight = concurrent.inflight + 1 end
		local dispatched = backend.chat(target, model, messages, {
			runtime_response = runtime_response,
			stream = DisplaySettings.get("streaming") == true and not retrying,
			temperature = sent_temperature,
			max_tokens = sent_tokens,
			-- Decided from the prompt, as macOS does: one continuation, unless the
			-- prompt asks for the two-line correction format or a batch. By id, a
			-- user's copy of "basic" never got the single-line stops.
			line_mode = not is_batch and not system_prompt:find("TAIL_CORRECTED", 1, true),
			-- Joins the other candidates of this prediction in flight instead of replacing them.
			candidate = concurrent.on and { group = concurrent.group, index = dispatch_index } or nil,
		}, function(delta)
			-- A part that comes after the final answer belongs to no request.
			if terminal_seen or not request_current(false) then return end
			streamed = streamed .. think_filter:feed(delta)
			if DisplaySettings.get("streaming") ~= true then return end
			if requested > 1 and DisplaySettings.get(require("settings.engine.keys").LEAF.STREAMING_MULTI) ~= true then return end
			local partials = parse_response(streamed, is_batch, trigger_chars)
			if concurrent.on then
				concurrent.streaming[dispatch_index] = partials[#partials]
				publish()
				return
			end
			publish(partials[#partials])
		end, function(full_text, err, usage)
			terminal_seen = true
			if concurrent.on then
				concurrent.inflight = concurrent.inflight - 1
				concurrent.streaming[dispatch_index] = nil
			end
			if not request_current(true) then return end
			if type(usage) == "table" then
				tokens.prompt = (tokens.prompt or 0) + (tonumber(usage.prompt_tokens) or 0)
				tokens.completion = (tokens.completion or 0) + (tonumber(usage.completion_tokens) or 0)
				tokens.cost = (tokens.cost or 0) + (tonumber(usage.est_cost_usd) or 0)
			end
			if concurrent.on then
				-- One candidate of several settled: the others keep running. A
				-- failed, empty or duplicate one is replaced alone while the
				-- attempt budget lasts; the request ends with its last call.
				local refill_budget
				if err then
					if err ~= "cancelled" then
						Logger.warn(LOG, "Prediction candidate %d/%d failed: %s", dispatch_index, max_attempts,
							require("ai.engine.settings.error_log").describe(err))
					end
					if require("ai.engine.policy.failure_class").is_authentication_failure(err) then
						Logger.warn(LOG, "Prediction stopped: the credential was refused (no retry).")
						concurrent.stopped = true
					end
					if err == "cancelled" then concurrent.stopped = true end
					local retry_tokens, retry_temperature = Inference.retry_budget(sent_tokens, sent_temperature)
					refill_budget = { tokens = retry_tokens, temperature = retry_temperature }
				else
					concurrent.answered = true
					local clean = Parser.strip_thinking(full_text)
					local parsed = parse_response(clean, is_batch, trigger_chars)
					for _, candidate in ipairs(parsed) do append_unique(candidates, candidate, 0) end
					-- An empty or unusable answer is retried with more room; a
					-- duplicate only spends its attempt, since its call was not too short.
					if #parsed == 0 then
						local retry_tokens, retry_temperature = Inference.retry_budget(sent_tokens, sent_temperature)
						refill_budget = { tokens = retry_tokens, temperature = retry_temperature }
					end
					Logger.info(LOG, "Prediction candidate %d complete: %d chars, %d candidates.", dispatch_index,
						#clean, #candidates)
				end
				-- What arrived shows while the others run only under progressive
				-- display, as the sequential variants do; that also withdraws
				-- the partial a failed candidate streamed.
				local progressive = DisplaySettings.get(require("settings.engine.keys").LEAF.STREAMING_MULTI) == true
				if not concurrent.stopped and #candidates + concurrent.inflight < requested
					and request_index < max_attempts then
					if progressive then publish() end
					dispatch(refill_budget, true)
					return
				end
				if concurrent.inflight > 0 then
					if progressive then publish() end
					return
				end
				if concurrent.answered then finish_answered() else finish_failed() end
				return
			end
			if err then
				if err ~= "cancelled" then
					Logger.warn(LOG, "Prediction variant %d/%d failed: %s", request_index, max_attempts,
						require("ai.engine.settings.error_log").describe(err))
				end
				-- A refused key is refused again: no retry, no further variant.
				local refused_key = require("ai.engine.policy.failure_class").is_authentication_failure(err)
				if refused_key then
					Logger.warn(LOG, "Prediction stopped: the credential was refused (no retry).")
				end
				if err ~= "cancelled" and not refused_key and attempts_remain() then
					arm_retry()
					-- The failed call's streamed partial is no candidate: withdrawn
					-- before the retry, it can no longer be accepted meanwhile.
					if streamed ~= "" then publish() end
					dispatch()
					return
				end
				_predicting = false
				if #candidates > 0 then publish() else clear_offer() end
				return
			end
			local clean = Parser.strip_thinking(full_text)
			local parsed = parse_response(clean, is_batch, trigger_chars)
			for _, candidate in ipairs(parsed) do
				append_unique(candidates, candidate, 0)
			end
			-- An empty or unusable answer is retried with more room; a duplicate
			-- only spends its attempt, since its call was not too short.
			if #parsed == 0 then
				arm_retry()
				if streamed ~= "" then publish() end
			end
			Logger.info(LOG, "Prediction request complete: %d chars, %d candidates.", #clean, #candidates)
			if attempts_remain() or (is_batch and request_index < batching.calls) then
				-- Shown now: the next variant may wait for the backend's interval.
				if #candidates > 0 and DisplaySettings.get(require("settings.engine.keys").LEAF.STREAMING_MULTI) == true then publish() end
				dispatch()
				return
			end
			finish_answered()
		end)
		-- A backend can refuse admission while its earlier native transport is
		-- still settling. A synchronous completion may already own the next
		-- variant, so only an unacknowledged, current dispatch retires loading.
		if concurrent.on then
			if dispatched == false and not terminal_seen then
				-- Refused before sending: this candidate never runs, the others do.
				concurrent.inflight = concurrent.inflight - 1
				Logger.warn(LOG, "Prediction candidate %d could not be dispatched: backend unavailable.", dispatch_index)
				if concurrent.inflight == 0 and request_current(false) then
					_inflight_backend = nil
					if concurrent.answered then finish_answered() else finish_failed() end
				end
				return
			end
			-- The first call sends the remaining candidates at once, without
			-- waiting for any answer; a refill goes alone.
			if not refill and request_index < requested and request_current(false) then dispatch() end
			return
		end
		if dispatched == false and not terminal_seen and dispatch_index == request_index and request_current(false) then
			_inflight_backend = nil
			_predicting = false
			Logger.warn(LOG, "Prediction could not be dispatched: backend unavailable.")
			if not request_current(false) then return end
			if #candidates > 0 then publish() else clear_offer() end
		end
	end
	dispatch()
end

--- Decides why a manual prediction request cannot run, if it cannot.
--- @return string|nil reason A key of MANUAL_REFUSAL_KEYS, or nil when ready.
--- @return string context The typing buffer the prediction would complete.
local function manual_refusal()
	if _is_paused() then return "paused", "" end
	if not _enabled then return "disabled", "" end
	if not M.get_prediction_model() then
		return "backend_not_ready", ""
	end
	local buffer = _context and _context:text() or ""
	if type(buffer) ~= "string" or buffer == "" then return "empty_context", "" end
	return nil, buffer
end

--- Shows the user a notice about a request that did not run.
--- @param key string Locale key of the notice.
--- @param reason string What the log names the refusal.
local function show_notice(key, reason)
	if not _notify then
		Logger.error(LOG, "No notice surface injected — the '%s' refusal is only logged.", reason)
	elseif _notify(i18n.get(key)) ~= true then
		Logger.warn(LOG, "The '%s' refusal notice was not shown.", reason)
	end
end

--- Runs a prediction now from the whole typing buffer, with the menu's prompt
--- or with the one a binding names. A chord pressed on purpose, so every
--- refusal is logged at INFO and shown as a notification, as the other two
--- drivers do.
--- @param output_context table|nil { app_id } for the metrics.
--- @param prompt table|nil prompt_action.parse() output, nil for the menu's prompt.
--- @return boolean requested True when predict() was started.
local function run_manual(output_context, prompt)
	if _runtime_closed or _scope_owner then return false end
	local reason, context = manual_refusal()
	if reason then
		Logger.info(LOG, "Manual prediction refused (%s).", reason)
		show_notice(MANUAL_REFUSAL_KEYS[reason], reason)
		return false
	end
	local override = nil
	if prompt then
		-- By exact id: a deleted prompt is refused, never replaced by another.
		local profile = binding_profile(prompt)
		if not profile then
			Logger.warn(LOG, "Prompt prediction refused: the prompt '%s' no longer exists.", prompt.profile_id)
			show_notice(UNKNOWN_PROMPT_KEY, "unknown_prompt")
			return false
		end
		override = { profile = profile, num_predictions = prompt.num_predictions }
	end
	_debounce.cancel()
	local superseded = _debounce.supersedes("prediction:" .. (prompt and prompt.profile_id or "menu"), _predicting)
	if superseded or #_suggestions > 0 then M.dismiss() end
	Logger.info(LOG, "Manual prediction requested (%d context byte(s), prompt %s).", #context,
		override and override.profile.id or "from the menu")
	local refusal = M.predict(context, _debounce.request_context(output_context, false, true), override)
	if refusal == false then
		show_notice(TEXT_TARGET_UNAVAILABLE_KEY, "text_target_unavailable")
		return false
	end
	if type(refusal) == "string" then
		Logger.info(LOG, "Manual prediction refused (%s).", refusal)
		show_notice(MANUAL_REFUSAL_KEYS[refusal], refusal)
		return false
	end
	return true
end

--- Runs a prediction now from the whole typing buffer: the llm_generate_prediction
--- action. Automatic triggers wait for typing; this one is a chord pressed on
--- purpose.
--- @param output_context table|nil { app_id } for the metrics; nil lets the
---   daemon's observers fall back to the focused application.
--- @return boolean requested True when predict() was started.
function M.trigger_now(output_context)
	return run_manual(output_context, nil)
end

--- Runs a prediction now with the prompt a binding names: the
--- llm_prompt_prediction action and its ready-made llm_predict_<id> presets.
--- The profile and count apply to this request only; the menu's stay as they are.
--- @param value string The binding's parameter, "<profile_id>" or "<profile_id>|<count>".
--- @param output_context table|nil { app_id } for the metrics.
--- @return boolean requested True when predict() was started.
function M.trigger_prompt(value, output_context)
	if _runtime_closed or _scope_owner then return false end
	local prompt, err = PromptAction.parse(value)
	if not prompt then
		Logger.warn(LOG, "Prompt prediction refused: invalid parameter '%s' (%s).", tostring(value), err)
		return false
	end
	return run_manual(output_context, prompt)
end

--- Shows the user a notice about a live mode transition.
--- @param text string The translated notice.
--- @param what string What the log names the notice.
local function announce(text, what)
	if not _notify then
		Logger.error(LOG, "No notice surface injected — the '%s' notice is only logged.", what)
	elseif _notify(text) ~= true then
		Logger.warn(LOG, "The '%s' notice was not shown.", what)
	end
end

--- Tells the tray that live mode changed, so its submenu redraws.
local function live_changed()
	if not _observers.live then return end
	local ok, err = pcall(_observers.live, M.get_live())
	if not ok then Logger.warn(LOG, "Live mode observer failed: %s", tostring(err)) end
end

--- Live mode's state, for the menu and the tests.
--- @return table|nil { profile_id, num_predictions? } nil when off; a nil
---   count means the menu's, read at every request.
function M.get_live()
	if not _live then return nil end
	return { profile_id = _live.profile_id, num_predictions = _live.num_predictions,
		translation_target = _live.translation_target }
end

--- Turns live mode off, withdrawing its request and its offer. The menu's
--- prediction takes over again at the next keystroke, unchanged.
--- @param reason string What the log names the cause.
--- @param notice boolean Tell the user (an explicit toggle); a pause or the AI
---   switch turn it off silently.
--- @return boolean stopped False when live mode was already off.
function M.stop_live(reason, notice)
	if not _live then return false end
	local profile_id = _live.profile_id
	_live = nil
	_debounce.cancel()
	if _suggestion_context and _suggestion_context.live then M.dismiss() end
	Logger.info(LOG, "Live mode off (%s; prompt %s).", tostring(reason), profile_id)
	if notice then announce(i18n.get(LIVE_OFF_KEY), "live off") end
	live_changed()
	return true
end

--- Turns live mode on with a prompt, refused like a manual prediction.
--- @param prompt table { profile_id, num_predictions? } prompt_action.parse() output.
--- @param source string What the log names the origin.
--- @return boolean started
local function start_live(prompt, source)
	if _runtime_closed or _scope_owner then return false end
	-- Live mode needs no text yet: it waits for typing.
	local reason = manual_refusal()
	if reason == "empty_context" then reason = nil end
	if reason then
		Logger.info(LOG, "Live mode refused (%s).", reason)
		show_notice(MANUAL_REFUSAL_KEYS[reason], reason)
		return false
	end
	-- By exact id: a deleted prompt is refused, never replaced by another.
	local profile = binding_profile(prompt)
	if not profile then
		Logger.warn(LOG, "Live mode refused: the prompt '%s' no longer exists.", prompt.profile_id)
		show_notice(UNKNOWN_PROMPT_KEY, "unknown_prompt")
		return false
	end
	if not live_config() then return false end
	_debounce.cancel()
	if _predicting or #_suggestions > 0 then M.dismiss() end
	_live = { profile_id = profile.id, num_predictions = prompt.num_predictions,
		translation_target = prompt.translation_target }
	Logger.info(LOG, "Live mode on from %s (prompt %s, count %s).", source, profile.id,
		prompt.num_predictions and tostring(prompt.num_predictions) or "from the menu")
	local count = prompt.num_predictions or ProfileSettings.get(require("settings.engine.keys").LEAF.NUM_PREDICTIONS) or 1
	local template = i18n.get(LIVE_ON_KEY)
	local at = template:find("{1}", 1, true)
	local label = ProfileSettings.menu_label(profile, count)
	announce(at and (template:sub(1, at - 1) .. label .. template:sub(at + 3)) or template, "live on")
	live_changed()
	return true
end

--- The llm_live_prompt_toggle action: turns live mode on with the binding's
--- prompt and count, or off when it is on, whatever the binding's parameter.
--- @param value string The binding's parameter, "<profile_id>" or "<profile_id>|<count>".
--- @return boolean changed True when live mode was turned on or off.
function M.toggle_live(value)
	if _runtime_closed or _scope_owner then return false end
	if _live then return M.stop_live("toggled off", true) end
	local prompt, err = PromptAction.parse(value)
	if not prompt then
		Logger.warn(LOG, "Live mode refused: invalid parameter '%s' (%s).", tostring(value), err)
		return false
	end
	return start_live(prompt, "a binding")
end

--- The AI menu's live submenu: a prompt id turns live mode on with it and the
--- menu's count, nil turns it off.
--- @param profile_id string|nil
--- @return boolean applied
function M.set_live(profile_id)
	if _runtime_closed or _scope_owner then return false end
	if profile_id == nil then
		if not _live then return true end
		return M.stop_live("menu", true)
	end
	if _live and _live.profile_id == profile_id and _live.num_predictions == nil then return true end
	return start_live({ profile_id = profile_id }, "the menu")
end

--- Told by the daemon after every pause transition: a pause turns live mode off.
--- @param paused boolean
function M.on_pause_change(paused)
	local retired = not paused or stop_runtime_app()
	_enable_generation = _enable_generation + 1
	if _enable_admission then _enable_admission.cancel() end
	if paused then M.stop_live("Ergoptia paused", false)
	else require("ai.engine.local_servers.warmup").schedule("resume") end
	return retired
end

--- The catalogue actions this engine answers, for the gesture executor's
--- daemon-injected handlers (shortcuts/engine/action_handlers.lua). The
--- presets follow the built-in profiles, so a new profile needs no code here.
--- @return table { [action_id] = function(binding, parameter) }
function M.action_handlers()
	local handlers = {
		llm_generate_prediction = function() return M.trigger_now() end,
		llm_prompt_prediction = function(_, parameter) return M.trigger_prompt(parameter) end,
		llm_translate_context = function(_, parameter)
			if not Translation.is_valid(parameter) then return false end
			return M.trigger_prompt(PromptAction.format("translate", 1, parameter))
		end,
		[LIVE_ACTION] = function(_, parameter) return M.toggle_live(parameter) end,
	}
	for _, profile in ipairs(ProfileSettings.list_built_in()) do
		local value = PromptAction.format(profile.id)
		handlers[PRESET_ACTION_PREFIX .. profile.id] = function() return M.trigger_prompt(value) end
	end
	for action in pairs(VISION_ACTIONS) do
		handlers[action] = function(_, parameter) return M.read_screen(action, parameter) end
	end
	handlers[TRANSLATE_ACTION] = function(_, parameter) return M.translate_selection(parameter) end
	handlers[AGENT_SELECTION_ACTION] = function() return M.agent_selection() end
	handlers[AGENT_COMMAND_ACTION] = function() return M.agent_command() end
	handlers[AGENT_AUTO_ACTION] = function() return M.toggle_agent_auto() end
	for _, step in ipairs(TONE_DIRECTIONS) do
		for _, cycle in ipairs({ false, true }) do
			handlers[TONE_ACTION_PREFIX .. step.name .. (cycle and TONE_CYCLE_SUFFIX or "")] = function()
				return M.shift_tone(step.direction, cycle)
			end
		end
	end
	return handlers
end

--- Drops the tone step in flight, if any: its answer will be ignored. For an
--- event after which the selection it would replace may be gone (typing, a
--- click, Backspace, Escape). Called on every keystroke, so it logs nothing.
--- @param _ string The cause, kept for the callers' readability.
function M.drop_tone(_)
	_tone_generation = _tone_generation + 1
	if _cancel_selection then pcall(_cancel_selection) end
end

--- The focused window's identity, "" when unknown.
--- @return string
current_focus = function()
	if not _focus_id then return "" end
	local ok, id = pcall(_focus_id)
	return (ok and type(id) == "string") and id or ""
end

--- Retains an action's authority across asynchronous native observations.
--- @param epoch integer Original AI request epoch.
--- @param generation integer Original tone generation.
--- @return boolean current
local function selection_current(epoch, generation)
	return not _runtime_closed and not _scope_owner and _enabled and not _is_paused()
		and epoch == _request_epoch and generation == _tone_generation
end

--- Replaces the selection with a tone step's rewrite, when that is still safe.
--- @param generation integer The step's generation.
--- @param plan table The tone.plan() result.
--- @param focus string The focused window's identity when the step was sent.
--- @param receipt table|nil Opaque original selected-range receipt.
--- @param full_text string|nil The model's answer.
--- @param err string|nil The backend's error.
local function finish_tone(generation, plan, focus, receipt, full_text, err)
	if _runtime_closed or _scope_owner then return end
	if generation ~= _tone_generation then
		Logger.debug(LOG, "Tone answer ignored: a newer step or an edit superseded it.")
		return
	end
	-- The step is settled: a late second callback finds no current generation.
	_tone_generation = _tone_generation + 1
	local epoch, committed_generation = _request_epoch, _tone_generation
	if _is_paused() or not _enabled then
		Logger.info(LOG, "Tone answer dropped: the AI was paused or switched off while it ran.")
		return
	end
	if err then
		if err ~= "cancelled" then Logger.warn(LOG, "Tone rewrite failed: %s", require("ai.engine.settings.error_log").describe(err)) end
		return
	end
	local text = Tone.extract(Parser.strip_thinking(full_text or ""))
	if not text then
		Logger.warn(LOG, "Tone rewrite dropped: the answer holds no REWRITE line (%d chars).", #(full_text or ""))
		return
	end
	-- An unreadable target cannot authorize insertion: comparing two unknown
	-- identities would mistake a programmatic window switch for unchanged focus.
	if global_privacy_blocks() or focus == "" or current_focus() ~= focus then
		Logger.info(LOG, "Tone rewrite dropped: another window took the focus while it ran.")
		return
	end
	local function authorized() return selection_current(epoch, committed_generation) end
	local function replaced(committed)
		if committed ~= true or not authorized() then return end
		_tone_memory = Tone.remember(plan, text)
		Logger.info(LOG, "Selection rewritten to %s (%d byte(s)).", plan.profile_id, #text)
		if _on_output then
			-- No context: the daemon attributes the output to the focused application.
			local observed, observe_err = pcall(_on_output, text, nil)
			if not observed then Logger.warn(LOG, "Tone output observer failed: %s", require("ai.engine.settings.error_log").describe(observe_err)) end
		end
	end
	local ok, accepted = pcall(_replace_selection, text, receipt, authorized, replaced)
	if not ok or accepted ~= true then Logger.error(LOG, "Tone rewrite selection verification was refused.") end
end

--- Rewrites the selection one register along the tone ladder and replaces it,
--- leaving the rewrite selected: the llm_tone_more_formal / _familiar actions
--- and their _cycle variants. One request, never shown as a suggestion. A new
--- step while one is waiting supersedes it.
--- @param direction number Tone.MORE_FORMAL or Tone.MORE_FAMILIAR.
--- @param cycle boolean Wrap around at the ends of the ladder.
--- @return boolean accepted True when capture/rewrite workflow was accepted.
function M.shift_tone(direction, cycle)
	if _runtime_closed or _scope_owner then return false end
	local step = nil
	for _, candidate in ipairs(TONE_DIRECTIONS) do
		if candidate.direction == direction then step = candidate end
	end
	if not step then error("shift_tone: direction must be Tone.MORE_FORMAL or Tone.MORE_FAMILIAR") end
	if not _read_selection or not _replace_selection then
		Logger.error(LOG, "Tone step refused: no selection surface was injected.")
		return false
	end
	-- Checked before the selection is read: a refused step sends no copy chord.
	-- The selection is the text, so an empty typing buffer refuses nothing; it
	-- is checked last, after every reason that does.
	local reason = manual_refusal()
	if reason == "empty_context" then reason = nil end
	if reason then
		Logger.info(LOG, "Tone step refused (%s).", reason)
		show_notice(MANUAL_REFUSAL_KEYS[reason], reason)
		return false
	end
	if _is_secure_context() then
		Logger.debug(LOG, "Tone step suppressed: secure field or excluded context.")
		show_notice(TEXT_TARGET_UNAVAILABLE_KEY, "text_target_unavailable")
		return false
	end
	if M._focused_app_excluded() then
		Logger.info(LOG, "Tone step refused: the focused app is excluded from the AI.")
		return false
	end
	local inflight = _debounce.tone_inflight
	if _debounce.supersedes("tone", inflight ~= nil) then
		_debounce.tone_inflight = nil
		local ok, cancelled = pcall(inflight.backend.cancel)
		if not ok or cancelled ~= true then
			Logger.error(LOG, "The superseded tone request could not be canceled: %s.", ok and "termination refused" or tostring(cancelled))
		end
	end
	M.drop_tone("superseded")
	local focus = current_focus()
	if focus == "" then
		Logger.warn(LOG, "Tone step refused: the focused window cannot be identified.")
		show_notice(TEXT_TARGET_UNAVAILABLE_KEY, "text_target_unavailable")
		return false
	end
	local origin_epoch, origin_generation = _request_epoch, _tone_generation
	local function authorized() return selection_current(origin_epoch, origin_generation) end
	local completed
	local function captured(read_ok, selection, read_err, receipt)
		if not authorized() then return false end
		if current_focus() ~= focus or not authorized() then
			Logger.info(LOG, "Tone step refused: focus changed while the selection was read.")
			show_notice(TEXT_TARGET_UNAVAILABLE_KEY, "text_target_unavailable")
			return false
		end
		if not read_ok then
			if read_err == "no_selection" then
				Logger.info(LOG, "Tone step ignored: nothing is selected.")
			else
				Logger.warn(LOG, "Tone step ignored: the selection could not be read (%s).", tostring(read_err))
			end
			return false
		end
		local plan, why = Tone.plan(selection, _tone_memory, direction, cycle == true)
		if not plan then
			if why == "end_of_ladder" then
				Logger.info(LOG, "Tone step refused: already at the end of the ladder.")
				show_notice(step.end_key, why)
			else
				Logger.info(LOG, "Tone step ignored: the selection is blank.")
			end
			return false
		end
		-- By exact id, like a prompt action: a missing ladder profile is a broken
		-- catalogue, never replaced by another prompt.
		local profile = ProfileSettings.resolve_id(plan.profile_id)
		if not profile then
			Logger.error(LOG, "Tone step refused: the built-in prompt '%s' is missing.", plan.profile_id)
			return false
		end
		local backend, target, model, runtime_response = M.resolve_backend()
		if not backend then return false end
		local system_prompt = resolve_system_prompt(profile, {
			min_words = Settings.get(require("settings.engine.keys").LEAF.MIN_WORDS),
			max_words = Settings.get(require("settings.engine.keys").LEAF.MAX_WORDS),
			language = prompt_language(),
		}, 1)
		if type(system_prompt) ~= "string" or system_prompt == "" then
			Logger.error(LOG, "Tone prompt '%s' has no usable system prompt.", plan.profile_id)
			return false
		end
		-- The backends serve one request at a time: a prediction in flight or on
		-- offer is withdrawn, or its callback would never come and block the next.
		_debounce.cancel()
		if _predicting or #_suggestions > 0 then M.dismiss() end

		local messages = PromptBuilder.build_messages(system_prompt, plan.source, plan.source)
		local generation = origin_generation
		local request_opts = {
			runtime_response = runtime_response,
			stream = false,
			-- A user-initiated rewrite names a missing local model before Ollama 404s.
			verify_local_model = true,
			temperature = Settings.get("temperature"),
			max_tokens = Rewrite.max_tokens(plan.source),
			line_mode = true,
		}
		Logger.info(LOG, "Sending tone rewrite (backend=%s, model=%s, profile=%s, %d byte(s)).",
			M.get_backend(), model, plan.profile_id, #plan.source)

		local function send()
			if _runtime_closed or _scope_owner or generation ~= _tone_generation then return end
			local now = _clock_ms()
			local blocked = global_privacy_blocks()
			if _runtime_closed or _scope_owner or generation ~= _tone_generation then return end
			if not blocked then blocked = current_focus() ~= focus end
			-- Native barriers can dispatch shutdown, configuration or a newer step.
			-- Only the originating tone generation may submit its captured text.
			if _runtime_closed or _scope_owner or generation ~= _tone_generation then return end
			if blocked then
				Logger.info(LOG, "Tone request dropped: the active text field changed before it was sent.")
				return
			end
			_debounce.plan:on_sent(now)
			-- Not the prediction's _inflight_backend: a dropped step is left to finish
			-- and ignored, and the next request on that backend cancels it anyway.
			local inflight = { backend = backend }
			_debounce.tone_inflight = inflight
			backend.chat(target, model, messages, request_opts, nil, function(full_text, err)
				if _debounce.tone_inflight == inflight then _debounce.tone_inflight = nil end
				finish_tone(generation, plan, focus, receipt, full_text, err)
			end)
		end
		send()
		return true
	end
	local accepted = _read_selection(focus, authorized, function(...) completed = captured(...) end)
	return accepted == true and completed ~= false
end

--- Requests cleanup through the capture owner after physical child retirement.
--- @param capture table Original capture handle with a discard receipt.
local function discard_capture(capture)
	if type(capture) ~= "table" or type(capture.discard) ~= "function" then
		Logger.error(LOG, "Screenshot cleanup owner is unavailable.")
		return false
	end
	local called, accepted = pcall(capture.discard)
	if not called or accepted ~= true then Logger.error(LOG, "Screenshot cleanup could not be registered.") end
	return called and accepted == true
end

--- Drops the screen action in flight, if any: its capture is stopped and
--- deleted and its vision request withdrawn. Answers already requested belong
--- to the offer and go with dismiss(). Called on every keystroke, so it logs
--- only when a screen action was actually running.
--- @param reason string What the log names the cause.
function M.drop_vision(reason)
	_vision_generation = _vision_generation + 1
	local flow = _vision_flow
	if not flow then return end
	_vision_flow = nil
	if flow.capture then
		local stopped, err = pcall(flow.capture.cancel)
		if not stopped then Logger.error(LOG, "The screen capture could not be stopped: %s", tostring(err)) end
		discard_capture(flow.capture)
	end
	if flow.reading and VisionRequest.cancel() ~= true then
		Logger.error(LOG, "The vision request could not be withdrawn.")
	end
	-- A prediction asked for since the tooltip was drawn owns it now.
	if flow.tooltip_epoch == _request_epoch then clear_offer() end
	Logger.info(LOG, "Screen reading dropped (%s).", tostring(reason))
end

--- Whether a screen flow is still the current one.
--- @param flow table
--- @return boolean
local function vision_current(flow)
	return _vision_flow == flow and flow.generation == _vision_generation
end

--- Opens an offer that one-off requests on the AI menu's text backend fill
--- (the screen answers, the translation): the tooltip says something is coming,
--- and a newer action, typing, Escape or a dismiss supersede it through
--- _request_epoch. The backends serve one request at a time, so a prediction
--- pending, in flight or on offer is withdrawn first.
--- @param action string The catalogue action, for the metrics.
--- @param label string The tooltip's info bar.
--- @param model string The text model.
--- @param focus string|nil The focused window's identity, for an offer whose
---   acceptance replaces the selection; nil for one typed at the caret.
--- @param explicit boolean|nil True for a shortcut's request, which supersedes its own
---   request still in flight (a mashed shortcut).
--- @return integer epoch The offer's _request_epoch.
--- @return table meta The tooltip's metadata, loading until the offer settles.
local function open_offer(action, label, model, focus, explicit)
	_debounce.cancel()
	local superseded = explicit == true and _debounce.supersedes(action, _predicting)
	if superseded or _predicting or #_suggestions > 0 then M.dismiss() end
	local meta = {
		model = model,
		profile = label,
		loading = true,
		validation_modifiers = NavigationSettings.get(),
	}
	_suggestion_context = { app_id = nil, input_chars = 0, model = model, profile = action, focus = focus or current_focus() }
	_offer_notified = false
	_predicting = true
	advance_request_epoch()
	show_candidates({}, meta)
	return _request_epoch, meta
end

--- Sends one explicit request of an offer (a shortcut is never held by the
--- minimum request interval). Nothing is sent once the offer is superseded, the
--- configuration is being changed or global privacy no longer admits it.
--- @param epoch integer The offer's _request_epoch.
--- @param what string What the log names the request.
--- @param send function Called when the request may go.
local function send_checked(epoch, what, send)
	if _runtime_closed or _scope_owner or epoch ~= _request_epoch then return end
	local now = _clock_ms()
	local blocked = global_privacy_blocks()
	-- A resident barrier can dispatch scope changes, shutdown or a new offer.
	-- Its old result owns neither permission to send nor the successor to dismiss.
	if _runtime_closed or _scope_owner or epoch ~= _request_epoch then return end
	if blocked then
		Logger.info(LOG, "%s dropped: global text privacy no longer admits the request.", what)
		M.dismiss()
		return
	end
	_debounce.plan:on_sent(now)
	send()
end

--- The request options of an offer's one-off request: chat mode, no streaming.
--- @param max_tokens integer
--- @return table
local function offer_request_opts(max_tokens, verify_local_model, runtime_response)
	return {
		runtime_response = runtime_response,
		stream = false,
		verify_local_model = verify_local_model == true,
		temperature = Settings.get("temperature"),
		max_tokens = max_tokens,
		-- Multi-line answers: the single-line stops would cut them.
		line_mode = false,
	}
end

local function offer_missing_model(failure, require_enabled)
	if not LocalModelPolicy.is_missing(failure) then return false end
	local owner = {
		epoch = _request_epoch, vision_generation = _vision_generation,
		agent_generation = _agent_generation, tone_generation = _tone_generation,
		base_url = failure.base_url, reset_claimed = false,
	}
	_model_consent_owner = owner
	local function current()
		local paused, origin = _is_paused(), M.get_base_url()
		return _model_consent_owner == owner and _scope_owner == nil and not _runtime_closed and not paused
			and (not require_enabled or _enabled)
			and owner.epoch == _request_epoch and owner.vision_generation == _vision_generation
			and owner.agent_generation == _agent_generation and owner.tone_generation == _tone_generation
			and owner.base_url == origin
	end
	local function observer(stage, receipt)
		if stage == "before" then
			if type(receipt) == "table" and receipt.ok == true and current() then
				_modal_resync_owner = owner
			else
				_model_consent_owner = nil
			end
		elseif stage == "after" then
			_modal_resync_owner = nil
			if type(receipt) ~= "table" or receipt.ok ~= true or not current() then _model_consent_owner = nil end
		elseif stage == "refused" then
			_model_consent_owner = nil
		end
	end
	local function retired()
		if _model_consent_owner == owner then _model_consent_owner = nil end
	end
	local ok, handled, downloading = pcall(LocalModelOffer.handle, failure, {
		current = current, modal_observer = observer, on_complete = retired, on_retired = retired,
	})
	_modal_resync_owner = nil
	if _model_consent_owner == owner and downloading ~= true then _model_consent_owner = nil end
	if not ok then Logger.warn(LOG, "Missing-model offer failed: %s.", tostring(handled)) end
	return ok and handled == true
end

--- Asks the AI menu's text backend for each answer of the screen action's list
--- (vision.json answers or error_answers) in turn and offers them as the
--- tooltip's candidates, in that order. Accepting one types it at the caret;
--- nothing is typed otherwise.
--- @param spec table The screen action's request (read_screen).
--- @param screen string The vision model's transcription.
--- @param take_down function Takes down the tooltip the reading drew.
local function request_screen_answers(spec, screen, take_down)
	local config = spec.config
	local answers = spec.answers
	local backend, target, model, runtime_response = M.resolve_backend()
	if not backend then
		take_down()
		show_notice(MANUAL_REFUSAL_KEYS.backend_not_ready, "backend_not_ready")
		return
	end
	local language = prompt_language()
	local candidates = {}
	local index = 0
	local epoch, meta = open_offer(spec.action, spec.label, model, nil, true)
	Logger.info(LOG, "Requesting %d screen answer(s) (backend=%s, model=%s).", #answers, M.get_backend(), model)

	local function publish()
		local visible = {}
		for position, candidate in ipairs(candidates) do visible[position] = candidate end
		show_candidates(visible, meta)
	end

	local function settle()
		_predicting = false
		_inflight_backend = nil
		meta.loading = false
		if #candidates == 0 then
			clear_offer()
			Logger.warn(LOG, "Screen reading produced no answer.")
			show_notice(VISION_READ_FAILED_KEY, "read_failed")
			return
		end
		Logger.info(LOG, "Screen answers on offer: %d of %d.", #candidates, #answers)
		publish()
	end

	local dispatch
	dispatch = function()
		index = index + 1
		local answer = answers[index]
		local messages = {
			{ role = "system", content = Vision.fill_language(answer.prompt, language) },
			{ role = "user", content = Vision.answer_user_text(screen) },
		}
		_inflight_backend = backend
		backend.chat(target, model, messages, offer_request_opts(config.answer_max_tokens, true, runtime_response), nil, function(full_text, err)
			if _runtime_closed or _scope_owner then return end
			if epoch ~= _request_epoch then
				Logger.info(LOG, "Screen answer '%s' ignored: a newer action or an edit superseded it.", answer.id)
				return
			end
			if err then
				if not _is_paused() and _enabled and LocalModelPolicy.is_missing(err) then
					_predicting, _inflight_backend = false, nil
					clear_offer()
					offer_missing_model(err, true)
					return
				end
				Logger.warn(LOG, "Screen answer '%s' failed: %s", answer.id, require("ai.engine.settings.error_log").describe(err))
			else
				local text = Vision.extract(Parser.strip_thinking(full_text or ""), config.answer_tag)
				if text then
					candidates[#candidates + 1] = { deletes = 0, to_type = text }
				else
					Logger.warn(LOG, "Screen answer '%s' dropped: no %s block (%d chars).",
						answer.id, config.answer_tag, #(full_text or ""))
				end
			end
			if index < #answers then
				-- Shown now, before the next answer is asked.
				if #candidates > 0 then publish() end
				send_checked(epoch, "Screen answers", dispatch)
				return
			end
			settle()
		end)
	end
	send_checked(epoch, "Screen answers", dispatch)
end

--- Reads the vision model's transcription and asks for the answers.
--- @param flow table The screen flow.
--- @param spec table The screen action's request.
--- @param text string|nil The vision model's answer.
--- @param err string|nil The transport's or the provider's error.
local function finish_screen_read(flow, spec, text, err)
	if _runtime_closed or _scope_owner then return end
	if not vision_current(flow) then
		Logger.info(LOG, "Screen transcription ignored: a newer action or an edit superseded it.")
		return
	end
	_vision_flow = nil
	--- Takes down the tooltip this reading drew. A prediction asked for since then
	--- owns the tooltip: erasing its offer would leave an answer nobody can accept.
	local function take_down()
		if flow.tooltip_epoch == _request_epoch then clear_offer() end
	end
	if err then
		Logger.warn(LOG, "Vision request failed: %s", require("ai.engine.settings.error_log").describe(err))
		take_down()
		if not _is_paused() and _enabled and offer_missing_model(err, true) then return end
		show_notice(VISION_READ_FAILED_KEY, "read_failed")
		return
	end
	if _is_paused() or not _enabled then
		Logger.info(LOG, "Screen transcription dropped: the AI was paused or switched off while it ran.")
		take_down()
		return
	end
	-- The transcription is what the user's screen shows: only its size is logged.
	local screen = Vision.extract(Parser.strip_thinking(text or ""), spec.config.screen_tag)
	if not screen then
		Logger.warn(LOG, "Vision answer dropped: no %s block (%d chars).", spec.config.screen_tag, #(text or ""))
		take_down()
		show_notice(VISION_READ_FAILED_KEY, "read_failed")
		return
	end
	Logger.info(LOG, "Screen read (%d byte(s) of transcription).", #screen)
	request_screen_answers(spec, screen, take_down)
end

--- Sends a finished capture to the vision model, then deletes it.
--- @param flow table The screen flow.
--- @param spec table The screen action's request.
--- @param outcome table screen_capture outcome { status, scaled, reason }.
local function finish_capture(flow, spec, outcome)
	local capture = flow.capture
	if _runtime_closed or _scope_owner or not vision_current(flow) then
		discard_capture(capture)
		Logger.info(LOG, "Screen capture ignored: a newer action or an edit superseded it.")
		return
	end
	flow.capture = nil
	if type(outcome) ~= "table" or outcome.status ~= "ok" then
		discard_capture(capture)
		_vision_flow = nil
		if type(outcome) == "table" and outcome.status == "cancelled" then
			Logger.info(LOG, "Screen reading canceled: no region was captured.")
			return
		end
		Logger.warn(LOG, "Screen capture failed: %s%s", tostring(type(outcome) == "table" and outcome.reason or outcome),
			type(outcome) == "table" and outcome.detail ~= nil and " (" .. tostring(outcome.detail) .. ")" or "")
		show_notice(VISION_CAPTURE_FAILED_KEY, "capture_failed")
		return
	end
	if outcome.scaled ~= true and not _vision_unscaled_logged then
		_vision_unscaled_logged = true
		Logger.info(LOG, "Screenshots are sent at their full size: install ImageMagick to downscale them.")
	end
	local read_ok, image, read_status = pcall(require("core.text.engine.toml_codec.writer").read_classified, capture.path)
	if not read_ok or read_status ~= "ok" then image = nil end
	discard_capture(capture)
	if type(image) ~= "string" or image == "" then
		_vision_flow = nil
		Logger.error(LOG, "Screen capture reported success but its image is unreadable.")
		show_notice(VISION_CAPTURE_FAILED_KEY, "capture_failed")
		return
	end
	if _is_paused() or not _enabled then
		_vision_flow = nil
		Logger.info(LOG, "Screen capture dropped: the AI was paused or switched off meanwhile.")
		return
	end
	local config = spec.config
	local body = Vision.build_request(spec.target.format, {
		model = spec.model,
		system = config.read_prompt,
		text = Vision.READ_USER_TEXT,
		image = Base64.encode(image),
		mime = config.image_mime,
		max_tokens = config.read_max_tokens,
		think = spec.target.format == "ollama" and require("ai.engine.api.api_remote").ollama_think(spec.model),
	})
	if _predicting or #_suggestions > 0 then
		-- A prediction asked for during the capture gives its tooltip up here. Its
		-- withdrawal can deliver a key, a pause or a newer action: the user then no
		-- longer wants this screenshot sent.
		M.dismiss()
		if _runtime_closed or _scope_owner or not vision_current(flow) or _predicting or _is_paused() or not _enabled then
			if _vision_flow == flow then _vision_flow = nil end
			Logger.info(LOG, "Screen capture ignored: a newer action or an edit superseded it.")
			return
		end
	end
	flow.reading = true
	-- The tooltip says something is coming: reading a screen takes seconds.
	flow.tooltip_epoch = _request_epoch
	_suggestion_context = nil
	show_candidates({}, {
		model = spec.model,
		profile = spec.label,
		loading = true,
		validation_modifiers = NavigationSettings.get(),
	})
	Logger.info(LOG, "Screen captured (%d byte(s)); sending it to %s.", #image, spec.backend)
	VisionRequest.send(spec.target, body, function(text, err) finish_screen_read(flow, spec, text, err) end)
end

--- Answers what is on the screen: the llm_screen_region, llm_screen_full and
--- llm_screen_error actions. A vision model transcribes a private screenshot,
--- then the AI menu's text backend drafts the action's answers of vision.json
--- (answers, or error_answers for llm_screen_error), offered in the tooltip.
--- A new screen action supersedes the one in flight.
--- @param action string A key of VISION_ACTIONS.
--- @param value string The binding's parameter, "<backend>" or "<backend>|<model>".
--- @return boolean started True when the capture was started.
function M.read_screen(action, value)
	if _runtime_closed or _scope_owner then return false end
	local screen_action = VISION_ACTIONS[action]
	if not screen_action then error("read_screen: unknown screen action '" .. tostring(action) .. "'") end
	local mode = screen_action.mode
	-- Every refusal comes before the capture: nothing is captured for nothing.
	-- The screen is the context, so an empty typing buffer refuses nothing.
	local reason = manual_refusal()
	if reason == "empty_context" then reason = nil end
	if reason then
		Logger.info(LOG, "Screen reading refused (%s).", reason)
		show_notice(MANUAL_REFUSAL_KEYS[reason], reason)
		return false
	end
	local parsed, parse_err = Vision.parse(value)
	if not parsed then
		Logger.warn(LOG, "Screen reading refused: invalid parameter '%s' (%s).", tostring(value), parse_err)
		return false
	end
	local config = VisionRequest.config()
	if not config then return false end
	local model = Vision.resolve_model(parsed, config)
	if not model then
		Logger.info(LOG, "Screen reading refused: '%s' has no default vision model and the binding names none.",
			parsed.backend)
		show_notice(VISION_NO_MODEL_KEY, "no_model")
		return false
	end
	if not _capture_screen then
		Logger.error(LOG, "Screen reading refused: no capture surface was injected.")
		return false
	end
	--- Starts the capture once the target is resolved.
	--- @param target table|nil VisionRequest.resolve_target() output.
	--- @param target_err string|nil Why there is no target.
	--- @param flow table|nil The flow that waited for the target; nil when resolved at once.
	--- @return boolean started
	local function begin_screen_read(target, target_err, flow)
		if not target then
			if flow and _vision_flow == flow then _vision_flow = nil end
			Logger.warn(LOG, "Screen reading refused: %s.", tostring(target_err))
			show_notice(MANUAL_REFUSAL_KEYS.backend_not_ready, "backend_not_ready")
			return false
		end
		if not flow then
			M.drop_vision("superseded")
			_debounce.cancel()
			if _predicting or #_suggestions > 0 then M.dismiss() end
			flow = { generation = _vision_generation }
			_vision_flow = flow
		end
		local spec = {
			action = action,
			label = i18n.get("sg_actions." .. action),
			backend = parsed.backend,
			model = model,
			target = target,
			config = config,
			answers = config[screen_action.answers],
		}
		Logger.info(LOG, "Screen reading requested (action=%s, mode=%s, backend=%s, model=%s).",
			action, mode, parsed.backend, model)
		local started, handle, capture_err = pcall(_capture_screen, mode, config.max_image_edge, function(outcome)
			-- A capture that finished before the handle came back is taken up below.
			if not flow.capture then flow.early = outcome; return end
			finish_capture(flow, spec, outcome)
		end)
		if not started or type(handle) ~= "table" then
			if _vision_flow == flow then _vision_flow = nil end
			Logger.error(LOG, "Screen capture could not start: %s", tostring(started and capture_err or handle))
			show_notice(VISION_CAPTURE_FAILED_KEY, "capture_failed")
			return false
		end
		if type(handle.cancel) ~= "function" or type(handle.discard) ~= "function"
			or type(handle.path) ~= "string" or handle.path == "" then
			-- A handle without a cancel makes this a refused call, which pcall absorbs.
			pcall(handle.cancel)
			if _vision_flow == flow then _vision_flow = nil end
			Logger.error(LOG, "Screen capture returned no cleanup owner.")
			show_notice(VISION_CAPTURE_FAILED_KEY, "capture_failed")
			return false
		end
		flow.capture = handle
		if flow.early then finish_capture(flow, spec, flow.early) end
		return true
	end

	-- A provider exchanging its key (watsonx, Vertex AI) has no endpoint until
	-- its access token arrives: the request waits for it through the access
	-- lease, and the capture starts once the address is known, so nothing is
	-- captured for a request that is then refused
	local settled_now, accepted = false, nil
	local waiting = nil
	VisionRequest.prepare_target(parsed.backend, model, function(target, target_err)
		if waiting == nil then
			settled_now = true
			accepted = begin_screen_read(target, target_err, nil)
			return
		end
		if _runtime_closed or _scope_owner or not vision_current(waiting) then
			if _vision_flow == waiting then _vision_flow = nil end
			Logger.info(LOG, "Screen reading's access token arrived after the action was dropped.")
			return
		end
		begin_screen_read(target, target_err, waiting)
	end)
	if settled_now then return accepted end
	M.drop_vision("superseded")
	_debounce.cancel()
	if _predicting or #_suggestions > 0 then M.dismiss() end
	waiting = { generation = _vision_generation }
	_vision_flow = waiting
	Logger.info(LOG, "Screen reading waits for the access token of '%s'.", parsed.backend)
	return true
end

--- Offers the translation of a translate request's answer, or tells the user
--- it failed. The selection and the translation are the user's text: only
--- their sizes are logged.
--- @param epoch integer The offer's _request_epoch.
--- @param meta table The tooltip's metadata.
--- @param config table Decoded translate.json.
--- @param full_text string|nil The model's answer.
--- @param err string|nil The backend's error.
--- @param focus string Exact native text destination captured before selection.
local function finish_translation(epoch, meta, config, full_text, err, focus)
	local function current()
		return not _runtime_closed and _scope_owner == nil and epoch == _request_epoch
	end
	if _runtime_closed or _scope_owner then return end
	if epoch ~= _request_epoch then
		Logger.info(LOG, "Translation ignored: a newer action or an edit superseded it.")
		return
	end
	_predicting = false
	_inflight_backend = nil
	meta.loading = false
	if _is_paused() or not _enabled then
		Logger.info(LOG, "Translation dropped: the AI was paused or switched off while it ran.")
		clear_offer()
		return
	end
	local blocked = global_privacy_blocks()
	if not current() then return end
	if not blocked and focus ~= "" then
		blocked = current_focus() ~= focus
		if not current() then return end
	end
	if blocked or focus == "" then
		Logger.info(LOG, "Translation dropped: the active text field changed while it ran.")
		M.dismiss()
		return
	end
	if err then
		Logger.warn(LOG, "Translation failed: %s", require("ai.engine.settings.error_log").describe(err))
		clear_offer()
		show_notice(TRANSLATE_FAILED_KEY, "failed")
		return
	end
	local text = Translate.extract(config, Parser.strip_thinking(full_text or ""))
	if not text then
		Logger.warn(LOG, "Translation dropped: no %s block (%d chars).", config.tag, #(full_text or ""))
		clear_offer()
		show_notice(TRANSLATE_FAILED_KEY, "failed")
		return
	end
	Logger.info(LOG, "Translation on offer (%d byte(s)).", #text)
	-- Accepting it replaces the selection instead of typing at the caret.
	show_candidates({ { deletes = 0, to_type = text, replaces_selection = true } }, meta)
end

--- Translates the selection: the llm_translate_selection action. The AI menu's
--- text backend translates it into the binding's language, the translation is
--- offered as one candidate, and accepting it replaces the selection, left
--- selected as a tone step leaves it. Escape, a dismiss or typing leave the
--- text untouched; a newer trigger supersedes the one in flight.
--- @param value string The binding's parameter, "ui" or a locale code.
--- @return boolean accepted True when capture/translation workflow was accepted.
function M.translate_selection(value)
	if _runtime_closed or _scope_owner then return false end
	if not _read_selection or not _replace_selection then
		Logger.error(LOG, "Translation refused: no selection surface was injected.")
		return false
	end
	-- Checked before the selection is read: a refused request sends no copy
	-- chord. The selection is the text, so an empty typing buffer refuses nothing.
	local reason = manual_refusal()
	if reason == "empty_context" then reason = nil end
	if reason then
		Logger.info(LOG, "Translation refused (%s).", reason)
		show_notice(MANUAL_REFUSAL_KEYS[reason], reason)
		return false
	end
	if M._focused_app_excluded() then
		Logger.info(LOG, "Translation refused: the focused app is excluded from the AI.")
		return false
	end
	local data = Translation.data()
	if not data then return false end
	local config = data.config
	local target = Translate.parse(value, config, data.names)
	if not target then
		Logger.warn(LOG, "Translation refused: invalid parameter '%s'.", tostring(value))
		return false
	end
	local code = Translate.target_locale(target, config, prompt_language())
	local language = Translate.resolve_language(target, config, data.names, prompt_language())
	if not language then
		Logger.error(LOG, "Translation refused: the locale '%s' has no native name.", tostring(code))
		return false
	end
	if _is_secure_context() then
		Logger.debug(LOG, "Translation suppressed: secure field or excluded context.")
		show_notice(TEXT_TARGET_UNAVAILABLE_KEY, "text_target_unavailable")
		return false
	end
	local focus = current_focus()
	if focus == "" then
		Logger.warn(LOG, "Translation refused: the focused window cannot be identified.")
		show_notice(TEXT_TARGET_UNAVAILABLE_KEY, "text_target_unavailable")
		return false
	end
	local origin_epoch, origin_generation = _request_epoch, _tone_generation
	local function authorized() return selection_current(origin_epoch, origin_generation) end
	local completed
	local function captured(read_ok, selection, read_err, receipt)
		if not authorized() then return false end
		if current_focus() ~= focus or not authorized() then
			Logger.info(LOG, "Translation refused: focus changed while the selection was read.")
			show_notice(TEXT_TARGET_UNAVAILABLE_KEY, "text_target_unavailable")
			return false
		end
		if not read_ok or type(selection) ~= "string" or not selection:find("%S") then
			if read_ok or read_err == "no_selection" then
				Logger.info(LOG, "Translation refused: nothing is selected.")
				show_notice(TRANSLATE_NO_SELECTION_KEY, "no_selection")
			else
				Logger.warn(LOG, "Translation ignored: the selection could not be read (%s).", tostring(read_err))
			end
			return false
		end
		local backend, backend_target, model, runtime_response = M.resolve_backend()
		if not backend then
			Logger.info(LOG, "Translation refused (backend_not_ready).")
			show_notice(MANUAL_REFUSAL_KEYS.backend_not_ready, "backend_not_ready")
			return false
		end
		-- One offer at a time: a screen reading in flight would replace this one,
		-- and a tone step would rewrite the text being translated.
		M.drop_vision("superseded")
		M.drop_tone("superseded")
		local epoch, meta = open_offer(TRANSLATE_ACTION, i18n.get("sg_actions." .. TRANSLATE_ACTION), model, focus, true)
		_suggestion_context.selection_receipt = receipt
		local messages = {
			{ role = "system", content = Translate.system_prompt(config, language) },
			{ role = "user", content = Translate.user_text(config, selection) },
		}
		Logger.info(LOG, "Sending translation (backend=%s, model=%s, target=%s, %d byte(s)).",
			M.get_backend(), model, code, #selection)
		send_checked(epoch, "Translation", function()
			local observed_focus = current_focus()
			if _runtime_closed or _scope_owner or epoch ~= _request_epoch then return end
			if observed_focus ~= focus then
				Logger.info(LOG, "Translation request dropped: the active text field changed before it was sent.")
				_predicting = false
				clear_offer()
				return
			end
			_inflight_backend = backend
			local terminal_seen = false
			local dispatched = backend.chat(backend_target, model, messages,
				offer_request_opts(config.max_tokens, nil, runtime_response), nil,
				function(full_text, err)
					terminal_seen = true
					finish_translation(epoch, meta, config, full_text, err, focus)
				end)
			-- A backend refuses admission while its earlier transport still settles;
			-- nothing will then answer this offer, so it retires its own loading state.
			if dispatched == false and not terminal_seen and epoch == _request_epoch
				and not _runtime_closed and not _scope_owner then
				_inflight_backend = nil
				_predicting = false
				meta.loading = false
				Logger.warn(LOG, "Translation could not be dispatched: backend unavailable.")
				clear_offer()
			end
		end)
		return true
	end
	local accepted = _read_selection(focus, authorized, function(...) completed = captured(...) end)
	return accepted == true and completed ~= false
end

--- Sends the test sample straight to the active backend, with the active prompt
--- and the test's own high temperature: the same sample at the low generation
--- temperature repeats one answer, which proves nothing. Nothing here reads a
--- cache. A candidate offer would be a text the user could accept into the focused
--- document, so none is opened and no engine state changes.
--- @param sample string
--- @param on_text function Receives the answer.
--- @param on_fail function Receives the failure.
function M._send_test_prediction(sample, on_text, on_fail)
	local backend, target, model, runtime_response = M.resolve_backend()
	if not backend then error("the backend is not ready", 0) end
	local profile = ProfileSettings.resolve(model)
	if not profile then error("the prediction profile catalogue is unavailable", 0) end
	local params = PromptBuilder.build_params(sample, {
		max_words = Settings.get(require("settings.engine.keys").LEAF.MAX_WORDS),
		min_words = Settings.get(require("settings.engine.keys").LEAF.MIN_WORDS),
		num_predictions = 1,
		temperature = HttpBridge.TEST_PREDICTION_TEMPERATURE,
		auto_raise_temp = false,
		language = prompt_language(),
		context_window_chars = max_context_chars(),
	})
	local system_prompt = resolve_system_prompt(profile, params, 1)
	if type(system_prompt) ~= "string" then error("the active prompt has no usable system prompt", 0) end
	local request = offer_request_opts(params.max_tokens, nil, runtime_response)
	request.temperature = HttpBridge.TEST_PREDICTION_TEMPERATURE
	backend.chat(target, model, PromptBuilder.build_messages(system_prompt, params.context, params.context_tail),
		request, nil,
		function(full_text, err)
			if err then return on_fail(err) end
			on_text(Parser.strip_thinking(full_text or ""))
		end)
end

--- The AI menu's « Test a prediction »: one prediction on a sample context, showing
--- the answer or why it could not run (ai/engine/prediction/test_prediction.lua).
--- @return boolean sent True when the request left.
function M.test_prediction()
	-- A field, not a local: this chunk is at Lua's limit of 200 locals.
	if not M._test_prediction then
		M._test_prediction = require("ai.engine.prediction.test_prediction").new({
			text = function(key) return i18n.get(key) end,
			refusal = function()
				-- A sample is sent, so an empty typing buffer refuses nothing.
				local reason = manual_refusal()
				if reason == "empty_context" then reason = nil end
				if not reason and not M.resolve_backend() then reason = "backend_not_ready" end
				return reason and MANUAL_REFUSAL_KEYS[reason] or nil
			end,
			may_publish = function()
				return not _runtime_closed and not _scope_owner and _enabled == true and not _is_paused()
			end,
			send = M._send_test_prediction,
			now_ms = function() return _clock_ms() end,
			show = function(text)
				if not _notify then
					Logger.error(LOG, "No notice surface injected: the test prediction is only logged.")
				elseif _notify(text) ~= true then
					Logger.warn(LOG, "A test prediction notice was not shown.")
				end
			end,
			info = function(fmt, ...) Logger.info(LOG, fmt, ...) end,
			warn = function(fmt, id, reason)
				Logger.warn(LOG, fmt, id, require("ai.engine.settings.error_log").describe(reason))
			end,
		})
	end
	return M._test_prediction.run()
end

--- Fills the {1}, {2}… of a translated template with plain values: a value is
--- data, never a pattern replacement.
--- @param template string
--- @param args table Array of values.
--- @return string
local function fill_args(template, args)
	return (template:gsub("{(%d+)}", function(index)
		local value = args[tonumber(index)]
		if value == nil then return nil end
		return tostring(value)
	end))
end

--- The focused window's application name and title, "" when unknown. Both are
--- private: sent in the agent's prompt, never logged.
--- @return table { app, title }
local function focused_window()
	if not _focused_window then return { app = "", title = "" } end
	local ok, info = pcall(_focused_window)
	if not ok or type(info) ~= "table" then return { app = "", title = "" } end
	return {
		app = type(info.app) == "string" and info.app or "",
		title = type(info.title) == "string" and info.title or "",
	}
end

--- Counts the code points of a UTF-8 text.
--- @param text string
--- @return integer
local function code_points(text)
	local _, count = text:gsub("[%z\1-\127\194-\244][\128-\191]*", "")
	return count
end

--- The state a Jev System 1 reads: the application, then the sentence.
--- @param app string The focused application, "" when unknown.
--- @param sentence string
--- @return string
local function jev_state(app, sentence)
	return "App: " .. app .. "\nText: " .. sentence
end

--- The System 1 transport: triages one sentence. A chat backend reads the
--- triage prompt; a Jev System 1 (a decisions provider, or a TypeSafe model
--- through Backboard: chat.decision) answers the typed question of
--- agent.jev_questions() instead. A new backend kind plugs in here and nowhere
--- else. on_done(triage, err) is called once, unless the request is withdrawn
--- (drop_agent_triage).
--- @param chat table AgentSettings.chat_target() output.
--- @param config table Decoded agent.json.
--- @param sentence string The sentence being typed.
--- @param ctx table { app, tools }
--- @param on_done function
local function system1_transport(chat, config, sentence, ctx, on_done)
	if chat.decision then
		chat.module.decide(chat.target, jev_state(ctx.app, sentence), Agent.jev_questions(config),
			function(answers, err)
				if err then on_done(nil, err) return end
				on_done(Agent.parse_jev_answers(config, answers), nil)
			end)
		return
	end
	local messages = {
		{ role = "system", content = Agent.system1_prompt(config, ctx) },
		{ role = "user", content = sentence },
	}
	chat.module.chat(chat.target, chat.model, messages, offer_request_opts(config.system1.max_tokens, true, chat.runtime_response), nil,
		function(full_text, err)
			if err then on_done(nil, err) return end
			on_done(Agent.parse_system1(config, Parser.strip_thinking(full_text or "")), nil)
		end)
end

--- Sends one System 2 request for actions. A new backend kind plugs in here
--- and nowhere else. on_done(raw, err) is called once, unless the request is
--- cancelled.
--- @param chat table AgentSettings.chat_target() output.
--- @param payload table { system, user, max_tokens }
--- @param on_done function
local function send_system2(chat, payload, on_done)
	chat.module.chat(chat.target, chat.model, {
		{ role = "system", content = payload.system },
		{ role = "user", content = payload.user },
	}, offer_request_opts(payload.max_tokens, true, chat.runtime_response), nil, on_done)
end

--- The System 2 transport of an offer the user asked for: its backend is the
--- offer's, so dismissing the offer cancels it.
--- @param chat table AgentSettings.chat_target() output.
--- @param payload table { system, user, max_tokens }
--- @param on_done function
local function system2_transport(chat, payload, on_done)
	_inflight_backend = chat.module
	send_system2(chat, payload, on_done)
end

--- Tells the user why an agent action cannot run, if it cannot: the pause, the
--- AI switch (nothing of the AI runs while it is off, the manual agent
--- included, and the picker greys these actions), then the agent's mode. The
--- agent still uses no backend of the AI menu: only its switch refuses here.
--- @param what string What the log names the action.
--- @return boolean refused
local function agent_refused(what)
	-- The order of the refusals is the shared plan's (request_plan/agent.lua).
	-- The mode is read only once the pause and the AI switch passed, as before.
	local facts = { paused = _is_paused() == true, ai_enabled = _enabled == true, mode = AgentPlan.MODE_ACTION }
	local decision = AgentPlan.admit(facts)
	if decision.allowed then
		facts.mode = AgentSettings.get_mode()
		decision = AgentPlan.admit(facts)
	end
	if decision.allowed then return false end
	if decision.step == "paused" then
		Logger.info(LOG, "%s refused (paused).", what)
		show_notice(MANUAL_REFUSAL_KEYS.paused, "paused")
	elseif decision.step == "ai_off" then
		Logger.info(LOG, "%s refused: the AI is off.", what)
		show_notice(MANUAL_REFUSAL_KEYS.disabled, "disabled")
	else
		Logger.info(LOG, "%s refused: the agent is off.", what)
		show_notice(AGENT_KEYS.off, "agent_off")
	end
	return true
end


--- Captures the original managed view before a model/origin reader can reenter.
--- @param system string Existing agent system identity.
--- @return table|nil chat
--- @return string|nil reason
local function owned_chat_target(system)
	local receipt = M.capture_runtime_response()
	local chat, reason = AgentSettings.chat_target(system)
	if chat and chat.kind == "ollama" then
		if not M.runtime_response_current(receipt, chat.target) then return nil, "runtime_source_changed" end
		chat.runtime_response = receipt
	end
	return chat, reason
end

--- System 2's chat target and agent.json, or nil after telling the user why:
--- off, no model, a provider without a stored key or that cannot chat all
--- mean that no System 2 is configured.
--- @param what string What the log names the action.
--- @return table|nil chat, table|nil config
local function system2_chat(what)
	local config = AgentSettings.config()
	if not config then return nil end
	local chat, reason = owned_chat_target("system2")
	if chat then return chat, config end
	if reason == "off" or reason == "no_model" then
		Logger.info(LOG, "%s refused: no System 2 is configured (%s).", what, reason)
	else
		Logger.warn(LOG, "%s refused: System 2 cannot answer (%s).", what, tostring(reason))
	end
	show_notice(AGENT_KEYS.no_system2, "no_system2")
	return nil
end

--- Carries out an accepted action and tells the user how it went.
--- @param config table Decoded agent.json.
--- @param action table A validated action.
--- @return boolean accepted Always true: the connector owns the outcome.
local function run_connector(config, action)
	Logger.info(LOG, "Agent action accepted: %s.", action.type)
	AgentConnectors.run(config, action, function(ok, reason)
		if ok then
			Logger.info(LOG, "Agent %s action done.", action.type)
			local arg = action.type == "shortcut" and action.name or action.title
			announce(fill_args(i18n.get(AGENT_DONE_KEYS[action.type]), { arg }), "agent " .. action.type .. " done")
			return
		end
		Logger.error(LOG, "Agent %s action failed: %s", action.type, tostring(reason))
		show_notice(AGENT_KEYS.connector_failed, "connector_failed")
	end)
	return true
end

--- Reads the actions of a System 2 answer and logs the refused ones.
--- @param config table Decoded agent.json.
--- @param tools table The tool names the request offered.
--- @param full_text string|nil The model's answer.
--- @return table|nil actions Nil when the answer holds no readable block.
--- @return table rejected
local function read_actions(config, tools, full_text)
	local actions, rejected = Agent.parse_actions(config, Parser.strip_thinking(full_text or ""), Json.decode_lossless,
		{ tools = tools, is_null = Json.is_null })
	-- The reasons name fields and rules, never the user's text.
	for _, reason in ipairs(rejected) do Logger.info(LOG, "Agent action refused: %s.", tostring(reason)) end
	if not actions then
		Logger.warn(LOG, "Agent answer dropped: no readable %s block (%d chars).", config.system2.tag, #(full_text or ""))
	end
	return actions, rejected
end

--- Shows validated actions as the tooltip's candidates, each accepted on its own.
--- @param meta table The tooltip's metadata.
--- @param config table Decoded agent.json.
--- @param actions table Validated actions.
--- @param rejected table The refused ones' reasons, for the log.
local function offer_actions(meta, config, actions, rejected)
	local candidates = {}
	for index, action in ipairs(actions) do
		local key, args = Agent.label(action)
		candidates[index] = {
			deletes = 0,
			to_type = fill_args(i18n.get(key), args),
			-- Accepting runs the connector; nothing is typed.
			on_accept = function() return run_connector(config, action) end,
		}
	end
	Logger.info(LOG, "Agent actions on offer: %d (%d refused).", #candidates, #rejected)
	show_candidates(candidates, meta)
end

--- Offers the actions of a System 2 answer the user asked for, or tells the
--- user why none is offered.
--- @param epoch integer The offer's _request_epoch.
--- @param meta table The tooltip's metadata.
--- @param config table Decoded agent.json.
--- @param tools table The tool names the request offered.
--- @param full_text string|nil The model's answer.
--- @param err string|nil The backend's error.
local function finish_agent(epoch, meta, config, tools, full_text, err)
	if _runtime_closed or _scope_owner then return end
	if epoch ~= _request_epoch then
		Logger.info(LOG, "Agent answer ignored: a newer action or an edit superseded it.")
		return
	end
	_predicting = false
	_inflight_backend = nil
	meta.loading = false
	local function fail(key, reason)
		clear_offer()
		show_notice(key, reason)
	end
	if _is_paused() then
		Logger.info(LOG, "Agent answer dropped: Ergoptia was paused while it ran.")
		clear_offer()
		return
	end
	if err then
		Logger.warn(LOG, "Agent request failed: %s", require("ai.engine.settings.error_log").describe(err))
		clear_offer()
		if offer_missing_model(err, false) then return end
		return fail(AGENT_KEYS.failed, "failed")
	end
	local actions, rejected = read_actions(config, tools, full_text)
	if not actions then return fail(AGENT_KEYS.failed, "failed") end
	if #actions == 0 then
		Logger.info(LOG, "Agent answer holds no action.")
		return fail(AGENT_KEYS.no_action, "no_action")
	end
	offer_actions(meta, config, actions, rejected)
end

--- The System 2 request for a text: its prompt with the local context, and
--- the text as the user turn.
--- @param source string "selection", "command" or "typing".
--- @param text string The source text.
--- @param config table Decoded agent.json.
--- @param window table { app, title }
--- @param tools table The tool names offered.
--- @return table payload { system, user, max_tokens }
local function system2_payload(source, text, config, window, tools)
	local time = AgentSettings.time_context(_now())
	local ok_zone, zone = pcall(_timezone)
	local ctx = {
		source = source, app = window.app, window = window.title, now = time.now, weekday = time.weekday,
		timezone = (ok_zone and type(zone) == "string" and zone ~= "") and zone or UNKNOWN_TIMEZONE,
		language = prompt_language(), tools = tools,
	}
	return {
		system = Agent.system2_prompt(config, ctx),
		user = Agent.system2_user_text(config, text),
		max_tokens = config.system2.max_tokens,
	}
end

--- Asks System 2 for the actions a text the user handed over implies and
--- offers them in the tooltip, each accepted on its own. A newer action,
--- typing or Escape supersede it; a stale answer is dropped.
--- @param source string "selection" or "command".
--- @param text string The source text.
--- @param opts table { chat, config, window?, focus? } focus is the field the
---   request was made from, when a dialog of ours took the focus since.
--- @return boolean requested
local function run_agent(source, text, opts)
	local config, chat = opts.config, opts.chat
	local window = opts.window or focused_window()
	local tools = AgentConnectors.tools(config)
	local payload = system2_payload(source, text, config, window, tools)
	local action = source == "selection" and AGENT_SELECTION_ACTION or AGENT_COMMAND_ACTION
	-- One offer at a time: a screen reading or a tone step in flight would
	-- replace or rewrite what the actions are made from.
	M.drop_vision("superseded")
	M.drop_tone("superseded")
	local epoch, meta = open_offer(action, i18n.get("sg_actions." .. action), chat.model, opts.focus or current_focus(), true)
	_suggestion_context.agent = { source = source, config = config }
	-- The text, the window and the answer are the user's: only sizes are logged.
	Logger.info(LOG, "Sending agent request (source=%s, backend=%s, model=%s, %d byte(s), %d tool(s)).",
		source, chat.backend, chat.model, #text, #tools)
	send_checked(epoch, "Agent request", function()
		system2_transport(chat, payload, function(full_text, err)
			finish_agent(epoch, meta, config, tools, full_text, err)
		end)
	end)
	return true
end

--- "What can I do with this?": the llm_agent_selection action. System 2 reads
--- the selection and its actions are offered in the tooltip.
--- @return boolean requested True when the request was started.
function M.agent_selection()
	if _runtime_closed or _scope_owner then return false end
	if not _read_selection then
		Logger.error(LOG, "Agent selection refused: no selection surface was injected.")
		return false
	end
	-- Checked before the selection is read: a refused request sends no copy chord.
	if agent_refused("Agent selection") then return false end
	local chat, config = system2_chat("Agent selection")
	if not chat then return false end
	if _is_secure_context() then
		Logger.debug(LOG, "Agent selection suppressed: secure field or excluded context.")
		return false
	end
	local window = focused_window()
	local focus, origin_epoch, origin_generation = current_focus(), _request_epoch, _tone_generation
	local function authorized() return selection_current(origin_epoch, origin_generation) end
	local completed
	local function captured(read_ok, selection, read_err)
		if not authorized() then return false end
		if not read_ok or type(selection) ~= "string" or not selection:find("%S") then
			if read_ok or read_err == "no_selection" then
				Logger.info(LOG, "Agent selection refused: nothing is selected.")
				show_notice(AGENT_KEYS.no_selection, "no_selection")
			else
				Logger.warn(LOG, "Agent selection ignored: the selection could not be read (%s).", tostring(read_err))
			end
			return false
		end
		return run_agent("selection", selection, { chat = chat, config = config, window = window })
	end
	local accepted = _read_selection(focus, authorized, function(...) completed = captured(...) end)
	return accepted == true and completed ~= false
end

--- The llm_agent_command action: System 2 reads a command the user types in a
--- dialog. Cancelling it, or confirming nothing, does nothing. The dialog never
--- blocks the daemon: the emulation and the hotstrings type in its field.
--- @return boolean opened True when the dialog opened; the request follows its answer.
function M.agent_command()
	if _runtime_closed or _scope_owner then return false end
	if not _ask_text then
		Logger.error(LOG, "Agent command refused: no text dialog was injected.")
		return false
	end
	if agent_refused("Agent command") then return false end
	if not system2_chat("Agent command") then return false end
	if _is_secure_context() then
		Logger.debug(LOG, "Agent command suppressed: secure field or excluded context.")
		return false
	end
	if _agent_command then
		Logger.info(LOG, "Agent command ignored: its dialog is already open.")
		return false
	end
	-- Read before the dialog takes the focus: the context is where the user was.
	local dialog = { window = focused_window(), focus = current_focus() }
	_agent_command = dialog
	local ok, opened = pcall(_ask_text, i18n.get("dialog.agent.command_title"), i18n.get("dialog.agent.command_prompt"),
		function(text)
			if _agent_command ~= dialog then return end
			_agent_command = nil
			if _runtime_closed or _scope_owner then return end
			if type(text) ~= "string" or not text:find("%S") then
				Logger.info(LOG, "Agent command canceled: nothing was typed.")
				return
			end
			-- The pause, the AI menu and System 2 may have changed while the user typed.
			if agent_refused("Agent command") then return end
			local current_chat, current_config = system2_chat("Agent command")
			if not current_chat then return end
			run_agent("command", text, { chat = current_chat, config = current_config,
				window = dialog.window, focus = dialog.focus })
		end)
	if ok and opened == true then return true end
	if _agent_command == dialog then _agent_command = nil end
	if not ok then Logger.error(LOG, "Agent command dialog failed: %s", tostring(opened)) end
	return false
end

--- Changes the agent's mode, from the menu or the toggle action. The automatic
--- mode needs a System 1 and a System 2 that can answer (configured, and a
--- stored key for a provider): without them it is refused with a notice and
--- the mode stays as it was.
--- @param mode string "off", "action" or "auto"
--- @return boolean applied
function M.set_agent_mode(mode)
	if _runtime_closed or _scope_owner then return false end
	if mode == "auto" then
		local system1, reason1 = owned_chat_target("system1")
		if not system1 then
			Logger.info(LOG, "Automatic agent refused: System 1 cannot answer (%s).", tostring(reason1))
			show_notice(AGENT_KEYS.no_system1, "no_system1")
			return false
		end
		local system2, reason2 = owned_chat_target("system2")
		if not system2 then
			Logger.info(LOG, "Automatic agent refused: System 2 cannot answer (%s).", tostring(reason2))
			show_notice(AGENT_KEYS.no_system2, "no_system2")
			return false
		end
	end
	local previous = AgentSettings.get_mode()
	if previous == mode then return true end
	if not AgentSettings.set_mode(mode) then return false end
	if mode ~= "auto" then M.drop_agent_triage("automatic mode off") end
	if mode == "auto" then
		announce(i18n.get(AGENT_KEYS.auto_on), "agent auto on")
	elseif previous == "auto" then
		announce(i18n.get(AGENT_KEYS.auto_off), "agent auto off")
	end
	return true
end

--- The llm_agent_auto_toggle action: the automatic mode on or off ("auto" <->
--- "action"; from "off" it turns the automatic mode on).
--- @return boolean changed
function M.toggle_agent_auto()
	if _runtime_closed or _scope_owner then return false end
	local changed = M.set_agent_mode(AgentSettings.get_mode() == "auto" and "action" or "auto")
	-- A binding changes the mode outside the menu: the tray's agent rows are
	-- redrawn, as Windows rebuilds its tray after the commit (LLM_Agent_RefreshTray).
	if changed == true and _observers.agent_mode then
		local ok, err = pcall(_observers.agent_mode, AgentSettings.get_mode())
		if not ok then Logger.warn(LOG, "Agent mode observer failed: %s", tostring(err)) end
	end
	return changed
end

--- The application the user last typed in, for the menu's exclusion row.
--- @return string|nil
function M.get_agent_last_app()
	return _agent_last_app
end

--- Withdraws the automatic mode's pause, its wait for a backend and its
--- request in flight (the triage, or System 2's), if any, and makes any answer
--- to come stale. Called on every keystroke, so it logs only when a request
--- was actually in flight.
--- @param reason string What the log names the cause.
function M.drop_agent_triage(reason)
	_agent_generation = _agent_generation + 1
	if _agent_timer then
		local timer = _agent_timer
		_agent_timer = nil
		_debounce.retire(timer)
	end
	local triage = _agent_triage
	if not triage then return end
	_agent_triage = nil
	if triage.chat.module.cancel() ~= true then Logger.error(LOG, "The agent's request could not be withdrawn.") end
	Logger.info(LOG, "Agent request withdrawn (%s).", tostring(reason))
end

--- Reports whether the automatic agent must stay away: live mode, a screen
--- reading, a tone step, a pause, another mode, or an offer in flight or on
--- screen that is not typing's own automatic prediction. That prediction does
--- not block it: it comes before the agent's pause is over, and the agent's
--- actions replace it when they arrive. The AI menu's switch off disarms the
--- automatic mode altogether, as on macOS and Windows: nothing of the AI runs.
--- @return boolean
local function agent_blocked()
	local offer = _predicting or #_suggestions > 0
	local automatic_prediction = _suggestion_context ~= nil and _suggestion_context.automatic == true
	local facts = { mode = AgentPlan.MODE_AUTO, paused = _is_paused() == true, ai_enabled = _enabled == true,
		live = _live ~= nil, ai_busy = offer and not automatic_prediction, vision = _vision_flow ~= nil,
		hotstring_preview = false, focus_blocked = false }
	-- The order of the blockers is the shared plan's (request_plan/agent.lua). The
	-- mode is read last, as before: an invalid stored mode is reported only when
	-- nothing else already blocked.
	if AgentPlan.auto_blocker(facts) ~= nil then return true end
	facts.mode = AgentSettings.get_mode()
	return AgentPlan.auto_blocker(facts) ~= nil
end

--- Remembers a triaged sentence, forgetting the oldest beyond the memory.
--- @param sentence string
local function remember_triaged(sentence)
	_agent_triaged[#_agent_triaged + 1] = sentence
	if #_agent_triaged > AGENT_TRIAGED_MEMORY then table.remove(_agent_triaged, 1) end
end

--- Reports whether a sentence was already triaged.
--- @param sentence string
--- @return boolean
local function already_triaged(sentence)
	for _, seen in ipairs(_agent_triaged) do if seen == sentence then return true end end
	return false
end

--- Sends one request of the automatic mode once its backend is free and its
--- minimum interval has passed. The backends serve one request at a time, and
--- the automatic prediction usually holds the same one when the pause ends:
--- sending would cancel it, so the agent waits on its own timer, which the
--- next keystroke withdraws (drop_agent_triage).
--- @param generation integer The keystroke generation the request belongs to.
--- @param chat table The system's chat target.
--- @param what string What the log names the request.
--- @param send function Called when the request may go.
local function send_when_free(generation, chat, what, send)
	if _runtime_closed or _scope_owner or generation ~= _agent_generation then return end
	local interval = TriggerSettings.get(require("settings.engine.keys").LEAF.MIN_REQUEST_INTERVAL_MS)
	local verdict = _debounce.plan:on_dispatch({ explicit = false }, _clock_ms())[1]
	local wait_ms = verdict.action == "defer" and verdict.delay_ms or 0
	local busy = type(chat.module.is_active) == "function" and chat.module.is_active() == true
	if wait_ms > 0 or busy then
		if not _debounce.drain_retired() or _runtime_closed or _scope_owner or generation ~= _agent_generation then return end
		local delay_ms = math.max(wait_ms, busy and math.max(interval, _debounce.busy_recheck_ms) or 0)
		Logger.debug(LOG, "%s waits %d ms for its backend.", what, delay_ms)
		local timer, cancel_timer, fired_early
		cancel_timer = _scheduler.cancel
		timer = _scheduler.after(delay_ms / 1000, function()
			if timer == nil then fired_early = true; return end
			if _agent_timer ~= timer then
				_debounce.retire(timer)
				return
			end
			_agent_timer = nil
			_debounce.retire(timer)
			send_when_free(generation, chat, what, send)
		end)
		_debounce.own(timer, cancel_timer)
		_agent_timer = timer
		if fired_early or type(_agent_timer) ~= "table" or _agent_timer.armed ~= true then
			if _agent_timer then _debounce.retire(_agent_timer) end
			_agent_timer = nil
			Logger.error(LOG, "%s could not wait for its backend: timer unavailable.", what)
		end
		return
	end
	_debounce.plan:on_sent(_clock_ms())
	send()
end

--- Asks System 2 for the actions of the sentence System 1 flagged, showing
--- nothing meanwhile. The actions are offered only if they arrive for the same
--- sentence (no keystroke since) while nothing but typing's automatic
--- prediction has the screen: they replace that prediction. The automatic
--- mode stays silent otherwise: the user asked for nothing.
--- @param generation integer The keystroke generation of the sentence.
--- @param sentence string
--- @param opts table { chat, config, window, tools, auto = { app, intent } }
local function auto_system2(generation, sentence, opts)
	local chat, config, tools = opts.chat, opts.config, opts.tools
	local payload = system2_payload("typing", sentence, config, opts.window, tools)
	send_when_free(generation, chat, "Agent request", function()
		if agent_blocked() then
			Logger.info(LOG, "Agent request not sent: another tooltip or request has the screen.")
			return
		end
		local state = { chat = chat }
		_agent_triage = state
		-- The sentence, the window and the answer are the user's: only sizes are logged.
		Logger.info(LOG, "Sending agent request (source=typing, backend=%s, model=%s, %d byte(s), %d tool(s)).",
			chat.backend, chat.model, #sentence, #tools)
		send_system2(chat, payload, function(full_text, err)
			if _runtime_closed or _scope_owner then return end
			if _agent_triage ~= state or generation ~= _agent_generation then
				Logger.info(LOG, "Agent answer ignored: typing superseded it.")
				return
			end
			_agent_triage = nil
			if err then
				if not _is_paused() then LocalModelOffer.handle(err, { automatic = true }) end
				Logger.warn(LOG, "Agent request failed: %s", require("ai.engine.settings.error_log").describe(err))
				return
			end
			if agent_blocked() then
				Logger.info(LOG, "Agent actions not shown: another tooltip or request has the screen.")
				return
			end
			local actions, rejected = read_actions(config, tools, full_text)
			if not actions then return end
			if #actions == 0 then
				Logger.info(LOG, "Agent answer holds no action.")
				return
			end
			if _predicting or #_suggestions > 0 then
				Logger.info(LOG, "Agent actions replace the automatic prediction.")
			end
			-- open_offer withdraws the prediction on screen, pending or in flight.
			local _, meta = open_offer(AGENT_AUTO_ACTION, i18n.get("menu.agent.title"), chat.model, current_focus())
			_suggestion_context.app_id = opts.auto.app
			_suggestion_context.agent = { source = "typing", auto = opts.auto, config = config }
			_predicting = false
			meta.loading = false
			offer_actions(meta, config, actions, rejected)
		end)
	end)
end

--- The automatic mode's pause elapsed: triages the current sentence with
--- System 1 and, above the learnt threshold of its intent in this application,
--- asks System 2 for the actions.
--- @param generation integer The keystroke generation the pause belongs to.
--- @param buffer string The typing buffer.
--- @param app string|nil The application typed in.
local function agent_pause_elapsed(generation, buffer, app)
	if _runtime_closed or _scope_owner or generation ~= _agent_generation or agent_blocked() then return end
	if AgentSettings.is_app_disabled(app) then
		Logger.debug(LOG, "Agent triage skipped: the application is excluded.")
		return
	end
	local config = AgentSettings.config()
	if not config then return end
	-- Trimmed: a space typed after the sentence does not make it a new one.
	local sentence = require("core.text.engine.utils_core").trim(Rewrite.sentence_span(buffer))
	if AgentPlan.triage_skip({ chars = code_points(sentence), min_chars = config.system1.min_chars,
		already_triaged = already_triaged(sentence) }) ~= nil then return end
	if _is_secure_context() then
		Logger.debug(LOG, "Agent triage suppressed: secure field or excluded context.")
		return
	end
	local system1, reason1 = owned_chat_target("system1")
	local system2, reason2 = owned_chat_target("system2")
	if not system1 or not system2 then
		Logger.debug(LOG, "Agent triage skipped: System 1 (%s) or System 2 (%s) cannot answer.",
			tostring(reason1 or "ready"), tostring(reason2 or "ready"))
		return
	end
	local window = focused_window()
	local tools = AgentConnectors.tools(config)
	send_when_free(generation, system1, "Agent triage", function()
		if agent_blocked() then
			Logger.info(LOG, "Agent triage not sent: another tooltip or request has the screen.")
			return
		end
		remember_triaged(sentence)
		local triage_state = { chat = system1 }
		_agent_triage = triage_state
		Logger.info(LOG, "Agent triage sent (backend=%s, model=%s, %s, %d char(s)).", system1.backend,
			system1.model, system1.decision and "Jev decision" or "chat", code_points(sentence))
		system1_transport(system1, config, sentence, { app = window.app, tools = tools }, function(triage, err)
			if _runtime_closed or _scope_owner then return end
			if _agent_triage ~= triage_state or generation ~= _agent_generation then
				Logger.info(LOG, "Agent triage ignored: typing superseded it.")
				return
			end
			_agent_triage = nil
			if err then
				if not _is_paused() then LocalModelOffer.handle(err, { automatic = true }) end
				Logger.warn(LOG, "Agent triage failed: %s", require("ai.engine.settings.error_log").describe(err))
				return
			end
			if not triage then
				Logger.info(LOG, "Agent triage unreadable.")
				return
			end
			local threshold = AgentLearning.threshold(config, app, triage.intent)
			if not Agent.should_act(triage, threshold) then
				Logger.info(LOG, "Agent triage: %s at %.2f, below %.2f.", triage.intent, triage.probability, threshold)
				return
			end
			if agent_blocked() then
				Logger.info(LOG, "Agent triage not followed: another tooltip or request has the screen.")
				return
			end
			Logger.info(LOG, "Agent triage: %s at %.2f (threshold %.2f); asking System 2.", triage.intent,
				triage.probability, threshold)
			auto_system2(generation, sentence, { chat = system2, config = config, window = window, tools = tools,
				auto = { app = app, intent = triage.intent } })
		end)
	end)
end

--- Arms the automatic mode's pause after a keystroke. Nothing while live mode
--- runs or a hotstring preview is on screen: on_hotstring_expired re-arms it.
--- @param buffer string The typing buffer.
--- @param output_context table|nil { app_id, hotstring_preview_visible }
arm_agent = function(buffer, output_context)
	local app = type(output_context) == "table" and output_context.app_id or nil
	if type(app) == "string" and app ~= "" then _agent_last_app = app end
	if _live or type(buffer) ~= "string" or buffer == "" then return end
	if type(output_context) == "table" and output_context.hotstring_preview_visible == true then return end
	if AgentSettings.get_mode() ~= "auto" then return end
	-- The AI switched off disarms the automatic mode: no pause timer is armed,
	-- and the switch-on re-arms it with the next keystroke.
	if not _enabled then return end
	local config = AgentSettings.config()
	if not config then return end
	if _agent_timer then
		local previous = _agent_timer
		_agent_timer = nil
		_debounce.retire(previous)
	end
	if not _debounce.drain_retired() or _runtime_closed or _scope_owner then return end
	local generation = _agent_generation
	local timer, cancel_timer, fired_early
	cancel_timer = _scheduler.cancel
	timer = _scheduler.after(config.system1.pause_ms / 1000, function()
		if timer == nil then fired_early = true; return end
		if _agent_timer ~= timer then
			_debounce.retire(timer)
			return
		end
		_agent_timer = nil
		_debounce.retire(timer)
		agent_pause_elapsed(generation, buffer, app)
	end)
	_debounce.own(timer, cancel_timer)
	_agent_timer = timer
	if fired_early or type(_agent_timer) ~= "table" or _agent_timer.armed ~= true then
		if _agent_timer then _debounce.retire(_agent_timer) end
		_agent_timer = nil
		Logger.error(LOG, "The agent's typing pause could not be armed: timer unavailable.")
	end
end

--- Cancels pending and in-flight work and shows nothing, leaving the hotstring
--- buffer alone. For edits the caller has already applied to that buffer:
--- Backspace and Escape update it precisely, and a reset here undid the edit.
function M.withdraw(resync_owner)
	if _scope_owner then return false end
	_debounce.cancel()
	-- Backspace, Escape, a desync or a blocked capture: the selection a tone
	-- step was about to rewrite may be gone, and Escape cancels a screen action.
	M.drop_tone("withdrawn")
	M.drop_vision("withdrawn")
	M.drop_agent_triage("withdrawn")
	M.dismiss(resync_owner)
	-- An empty matcher retires the typing context as well as its offer. Retained
	-- text must keep its original target even if a fresh focus query now succeeds.
	if _context and _context:text() == "" then
		_buffer_focus = nil
	end
end


--- Cancels pending/in-flight work and discards the current engine buffer.
function M.cancel()
	if _scope_owner then return false end
	-- Only the one reset bracketed by this enable dialog's native restoration
	-- may continue its unchanged receipt. Every other cancellation still revokes it.
	if _enable_modal_resync_owner then _enable_modal_resync_owner.claim() end
	if retire_runtime_request and not retire_runtime_request() then return false end
	_enable_generation = _enable_generation + 1
	if _enable_admission and _enable_admission.cancel() ~= true then return false end
	M.withdraw(_modal_resync_owner)
	if _engine and type(_engine.reset) == "function" then _engine:reset() end
	_buffer_focus = nil
end

--- Dismisses in-flight and visible suggestions without changing the buffer.
function M.dismiss(resync_owner)
	if _scope_owner then return false end
	-- An automatic suggestion on screen that goes without acceptance (Escape,
	-- typing over it) raises its intent's threshold in that application.
	local agent = _suggestion_context and _suggestion_context.agent or nil
	if agent and agent.auto and #_suggestions > 0 then
		AgentLearning.record(agent.config, agent.auto.app, agent.auto.intent, false)
	end
	advance_request_epoch(resync_owner)
	local retired_epoch, timer = _request_epoch, _rate_timer
	local backend = _predicting and _inflight_backend or nil
	_rate_timer, _inflight_backend, _predicting = nil, nil, false
	-- Native cancellation can dispatch another user action synchronously. Detach
	-- the old state first, then leave any successor request and offer untouched.
	clear_offer(true)
	if timer then _debounce.retire(timer) end
	if backend then
		local ok, cancelled = pcall(backend.cancel)
		if not ok or cancelled ~= true then
			Logger.error(LOG, "Dismissed prediction transport cancellation failed: %s.", ok and "termination refused" or tostring(cancelled))
		end
	end
	if _request_epoch == retired_epoch then hide_overlay() end
end


--- Cancels a pending prediction because the user did something: moved the
--- pointer, scrolled, touched the touchpad, switched window, or pressed a key
--- the tooltip does not own. Predictions run only while the user does nothing
--- (maintainer decision 2026-11-06): the debounce, the pacing timer and the
--- request in flight (with its retries, which fail the epoch check) go, and the
--- tooltip hides. The buffer stays: motion does not move the caret, and the
--- next typing pause asks again. A tone or vision action the user asked for is
--- left alone. The pointer stream calls this on every report, so an idle engine
--- costs four field reads.
--- @param reason string Diagnostic label of the activity.
--- @return boolean cancelled True when pending prediction work was cancelled.
function M.note_user_activity(reason)
	if not _predicting and _pending_trigger == nil and _rate_timer == nil
		and #_suggestions == 0 then return false end
	if _runtime_closed or _scope_owner then return false end
	_debounce.cancel()
	M.dismiss()
	Logger.debug(LOG, "User activity (%s) — pending prediction cancelled.", tostring(reason))
	return true
end


--- Retires an accepted offer without recording an automatic agent rejection.
--- A streaming partial or an early sequential variant can be accepted while its
--- request still runs. Revoke callbacks before cancelling native work: cancellation
--- may synchronously deliver a final response, and the physical edit is committed.
local function close_accepted_offer()
	advance_request_epoch()
	local retired_epoch = _request_epoch
	_debounce.cancel()
	if _rate_timer then
		local timer = _rate_timer
		_rate_timer = nil
		_debounce.retire(timer)
	end
	local backend = _predicting and _inflight_backend or nil
	_inflight_backend, _predicting = nil, false
	clear_offer(true)
	if backend then
		local ok, cancelled = pcall(backend.cancel)
		if not ok or cancelled ~= true then
			Logger.error(LOG, "Accepted prediction transport cancellation failed: %s.", ok and "termination refused" or tostring(cancelled))
		end
	end
	if _request_epoch == retired_epoch then hide_overlay() end
	return retired_epoch
end

--- Accepts one displayed prediction, or starts selection verification.
--- Selection offers close only after the asynchronous physical commit ACK.
--- @param index integer
--- @param complete function Actual physical/connector commit callback.
--- @return boolean accepted Workflow accepted; selection commit may be pending.
local function accept_candidate(index, complete)
	if _runtime_closed or _scope_owner then return false end
	local candidate = _suggestions[tonumber(index)]
	if not candidate then return false end
	local context, epoch, output = _suggestion_context, _request_epoch, _on_output
	local function current()
		return not _runtime_closed and not _scope_owner
			and _request_epoch == epoch and _suggestion_context == context
			and _suggestions[tonumber(index)] == candidate
	end
	local continuation_current, continuation_context, continuation_apply
	if not candidate.on_accept and not candidate.replaces_selection then
		-- These are original request identities, captured before privacy/focus
		-- callbacks can cancel, pause or publish a successor offer.
		local context, epoch, runtime, engine, apply, paused = _suggestion_context, _request_epoch,
			_runtime_owner, _engine, _apply_prediction, _is_paused
		local focus = context and context.focus
		local function retained()
			return not _runtime_closed and _scope_owner == nil and epoch == _request_epoch
				and rawequal(_runtime_owner, runtime) and rawequal(_engine, engine)
				and rawequal(_suggestion_context, context) and context ~= nil and context.focus == focus
				and rawequal(_suggestions[tonumber(index)], candidate) and _apply_prediction == apply and _is_paused == paused
		end
		continuation_current = function()
			local checked, is_paused = pcall(paused)
			return checked and is_paused == false and retained()
		end
		continuation_context, continuation_apply = context, apply
		if not continuation_current() then return false end
	end
	local blocked = global_privacy_blocks()
	if continuation_current and not continuation_current() then return false end
	if blocked then
		Logger.info(LOG, "AI offer withdrawn: global text privacy no longer admits output.")
		if current() then M.dismiss() end
		return false
	end
	if not current() then return false end
	local ok, committed, reason
	if candidate.on_accept then
		-- An agent action: its connector runs, nothing is typed.
		if _is_paused() then
			Logger.info(LOG, "Agent action refused (paused).")
			return false
		end
		ok, committed = pcall(candidate.on_accept)
		if ok and committed == true then
			local agent = context and context.agent or nil
			if agent and agent.auto then AgentLearning.record(agent.config, agent.auto.app, agent.auto.intent, true) end
			if current() then close_accepted_offer() end
			complete(true)
			return true
		end
	elseif candidate.replaces_selection then
		-- A translation replaces the selection it was made from, left selected as
		-- a tone step leaves it. Compared like a tone step's focus: in another
		-- window the text would land where nothing was selected.
		local focus = context and context.focus or ""
		if focus == "" or current_focus() ~= focus or not current() then
			Logger.info(LOG, "Translation not inserted: another window has the focus.")
			return false
		end
		local generation = _tone_generation
		if context.selection_accepting then return false end
		local pending = {}
		context.selection_accepting = pending
		local function authorized()
			return selection_current(epoch, generation) and _suggestion_context == context
				and context.selection_accepting == pending and _suggestions[tonumber(index)] == candidate
		end
		local completed
		ok, committed = pcall(_replace_selection, candidate.to_type, context.selection_receipt, authorized, function(ack)
			if not authorized() then complete(false); return end
			context.selection_accepting = nil
			completed = ack == true
			if not completed then complete(false); return end
			context.acceptance = { chosen_index = tonumber(index), all_predictions = { candidate.to_type }, deletes = 0 }
			if _on_output then
				pcall(_on_output, candidate.to_type, context)
			end
			if _suggestion_context ~= context or epoch ~= _request_epoch then complete(true); return end
			local retired_epoch = close_accepted_offer()
			if _request_epoch == retired_epoch then
				_buffer_focus = nil
				if _engine and type(_engine.reset) == "function" then _engine:reset(nil, nil, nil, "gone") end
			end
			complete(true)
		end)
		if not ok or committed ~= true then
			-- The refusal's callback may have accepted again: its pending one stays.
			if context.selection_accepting == pending then context.selection_accepting = nil end
			return false
		end
		return completed ~= false
	else
		if type(continuation_apply) ~= "function" then return false end
		local focus = continuation_context.focus or ""
		local observed = current_focus()
		if not continuation_current() then return false end
		if focus == "" or observed ~= focus then
			Logger.info(LOG, "Prediction not inserted: the native typing target is unavailable or changed.")
			if current() then M.dismiss() end
			return false
		end
		ok, committed, reason = pcall(continuation_apply, candidate, continuation_context, continuation_current)
	end
	if not ok or committed ~= true then
		if ok and committed == false and reason == "dry_run" then
			Logger.debug(LOG, "Prediction not inserted: dry-run mode.")
			return false
		end
		Logger.error(LOG, "Prediction acceptance failed: %s", ok and "commit refused" or tostring(committed))
		return false
	end
	-- What the user took out of what was shown, for the metrics: an accepted offer is
	-- no dismissal, whether or not something observes the output.
	local shown = {}
	for position, offered in ipairs(_suggestions) do shown[position] = offered.to_type end
	context.acceptance = { chosen_index = tonumber(index), all_predictions = shown, deletes = candidate.deletes }
	if output then
		local observed, observe_err = pcall(output, candidate.to_type, context)
		if not observed then Logger.warn(LOG, "Prediction output observer failed: %s", require("ai.engine.settings.error_log").describe(observe_err)) end
	end
	-- Only a typed prediction reaches here: its output observer may have revoked it.
	if not continuation_current() then complete(true); return true end
	local retired_epoch = close_accepted_offer()
	-- The accepted text is not asked about again until the user types.
	if _request_epoch == retired_epoch then
		_buffer_focus = nil
		-- The field now holds the accepted words, which the typing context keeps
		-- (macOS appends them too); only the hotstring word buffer is dropped.
		if _context then _context:replaced(candidate.deletes, candidate.to_type) end
		if _engine and type(_engine.reset_after_text) == "function" then
			_engine:reset_after_text(candidate.deletes, candidate.to_type)
		end
	end
	complete(true)
	return true
end

--- Accepts an offer or starts its native selection verification.
--- @param index integer Candidate index.
--- @param on_complete function|nil Receives actual physical/connector commit ACK.
--- @return boolean accepted Workflow admission, not an asynchronous commit receipt.
function M.accept(index, on_complete)
	local completed = false
	local function complete(committed)
		if completed then return end
		completed = true
		-- The callback is optional: pcall absorbs its absence as it does its failure.
		pcall(on_complete, committed == true)
	end
	local accepted = accept_candidate(index, complete)
	if accepted ~= true then complete(false) end
	return accepted
end

function M.select(index)
	if _runtime_closed or _scope_owner then return false end
	if not _suggestions[tonumber(index)] then return false end
	if _overlay and type(_overlay.select) == "function" then return _overlay.select(tonumber(index)) == true end
	return true
end

--- Whether an offer is on screen: suggestions exist and the tooltip, when this
--- daemon has one, presents them. Its logical state, not its window's: the
--- window maps asynchronously, and the digit must not type meanwhile. Hidden
--- by any path (a pause, a focus change), it presents nothing.
local function offer_visible()
	if #_suggestions == 0 then return false end
	if _overlay and type(_overlay.is_showing) == "function" then return _overlay.is_showing() == true end
	return true
end

-- Step of each arrow through the offered predictions: Up and Left to the
-- previous one, Down and Right to the next, as the shared menu.llm.nav_label
-- (↑/← and ↓/→) and the macOS ARROW_NAVIGATION_DELTA say.
local ARROW_NAVIGATION_DELTA = {
	[EvdevCodes.KEY_UP] = -1,
	[EvdevCodes.KEY_LEFT] = -1,
	[EvdevCodes.KEY_DOWN] = 1,
	[EvdevCodes.KEY_RIGHT] = 1,
}

-- Step of each side of the Shift+Tab chord, as the Windows and macOS tooltip
-- footers say (⇧G + Tab, ⇧D + Tab): the left Shift to the previous prediction,
-- the right one to the next, whatever the navigation modifiers are.
local SHIFT_TAB_NAVIGATION_DELTA = { left = -1, right = 1 }

--- The step of a Shift+Tab chord: Tab with one Shift and no other modifier.
--- @param detail table { code, mods, shift_side }
--- @return integer|nil The step, nil for any other key or chord.
local function shift_tab_step(detail)
	if detail.code ~= EvdevCodes.KEY_TAB then return nil end
	local mods = type(detail.mods) == "table" and detail.mods or {}
	if not mods.shift then return nil end
	for name, held in pairs(mods) do
		if held and name ~= "shift" then return nil end
	end
	return SHIFT_TAB_NAVIGATION_DELTA[detail.shift_side]
end

--- Consumes the chords of the offer on screen: the navigation chord (an arrow
--- with the navigation modifiers, or Shift+Tab on either side) and the
--- validation chord (a digit with the validation modifiers), each exact and
--- bare by default.
---
--- The navigation chord moves the active prediction while several are shown.
--- A digit that numbers a shown prediction is the instruction to insert it,
--- never text, even when the insertion fails. Any other chord, an arrow over a
--- single prediction, and a digit beyond the predictions on offer (5 with
--- three shown) reach the application, as on Windows and macOS
--- (llm-tooltip-chords-consumed).
--- @param detail table { key, code, mods }
--- @return boolean True when the key was the chord and must not reach the app.
function M.handle_shortcut(detail)
	if _runtime_closed or _scope_owner then return false end
	if type(detail) ~= "table" or not offer_visible() then return false end
	local navigation = ARROW_NAVIGATION_DELTA[detail.code]
	if navigation then
		if #_suggestions < 2 or not (_overlay and type(_overlay.move) == "function")
			or not NavigationSettings.matches_navigation(detail.mods) then return false end
		_overlay.move(navigation)
		return true
	end
	local shift_tab = shift_tab_step(detail)
	if shift_tab then
		if #_suggestions < 2 or not (_overlay and type(_overlay.move) == "function") then return false end
		_overlay.move(shift_tab)
		return true
	end
	-- Tab accepts live mode's rewrite or runs the selected agent action, and
	-- only while that tooltip is on screen: another offer, a modified key or no
	-- offer leave Tab to the application.
	local agent_offer = _suggestion_context ~= nil and _suggestion_context.agent ~= nil
	if detail.code == EvdevCodes.KEY_TAB then
		if not (_suggestion_context and (_suggestion_context.live or agent_offer)) then return false end
		for _, held in pairs(type(detail.mods) == "table" and detail.mods or {}) do
			if held then return false end
		end
		local index = 1
		if agent_offer and _overlay and type(_overlay.active_index) == "function" then
			index = tonumber(_overlay.active_index()) or 1
		end
		if not M.accept(index) then
			Logger.warn(LOG, "The offer could not be accepted — Tab is swallowed, nothing typed.")
		end
		return true
	end
	if not NavigationSettings.matches(detail.mods) then return false end
	-- A digit-row key numbers its slot whatever the chord makes it type, so
	-- Shift+1 is slot 1, not "!". Another key typing a digit (the keypad with
	-- NumLock on) numbers the slot of that digit.
	local index = EvdevCodes.DIGIT_ROW_SLOT[detail.code]
	if not index then
		local key = tostring(detail.key or detail.char or "")
		local digit = key:match("^([0-9])$") or key:match("^[Kk][Pp]_?([0-9])$")
		index = digit == "0" and 10 or tonumber(digit)
	end
	if not _suggestions[index] then return false end
	if not M.accept(index) then
		Logger.warn(LOG, "Prediction %d could not be inserted — the key is swallowed, nothing typed.", index)
	end
	return true
end

function M.has_suggestions() return #_suggestions > 0 end

function M.get_suggestions()
	local copy = {}
	for index, candidate in ipairs(_suggestions) do copy[index] = candidate end
	return copy
end

function M.is_enabled() return _enabled end

--- The real master/backend/scope revision observed by retained display commands.
--- @return integer revision Monotonic native admission revision.
function M.streaming_revision() return _enable_generation end


-- ========================================
-- ======= 6/ Owned Runtime Repair =========
-- ========================================

--- Retires the exact disabled enable ticket while preserving a promoted app lease.
--- @return boolean acknowledged Physical request cleanup has settled.
retire_runtime_request = function()
	local request = _runtime_request
	if not request then return true end
	if request:cancel() ~= true then return false end
	if _runtime_request == request then _runtime_request = nil end
	return _runtime_request == nil
end
--- Revokes the app epoch and retains exact request/service cleanup debt.
--- @return boolean acknowledged Every owned native runtime resource has retired.
stop_runtime_app = function()
	_runtime_app_epoch = _runtime_app_epoch + 1
	local owner = _runtime_owner
	local profiles = Collision.inventory.profiles
	local inventory_closed = not profiles or package.loaded["ai.engine.settings.profiles"] == profiles
		and profiles.cancel_model_inventory == Collision.inventory.cancel and type(Collision.inventory.cancel) == "function"
		and Collision.inventory.cancel() == true
	local retired = retire_runtime_request()
	-- The warmup loads the model into the service this stop ends or pauses.
	local warmup_closed = require("ai.engine.local_servers.warmup").stop()
	local stopped = not owner or owner.controller:stop_app() == true
	return inventory_closed and retired and warmup_closed and stopped and _runtime_owner == owner
		and (not owner or not owner.controller:has_debt())
end
--- Stops only this app's Ollama service for pause, scope or app shutdown.
--- @return boolean acknowledged Actual process/group/timer/HTTP retirement.
function M.stop_runtime() return stop_runtime_app() end
--- Permanently revokes this daemon's AI runtime authority before native teardown.
--- @return boolean acknowledged Physical runtime cleanup has settled.
function M.shutdown_runtime()
	_runtime_closed = true
	_enable_generation = _enable_generation + 1
	_debounce.cancel()
	M.drop_agent_triage("runtime shutdown")
	if _rate_timer then
		local timer = _rate_timer
		_rate_timer = nil
		_debounce.retire(timer)
	end
	local timers_closed = _debounce.drain_retired()
	-- Revoke ordinary probe/download authority before a native stop can reenter.
	local probe_closed = not _enable_admission or _enable_admission.cancel() == true
	local download_closed = M.cancel_model_download() == true
	local delete_closed = M.cancel_model_delete() == true
	local runtime_closed = stop_runtime_app()
	local selection_closed = true
	if _cancel_selection then
		local checked, acknowledged = pcall(_cancel_selection)
		selection_closed = checked and acknowledged == true
	end
	return timers_closed and probe_closed and download_closed and delete_closed and runtime_closed and selection_closed
end

--- Captures existing managed lifetime before origin/settings/native readers run.
--- This creates no runtime owner and invokes no readiness or service observer.
--- @return table|nil receipt Opaque request identity or explicit refusal.
function M.capture_runtime_response()
	if _runtime_closed or _scope_owner then return nil end
	local owner, epoch = _runtime_owner, _runtime_app_epoch
	local ports = _runtime_response_ports
	local controller = owner and ports and ports.owner == owner and ports.controller
	local capture, current = controller and ports.capture, controller and ports.current
	local app
	if owner then
		if type(capture) ~= "function" or type(current) ~= "function" or owner.controller ~= controller
			or controller.capture_response ~= capture or controller.response_current ~= current then return nil end
		local ok, captured = pcall(capture, controller)
		if not ok or type(captured) ~= "table" then return nil end
		app = captured
	end
	if owner ~= _runtime_owner or epoch ~= _runtime_app_epoch or _runtime_closed or _scope_owner then return nil end
	local receipt = {}
	_runtime_responses[receipt] = { owner = owner, epoch = epoch, controller = controller,
		capture = capture, current = current, app = app }
	return receipt
end

--- Validates only the originating managed owner; external same-URL replacement is unobservable.
--- @param receipt table Original opaque request receipt.
--- @param origin string Requested service origin.
--- @return boolean current Read-only observation, without runtime construction or effects.
function M.runtime_response_current(receipt, origin)
	local held = _runtime_responses[receipt]
	if not held or held.owner ~= _runtime_owner or held.epoch ~= _runtime_app_epoch
		or _runtime_closed or _scope_owner then return false end
	if held.owner then
		if held.owner.controller ~= held.controller or held.controller.capture_response ~= held.capture
			or held.controller.response_current ~= held.current then return false end
		local called, current = pcall(held.current, held.controller, held.app, origin)
		if not called or current ~= true then return false end
	end
	return held.owner == _runtime_owner and held.epoch == _runtime_app_epoch
		and (not held.owner or held.owner.controller == held.controller
			and held.controller.capture_response == held.capture and held.controller.response_current == held.current)
		and _runtime_responses[receipt] == held and not _runtime_closed and _scope_owner == nil
end

--- Reports retained runtime repair or app-service cleanup ownership.
--- @return boolean pending
function M.runtime_pending()
	local profiles = Collision.inventory.profiles
	local inventory_pending = profiles ~= nil and (package.loaded["ai.engine.settings.profiles"] ~= profiles
		or profiles.model_inventory_pending ~= Collision.inventory.pending or type(Collision.inventory.pending) ~= "function"
		or Collision.inventory.pending() ~= false)
	return not _debounce.drain_retired() or inventory_pending or (_runtime_request ~= nil and not _runtime_request:is_settled())
		or (_runtime_owner ~= nil and _runtime_owner.controller:has_debt())
end
--- Builds native composition lazily and classifies construction refusal.
--- @return table|nil owner
--- @return string|nil reason
local function runtime_owner()
	if _runtime_owner then return _runtime_owner end
	local engine = { backend_key = BACKEND_KEY }
	--- Captures native lexical revisions after potentially reentrant readers.
	--- @return table state Current engine admission and app lifetime.
	function engine.state()
		local backend, model, origin = M.get_backend(), M.get_current_model(), M.get_base_url()
		local paused = _is_paused()
		return { backend=backend, model=model, origin=origin, revision=_enable_generation,
			app_epoch=_runtime_app_epoch, enabled=_enabled, paused=paused, blocked=_runtime_closed or _scope_owner ~= nil }
	end
	--- Admits a conditional preference publication with final lexical guards.
	--- @param revision integer Originating enable admission revision.
	--- @param app_epoch integer Originating application lifetime.
	--- @param enabled boolean Expected current native enable state.
	--- @param observe_source function Captured source reader ending in cheap owner checks.
	--- @return boolean admitted
	function engine.admit_write(revision, app_epoch, enabled, observe_source)
		local paused = _is_paused()
		if paused or type(observe_source) ~= "function" then return false end
		local observed = observe_source()
		return observed == true and not _runtime_closed and _scope_owner == nil and _enabled == enabled
			and revision == _enable_generation and app_epoch == _runtime_app_epoch
	end
	--- Publishes native enable only after the existing profile writer ACK.
	--- @param revision integer Exact originating engine admission revision.
	--- @param app_epoch integer Exact originating application lifetime.
	--- @return boolean acknowledged
	function engine.publish_enabled(revision, app_epoch)
		local paused = _is_paused()
		if paused or _runtime_closed or _scope_owner or _enabled or revision ~= _enable_generation
			or app_epoch ~= _runtime_app_epoch then return false end
		_enabled = true
		require("ai.engine.local_servers.warmup").schedule("local runtime")
		return true
	end
	--- Restores only the originating native gate after conditional profile compensation.
	--- @param revision integer Exact originating native admission revision.
	--- @param app_epoch integer Exact originating application lifetime.
	--- @return boolean acknowledged
	function engine.restore_disabled(revision, app_epoch)
		local paused = _is_paused()
		if paused or _runtime_closed or _scope_owner or revision ~= _enable_generation
			or app_epoch ~= _runtime_app_epoch then return false end
		_enabled = false
		return true
	end
	local ok, owner, reason = pcall(function()
		return require("ai.engine.local_servers.runtime_factory").new(engine, get_profiles())
	end)
	if ok and owner then
		if _runtime_closed or _scope_owner then return nil, "runtime_cancelled" end
		_runtime_owner = owner
		local controller = owner.controller
		_runtime_response_ports = { owner = owner, controller = controller,
			capture = controller and controller.capture_response, current = controller and controller.response_current }
		return owner
	end
	Logger.error(LOG, "Local Ollama runtime construction refused: %s.", tostring(ok and reason or owner))
	return nil, "runtime_composition_unavailable"
end

--- Requests a fresh local receipt before the existing consent owner publishes.
--- API activation does not depend on a local Ollama installation or server.
--- @param on_changed function|nil Menu refresh after acknowledged publication.
--- @return boolean dispatched
function M.enable(on_changed)
	if _runtime_closed or _scope_owner then return false end
	if _enabled then return true end
	if M.runtime_pending() then return false end
	if _enable_admission and _enable_admission.pending() then return false end
	local Preferences = require("ai.engine.preferences")
	local modal_generation_offset = 0
	local function snapshot()
		local values, source = Preferences.get_many({ BACKEND_KEY, require("settings.engine.keys").KEY.LLM_MODELS_OLLAMA, require("settings.engine.keys").KEY.LLM_ENABLED })
		local backend = M.get_backend()
		return {
			backend = backend, model = values[require("settings.engine.keys").KEY.LLM_MODELS_OLLAMA], origin = M.get_base_url(),
			generation = Preferences.generation() + _enable_generation
				- modal_generation_offset, source = source,
			enabled = values[require("settings.engine.keys").KEY.LLM_ENABLED], paused = _is_paused(),
			blocked = _scope_owner ~= nil or not Preferences.admit() or _enabled ~= values[require("settings.engine.keys").KEY.LLM_ENABLED]
				or (backend == "ollama" and M.get_current_model() ~= values[require("settings.engine.keys").KEY.LLM_MODELS_OLLAMA])
				or _runtime_closed,
		}
	end
	_enable_admission = require("ai.engine.settings.enable_admission").new({
		snapshot = snapshot,
		commit = function(source)
			local revision, app_epoch = _enable_generation, _runtime_app_epoch
			local function admit()
				return not _runtime_closed and _scope_owner == nil and not _enabled
					and revision == _enable_generation and app_epoch == _runtime_app_epoch
			end
			local profiles = get_profiles()
			if not admit() or not profiles or type(profiles.enable) ~= "function"
				or profiles.enable(source, admit) ~= true or not admit() then
				Logger.error(LOG, "Prediction engine enable was not persisted - keeping the current state.")
				return false
			end
			_enabled = true
			Logger.info(LOG, "Prediction engine enabled after current admission.")
			require("ai.engine.local_servers.warmup").schedule("enable")
			return true
		end,
		reject = function(origin, _, _, captured, current, cleanup_only)
			local Servers = require("ai.engine.local_servers.local_servers")
			local Entries = require("ai.engine.settings.api_entries")
			local Discovery = require("ai.engine.local_servers.discovery")
			local I18n = require("core.i18n.engine.i18n")
			local replacements = {}
			local function current_cached()
				return not cleanup_only and current() and not Servers.is_stale() and not Servers.is_sweeping()
			end
			-- The Models menu owns discovery. A refused enable consumes only its
			-- current cached verdicts, never treating logical publication as proof
			-- that the HTTP owner's process and native handles have retired.
			if current_cached() then
				for _, id in ipairs(Servers.detected()) do
					local verdict = Servers.result(id)
					local server = Servers.servers()[id]
					local model = verdict and verdict.models and verdict.models[1]
					local receipt = verdict and Servers.capture(id)
					if server and verdict and verdict.status == Discovery.STATUS_UP and model
						and receipt and Servers.is_current(receipt, model) then
						local values = { server.label, model,
							require("ai.engine.local_servers.menu").host_of(verdict.base_url) }
						replacements[#replacements + 1] = {
							label = (I18n.get("llm.unreachable.use_server"):gsub("{(%d+)}",
								function(index) return tostring(values[tonumber(index)] or "") end)),
							value = { id = id, model = model, receipt = receipt },
						}
					end
				end
			end
			local runtime_choices, runtime_note = {}, nil
			if not cleanup_only and current() and require('ai.engine.local_servers.runtime_repair').loopback_origin(origin) then
				local runtime = runtime_owner()
				if not runtime then runtime_note = I18n.get("ollama.runtime_repair_failed") end
				local ok, resolved = pcall(function() return runtime and runtime.resolve() end)
				if current() and ok and type(resolved)=='table'
					and (resolved.status=='installed' or resolved.status=='missing') then
					local token={}
					local action=resolved.status=='installed' and 'start' or 'download'
					runtime_choices[token]=action
					replacements[#replacements+1]={value=token,label=I18n.get(action=='download'
						and 'ollama.offer_download' or 'ollama.runtime_start')}
					if action=='download' then runtime_note=I18n.get('ollama.offer_body') end
				end
			end
			local continuation = { claimed = false }
			function continuation.claim()
				if continuation.claimed or not current() then return end
				continuation.claimed = true
				modal_generation_offset = modal_generation_offset + 1
			end
			local function modal_observer(stage, receipt)
				if stage == "before" then
					if type(receipt) ~= "table" or receipt.ok ~= true or not current() then return false end
					_enable_modal_resync_owner = continuation
				elseif stage == "after" or stage == "refused" then
					_enable_modal_resync_owner = nil
					if stage == "refused" or type(receipt) ~= "table" or receipt.ok ~= true then return false end
					return current()
				end
				return true
			end
			local shown, _, retry, replacement = pcall(require("ai.ui.enable_refusal").show,
				origin, replacements, modal_observer, runtime_note)
			_enable_modal_resync_owner = nil
			if not shown then
				Logger.error(LOG, "The local AI refusal dialog failed: %s.", tostring(_))
				return nil
			end
			local runtime_action = replacement and runtime_choices[replacement]
			if runtime_action and not cleanup_only and current() then
				if _enable_admission.cancel() ~= true or not current() then return nil end
				local handle=_runtime_owner.source.capture()
				if not handle or not current() then return nil end
				local owner = _runtime_owner
				-- Reserve teardown admission before any constructor can reenter.
				-- This frame never acknowledges an unknown/unfinished acquisition.
				local frame = { cancelled = false, epoch = _runtime_app_epoch }
				function frame:is_settled()
					-- The operation and its two methods are set together, once known.
					if not self.operation then return false end
					local called, settled = pcall(self.settled, self.operation)
					return called and settled == true
				end
				function frame:cancel()
					self.cancelled = true
					if not self.operation then return false end
					local called, retired = pcall(self.retire, self.operation)
					return called and retired == true and self:is_settled()
				end
				_runtime_request = frame
				local called, request = pcall(owner.controller.start, owner.controller, handle, runtime_action, true, function(result)
					if type(result) == "table" and result.ok == true and not frame.cancelled
						and _runtime_request == frame and _runtime_owner == owner
						and frame.epoch == _runtime_app_epoch and type(on_changed) == "function" then on_changed() end
				end)
				if not called or type(request) ~= "table" or type(request.cancel) ~= "function"
					or type(request.is_settled) ~= "function" or type(request.on_result) ~= "function" then
					Logger.error(LOG, "Local Ollama repair construction is unknown; its exact acquisition frame remains retained.")
					return nil
				end
				frame.operation, frame.retire, frame.settled = request, request.cancel, request.is_settled
				if frame.cancelled or frame.epoch ~= _runtime_app_epoch or _runtime_owner ~= owner then frame:cancel() end
				request:on_result(function(result)
					-- The model selector page greys Ollama after a failed repair.
					require("ai.engine.ollama.install_state").note_repair(result)
					if type(result) ~= "table" or result.ok ~= false or result.error == "runtime_cancelled" then return end
					-- An install failure names its class (disk, network, checksum...): the
					-- shared classes of common/ai/data/ollama_install_errors.json (OLL-05).
					-- A transfer whose curl receipt proves the network missing is no
					-- fault (maintainer report 2026-12-18): INFO and a calm notice.
					local notice = require("ai.engine.ollama.install_error_messages").repair_notice(result, Logger, LOG)
					Logger[notice.level](LOG, "Local Ollama repair refused; its native cleanup owner remains retained until acknowledgment: %s (install class %s: %s; network cause %s).",
						tostring(result.error), tostring(notice.class), tostring(result.install_failure), notice.cause)
					-- An open model page showed « running » after a failure: it is
					-- redrawn from the repair state noted above.
					if not frame.cancelled and _runtime_request == frame and _runtime_owner == owner
						and frame.epoch == _runtime_app_epoch and type(on_changed) == "function" then on_changed() end
					-- A failure is always told: a source that changed since the repair
					-- started (a newer config) does not make the install succeed.
					if not owner.source.diagnostic_current(handle) then
						Logger.warn(LOG, "The local Ollama repair failed after its source changed; the failure is still shown.")
					end
					local delivered = require("platform.system.notifier").send(I18n.get(notice.key), {
						title = I18n.get("ollama.fail_title"), level = notice.level,
					})
					if delivered ~= true then Logger.warn(LOG, "The local Ollama failure notice was not delivered.") end
				end)
				return nil
			end
			if replacement and current_cached() then
				local selection_revision = _enable_generation
				local preference_revision = Preferences.generation()
				local result = Servers.apply(replacement.receipt, { model = replacement.model }, current_cached)
				if not result or not result.saved or not result.entry then return nil end
				local source = Entries.capture_source()
				local function selection_current(phase)
					local values, live_source = Preferences.get_many({ BACKEND_KEY, require("settings.engine.keys").KEY.LLM_MODELS_OLLAMA, require("settings.engine.keys").KEY.LLM_ENABLED })
					local active = Entries.active()
					-- Only the backend owner's second admission observes its one revision
					-- advance. A reset or preference rewrite during dismissal cannot borrow
					-- that advance, even when the resulting source bytes happen to match.
					local expected_revision = selection_revision + (phase == "after" and 1 or 0)
					return not _is_paused() and M.can_configure_local_servers() and not _enabled
						and _enable_generation == expected_revision and Preferences.generation() == preference_revision
						and values[require("settings.engine.keys").KEY.LLM_ENABLED] == false and values[BACKEND_KEY] == captured.backend
						and values[require("settings.engine.keys").KEY.LLM_MODELS_OLLAMA] == captured.model
						and live_source.status == captured.source.status and live_source.content == captured.source.content
						and source ~= nil and Entries.source_is_current(source)
						and active ~= nil and active.id == result.entry.id and active.model == replacement.model
				end
				if selection_current() and M.set_backend("api", selection_current) == true then
					if M.enable() ~= true then
						Logger.warn(LOG, "The replacement backend was selected; AI enable was refused.")
					end
				else
					Logger.warn(LOG, "The replacement server was saved; its backend selection was refused.")
				end
				if type(on_changed) == "function" then on_changed() end
			end
			return retry == true and "retry" or nil
		end,
		changed = on_changed,
	})
	local dispatched = _enable_admission.enable()
	-- A refused synchronous probe can open the repair dialog before returning.
	-- Its explicit replacement may already have acknowledged API enable through
	-- the same preference owner; report that actual enabled state to the caller.
	return dispatched == true or _enabled == true
end

function M.disable()
	if _runtime_closed or _scope_owner then return false end
	if not retire_runtime_request() then return false end
	_enable_generation = _enable_generation + 1
	if _enable_admission and _enable_admission.cancel() ~= true then return false end
	local profiles = get_profiles()
	if not profiles or type(profiles.disable) ~= "function" or profiles.disable() ~= true then
		Logger.error(LOG, "Prediction engine disable was not persisted - keeping the current state.")
		return false
	end
	_enabled = false
	M.stop_live("AI switched off", false)
	M.cancel()
	-- Switching the AI off ends what the app started for it, as a pause does for
	-- the Ollama it serves: that service and a running model download.
	-- A refused stop keeps its cleanup debt with the owner that retries it.
	if not stop_runtime_app() then
		Logger.error(LOG, "AI switched off but the app-started Ollama service has not stopped yet.")
	end
	if not M.cancel_model_download() then
		Logger.error(LOG, "AI switched off but the model download has not stopped yet.")
	end
	if not M.cancel_model_delete() then
		Logger.error(LOG, "AI switched off but the model deletion has not stopped yet.")
	end
	Logger.info(LOG, "Prediction engine disabled.")
	return true
end

function M.toggle(on_changed)
	if _enabled or (_enable_admission and _enable_admission.pending()) then return M.disable() end
	return M.enable(on_changed)
end

function M.is_predicting() return _predicting or _pending_trigger ~= nil end
function M.get_trigger_setting(name) return TriggerSettings.get(name) end
function M.set_trigger_setting(name, value) return TriggerSettings.set(name, value) end
function M.get_triggers() return _triggers end

function M.set_triggers(triggers)
	if _runtime_closed or _scope_owner then return false end
	if type(triggers) ~= "table" then return false end
	local accepted = {}
	for _, trigger in ipairs(triggers) do
		if type(trigger) == "string" and trigger ~= "" then accepted[#accepted + 1] = trigger end
	end
	if #accepted == 0 then return false end
	_triggers = accepted
	Logger.info(LOG, "Triggers: %d configured.", #_triggers)
	return true
end

--- Whether a stored backend choice is one this build runs.
--- @param kind any
--- @return boolean
function M.is_backend(kind)
	return BACKENDS[kind] == true
end

--- The selected backend: "ollama" or "api". A stored backend this build no
--- longer runs (a retired provider id) is an outdated entry: warned once and
--- read as the manifest default, never a raise on the menu or typing path.
--- @return string
function M.get_backend()
	local value = require("ai.engine.preferences").get(BACKEND_KEY)
	if value ~= nil and not BACKENDS[value] then
		-- The cleanup's spelling (mark_config_read), so the entry is named once.
		ConfigOutdated.report(BACKEND_KEY, ConfigOutdated.REFUSED, Logger)
		value = nil
	end
	if value == nil then value = require("menu.engine.manifest_reader").default_for(BACKEND_KEY) end
	assert(BACKENDS[value], "the manifest default prediction backend is not one this build runs")
	return value
end

--- Current admission for local-server configuration, including master OFF.
--- A pause stops typing, not configuration (EDD-1): it admits a write while
--- paused; the menu holds the discovery's network work by its own pause read.
--- The existing preference transaction owns the backend mutation separately.
--- @return boolean
function M.can_configure_local_servers()
	return _scope_owner == nil and not _runtime_closed
end

--- Selects the backend.
--- @param kind string "ollama" or "api"
--- @param admit function|nil Receives "before" or "after" the owner's revision advance.
--- @return boolean
function M.set_backend(kind, admit)
	local function admitted(phase)
		if admit == nil then return true end
		if type(admit) ~= "function" then return false end
		local ok, value = pcall(admit, phase)
		return ok and value == true
	end
	local initial_revision, initial_epoch = _enable_generation, _runtime_app_epoch
	if _runtime_closed or _scope_owner or not admitted("before") then return false end
	if _runtime_closed or _scope_owner or initial_revision ~= _enable_generation
		or initial_epoch ~= _runtime_app_epoch then return false end
	if not BACKENDS[kind] then return false end
	if not retire_runtime_request() then return false end
	if kind ~= M.get_backend() and not stop_runtime_app() then return false end
	_enable_generation = _enable_generation + 1
	local revision, app_epoch = _enable_generation, _runtime_app_epoch
	if _enable_admission and _enable_admission.cancel() ~= true then return false end
	M.withdraw()
	if _runtime_closed or _scope_owner or not admitted("after") then return false end
	local function current()
		return not _runtime_closed and _scope_owner == nil
			and revision == _enable_generation and app_epoch == _runtime_app_epoch
	end
	if not current() then return false end
	if require("ai.engine.preferences").set_many({ [BACKEND_KEY] = kind }, nil, current) ~= true
		or not current() then return false end
	Logger.info(LOG, "Prediction backend set to '%s'.", kind)
	require("ai.engine.local_servers.warmup").schedule("backend selected")
	return true
end

--- Revalidates one private API publication without exposing its configuration gate.
--- @param receipt table Opaque API selection receipt.
--- @param source_current function|nil Exact private source check inside the runtime bracket.
--- @return boolean current
function M.api_selection_is_current(receipt, source_current)
	local held = type(receipt) == "table" and Collision.api_selections[receipt] or nil
	if not held then return false end
	local expected_owner
	if not held.published then expected_owner = held.owner end
	if _runtime_closed or _scope_owner ~= expected_owner or held.revision ~= _enable_generation
		or held.epoch ~= _runtime_app_epoch then return false end
	local paused_ok, paused = pcall(_is_paused)
	local paths = require("settings.engine.paths")
	local path_ok, path = pcall(paths.config, "config.toml")
	local loaded, values, source = pcall(require("ai.engine.preferences").get_many, { BACKEND_KEY })
	local final_path_ok, final_path = pcall(paths.config, "config.toml")
	local source_ok, source_live = true, true
	if source_current ~= nil then
		if type(source_current) ~= "function" then return false end
		source_ok, source_live = pcall(source_current)
	end
	return source_ok and source_live == true and paused_ok and paused == false and path_ok and final_path_ok and path == held.path and final_path == held.path
		and loaded and type(values) == "table" and type(source) == "table" and values[BACKEND_KEY] == "api"
		and source.status == held.source.status and source.content == held.source.content
		and Collision.api_selections[receipt] == held and not _runtime_closed and _scope_owner == expected_owner
		and held.revision == _enable_generation and held.epoch == _runtime_app_epoch
end

--- Quiesces an already-selected API backend and owns its tentative private RAM.
--- This action never writes config.toml or changes an Ollama selection.
--- @return table|nil receipt Opaque admission; finish_api_selection must retire it.
function M.begin_api_selection()
	local revision, epoch = _enable_generation, _runtime_app_epoch
	if _runtime_closed or _scope_owner then return nil end
	local paused_ok, paused = pcall(_is_paused)
	local paths = require("settings.engine.paths")
	local path_ok, path = pcall(paths.config, "config.toml")
	local loaded, values, source = pcall(require("ai.engine.preferences").get_many, { BACKEND_KEY })
	local function initial()
		return not _runtime_closed and _scope_owner == nil and revision == _enable_generation
			and epoch == _runtime_app_epoch
	end
	if not paused_ok or paused ~= false or not path_ok or not loaded or type(values) ~= "table" or type(source) ~= "table"
		or values[BACKEND_KEY] ~= "api" or not initial() then return nil end
	if not retire_runtime_request() or not initial() then return nil end
	_enable_generation = _enable_generation + 1
	revision = _enable_generation
	if _enable_admission and _enable_admission.cancel() ~= true then return nil end
	if not initial() then return nil end
	M.withdraw()
	if not initial() then return nil end
	local owner, receipt = { unsettled = true }, {}
	function owner.pending() return owner.unsettled end
	if not M.acquire_configuration(owner) then return nil end
	Collision.api_selections[receipt] = { owner = owner, source = source, path = path, revision = _enable_generation, epoch = _runtime_app_epoch }
	local checked, current = pcall(M.api_selection_is_current, receipt)
	if not checked or current ~= true then
		M.finish_api_selection(receipt, false, true)
		return nil
	end
	return receipt
end

--- Releases tentative API state only after an acknowledged commit or rollback.
--- Unknown publication keeps its private gate; a caller cannot forge its token.
--- @param receipt table Opaque original admission.
--- @param committed boolean Whether the private entry was committed.
--- @param settled boolean Literal true acknowledges the private publication.
--- @return boolean acknowledged
function M.finish_api_selection(receipt, committed, settled)
	local held = type(receipt) == "table" and Collision.api_selections[receipt] or nil
	if not held or held.published or _scope_owner ~= held.owner or settled ~= true
		or type(committed) ~= "boolean" then return false end
	held.owner.unsettled = false
	if not M.release_configuration(held.owner) then held.owner.unsettled = true; return false end
	if committed == true then held.published = true else Collision.api_selections[receipt] = nil end
	return true
end

--- The module, target and model a prediction would be sent with.
--- @param quiet boolean Do not log why the backend cannot answer.
--- @return table|nil backend, any target, string|nil model
local function backend_target(quiet)
	local runtime_response = M.capture_runtime_response()
	local function refuse(...)
		if not quiet then Logger.warn(LOG, ...) end
		return nil
	end
	if M.get_backend() == "api" then
		local remote, entries = get_remote(), get_api_entries()
		local entry = entries and entries.active() or nil
		if not remote or not entry then
			return refuse("predict(): the API backend is selected but no API entry is — add one in the AI menu.")
		end
		local provider = remote.provider(entry.provider)
		if provider and not remote.serves(entry.provider, "chat") then
			return refuse("predict(): API entry '%s' is no chat model (the agent's System 1 only).", entry.id)
		end
		local model = entry.model ~= "" and entry.model or (provider and provider.default_model) or nil
		if not model or model == "" then return refuse("predict(): API entry '%s' names no model.", entry.id) end
		return remote, entry, model
	end
	local ollama, profiles = get_ollama(), get_profiles()
	local model = profiles and profiles.get_current_model()
	if not ollama then return refuse("predict(): Ollama API not available.") end
	if not model then return refuse("predict(): No model selected - run Ollama and refresh models.") end
	local origin = profiles.get_base_url() or HttpBridge.resolve_base_url() or ""
	if not M.runtime_response_current(runtime_response, origin) then return refuse("predict(): originating managed runtime changed.") end
	return ollama, origin, model, runtime_response
end

--- The module, target and model a prediction is sent with, or nil when the
--- selected backend cannot answer (reason logged).
--- @return table|nil backend, any target, string|nil model
function M.resolve_backend()
	return backend_target(false)
end

--- The Ollama origin and model a warmup would load now, or nil when the AI is
--- off, paused, reconfiguring or answered by an API entry.
--- @return table|nil target { origin, model, receipt }
function M.warmup_target()
	if _runtime_closed or _scope_owner or not _enabled or _is_paused() or M.get_backend() ~= "ollama" then return nil end
	local ollama, origin, model, receipt = backend_target(true)
	if not ollama or type(origin) ~= "string" or origin == "" or type(model) ~= "string" or model == "" then return nil end
	return { origin = origin, model = model, receipt = receipt }
end

--- Sends one model load request for a warmup target.
--- @param target table From warmup_target().
--- @param on_done function Receives (loaded, failure).
--- @return table|nil operation Owned transport, nil when Ollama's module is unavailable.
function M.warmup_request(target, on_done)
	local ollama = get_ollama()
	if not ollama then return nil end
	return ollama.warmup(target.origin, target.model, target.receipt, on_done)
end

--- Pulls a model once more after Ollama could not load it, as Windows and
--- macOS do: Ollama downloads the damaged layers again, then the selection of
--- the installed tag warms it again.
--- @param failure table The shared policy's load failure.
--- @return boolean dispatched
function M.repair_model(failure)
	if not LocalModelPolicy.is_load_failure(failure) then return false end
	local text = string.format(i18n.get("ollama.model_repair"), failure.model)
	local ok, sent = pcall(require("platform.focus.application_notifier").send, text,
		{ title = i18n.get("ollama.model_repair_title"), level = "info" })
	if not ok or sent ~= true then Logger.warn(LOG, "The model repair notice was not shown.") end
	return M.download_model(failure.model, failure.model, function(succeeded)
		if succeeded then Logger.info(LOG, "The model Ollama could not load was pulled again.")
		else Logger.error(LOG, "The repair pull of a model Ollama could not load failed.") end
	end) == true
end

--- The health the AI title dot shows, from the Ollama warmup chain.
--- @return string|nil status "ready", "warming", "unreachable", or nil when
---   no Ollama model may be loaded now (the API backend has no load gate).
function M.health_status()
	return require("ai.engine.local_servers.warmup").status()
end

--- The model the next prediction goes to, whichever backend serves it. The
--- menu resolves the automatic profile against it: resolving against the
--- Ollama model while an API answered showed one profile and used another.
--- @return string|nil
function M.get_prediction_model()
	local _, _, model = backend_target(true)
	return model
end

function M.get_models()
	local profiles = get_profiles()
	return profiles and type(profiles.get_models) == "function" and profiles.get_models() or {}
end

--- Projects validated installed models without starting network work.
--- @return table models Immediate array projection.
function M.get_cached_models()
	local profiles = get_profiles()
	return profiles and type(profiles.get_cached_models) == "function" and profiles.get_cached_models() or {}
end

--- Returns the current runtime's cached models without starting acquisition.
--- @return table models
--- @return boolean known
--- @return table|nil identity Opaque identity of the exact published cache.
function M.get_cached_models_status()
	local profiles = get_profiles()
	if not profiles or type(profiles.get_cached_models_status) ~= "function" then return {}, false end
	return profiles.get_cached_models_status()
end

function M.get_current_model()
	local profiles = get_profiles()
	return profiles and type(profiles.get_current_model) == "function" and profiles.get_current_model() or nil
end

function M.set_model(model_name)
	if _runtime_closed or _scope_owner then return false end
	if not retire_runtime_request() then return false end
	_enable_generation = _enable_generation + 1
	if _enable_admission and _enable_admission.cancel() ~= true then return false end
	local revision, app_epoch = _enable_generation, _runtime_app_epoch
	M.withdraw()
	local function current()
		return not _runtime_closed and _scope_owner == nil
			and revision == _enable_generation and app_epoch == _runtime_app_epoch
	end
	local _, source = require("ai.engine.preferences").get_many({ require("settings.engine.keys").KEY.LLM_MODELS_OLLAMA })
	local profiles = get_profiles()
	local selected = current() and profiles and type(profiles.set_model) == "function"
		and profiles.set_model(model_name, source, current) == true and current() or false
	if selected then require("ai.engine.local_servers.warmup").schedule("model selected") end
	return selected
end

function M.refresh_models()
	if _runtime_closed or _scope_owner then return false end
	local profiles = get_profiles()
	if profiles and type(profiles.refresh_models) == "function" then return profiles.refresh_models() end
	return nil
end

function M.get_base_url()
	local profiles = get_profiles()
	return profiles and type(profiles.get_base_url) == "function" and profiles.get_base_url() or nil
end

--- Downloads one Ollama model asynchronously, then selects the installed tag.
--- @param model_tag string
--- @param label string
--- @param on_done function|nil
--- @return boolean
function M.download_model(model_tag, label, on_done)
	if _runtime_closed or _scope_owner then return false end
	local revision, app_epoch = _enable_generation, _runtime_app_epoch
	local function current()
		return not _runtime_closed and _scope_owner == nil
			and revision == _enable_generation and app_epoch == _runtime_app_epoch
	end
	local base_url = M.get_base_url()
	local ok_download, Download = pcall(require, "ai.engine.local_servers.model_download")
	if not current() or not base_url or not ok_download or type(Download.start) ~= "function" then return false end
	return (Download.start(base_url, model_tag, label, function(succeeded, tag)
		if not current() then return end
		if succeeded then
			local profiles = get_profiles()
			if not current() then return end
			if not profiles or type(profiles.refresh_models_after_mutation) ~= "function" then succeeded = false
			else
				profiles.refresh_models_after_mutation()
				if not current() then return end
				if not M.set_model(tag) then succeeded = false end
			end
		end
		if _runtime_closed or _scope_owner then return end
		if type(on_done) == "function" then on_done(succeeded, tag) end
	end, current))
end

--- Cancels a model pull owned by this engine.
--- @return boolean
function M.cancel_model_download()
	local ok_download, Download = pcall(require, "ai.engine.local_servers.model_download")
	return not ok_download or type(Download.shutdown) ~= "function" or Download.shutdown() == true
end

--- Removes one installed Ollama model, then lists the installed models again.
--- The selection is left alone, as on Windows and macOS: a prediction asked of
--- the removed model offers its download.
--- @param model_tag string Ollama-native model identity.
--- @param on_done function Receives (succeeded, tag, reason) once Ollama answered.
--- @return boolean dispatched
function M.delete_model(model_tag, on_done)
	if _runtime_closed or _scope_owner or type(on_done) ~= "function" then return false end
	local revision, app_epoch = _enable_generation, _runtime_app_epoch
	local function current()
		return not _runtime_closed and _scope_owner == nil
			and revision == _enable_generation and app_epoch == _runtime_app_epoch
	end
	local base_url = M.get_base_url()
	if not base_url then return false end
	return require("ai.engine.local_servers.model_delete").start(base_url, model_tag, function(succeeded, tag, reason)
		if not current() then return end
		if succeeded then
			local profiles = get_profiles()
			if profiles and type(profiles.refresh_models_after_mutation) == "function" then
				profiles.refresh_models_after_mutation()
			end
		end
		if current() then on_done(succeeded, tag, reason) end
	end, current) == true
end

--- Cancels a model removal owned by this engine.
--- @return boolean settled
function M.cancel_model_delete()
	return require("ai.engine.local_servers.model_delete").cancel() == true
end

function M.get_max_tokens() return _max_tokens or PromptBuilder.DEFAULT_MAX_TOKENS end

function M.set_max_tokens(value)
	local tokens = tonumber(value)
	if not tokens or tokens ~= tokens or tokens == math.huge or tokens < 1 then return false end
	_max_tokens = math.floor(tokens)
	return true
end

function M.get_temperature()
	return Settings.get("temperature") or HttpBridge.DEFAULT_TEMPERATURE
end

function M.set_temperature(value) return Settings.set("temperature", tonumber(value)) end
function M.get_max_context() return max_context_chars() end

function M.set_max_context(value)
	return Settings.set(require("settings.engine.keys").LEAF.CONTEXT_LENGTH, value)
end

function M.get_stop_sequences() return {} end

--- Compatibility query retained for UI bridges: Linux suggestions are explicit.
function M.is_auto_inject() return false end

--- Acquires the prediction gate before scope cancellation or publication.
--- @param owner table Transaction identity.
--- @return boolean acquired
function M.acquire_configuration(owner)
	if _runtime_closed or _scope_owner or type(owner) ~= "table" then return false end
	_scope_owner = owner
	_runtime_app_epoch = _runtime_app_epoch + 1
	_enable_generation = _enable_generation + 1
	return true
end

--- Releases only the settled transaction's prediction admission.
--- @param owner table Transaction identity.
--- @return boolean released
function M.release_configuration(owner)
	if _scope_owner ~= owner or owner.pending() then return false end
	_scope_owner = nil
	return true
end

--- Cancels native work before taking a reversible preference snapshot.
--- Completed cancellations are intentionally not replayed: a remote prompt may
--- already have been billed. Refusals retain ownership for an explicit retry.
--- @param owner table Admission identity.
--- @return boolean quiescent
function M.quiesce_configuration(owner)
	if _scope_owner ~= owner then return false end
	if _cancel_selection then
		local checked, acknowledged = pcall(_cancel_selection)
		if not checked or acknowledged ~= true or _scope_owner ~= owner then return false end
	end
	if not stop_runtime_app() then return false end
	if _enable_admission and _enable_admission.cancel() ~= true then return false end
	if _pending_trigger then
		local timer = _pending_trigger
		_pending_trigger = nil
		_debounce.plan:on_cancel()
		if not _debounce.retire(timer) then return false end
	end
	if _rate_timer then
		local timer = _rate_timer
		_rate_timer = nil
		if not _debounce.retire(timer) then return false end
	end
	_tone_generation = _tone_generation + 1
	M.drop_vision("configuration change")
	M.drop_agent_triage("configuration change")
	if not _debounce.drain_retired() then return false end
	-- Backend connectivity probes share these owners, even when the prediction
	-- engine did not start them. Model downloads have a separate HTTP owner.
	local backends = { get_ollama(), get_remote() }
	if #backends ~= 2 then return false end
	for _, backend in ipairs(backends) do if backend.cancel() ~= true then return false end end
	_inflight_backend = nil
	advance_request_epoch()
	_predicting = false
	if _overlay and _overlay.hide() ~= true then return false end
	_suggestions, _suggestion_context, _offer_notified = {}, nil, false
	return true
end

--- Captures only a quiescent gate; cancelled external work is not reversible.
--- @param owner table Admission identity.
--- @return table|nil snapshot
function M.configuration_snapshot(owner)
	if _scope_owner ~= owner or next(_debounce.retired) ~= nil or _predicting or _pending_trigger or _rate_timer
		or _inflight_backend or _vision_flow or _agent_timer or _agent_triage
		or (_enable_admission and _enable_admission.pending()) or M.runtime_pending() then return nil end
	return { enabled = _enabled }
end

--- Applies the desired prediction gate without inference or buffer edits.
--- @param owner table Admission identity.
--- @param snapshot table Desired enabled state.
--- @return boolean applied
function M.apply_configuration(owner, snapshot)
	if _runtime_closed or _scope_owner ~= owner or type(snapshot.enabled) ~= "boolean" then return false end
	if not M.quiesce_configuration(owner) then return false end
	_enabled = snapshot.enabled
	if not _enabled then M.stop_live("AI switched off", false) end
	return _enabled == snapshot.enabled
end

-- Isolate observer locals from this large original engine chunk.
(function()

	local collision_init, collision_handle, collision_accept = M.init, M.handle_shortcut, M.accept
	local collision_tab, collision_digit_table = EvdevCodes.KEY_TAB, EvdevCodes.DIGIT_ROW_SLOT
	local collision_digits = {}
	for code, slot in pairs(collision_digit_table) do collision_digits[code] = slot end

	local function collision_modifiers(chord)
		local result = {}
		for _, role in ipairs(chord) do result[role == "cmd" and "super" or role] = true end
		return result
	end

	local function collision_roles_current()
		if not rawequal(package.loaded["platform.input.evdev_codes"], EvdevCodes) or EvdevCodes.KEY_TAB ~= collision_tab
			or not rawequal(EvdevCodes.DIGIT_ROW_SLOT, collision_digit_table)
			or getmetatable(collision_digit_table) ~= nil then return false end
		for code, slot in pairs(collision_digit_table) do if collision_digits[code] ~= slot then return false end end
		for code, slot in pairs(collision_digits) do if collision_digit_table[code] ~= slot then return false end end
		return true
	end

	--- Captures the genuine configured tooltip input domain, without polling an offer.
	--- This observes original construction/preferences; it grants no native/output rights.
	--- @return table|nil frame Detached configured claims and original lifetime guards.
	function M.capture_collision_inventory()
		local construction = Collision.construction
		if type(construction) ~= "table" or _scope_owner or not _runtime_closed and _enabled ~= true
			or type(Collision.navigation) ~= "function" then return nil end
		local captured, navigation = pcall(Collision.navigation)
		if not captured or type(navigation) ~= "table" or type(navigation.current) ~= "function"
			or type(navigation.sealed) ~= "function" or navigation.current() ~= true
			or type(_enabled) ~= "boolean" or navigation.enabled ~= _enabled then return nil end
		local enabled, closed, revision, request, app = _enabled, _runtime_closed, _enable_generation, _request_epoch, _runtime_app_epoch
		local overlay, pause = _overlay, _is_paused
		local function runtime()
			if not rawequal(package.loaded["ai.engine.prediction.engine"], M) or getmetatable(M) ~= nil
				or M.init ~= collision_init or M.handle_shortcut ~= collision_handle or M.accept ~= collision_accept
				or M.capture_collision_inventory ~= Collision.factory or not rawequal(Collision.construction, construction)
				or _runtime_closed ~= closed or _scope_owner or _enabled ~= enabled or _enable_generation ~= revision
				or _request_epoch ~= request or _runtime_app_epoch ~= app
				or _is_paused ~= pause or not rawequal(_overlay, overlay) or not rawequal(overlay, construction.overlay)
				or _apply_prediction ~= construction.apply or not collision_roles_current()
				or not rawequal(package.loaded["ai.engine.settings.navigation_settings"], NavigationSettings)
				or NavigationSettings.capture_collision_configuration ~= Collision.navigation
				or navigation.sealed() ~= true then return false end
			return overlay == nil or getmetatable(overlay) == nil and rawget(overlay, "move") == construction.move
				and rawget(overlay, "is_showing") == construction.showing and rawget(overlay, "active_index") == construction.active
		end
		local function current()
			return runtime() and navigation.current() == true and runtime()
		end
		if not current() then return nil end
		local claims = {}
		if not closed then
			local validation_mods, navigation_mods = collision_modifiers(navigation.validation), collision_modifiers(navigation.navigation)
			if type(construction.move) == "function" then
				for code in pairs(ARROW_NAVIGATION_DELTA) do
					claims[#claims + 1] = { kind = "chord", binding = "prediction__navigation", code = code, mods = navigation_mods }
				end
				claims[#claims + 1] = { kind = "chord", binding = "prediction__shift_tab", code = collision_tab, mods = { shift = true } }
			end
			for code, slot in pairs(collision_digits) do
				claims[#claims + 1] = { kind = "chord", binding = "prediction__digit_" .. slot, code = code, mods = validation_mods }
			end
			for digit = 0, 9 do
				for _, prefix in ipairs({ "", "kp", "kp_" }) do
					claims[#claims + 1] = { kind = "logical", binding = "prediction__logical_digit_" .. digit,
						key = prefix .. digit, mods = validation_mods }
				end
			end
			-- A live/agent request can legitimately create a future plain-Tab offer.
			claims[#claims + 1] = { kind = "chord", binding = "prediction__live_agent_tab", code = collision_tab, mods = {} }
		end
		if not current() then return nil end
		return { path = navigation.path, content = navigation.content, status = navigation.status,
			claims = claims, current = current, sealed = runtime }
	end
	Collision.factory = M.capture_collision_inventory

end)()

return M
