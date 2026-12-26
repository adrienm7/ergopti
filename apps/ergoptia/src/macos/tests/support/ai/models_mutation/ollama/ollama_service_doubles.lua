--- tests/support/ai/models_mutation/ollama/ollama_service_doubles.lua

--- ==============================================================================
--- MODULE: Ollama Manager Service Doubles
--- DESCRIPTION:
--- Stands in for the synchronous services of the Ollama models manager: log,
--- texts, notices, binary, network prelude, policies and offers.
---
--- FEATURES & RATIONALE:
--- 1. Same contract: each double keeps the names, arguments and answers of the
---    module it replaces.
--- 2. Recorded: every call with an effect adds one line to the world's record.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Record = require("tests.support.ai.models_mutation.ollama.ollama_record")

local render_all, answer, stable = Record.render_all, Record.answer, Record.stable

-- Locale values that take arguments; every other key is its own text.
local FORMATS = {
	["ollama.delete_error"] = "ollama.delete_error(%s, %s)",
	["ollama.digest_mismatch"] = "ollama.digest_mismatch(%s)",
	["ollama.download_error"] = "ollama.download_error(%s)",
	["ollama.model_deleted"] = "ollama.model_deleted(%s)",
	["ollama.model_ready"] = "ollama.model_ready(%s)",
	["ollama.model_repair"] = "ollama.model_repair(%s)",
	["pull.disk_full"] = "pull.disk_full(%s)",
	["pull.offline"] = "pull.offline(%s)",
}


--- Installs the logger, whose guarded callbacks really run guarded.
--- @param w table World.
local function install_logger(w)
	local loaded = package.loaded
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			local text = select("#", ...) > 0 and string.format(message, ...) or message
			if tag ~= "menu_llm.ollama" then text = "[" .. tostring(tag) .. "] " .. text end
			w.note("%s: %s", level, stable(text))
		end
	end
	logger.callback = function(tag, label, fn, ...)
		w.labels[tostring(tag) .. " / " .. tostring(label)] = true
		if type(fn) ~= "function" then
			w.note("callback '%s' is not callable", tostring(label))
			return false, "not callable"
		end
		local results = table.pack(xpcall(fn, debug.traceback, ...))
		if not results[1] then w.note("callback '%s' raised: %s", tostring(label), stable(tostring(results[2]))) end
		return table.unpack(results, 1, results.n)
	end
	loaded["core.logger.engine.logger"] = logger
end

--- Installs the texts and the notices.
--- @param w table World.
local function install_notices(w)
	local loaded = package.loaded
	loaded["core.i18n.engine.i18n"] = { get = function(key) return FORMATS[key] or key end }
	loaded["core.ui.engine.notifications"] = {
		notify = function(title, body, level, on_click)
			w.click = on_click
			w.note("notify %s | %s | %s%s", tostring(title), tostring(body), tostring(level),
				on_click and " | clickable" or "")
			return answer(w.modes.notify, true)
		end,
	}
end

--- Installs the binary resolver and the network preludes.
--- @param w table World.
local function install_network(w)
	local loaded = package.loaded
	loaded["ai.engine.ollama.binary"] = {
		SOURCE_NATIVE_MANAGED = "native_managed",
		resolve = function()
			local binary = w.binary
			if type(binary) == "function" then binary = binary() end
			return binary.path, binary.err, binary.source
		end,
	}
	loaded["ai.engine.ollama.server_command"] = {}
	loaded["ai.engine.api.network_env"] = {
		prelude = function(...)
			w.note("prelude(%s)", render_all(...))
			if w.modes.prelude then return nil, w.modes.prelude end
			return "PRELUDE; "
		end,
		opaque_prelude = function(...)
			w.note("opaque_prelude(%s)", render_all(...))
			if w.modes.prelude then return nil, w.modes.prelude end
			return "OPAQUE; "
		end,
	}
	loaded["ai.engine.api.proxy_relay_receipt"] = {
		pull_refusal = function()
			if w.relay_refusal then return "network.relay.key", w.relay_refusal end
			return nil, nil
		end,
	}
end

--- Installs the endpoint, the load policy and the timing registry.
--- @param w table World.
local function install_policies(w)
	local loaded = package.loaded
	loaded["ai.engine.ollama.endpoint"] = {
		UNREACHABLE = "ollama_unreachable",
		get_base_url = function() return answer(w.modes.origin, "http://127.0.0.1:11435") end,
		get_port = function() return 11435 end,
	}
	loaded["ai.engine.ollama.local_model_policy"] = {
		load_failed = function(status, text)
			w.note("load_failed(%s, %s)", tostring(status), tostring(text))
			return w.load_failed == true
		end,
	}
	loaded["ai.engine.api.thinking_families"] = {
		ollama_think = function(model) return "think:" .. tostring(model) end,
	}
	loaded["core.timing.engine.timings"] = {
		ms = function(section, key)
			w.note("timing %s.%s", tostring(section), tostring(key))
			return answer(w.modes.timing, 90000)
		end,
	}
end

--- Installs the interpreter, the runtime offers and the failure classes.
--- @param w table World.
local function install_offers(w)
	local loaded = package.loaded
	loaded["ai.engine.bootstrap.managed_native_python"] = {
		resolve = function() return answer(w.modes.python, "/native/python3") end,
	}
	loaded["ai.ui.menu.runtime_install_offer"] = {
		notify_if_missing = function(runtime)
			w.note("offer the %s runtime", tostring(runtime))
			return answer(w.modes.offer, true)
		end,
	}
	loaded["ai.ui.menu.models.mlx_repair_offer"] = {
		OPEN_BIN = "/usr/bin/open", NETWORK_SETTINGS_URL = "settings:network",
	}
	loaded["ai.engine.ollama.install_error_messages"] = {
		for_pull = function(class)
			w.note("for_pull(%s)", tostring(class))
			if class == "disk_full" then return "pull.disk_full", "disk", "error" end
			if class == "offline" then return "pull.offline", "network", "info" end
			return nil, nil, nil
		end,
	}
end

--- Installs every synchronous service double.
--- @param w table World.
function M.install_services(w)
	install_logger(w)
	install_notices(w)
	install_network(w)
	install_policies(w)
	install_offers(w)
end

return M
