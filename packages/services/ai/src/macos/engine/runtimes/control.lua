--- ai/engine/runtimes/control.lua

--- ==============================================================================
--- MODULE: Local Runtime Control (programmatic entry point)
--- DESCRIPTION:
--- The stable API that starts one (runtime, model) pair, waits until it
--- answers in the OpenAI dialect, and stops it: MTPLX, MLX (mlx_lm.server) and
--- the owned Ollama. The benchmark of the test section compares runtimes
--- through it; nothing here touches the user's selected backend.
---
--- FEATURES & RATIONALE:
--- 1. One session shape for every runtime: { runtime, model, model_id,
---    base_url, openai_base_url, stop(cb) }, so a caller sends the same
---    POST <openai_base_url>/chat/completions whatever runs the model.
--- 2. Catalogue names or native ids: "Qwen3.5-9B" resolves through models.json
---    (urls.mtplx / urls.mlx / urls.ollama); a repository id or an Ollama tag
---    is used as given.
--- 3. Fail fast: an unsupported runtime, a missing runtime or model, a busy
---    port range or a server that never answers settles start with a named
---    reason; nothing is downloaded behind the caller's back.
--- 4. MLX and MTPLX servers run on a free port of mtplx_runtime.json's range,
---    beside (never instead of) the user's own MLX server; Ollama keeps its
---    owned daemon, and stop unloads the model (keep_alive 0).
--- ==============================================================================

local M = {}

local Logger    = require("core.logger.engine.logger")
local Json      = require("core.text.engine.json")
local Lifecycle = require("ai.engine.runtimes.server_lifecycle")
local Catalogue = require("ai.engine.local_servers.model_catalogue")
local Mtplx     = require("ai.engine.runtimes.mtplx")

local LOG = "ai.engine.runtimes.control"

-- The runtimes start() accepts, in display order.
M.RUNTIMES = { "mtplx", "mlx", "ollama" }

-- Why a start did not answer (besides server_lifecycle's own reasons), from
-- the shared benchmark core that names them in its report.
local SKIP_REASON = require("ai.engine.benchmark_core").SKIP_REASON
M.REASON_UNKNOWN_RUNTIME = SKIP_REASON.unknown_runtime
M.REASON_UNSUPPORTED     = SKIP_REASON.unsupported
M.REASON_RUNTIME_MISSING = SKIP_REASON.runtime_missing
M.REASON_MODEL_MISSING   = SKIP_REASON.model_missing
M.REASON_NO_FREE_PORT    = SKIP_REASON.no_free_port

local _deps = nil





-- ===============================
-- ===============================
-- ======= 1/ Dependencies =======
-- ===============================
-- ===============================

--- The live collaborators, or the ones a test injected.
--- @return table deps { host, mlx_runtime = fn() -> installed, python, ollama_base_url = fn() -> string }
local function deps()
	if _deps then return _deps end
	return {
		host = require("ai.adapters.runtime_host"),
		mlx_runtime = function()
			return require("ai.engine.local_servers.mlx_deps_checker").runtime_installed()
		end,
		ollama_base_url = function() return require("ai.engine.api.ollama").get_base_url() end,
	}
end

--- Injects collaborators (tests); nil restores the live ones.
--- @param replacement table|nil As deps() returns.
function M.set_deps(replacement)
	_deps = replacement
	Mtplx.set_host(replacement and replacement.host or nil)
end





-- ===================================
-- ===================================
-- ======= 2/ Model Resolution =======
-- ===================================
-- ===================================

--- Reads models.json through the host.
--- @return table catalogue
local function catalogue()
	local host = deps().host
	local raw = host.read_file(host.shared_path("ai/data/models.json") or "")
	local decoded = type(raw) == "string" and Json.decode(raw) or nil
	return type(decoded) == "table" and decoded or {}
end

--- The repository id of a Hugging Face URL.
local function repo_of(url)
	return type(url) == "string" and url:match("^https://huggingface%.co/([%w%._%-]+/[%w%._%-]+)/?$") or nil
end

--- Resolves a catalogue name or a native id to the id a runtime loads.
--- @param runtime string "mtplx", "mlx" or "ollama".
--- @param model string Catalogue name ("Qwen3.5-9B"), repository id or Ollama tag.
--- @return string|nil native_id
function M.resolve_model(runtime, model)
	if type(model) ~= "string" or model == "" then return nil end
	for _, provider in ipairs(catalogue()) do
		for _, family in ipairs(type(provider.families) == "table" and provider.families or {}) do
			for _, entry in ipairs(type(family.models) == "table" and family.models or {}) do
				if entry.name == model then
					local urls = type(entry.urls) == "table" and entry.urls or {}
					if runtime == "ollama" then return Catalogue.runtime_name(entry, "ollama") end
					return repo_of(urls[runtime])
				end
			end
		end
	end
	if runtime == "ollama" then return model:match("^[%w%._%-/:]+$") and model or nil end
	return Mtplx.valid_repo(model) and model or nil
end

--- The runtimes of a catalogue model, in M.RUNTIMES order, for a picker.
--- @param model string Catalogue name.
--- @return table runtimes { { backend, runtime_name } }
function M.runtimes_of(model)
	for _, provider in ipairs(catalogue()) do
		for _, family in ipairs(type(provider.families) == "table" and provider.families or {}) do
			for _, entry in ipairs(type(family.models) == "table" and family.models or {}) do
				if entry.name == model then return Catalogue.runtimes(entry, M.RUNTIMES) end
			end
		end
	end
	return {}
end

--- Whether each runtime can run on this Mac now.
--- @return table list { { id, available, reason } }
function M.available_runtimes()
	local list = {}
	local supported, reason_key = Mtplx.support()
	list[#list + 1] = { id = "mtplx", available = supported and Mtplx.runtime_installed(),
		reason = (not supported and reason_key) or (not Mtplx.runtime_installed() and M.REASON_RUNTIME_MISSING) or nil }
	local mlx_ok = deps().host.arch() == "arm64" and deps().mlx_runtime() == true
	list[#list + 1] = { id = "mlx", available = mlx_ok, reason = not mlx_ok and M.REASON_RUNTIME_MISSING or nil }
	list[#list + 1] = { id = "ollama", available = true }
	return list
end





-- =================================
-- =================================
-- ======= 3/ Runtime Starts =======
-- =================================
-- =================================

--- Starts mlx_lm.server from the MLX venv on a free port.
local function start_mlx(repo, on_ready)
	local installed, python = deps().mlx_runtime()
	if deps().host.arch() ~= "arm64" then return on_ready(false, M.REASON_UNSUPPORTED) end
	if installed ~= true or type(python) ~= "string" then return on_ready(false, M.REASON_RUNTIME_MISSING) end
	local config = Mtplx.config()
	Mtplx.find_free_port(function(port)
		if not port then return on_ready(false, M.REASON_NO_FREE_PORT) end
		local host = deps().host
		local base = "http://" .. config.host .. ":" .. port
		local server = Lifecycle.new({
			spawn = function(spec, on_exit) return host.spawn(spec, on_exit) end,
			probe = function(url, cb) host.probe(url, cb) end,
			after = function(seconds, fn) return host.after(seconds, fn) end,
		}, {
			label = "MLX benchmark server " .. repo,
			command = python,
			arguments = { "-m", "mlx_lm.server", "--model", repo, "--host", config.host, "--port", tostring(port) },
			environment = { HF_HUB_OFFLINE = "1" },
			base_url = base, ready_path = "/v1/models",
			ready_timeout_sec = config.ready_timeout_sec, poll_interval_sec = config.ready_poll_interval_sec,
			stop_grace_sec = config.stop_grace_sec,
		})
		server.start(function(ok, reason)
			if not ok then return on_ready(false, reason) end
			on_ready(true, nil, {
				runtime = "mlx", model = repo, model_id = repo, port = port, base_url = base,
				openai_base_url = base .. "/v1",
				stop = function(callback) server.stop(callback) end,
			})
		end)
	end)
end

--- Loads a pulled Ollama model in the owned daemon.
local function start_ollama(tag, on_ready)
	local host = deps().host
	local base = deps().ollama_base_url()
	host.probe(base .. "/api/tags", function(status, body)
		if status ~= 200 then return on_ready(false, M.REASON_RUNTIME_MISSING) end
		local listed = type(body) == "string" and Json.decode(body) or nil
		local found = false
		for _, model in ipairs(type(listed) == "table" and type(listed.models) == "table" and listed.models or {}) do
			if type(model) == "table" and (model.name == tag or model.model == tag) then found = true end
		end
		if not found then return on_ready(false, M.REASON_MODEL_MISSING) end
		host.post(base .. "/api/generate", Json.encode({ model = tag, prompt = "", keep_alive = "30m", stream = false }),
			function(load_status)
				if load_status ~= 200 then return on_ready(false, Lifecycle.FAILURE_EXITED, load_status) end
				on_ready(true, nil, {
					runtime = "ollama", model = tag, model_id = tag, base_url = base, openai_base_url = base .. "/v1",
					stop = function(callback)
						host.post(base .. "/api/generate", Json.encode({ model = tag, keep_alive = 0 }), function()
							if type(callback) == "function" then callback() end
						end)
					end,
				})
			end)
	end)
end

--- Starts one (runtime, model) pair and reports once it answers.
--- @param request table { runtime = "mtplx"|"mlx"|"ollama", model = catalogue name or native id }.
--- @param on_ready function Receives (ok, reason, session); session =
---        { runtime, model, model_id, base_url, openai_base_url, stop = fn(callback) }.
--- @return boolean started False when the request was refused at once (on_ready already called).
function M.start(request, on_ready)
	if type(on_ready) ~= "function" then error("runtimes.control.start: on_ready must be a function", 2) end
	local runtime = type(request) == "table" and request.runtime or nil
	local known = false
	for _, id in ipairs(M.RUNTIMES) do if id == runtime then known = true end end
	if not known then
		on_ready(false, M.REASON_UNKNOWN_RUNTIME)
		return false
	end
	local native = M.resolve_model(runtime, request.model)
	if not native then
		on_ready(false, M.REASON_MODEL_MISSING)
		return false
	end
	Logger.start(LOG, "Starting %s for %s (%s)…", runtime, tostring(request.model), native)
	local settled = false
	local function settle(ok, reason, session)
		if settled then return end
		settled = true
		if ok then
			Logger.success(LOG, "%s answers for %s at %s.", runtime, native, session.openai_base_url)
		else
			Logger.error(LOG, "%s did not start for %s: %s.", runtime, native, tostring(reason))
		end
		on_ready(ok, reason, session)
	end
	if runtime == "mtplx" then
		local options = nil
		local ok_env, NetworkEnv = pcall(require, "ai.engine.api.network_env")
		if ok_env and not _deps then options = { prelude = NetworkEnv.prelude("MTPLX-SERVE") } end
		Mtplx.start(native, settle, options)
	elseif runtime == "mlx" then
		start_mlx(native, settle)
	else
		start_ollama(native, settle)
	end
	return true
end

--- Stops a session start() delivered.
--- @param session table The session.
--- @param callback function|nil Called once it stopped.
function M.stop(session, callback)
	if type(session) ~= "table" or type(session.stop) ~= "function" then
		if type(callback) == "function" then callback() end
		return
	end
	Logger.info(LOG, "Stopping %s for %s…", tostring(session.runtime), tostring(session.model))
	session.stop(callback)
end

return M
