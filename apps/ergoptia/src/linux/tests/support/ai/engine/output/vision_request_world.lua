--- tests/support/ai/engine/output/vision_request_world.lua

--- ==============================================================================
--- MODULE: Screen Reading Request Over Scripted Neighbours
--- DESCRIPTION:
--- Loads a fresh vision_request module whose shared file, provider client, API
--- entries, local Ollama address, model probe and HTTP client are scripted.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

--- The module under test.
M.MODULE = "ai.engine.prediction.vision_request"
--- The local Ollama's address when nothing else is configured.
M.LOCAL_URL = "http://127.0.0.1:11434"

local REPLACED = {
	M.MODULE, "core.logger.engine.shim", "core.fs.engine.paths", "core.text.engine.toml_codec.writer",
	"core.i18n.engine.i18n", "core.network.adapters.http_client", "ai.engine.api.api_remote",
	"ai.engine.settings.api_entries", "ai.engine.settings.profiles", "ai.engine.bridge",
	"ai.engine.ollama.local_model_probe",
}

--- The smallest vision.json parse_config admits, decoded, fresh for each call.
--- @return table config
function M.valid_config()
	return { screen_tag = "SCREEN:", answer_tag = "ANSWER:", image_mime = "image/png", read_prompt = "Read",
		max_image_edge = 1, read_max_tokens = 1, answer_max_tokens = 1, default_models = { ["local"] = "eye", acme = "acme-v" },
		answers = { { id = "reply", prompt = "Reply" } }, error_answers = { { id = "cause", prompt = "Why" } } }
end

--- Installs the log and the shared file read.
local function install_files(world, opts)
	local logger = helpers.make_logger_stub()
	logger.error = function(tag, format, ...)
		world.errors[#world.errors + 1] = { tag = tag, text = string.format(format, ...) }
	end
	logger.info = function(tag, format, ...)
		world.infos[#world.infos + 1] = { tag = tag, text = string.format(format, ...) }
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.fs.engine.paths"] = { shared = function(relative)
		world.resolved[#world.resolved + 1] = relative
		return not opts.no_file and "/shared/" .. relative or nil
	end }
	package.loaded["core.text.engine.toml_codec.writer"] = { read_classified = function(path)
		world.reads[#world.reads + 1] = path
		return Json.encode(M.valid_config()), world.status
	end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
end

--- Installs the provider client.
local function install_remote(world)
	package.loaded["ai.engine.api.api_remote"] = {
		provider = function(id) return (id == "acme" or id == "blind") and { id = id } or nil end,
		serves = function(id, use) return id == "acme" and use == "vision" end,
		providers_for = function(use)
			world.uses[#world.uses + 1] = use
			return { { id = "acme", label = "Acme" }, { id = "zeta", label = "Zeta" } }
		end,
		endpoint = function(entry, model)
			return { url = "https://acme.test/v1", headers = {}, format = "openai", provider = entry.provider,
				model = model, entry = entry }
		end,
		prepare_access = function(entry, on_ready)
			world.access[#world.access + 1] = { entry = entry, on_ready = on_ready }
		end,
		complete_body = function(provider, model, request_body)
			world.completed = { provider = provider, model = model }
			request_body.thinking = "off"
			world.added = { "thinking" }
			return request_body, world.added
		end,
		thinking_refusal = function(provider, model, result, added, request_body)
			world.refusals = (world.refusals or 0) + 1
			world.refusal_args = { provider = provider, model = model, result = result, added = added }
			if result.refuses_thinking then request_body.thinking = nil; return true end
			return false
		end,
		extract_text = function(format, text) return format == "openai" and text or nil end,
		server_message = function(text) return text and "said " .. text or nil end,
		redact_url = function() return "<redacted>" end,
	}
end

--- Installs the HTTP client, the stored entries and the local server.
local function install_transport(world, opts)
	package.loaded["core.network.adapters.http_client"] = {
		post = function(url, headers, encoded, callback, options)
			world.posts[#world.posts + 1] = { url = url, headers = headers, body = Json.decode(encoded),
				callback = callback, options = options }
			return world.post_result
		end,
		cancel = function(owner)
			world.cancels[#world.cancels + 1] = owner
			return world.cancel_result
		end,
	}
	package.loaded["ai.engine.settings.api_entries"] = {
		active = function() return opts.active end,
		list = function() return opts.entries or {} end,
	}
	package.loaded["ai.engine.settings.profiles"] = { get_base_url = function() return opts.base_url end }
	package.loaded["ai.engine.bridge"] = {
		resolve_base_url = function() return opts.resolved_url or M.LOCAL_URL end,
		ollama_endpoint = function(base, path)
			if base == "bad" then return nil end
			return base .. "/api/" .. path
		end,
	}
	package.loaded["ai.engine.ollama.local_model_probe"] = {
		verify = function(base_url, model, owner, callback)
			world.probes[#world.probes + 1] = { base_url = base_url, model = model, owner = owner, callback = callback }
			return true
		end,
	}
end

--- Runs body with a fresh module over scripted neighbours.
--- @param opts table|nil { entries?, active?, base_url?, resolved_url?, no_file?, status? }
--- @param body function Receives the module and the world of recorded calls.
function M.with_module(opts, body)
	opts = opts or {}
	local restore = helpers.keep_loaded(REPLACED)
	local world = { errors = {}, infos = {}, posts = {}, cancels = {}, probes = {}, done = {}, resolved = {}, reads = {},
		uses = {}, access = {}, status = opts.status or "ok", post_result = true, cancel_result = true }
	install_files(world, opts)
	install_remote(world)
	install_transport(world, opts)
	package.loaded[M.MODULE] = nil

	--- Records one answer of a request.
	function world.on_done(text, err) world.done[#world.done + 1] = { text = text, err = err } end

	local ok, err = pcall(body, require(M.MODULE), world)
	restore()
	if not ok then error(err, 0) end
end

--- @return table target A provider's target, as resolve_target returns it.
function M.remote_target()
	return { url = "https://acme.test/v1", headers = { Key = "k" }, format = "openai", provider = "acme", model = "acme-v" }
end

--- @return table target The local server's target.
function M.local_target()
	return { url = M.LOCAL_URL .. "/api/chat", headers = {}, format = "ollama", base_url = M.LOCAL_URL }
end

return M
