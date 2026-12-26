--- _shared/tests/lua/layouts/registry/registry_entries_fixture.lua

--- ==============================================================================
--- MODULE: Layout Registry Entries Fixture
--- DESCRIPTION:
--- Loads layouts/engine/registry/entries.lua over recording doubles of the
--- stores it builds, so the two entries contracts can read back every port,
--- and restores the loaded modules afterwards.
--- ==============================================================================

local Catalogue = require("layouts.engine.composer.catalogue")

local M = {}

--- A logger recording one line per call, formatted as the real one would.
function M.logger(seen)
	local logger = {}
	for _, level in ipairs({ "info", "warn", "error", "success", "debug", "start" }) do
		logger[level] = function(tag, message, ...)
			seen[#seen + 1] = { level = level, tag = tag, text = string.format(message, ...) }
		end
	end
	return logger
end

--- A store double: its builder keeps the ports, its settings can be refused.
local function store_double(env, key)
	return {
		settings = function(defaults)
			assert(defaults == env.defaults_json, "the shared defaults are handed over")
			if not env[key .. "_settings"] then return nil, "no " .. key .. " settings" end
			return env[key .. "_settings"]
		end,
		new = function(ports)
			local built = { ports = ports }
			env[key .. "_built"] = built
			return built
		end,
	}
end

local function corpus_double(env)
	return {
		settings = function()
			if not env.corpus_settings then return nil, "no corpus settings" end
			return env.corpus_settings
		end,
		new = function(ports)
			env.corpus_ports = ports
			return { read = function(payload, on_done) env.corpus_read = { payload, on_done } end }
		end,
	}
end

local function new_env()
	local env = {
		Catalogue = Catalogue, seen = {}, refreshes = {}, writes = {}, driver_calls = {}, settings_reads = 0,
		settings_value = { name = "settings" }, defaults = { name = "defaults" }, defaults_json = {},
		composer_settings = { id = "composed" }, source_settings = {}, studio_settings = {},
		corpus_settings = { folder = "corpus/folder", failure = "corpus_failed" }, bundled = { layouts = {} },
		shared_root = "/shared", composed = { folder = "composer", source_file = "source.toml" },
		extension_calls = {},
	}
	env.driver = { shortcuts = { name = "shortcuts" }, active_id = function() end, select_after_login = function() end }
	env.store = {
		refresh = function(...) env.refreshes[#env.refreshes + 1] = { ... } end,
		read_installed = function() return env.record, env.record_error end,
		write_file = function(...) env.writes[#env.writes + 1] = { ... }; return "written", "note" end,
		bundled_index = function(deps) env.bundled_for = deps; return env.bundled end,
	}
	--- Collaborators of one call.
	env.deps = function()
		return {
			config_dir = "/deps-config/", settings = { max_file_bytes = 4096 }, local_dir = "/local/",
			bundled_dir = "/bundled/", decode_json = function() end, decode_toml = function() end,
			encode_json = function() end, read = function() end, read_bounded = function() end,
			exists = function() return false end, delete = function() end, list_names = function() end,
			transport = { sha256 = function() end },
		}
	end
	return env
end

local function driver_module(env)
	local function record(answer)
		return function(...) env.driver_calls[#env.driver_calls + 1] = { ... }; return answer end
	end
	return {
		FAILURE_WRITE = "write_failed",
		install_local = record("installed"), uninstall = record("removed"), select = record("selected"),
		composer_emulate = record("emulating"),
		composer_settings = function()
			if env.composed then return env.composed end
			return nil, "no composer"
		end,
	}
end

local function context(env)
	return {
		store = env.store, logger = M.logger(env.seen), tag = "registry.tag", platform = "linux",
		read_shared_json = function(path)
			env.read_shared = path
			if not env.defaults_json then return nil, "no shared defaults" end
			return env.defaults_json
		end,
		settings = function()
			env.settings_reads = env.settings_reads + 1
			return env.settings_value, env.settings_error
		end,
		shared_root = function() return env.shared_root end,
		getenv = function(name) return name end,
		default_deps = function(settings) env.defaults_settings = settings; return env.defaults end,
		scope = function(deps) deps.scoped = true; return deps end,
		config_dir = function() return "/ctx-config/" end,
		copies_dir = function(deps) return deps.local_dir .. "copies/" end,
		composer = function(deps) env.composer_for = deps; return env.driver end,
	}
end

--- Runs body(env) with the entries installed on env.R over the doubles.
function M.with_entries(body)
	local env = new_env()
	local doubles = {
		["layouts.engine.composer.composer"] = store_double(env, "composer"),
		["layouts.engine.composer.source_store"] = store_double(env, "source"),
		["layouts.engine.composer.studio_store"] = store_double(env, "studio"),
		["layouts.engine.composer.studio_corpus_text"] = corpus_double(env),
		["layouts.engine.composer.extension"] = { roots = function(local_dir, record)
			env.extension_calls[#env.extension_calls + 1] = { local_dir, record }
			return { "/root-1" }
		end },
		["metrics.engine.maintenance"] = { downloads_dir = function(getenv) return "downloads:" .. type(getenv) end },
	}
	doubles["layouts.engine.composer.composer"].read_emulation = function(...)
		env.emulation_read = { ... }
		return "emulation"
	end
	local saved = { ["layouts.engine.registry.entries"] = package.loaded["layouts.engine.registry.entries"] }
	for name, double in pairs(doubles) do
		saved[name] = package.loaded[name]
		package.loaded[name] = double
	end
	package.loaded["layouts.engine.registry.entries"] = nil
	local ok, failure = xpcall(function()
		env.Entries = require("layouts.engine.registry.entries")
		env.R = driver_module(env)
		env.helpers = env.Entries.install(env.R, context(env))
		body(env)
	end, debug.traceback)
	for name in pairs(doubles) do package.loaded[name] = saved[name] end
	package.loaded["layouts.engine.registry.entries"] = saved["layouts.engine.registry.entries"]
	if not ok then error(failure, 0) end
end

return M
