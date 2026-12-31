--- ai/engine/runtimes/mtplx.lua

--- ==============================================================================
--- MODULE: MTPLX Runtime Owner (macOS)
--- DESCRIPTION:
--- Owns the MTPLX runtime on an Apple silicon Mac: whether this Mac can run
--- it, its pinned virtualenv and the install that builds it, the model packs
--- and their pull, and the servers it starts, one per (pack, port), stopped
--- by their owner or when Hammerspoon stops.
---
--- FEATURES & RATIONALE:
--- 1. One source: every name, flag, port and delay comes from
---    common/ai/data/mtplx_runtime.json; nothing here repeats one.
--- 2. Supported only where MTPLX runs: macOS 14 or later on Apple silicon.
---    support() names the reason key of every other Mac.
--- 3. Never the MTPLX app's state: the app's own venv, its own model folder
---    (--cache-dir) and a free port of its own range, never port 8000.
--- 4. Ready means loaded: a server is ready only when /v1/models lists a model
---    MTPLX owns; its id is what the OpenAI requests then name.
--- 5. No orphan: each server gets MTPLX_APP_PARENT_PID, so the serve wrapper
---    stops it when Hammerspoon dies, and stop_all() terminates every server
---    on a controlled reload or quit.
--- 6. OS access only through ai/adapters/runtime_host.lua (set_host() in tests).
--- ==============================================================================

local M = {}

local Logger    = require("core.logger.engine.logger")
local Json      = require("core.text.engine.json")
local Lifecycle = require("ai.engine.runtimes.server_lifecycle")

local LOG = "ai.engine.runtimes.mtplx"

local _host = nil
local _config = nil
-- Live servers by handle; each { server, repo, port, model_id }.
local _servers = {}
-- The running install, or nil: { waiters = { fn } }.
local _install = nil
-- Running pulls by repo: { waiters = { fn }, percent = integer|nil }.
local _pulls = {}





-- =========================================
-- =========================================
-- ======= 1/ Host and Configuration =======
-- =========================================
-- =========================================

--- The OS adapter (the real one unless a test set another).
--- @return table host
local function host()
	if _host == nil then _host = require("ai.adapters.runtime_host") end
	return _host
end

--- Replaces the OS adapter; tests pass a fake host, nil restores the real one.
--- @param replacement table|nil Host table.
function M.set_host(replacement)
	_host = replacement
	_config = nil
	_servers, _install, _pulls = {}, nil, {}
end

--- Reads mtplx_runtime.json once; a missing or malformed file is a broken
--- install, so it raises.
--- @return table config
function M.config()
	if _config then return _config end
	local path = host().shared_path("ai/data/mtplx_runtime.json")
	if type(path) ~= "string" then error("mtplx: the shared tree cannot be resolved") end
	local raw = host().read_file(path)
	local decoded = type(raw) == "string" and Json.decode(raw) or nil
	if type(decoded) ~= "table" or type(decoded.port_range) ~= "table" or type(decoded.serve_arguments) ~= "table"
		or type(decoded.pull_arguments) ~= "table" or type(decoded.platform) ~= "table" then
		error("mtplx: " .. path .. " is missing or malformed")
	end
	_config = decoded
	return decoded
end





-- ========================================
-- ========================================
-- ======= 2/ Support and Locations =======
-- ========================================
-- ========================================

--- Whether this Mac can run MTPLX.
--- @return boolean supported
--- @return string|nil reason_key Locale key of why it cannot.
function M.support()
	local config = M.config()
	if host().arch() ~= config.platform.arch then return false, config.unsupported_reason_keys.macos_intel end
	local major = host().os_major()
	if type(major) ~= "number" or major < config.platform.min_macos_major then
		return false, config.unsupported_reason_keys.macos_too_old
	end
	return true, nil
end

--- The Application Support folder of the driver.
--- @return string|nil folder
local function support_dir()
	local home = host().getenv("HOME")
	if type(home) ~= "string" or home:sub(1, 1) ~= "/" then return nil end
	return home .. "/" .. require("core.fs._generated.app_dirs").macos.support_relative
end

--- The venv ensure-mtplx-deps.sh publishes: Application Support under the
--- launcher (its bundle is read-only), beside the driver in a checkout.
--- @return string|nil venv
function M.venv_dir()
	if host().getenv("ERGOPTI_CONFIG_DIR") then
		local support = support_dir()
		return support and (support .. "/mtplx-venv") or nil
	end
	local root = host().driver_root()
	return root and (root .. "/.venv-mtplx") or nil
end

--- The mtplx console script of the venv.
--- @return string|nil executable
function M.executable()
	local venv = M.venv_dir()
	return venv and (venv .. "/bin/mtplx") or nil
end

--- Whether the venv is complete: its script and the fingerprint the install
--- writes only after the import probe passed.
--- @return boolean installed
function M.runtime_installed()
	local venv = M.venv_dir()
	return venv ~= nil and host().mode(venv .. "/bin/mtplx") == "file"
		and host().mode(venv .. "/.last_sync_hash") == "file"
end

--- The app's own model folder (MTPLX's --cache-dir).
--- @return string|nil folder
function M.model_dir()
	local support = support_dir()
	return support and (support .. "/" .. M.config().model_dir) or nil
end

--- Whether a value is a Hugging Face repository id "owner/name".
--- @param repo any Candidate.
--- @return boolean valid
function M.valid_repo(repo)
	return type(repo) == "string" and repo:match("^[%w%._%-]+/[%w%._%-]+$") ~= nil
end

--- Whether a pack is fully pulled: MTPLX's provenance marker exists and no
--- transfer marker says a pull is still writing it.
--- @param repo string Hugging Face repository id.
--- @return boolean installed
function M.model_installed(repo)
	if not M.valid_repo(repo) then return false end
	local dir = M.model_dir()
	if not dir then return false end
	local pack = dir .. "/" .. repo:gsub("/", "--")
	local config = M.config()
	return host().mode(pack .. "/" .. config.installed_marker) == "file"
		and host().mode(pack .. "/" .. config.transfer_marker) == nil
end





-- ==================================
-- ==================================
-- ======= 3/ Runtime Install =======
-- ==================================
-- ==================================

--- Whether an install runs now.
--- @return boolean running
function M.is_installing() return _install ~= nil end

--- Builds the venv through ensure-mtplx-deps.sh; concurrent calls share it.
--- @param on_done function Receives (ok, cause): cause "uv_missing" when MLX
---        must be installed first, "unsupported", "network" or "failed".
--- @param options table|nil { prelude = network shell prelude, native_pythons = "a:b" }.
--- @return boolean started
function M.install(on_done, options)
	local supported = M.support()
	if not supported then
		if type(on_done) == "function" then on_done(false, "unsupported") end
		return false
	end
	if _install then
		_install.waiters[#_install.waiters + 1] = on_done
		return true
	end
	local root = host().driver_root()
	if not root then
		if type(on_done) == "function" then on_done(false, "failed") end
		return false
	end
	local job = { waiters = { on_done }, uv_missing = false }
	_install = job
	Logger.start(LOG, "Installing the MTPLX runtime…")
	local environment = { ERGOPTI_NATIVE_ARCH = host().arch() or "" }
	if options and type(options.native_pythons) == "string" then
		environment.ERGOPTI_NATIVE_PYTHONS = options.native_pythons
	end
	local function settle(ok, cause)
		if _install ~= job then return end
		_install = nil
		if ok then
			Logger.success(LOG, "The MTPLX runtime is installed.")
		else
			Logger.error(LOG, "The MTPLX runtime install failed (%s).", tostring(cause))
		end
		for _, waiter in ipairs(job.waiters) do
			if type(waiter) == "function" then pcall(waiter, ok, cause) end
		end
	end
	local handle, err = host().spawn({
		label = "MTPLX runtime install",
		command = "/bin/bash",
		arguments = { root .. "/ai/engine/ensure-mtplx-deps.sh" },
		environment = environment,
		prelude = options and options.prelude or nil,
	}, function(status)
		if status == 0 then settle(true, nil) return end
		settle(false, (status == 3 or job.uv_missing) and "uv_missing" or "failed")
	end, function(line)
		if line == "UV_MISSING" then job.uv_missing = true end
		Logger.info(LOG, "%s", line)
	end)
	if not handle then
		Logger.error(LOG, "The MTPLX install did not start: %s.", tostring(err))
		settle(false, "failed")
		return false
	end
	return true
end





-- =============================
-- =============================
-- ======= 4/ Model Pull =======
-- =============================
-- =============================

--- Replaces the {placeholders} of a CLI word list.
--- @param words table Template words.
--- @param values table Placeholder -> value.
--- @return table arguments
local function expand(words, values)
	local out = {}
	for index, word in ipairs(words) do
		out[index] = (tostring(word):gsub("{([%w_]+)}", function(name)
			local value = values[name]
			if value == nil then error("mtplx: no value for {" .. name .. "}") end
			return tostring(value)
		end))
	end
	return out
end

--- The pull's percentage from one --progress-json line, or nil.
--- @param line string One output line.
--- @return number|nil percent
--- @return string|nil event
function M.parse_progress(line)
	if type(line) ~= "string" or line:sub(1, 1) ~= "{" then return nil, nil end
	local event = Json.decode(line)
	if type(event) ~= "table" then return nil, nil end
	local size, total = tonumber(event.size_bytes), tonumber(event.total_bytes)
	if event.event == "progress" and size and total and total > 0 then
		return math.floor(math.min(100, size * 100 / total)), event.event
	end
	return nil, type(event.event) == "string" and event.event or nil
end

--- The percentage of a running pull, or nil.
--- @param repo string Repository id.
--- @return number|nil percent
function M.pull_percent(repo)
	return _pulls[repo] and _pulls[repo].percent or nil
end

--- Whether a pull of the pack runs now.
--- @param repo string Repository id.
--- @return boolean running
function M.is_pulling(repo) return _pulls[repo] ~= nil end

--- Pulls one pack into the app's model folder.
--- @param repo string Hugging Face repository id.
--- @param on_progress function|nil Receives (percent).
--- @param on_done function|nil Receives (ok, err).
--- @param options table|nil { prelude = network shell prelude }.
--- @return boolean started
function M.pull(repo, on_progress, on_done, options)
	if not M.valid_repo(repo) or not M.runtime_installed() or not M.model_dir() then
		if type(on_done) == "function" then on_done(false, "unavailable") end
		return false
	end
	if _pulls[repo] then
		local job = _pulls[repo]
		job.waiters[#job.waiters + 1] = on_done
		return true
	end
	local job = { waiters = { on_done }, percent = nil, failed_message = nil }
	_pulls[repo] = job
	local function settle(ok, err)
		if _pulls[repo] ~= job then return end
		_pulls[repo] = nil
		for _, waiter in ipairs(job.waiters) do
			if type(waiter) == "function" then pcall(waiter, ok, err) end
		end
	end
	Logger.start(LOG, "Pulling the MTPLX pack %s…", repo)
	local config = M.config()
	local handle, err = host().spawn({
		label = "MTPLX pull " .. repo,
		command = M.executable(),
		arguments = expand(config.pull_arguments, { model = repo, model_dir = M.model_dir() }),
		environment = { HF_HUB_DISABLE_TELEMETRY = "1" },
		prelude = options and options.prelude or nil,
	}, function(status)
		local ok = status == 0 and M.model_installed(repo)
		if ok then
			Logger.success(LOG, "The MTPLX pack %s is pulled.", repo)
			settle(true)
		else
			Logger.error(LOG, "The MTPLX pull of %s failed (exit %s): %s.", repo, tostring(status),
				tostring(job.failed_message))
			settle(false, job.failed_message or "exit " .. tostring(status))
		end
	end, function(line)
		local percent, event = M.parse_progress(line)
		if percent and percent ~= job.percent then
			job.percent = percent
			if type(on_progress) == "function" then pcall(on_progress, percent) end
		elseif event == "failed" then
			local decoded = Json.decode(line)
			job.failed_message = type(decoded) == "table" and decoded.message or "failed"
		end
	end)
	if not handle then
		Logger.error(LOG, "The MTPLX pull of %s did not start: %s.", repo, tostring(err))
		settle(false, err)
		return false
	end
	return true
end





-- ===================================
-- ===================================
-- ======= 5/ Server Lifecycle =======
-- ===================================
-- ===================================

--- The id of the chat model an MTPLX listing names, or nil.
--- @param body string|nil GET /v1/models body.
--- @return string|nil model_id
function M.listed_model(body)
	local decoded = type(body) == "string" and Json.decode(body) or nil
	local owned_by = M.config().owned_by
	for _, model in ipairs(type(decoded) == "table" and type(decoded.data) == "table" and decoded.data or {}) do
		if type(model) == "table" and model.owned_by == owned_by and type(model.id) == "string"
			and (model.capability == nil or model.capability == "chat") then
			return model.id
		end
	end
	return nil
end

--- Whether a port is taken by a server this module started.
local function port_owned(port)
	for entry in pairs(_servers) do if entry.port == port then return true end end
	return false
end

--- Finds the first port of the range where nothing answers.
--- @param on_found function Receives (port|nil).
function M.find_free_port(on_found)
	local config = M.config()
	local function try(port)
		if port > config.port_range.last then on_found(nil) return end
		if port_owned(port) then try(port + 1) return end
		host().probe("http://" .. config.host .. ":" .. port .. config.ready_path, function(status)
			-- Another search may have taken the port while this probe was out.
			if status == 0 and not port_owned(port) then on_found(port) else try(port + 1) end
		end)
	end
	try(config.port_range.first)
end

--- The lifecycle spec of one MTPLX server.
--- @param repo string Pack repository id.
--- @param port number Loopback port.
--- @param on_model function Receives the model id once listed.
--- @return table spec
function M.server_spec(repo, port, on_model)
	local config = M.config()
	return {
		label = "MTPLX server " .. repo,
		command = M.executable(),
		arguments = expand(config.serve_arguments, {
			host = config.host, port = port, model = repo, model_dir = M.model_dir(),
		}),
		environment = { [config.parent_pid_env] = tostring(host().pid() or "") },
		base_url = "http://" .. config.host .. ":" .. port,
		ready_path = config.ready_path,
		ready_timeout_sec = config.ready_timeout_sec,
		poll_interval_sec = config.ready_poll_interval_sec,
		stop_grace_sec = config.stop_grace_sec,
		ready_check = function(_, body)
			local id = M.listed_model(body)
			if id then on_model(id) end
			return id ~= nil
		end,
	}
end

--- Starts an MTPLX server for one pulled pack on a free port.
--- @param repo string Pack repository id.
--- @param on_ready function Receives (ok, reason, session): session =
---        { runtime = "mtplx", model = repo, model_id, base_url, openai_base_url, port, stop = fn(cb) }.
--- @param options table|nil { prelude = network shell prelude }.
--- @return boolean started
function M.start(repo, on_ready, options)
	local function fail(reason)
		Logger.error(LOG, "The MTPLX server for %s did not start: %s.", tostring(repo), tostring(reason))
		if type(on_ready) == "function" then on_ready(false, reason, nil) end
		return false
	end
	if not M.support() then return fail("unsupported") end
	if not M.runtime_installed() then return fail("runtime_missing") end
	if not M.model_installed(repo) then return fail("model_missing") end
	Logger.start(LOG, "Starting an MTPLX server for %s…", repo)
	M.find_free_port(function(port)
		if not port then fail("no_free_port") return end
		local entry = { repo = repo, port = port, model_id = nil }
		local spec = M.server_spec(repo, port, function(id) entry.model_id = id end)
		local prelude = options and options.prelude or nil
		local server = Lifecycle.new({
			spawn = function(server_spec, on_exit)
				server_spec.prelude = prelude
				return host().spawn(server_spec, on_exit, function(line)
					Logger.debug(LOG, "MTPLX server [%d]: %s", port, line)
				end)
			end,
			probe = function(url, cb) host().probe(url, cb) end,
			after = function(seconds, fn) return host().after(seconds, fn) end,
		}, spec)
		entry.server = server
		_servers[entry] = true
		local session = {
			runtime = "mtplx", model = repo, port = port, base_url = spec.base_url,
			openai_base_url = spec.base_url .. "/v1",
		}
		function session.stop(callback) M.stop(session, callback) end
		session._entry = entry
		server.start(function(ok, reason)
			if not ok then
				_servers[entry] = nil
				fail(reason)
				return
			end
			session.model_id = entry.model_id
			Logger.success(LOG, "The MTPLX server for %s answers on port %d as '%s'.", repo, port, tostring(entry.model_id))
			if type(on_ready) == "function" then on_ready(true, nil, session) end
		end)
	end)
	return true
end

--- Stops one server a start() returned.
--- @param session table The session.
--- @param callback function|nil Called once its process exited.
function M.stop(session, callback)
	local entry = type(session) == "table" and session._entry or nil
	if not entry or not entry.server then
		if type(callback) == "function" then callback() end
		return
	end
	Logger.info(LOG, "Stopping the MTPLX server for %s (port %d)…", entry.repo, entry.port)
	entry.server.stop(function()
		_servers[entry] = nil
		Logger.info(LOG, "The MTPLX server for %s stopped.", entry.repo)
		if type(callback) == "function" then callback() end
	end)
end

--- The servers alive now (tests, diagnostics).
--- @return table list { { repo, port, model_id, state } }
function M.servers()
	local list = {}
	for entry in pairs(_servers) do
		list[#list + 1] = { repo = entry.repo, port = entry.port, model_id = entry.model_id, state = entry.server.state() }
	end
	table.sort(list, function(a, b) return a.port < b.port end)
	return list
end

--- Terminates every server this module started (controlled reload or quit).
--- Synchronous: the signals are sent; each exit settles later.
--- @return boolean accepted
function M.stop_all()
	for entry in pairs(_servers) do
		pcall(entry.server.stop)
	end
	return true
end

return M
