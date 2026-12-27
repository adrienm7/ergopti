--- ai/engine/prediction/vision_request.lua

--- ==============================================================================
--- MODULE: Screen Reading Requests (Linux)
--- DESCRIPTION:
--- Sends a screenshot to the vision model an llm_screen_region, llm_screen_full
--- or llm_screen_error binding names and returns the model's answer text. The
--- request bodies come from the shared _shared/ai/engine/prediction/vision.lua; this module
--- adds the address and the credentials.
---
--- FEATURES & RATIONALE:
--- 1. "local" is the local Ollama server's /api/chat, whatever backend the AI
---    menu uses for text: a vision model runs there even when the predictions
---    go to a remote API.
--- 2. Any other backend is a provider of api_providers.json, reached through
---    api_remote.endpoint() with the key the user stored for that provider, so
---    the URL rules, headers and key handling are the predictions' own.
--- 3. The request has its own HTTP owner: it never cancels, and is never
---    cancelled by, a prediction in flight.
--- 4. Neither the image nor the model's transcription is ever logged.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Json = require("core.text.engine.json")
local Vision = require("ai.engine.prediction.vision")
local LocalModelPolicy = require("ai.engine.ollama.local_model_policy")

local LOG = "ai.engine.prediction.vision_request"

-- The HTTP owner of the vision request, apart from the predictions' owners
local OWNER = "llm_vision"

-- The request format of the local backend (vision.lua)
local LOCAL_FORMAT = "ollama"

-- The decoded vision.json, loaded once
local _config = nil
local _active_request = nil
local _request_epoch = 0




-- =========================================
-- =========================================
-- ======= 1/ Configuration ================
-- =========================================
-- =========================================

--- Parses vision.json. Exposed for tests.
--- @param text string|nil The file's content.
--- @return table|nil config, string|nil reason
function M.parse_config(text)
	local root = type(text) == "string" and Json.decode(text) or nil
	if type(root) ~= "table" then return nil, "vision.json is missing or not JSON" end
	for _, key in ipairs({ "screen_tag", "answer_tag", "image_mime", "read_prompt" }) do
		if type(root[key]) ~= "string" or root[key] == "" then return nil, "vision.json has no " .. key end
	end
	for _, key in ipairs({ "max_image_edge", "read_max_tokens", "answer_max_tokens" }) do
		local value = root[key]
		if type(value) ~= "number" or value < 1 or value % 1 ~= 0 then
			return nil, "vision.json " .. key .. " is not a positive integer"
		end
	end
	if type(root.default_models) ~= "table" then return nil, "vision.json has no default_models" end
	-- answers are the region and full-screen actions', error_answers
	-- llm_screen_error's: each list is offered in its order.
	for _, list in ipairs({ "answers", "error_answers" }) do
		if type(root[list]) ~= "table" or #root[list] == 0 then return nil, "vision.json has no " .. list end
		for index, answer in ipairs(root[list]) do
			if type(answer) ~= "table" or type(answer.id) ~= "string" or type(answer.prompt) ~= "string"
				or answer.prompt == "" then
				return nil, "vision.json " .. list .. " entry " .. index .. " is invalid"
			end
		end
	end
	return root, nil
end

--- The shipped vision.json. A missing or malformed file is an installation
--- fault: the screen actions refuse to run, and the reason is logged once.
--- @return table|nil config
function M.config()
	if _config then return _config end
	local path = require("core.fs.engine.paths").shared("ai/data/vision.json")
	local text, status
	if path then text, status = require("core.text.engine.toml_codec.writer").read_classified(path) end
	if status ~= "ok" then text = nil end
	local config, reason = M.parse_config(text)
	if not config then
		Logger.error(LOG, "Screen reading unavailable: %s.", tostring(reason))
		return nil
	end
	_config = config
	return _config
end

--- The backends a binding or a setting may name, for the editors: the local
--- server first, then the API providers serving the use in catalogue order
--- (api_remote.serves: Backboard and Jev read no image, Jev chats with no one).
--- The screen actions use vision.json's default models; the agent passes
--- agent.json's.
--- @param default_models table|nil backend -> default model; nil for vision.json's.
--- @param use string|nil "vision" (default), "chat" or "system1".
--- @return table Array of { value, label, defaultModel } ("" when the backend has no default).
function M.backend_choices(default_models, use)
	local defaults = default_models
	if defaults == nil then
		local config = M.config()
		defaults = config and config.default_models or {}
	end
	local choices = { {
		value = Vision.LOCAL_BACKEND,
		label = require("core.i18n.engine.i18n").get("llm.vision.local_backend"),
		defaultModel = defaults[Vision.LOCAL_BACKEND] or "",
	} }
	for _, provider in ipairs(require("ai.engine.api.api_remote").providers_for(use or "vision")) do
		choices[#choices + 1] = { value = provider.id, label = provider.label, defaultModel = defaults[provider.id] or "" }
	end
	return choices
end




-- =========================================
-- =========================================
-- ======= 2/ Target =======================
-- =========================================
-- =========================================

--- The API entry holding the user's key for a provider: the active entry when
--- it is that provider's, else the first one added. The agent's backends are
--- reached with the same key.
--- @param provider_id string
--- @return table|nil entry
function M.entry_for(provider_id)
	local Entries = require("ai.engine.settings.api_entries")
	local active = Entries.active()
	if type(active) == "table" and active.provider == provider_id then return active end
	for _, entry in ipairs(Entries.list()) do
		if entry.provider == provider_id then return entry end
	end
	return nil
end

--- Where a vision request for a backend goes.
--- @param backend string The binding's backend id.
--- @param model string The resolved vision model.
--- @return table|nil target { url, headers, format, provider?, model? }, string|nil reason
function M.resolve_target(backend, model)
	if backend == Vision.LOCAL_BACKEND then
		local profiles = require("ai.engine.settings.profiles")
		local Bridge = require("ai.engine.bridge")
		local base_url = profiles.get_base_url() or Bridge.resolve_base_url()
		local url = Bridge.ollama_endpoint(base_url, "chat")
		if not url then return nil, "invalid Ollama origin" end
		return { url = url, headers = { ["Content-Type"] = "application/json" }, format = LOCAL_FORMAT, base_url = base_url }, nil
	end
	local Remote = require("ai.engine.api.api_remote")
	if not Remote.provider(backend) then return nil, "unknown provider " .. backend end
	if not Remote.serves(backend, "vision") then return nil, "the provider " .. backend .. " reads no image" end
	local entry = M.entry_for(backend)
	if not entry then return nil, "no API key is stored for " .. backend end
	-- The endpoint names its provider and model, which send() completes the
	-- body for (thinking off).
	return Remote.endpoint(entry, model)
end

--- Resolves a vision target once its key's access token is usable: at once
--- for a local backend, a provider sending its key as is or a fresh token,
--- else when the exchange of the access lease (api_remote.prepare_access)
--- settles, so the first vision request to watsonx or Vertex AI waits for
--- its token instead of being refused while it is fetched.
--- @param backend string The binding's backend id.
--- @param model string The resolved vision model.
--- @param on_target function on_target(target|nil, reason|nil), called exactly once.
function M.prepare_target(backend, model, on_target)
	if type(on_target) ~= "function" then error("vision_request.prepare_target requires a callback", 2) end
	local entry = backend ~= Vision.LOCAL_BACKEND and M.entry_for(backend) or nil
	if not entry then return on_target(M.resolve_target(backend, model)) end
	require("ai.engine.api.api_remote").prepare_access(entry, function(ok, reason)
		if not ok then return on_target(nil, reason or "the access token could not be fetched") end
		on_target(M.resolve_target(backend, model))
	end)
end




-- =========================================
-- =========================================
-- ======= 3/ Transport ====================
-- =========================================
-- =========================================

--- The answer text of a response body, or nil.
--- @param format string
--- @param body string
--- @return string|nil
local function extract_text(format, body)
	if format ~= LOCAL_FORMAT then return require("ai.engine.api.api_remote").extract_text(format, body) end
	local root = type(body) == "string" and Json.decode(body) or nil
	local message = type(root) == "table" and root.message or nil
	return type(message) == "table" and type(message.content) == "string" and message.content or nil
end

--- Builds what posts the bodies of one request. Only the reply of its latest post
--- counts: a first refusal that comes again must not fail the second try.
--- @param target table resolve_target() output.
--- @return function post post(encoded, on_result) -> boolean dispatched
local function poster(target)
	local latest = 0
	return function(encoded, on_result)
		latest = latest + 1
		local attempt = latest
		return require("core.network.adapters.http_client").post(target.url, target.headers, encoded, function(result)
			if attempt == latest then on_result(result) end
		end, { owner = OWNER, timeout_ms = require("core.timing.engine.timings").ms("llm", "request_timeout_ms") }) == true
	end
end

--- Sends one vision request. on_done(text, err) is called exactly once unless
--- cancel() withdraws the request first.
--- @param target table resolve_target() output.
--- @param body table vision.build_request() output.
--- @param on_done function
--- @return boolean dispatched
function M.send(target, body, on_done)
	local added = {}
	if target.format ~= LOCAL_FORMAT then
		local _
		_, added = require("ai.engine.api.api_remote").complete_body(target.provider, target.model, body)
	end
	local retried = false
	local encoded = Json.encode(body)
	if type(encoded) ~= "string" then
		Logger.error(LOG, "Vision request could not be encoded.")
		on_done(nil, "request could not be encoded")
		return false
	end
	if _active_request and M.cancel() ~= true then return false end
	_request_epoch = _request_epoch + 1
	local request = { epoch = _request_epoch, terminal = false }
	_active_request = request
	local function current()
		return _active_request == request and request.epoch == _request_epoch and not request.terminal
	end
	local function finish(text, err)
		if not current() then return end
		request.terminal = true
		_active_request = nil
		on_done(text, err)
	end
	-- Image and transcription never enter the logs; only the encoded size does.
	Logger.info(LOG, "Vision request → %s (format=%s, %d byte(s)).",
		require("ai.engine.api.api_remote").redact_url(target.url), target.format, #encoded)
	local function dispatch()
		if not current() then return false end
		local post = poster(target)
		local function on_result(result)
			if not current() then return end
			if type(result) ~= "table" or result.ok ~= true then
				-- A refused thinking field: the same request once more without it
				if not retried and target.format ~= LOCAL_FORMAT and require("ai.engine.api.api_remote")
					.thinking_refusal(target.provider, target.model, result, added, body) then
					retried = true
					local again = Json.encode(body)
					if type(again) == "string" and post(again, on_result) then return end
				end
				local missing = target.format == LOCAL_FORMAT
					and LocalModelPolicy.response_failure(result, target.base_url) or nil
				if missing then finish(nil, missing) return end
				local status = type(result) == "table" and result.status or 0
				local server = type(result) == "table" and require("ai.engine.api.api_remote").server_message(result.error_body)
				local detail = status ~= 0 and string.format("HTTP %d%s", status, server and (": " .. server) or "")
					or tostring(type(result) == "table" and result.error or "transport failed")
				-- The provider may repeat the key it refuses
				finish(nil, require("ai.engine.api.sent_secrets").mask(detail, target.url, target.headers))
				return
			end
			local text = extract_text(target.format, result.body)
			if not text or text == "" then finish(nil, "the response holds no answer text") return end
			finish(text, nil)
		end
		return post(encoded, on_result)
	end
	if target.format == LOCAL_FORMAT then
		return require("ai.engine.ollama.local_model_probe").verify(target.base_url, body.model, OWNER,
			function(installed, reason)
				if not current() then return end
				if installed == nil then finish(nil, reason) return end
				if installed == false then finish(nil, LocalModelPolicy.failure(body.model, target.base_url)) return end
				dispatch()
			end)
	end
	return dispatch()
end

--- Withdraws the vision request in flight; its callback is not called.
--- @return boolean cancelled
function M.cancel()
	if require("core.network.adapters.http_client").cancel(OWNER) ~= true then return false end
	_request_epoch = _request_epoch + 1
	if _active_request then _active_request.terminal = true end
	_active_request = nil
	return true
end

--- Forgets the loaded configuration (tests).
function M._reset_for_test()
	_config, _active_request, _request_epoch = nil, nil, 0
end

return M
