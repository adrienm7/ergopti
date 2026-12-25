--- tests/support/ai/engine/output/runtime_world.lua

--- ==============================================================================
--- MODULE: Runtime World Of The Prediction Engine
--- DESCRIPTION:
--- The real engine over scripted profiles, backends, API entries and
--- configuration paths, plus the neighbours of runtime_neighbours.lua: what a
--- test needs to switch the AI, its backend, its model and its configuration.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Core = require("tests.support.ai.engine.output.engine_core")
local Neighbours = require("tests.support.ai.engine.output.runtime_neighbours")

--- The preferences the engine owns.
M.BACKEND, M.MODEL, M.ENABLED = "llm.models.selected", "llm.models.ollama", "llm.enabled"

--- @param opts table
--- @return table world
local function new_state(opts)
	return { paused = false, warmups = {}, warmup_stop = true, model = "m1", base_url = "http://ollama", chats = {},
		cancels = { ollama = 0, remote = 0 }, backend_cancel = {}, admissions = 0, admission_cancels = 0, shows = {},
		repairs = {}, sent = {}, app_sent = {}, downloads = {}, deletes = {}, outdated = {}, stops = 0, debt = false,
		stop_result = true, starts = {}, owners = 0, resolved = { status = "other" }, handle = { origin = "http://ollama" },
		diagnostic = true, enabled = opts.enabled ~= false, path = "/cfg/config.toml", inventory_cancel = true,
		inventory_pending = false, shutdowns = 0, transfers = true, delete_cancels = 0, captures = 0, response_ok = true,
		hides = 0, refreshed = 0 }
end

--- Installs the profiles, the owner of the local model.
local function install_profiles(world)
	world.profiles = {
		init = function() return true end, is_enabled = function() return world.enabled end,
		get_current_model = function() return world.model end, get_base_url = function() return world.base_url end,
		cancel_model_inventory = function() return world.inventory_cancel end,
		model_inventory_pending = function() return world.inventory_pending end,
		enable = function(source, admit)
			world.enabled_with = { source = source, admit = admit }
			if world.on_enable_write then world.on_enable_write() end
			return world.enable_result ~= false
		end,
		disable = function() world.disabled = (world.disabled or 0) + 1; return world.disable_result ~= false end,
		set_model = function(name, source, current)
			world.set = { name = name, source = source, current = current() }
			if world.on_set_model then world.on_set_model() end
			return world.set_result ~= false
		end,
		refresh_models = function() return "refreshed" end,
		refresh_models_after_mutation = function()
			world.refreshed = world.refreshed + 1
			if world.on_refresh then world.on_refresh() end
		end,
		get_models = function() return { "m1", "m2" } end,
		get_cached_models = function() return { "m1" } end,
		get_cached_models_status = function() return { "m1" }, true, "identity" end,
	}
	package.loaded["ai.engine.settings.profiles"] = world.profiles
end

--- A text backend that records its requests.
--- @return table backend
local function backend(world, name)
	return {
		chat = function(target, model, _, _, _, on_done)
			world.chats[#world.chats + 1] = { name = name, target = target, model = model, on_done = on_done }
		end,
		cancel = function() world.cancels[name] = world.cancels[name] + 1; return world.backend_cancel[name] ~= false end,
	}
end

--- Installs both backends and the stored API entries.
local function install_backends(world)
	package.loaded["core.i18n.engine.i18n"] = { get_locale = function() return "fr" end, get = function(key)
		if key == "llm.unreachable.use_server" then return "use {1} {2} {3} {4}" end
		if key == "ollama.model_repair" then return "repair %s" end
		return "<" .. key .. ">"
	end }
	world.ollama, world.remote = backend(world, "ollama"), backend(world, "remote")
	world.ollama.warmup = function(origin, model, receipt, on_done)
		world.warmed = { origin = origin, model = model, receipt = receipt, on_done = on_done }
		return "operation"
	end
	world.remote.provider = function(id) return world.provider ~= false and { id = id, default_model = world.default_model } or nil end
	world.remote.serves = function(id, use) world.served = { id = id, use = use }; return world.serves ~= false end
	package.loaded["ai.engine.api.api_ollama"], package.loaded["ai.engine.api.api_remote"] = world.ollama, world.remote
	package.loaded["ai.engine.prediction.vision_request"] = { cancel = function() return true end }
	package.loaded["ai.engine.settings.api_entries"] = {
		active = function() return world.entry end,
		capture_source = function() return world.entry_source end,
		source_is_current = function(source) return source == world.entry_source and world.entry_current ~= false end,
	}
end

--- Installs the configuration path and the outdated entries' report.
local function install_configuration(world)
	local real_paths = package.loaded["settings.engine.paths"]
	package.loaded["settings.engine.paths"] = setmetatable({ config = function(name)
		world.path_asked = name
		if name ~= "config.toml" then world.wrong_path = name end
		if world.on_path then world.on_path() end
		return world.path
	end }, { __index = real_paths })
	package.loaded["settings.engine.migration.outdated"] = { REFUSED = "refused", report = function(key, reason, given)
		world.outdated[#world.outdated + 1] = { key = key, reason = reason, logger = given == world.logger }
	end }
end

--- @return table options The engine's init options.
local function options_of(world)
	return {
		is_paused = function()
			if world.on_pause_check then world.on_pause_check() end
			return world.paused
		end,
		engine = { reset = function() world.resets = (world.resets or 0) + 1 end },
		context = { text = function() return "" end, replaced = function() end },
		notify = function(text) world.notices[#world.notices + 1] = text; return true end,
		focus_id = function() return "win-1" end,
		read_selection = function(_, _, callback) callback(true, "Hallo", nil, "receipt"); return true end,
		replace_selection = function() return true end,
		cancel_selection = function()
			world.selection_cancels = (world.selection_cancels or 0) + 1
			if world.on_selection_cancel then world.on_selection_cancel() end
			return world.selection_cancel ~= false
		end,
		overlay = { show = function(candidates) world.shown = candidates; return true end,
			hide = function() world.hides = world.hides + 1; world.shown = nil; return world.hide_result ~= false end },
	}
end

--- Adds the refused enable a test starts a repair from.
local function add_refusals(world)
	world.admission_cancels, world.selection_cancels = 0, 0

	--- Refuses the enable probe, as the admission owner does.
	--- @param on_changed function|nil The menu's refresh.
	--- @return any choice What the engine answers the admission owner.
	function world.refuse(on_changed, cleanup_only)
		world.engine.enable(on_changed)
		local captured = world.context.snapshot()
		return world.context.reject("http://ollama", "unreachable", nil, captured,
			function() return world.source_changed ~= true end, cleanup_only)
	end

	--- Builds the managed runtime owner through a refused enable.
	function world.build_owner()
		world.loopback = true
		world.refuse()
		world.loopback = false
		helpers.assert_eq(world.owners, 1)
	end

	--- Starts a repair the user chose in the refusal dialog.
	--- @param on_changed function|nil
	function world.start_repair(on_changed)
		world.loopback, world.resolved = true, { status = "installed" }
		world.stale = true
		world.on_show = function(replacements) return true, false, replacements[1].value end
		return world.refuse(on_changed)
	end
end

local SPEC = {
	state = new_state,
	preferences = function(opts) return { [M.BACKEND] = "ollama", [M.MODEL] = "m1", [M.ENABLED] = opts.enabled ~= false } end,
	reloaded = { "ai.engine.settings.navigation_settings" },
	faked = { "ai.engine.settings.profiles", "ai.engine.api.api_ollama", "ai.engine.api.api_remote",
		"ai.engine.settings.api_entries", "ai.engine.local_servers.warmup", "ai.engine.settings.enable_admission",
		"ai.ui.enable_refusal", "ai.engine.local_servers.local_servers", "ai.engine.local_servers.menu",
		"ai.engine.local_servers.runtime_repair", "ai.engine.local_servers.runtime_factory", "ai.engine.ollama.install_state",
		"ai.engine.ollama.install_error_messages", "platform.system.notifier", "platform.focus.application_notifier",
		"ai.engine.local_servers.model_download", "ai.engine.local_servers.model_delete", "settings.engine.paths",
		"settings.engine.migration.outdated", "ai.engine.prediction.vision_request" },
	installers = { install_profiles, install_backends, install_configuration, Neighbours.install_admission,
		Neighbours.install_servers, Neighbours.install_runtime, Neighbours.install_notices, Neighbours.install_transfers },
	options = options_of,
	before_load = function(opts)
		if not opts.collision_frame then return end
		require("ai.engine.settings.navigation_settings").capture_collision_configuration = opts.collision_frame
	end,
	finish = add_refusals,
}

--- A change that rewrites what every later read of the preferences answers.
--- @param rewrite function (values, source) -> values, source
--- @return function change Applies it to a world.
function M.rewriting(rewrite)
	return function(world)
		local many = world.preferences.get_many
		world.preferences.get_many = function(paths) return rewrite(many(paths)) end
	end
end

--- Runs body with a fresh engine over scripted runtime owners.
--- @param opts table|nil { enabled?, prefs?, collision_frame?, init? (extra or false init options) }
--- @param body function Receives the world.
function M.with_engine(opts, body) Core.run(SPEC, opts, body) end

return M
