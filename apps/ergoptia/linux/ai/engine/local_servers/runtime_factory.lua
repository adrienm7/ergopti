--- ai/engine/local_servers/runtime_factory.lua

--- ==============================================================================
--- MODULE: Native Linux Ollama Runtime Composition
--- DESCRIPTION:
--- Constructs source, file, process, HTTP and timer owners only when the user
--- requests local runtime repair. Construction never downloads, installs,
--- starts a process or changes a preference. Each injected module retains its
--- existing native lifetime and classified-source ownership.
--- ==============================================================================

local M = {}

-- ========================================
-- ======= 1/ Native Composition ===========
-- ========================================

--- The environment as sorted "KEY=value" rows, as libuv spawns a child with.
--- @param values any What native.os_environ() returned.
--- @return table|nil rows nil when the environment is unreadable or ambiguous.
local function environment_rows(values)
	if type(values) ~= "table" then return nil end
	local keys = {}
	for key, value in pairs(values) do
		if type(key) ~= "string" or type(value) ~= "string" or key:find("=", 1, true) then return nil end
		keys[#keys + 1] = key
	end
	table.sort(keys)
	local rows = {}
	for _, key in ipairs(keys) do rows[#rows + 1] = key .. "=" .. values[key] end
	return rows
end

--- Creates the actual per-user runtime composition after explicit UI intent.
--- @param engine table Lexical state/publication hooks and canonical backend key.
--- @param profiles table Existing profile preference writer.
--- @return table|nil owner Controller, source and read-only managed resolver.
--- @return string|nil reason Classified native construction refusal.
function M.new(engine, profiles)
	local native = require("luv")
	local Timings = require("core.timing.engine.timings")
	local resolver, reason = require("ai.engine.ollama.install_resolver").new()
	if not resolver then return nil, reason end
	local serve_environment, environment_reason = require("ai.engine.ollama.managed_ollama_environment").load()
	if not serve_environment then return nil, environment_reason end
	-- The daemon cannot evaluate a PAC: the desktop proxy is resolved for it.
	local proxy_policy, proxy_reason = require("core.network.engine.proxy_policy").load()
	if not proxy_policy then return nil, proxy_reason end
	local origins, origins_reason = require("core.network.engine.route_origins").client("ollama")
	if not origins then return nil, origins_reason end
	-- A proxy that demands an NTLM/Negotiate sign-in is answered by the local relay.
	local Relay = require("core.network.engine.proxy_auth_relay")
	local relay_policy, relay_reason = Relay.load()
	if not relay_policy then return nil, relay_reason end
	local source = require("ai.engine.local_servers.runtime_source").new({
		preferences = require("ai.engine.preferences"), profiles = profiles,
		writer = require("core.text.engine.toml_codec.writer"), manifest = require("menu.engine.manifest_reader"),
		engine = engine, backend_key = engine.backend_key,
		path = require("settings.engine.paths").config("config.toml"),
	})
	local process = require("ai.engine.policy.process_port").new(require("core.lifecycle.engine.native_worker_owner"),
		require("core.process.adapters.owned_process"), native, Timings.ms("llm", "poll_interval_ms"))
	local timer = require("ai.engine.local_servers.owned_timer").new(native, require("core.timing.engine.native_timer"))
	local installed = require("ai.engine.ollama.installed_runtime")
	local controller = require("ai.engine.local_servers.runtime_composition").new({
		source = source, resolver = resolver, installed = installed,
		file_factory = require("ai.engine.ollama.install_files"),
		archive_factory = require("updater.engine.archive_output"),
		admission = require("ai.engine.ollama.install_admission"),
		install_phase = require("ai.engine.ollama.install_phase"), process = process,
		-- The shared page's ollama_install kind: bytes, then the outcome's class,
		-- and the failed transfer's own curl receipt, which the page classifies
		-- with the managed-network contract (a missing network is a calm notice).
		install_window = function(asset)
			local window = require("updater.ui.download_window.install_progress").open("ollama_install",
				"Ollama " .. tostring(asset.version), "ollama.install_subtitle")
			if not window then return nil end
			return {
				transfer = window.transfer,
				finished = function(result)
					local ok = type(result) == "table" and result.ok == true
					window.finished(ok, require("core.i18n.engine.i18n").get(ok and "download_window.done_success"
						or (require("ai.engine.ollama.install_error_messages").for_installer(result))),
						not ok and type(result) == "table" and result.failure_receipt or nil)
				end,
			}
		end,
		free_space = { free_bytes = function(path) return require("ai.engine.ollama.install_files").free_bytes(native, path) end },
		http = require("core.network.adapters.http_client"), owned_timer = timer, timings = Timings,
		serve_environment = serve_environment,
		listeners = require("ai.engine.ollama.listener_owner"),
		seal = require("ai.engine.ollama.runtime_seal"),
		retention = require("ai.engine.ollama.runtime_retention"),
		network = { policy = proxy_policy, lookup = require("core.network.adapters.system_proxy").lookup_owned,
			timeout_ms = Timings.ms("llm", "managed_proxy_lookup_timeout_ms"), origins = origins,
			relay = { policy = relay_policy, probe = Relay.probe, executable = Relay.executable,
				timings = Relay.timings, timeout_ms = Relay.timings().probe_ms },
			probe = require("core.network.adapters.tcp_probe").probe, relay_address = require("core.network.adapters.tcp_probe").relay_address,
			probe_timeout_ms = Timings.ms("llm", "managed_proxy_probe_timeout_ms") },
		environment = function() return environment_rows(native.os_environ()) end,
	})
	local owner = { controller = controller, source = source }
	--- Captures read-only native managed runtime identities before offering UI.
	--- @return table verdict Installed, missing or classified unavailable.
	function owner.resolve() return installed.capture(resolver) end
	return owner
end

return M
