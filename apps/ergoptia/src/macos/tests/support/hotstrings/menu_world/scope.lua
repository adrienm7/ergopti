--- tests/support/hotstrings/menu_world/scope.lua

--- ==============================================================================
--- MODULE: Hotstring Menu World — Scope Owners
--- DESCRIPTION:
--- The hotstrings restore/clear scope over doubled owners: the override file,
--- the override store, the engine and the dynamic hotstrings. The shared
--- transaction is replaced by a port capture, so a suite runs each native step
--- and reads what it answers and leaves behind.
---
--- FEATURES & RATIONALE:
--- 1. Each owner refuses on demand, one operation at a time, so every refusal
---    path of the scope is observable.
--- 2. The plan is handed in by the suite: what the planner decides has its own
---    suites, this world checks what the scope does with it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keymap = require("tests.support.hotstrings.menu_world.keymap")

local M = {}

local OWNED = {
	"hotstrings.ui.menu.scope", "settings.ui.menu.scoped_preferences", "settings.engine.scope.transaction",
	"settings.engine.scope.file", "hotstrings.engine.scope_overrides", "core.text.engine.toml_codec.writer",
	"layouts.engine.layers.terminators", "layouts.engine.layers.terminators_catalogue",
	"layouts.engine.layers.terminator_scope", "hotstrings.engine.matcher.terminator_scope",
}

-- The engine setters the scope writes that the menu world does not already hold.
local EXTRA_SETTERS = {
	"set_base_delay", "set_preview_star_enabled", "set_preview_autocorrect_enabled",
	"set_preview_colored_tooltips", "set_preview_category_glyphs", "set_preview_announcements",
	"set_preview_ai_enabled", "set_language_settings", "set_dictionary_settings", "set_typography_settings",
}

local function engine()
	local km = Keymap.new()
	km.DELAY_KEY_TO_CATEGORY = { autocorrection = "autocorrection", rolls = "rolls" }
	km.published = {}
	for _, name in ipairs(EXTRA_SETTERS) do
		km.guard(name, function(value)
			km.published[name] = value
			return true
		end)
	end
	km.values.base, km.values.trigger = 0.9, "★"
	km.get_base_delay = function() return km.values.base end
	km.get_trigger_char = function() return km.values.trigger end
	km.guard("registry_transaction", function(_, mutation) return mutation() end)
	km.guard("apply_hotstring_preferences", function(saved)
		km.applied = saved
		return true
	end)
	km.guard("hotstring_delay_inventory", function() return km.inventory end)
	km.inventory = {}
	return km
end

local function dynamic_owner(world)
	local owner = { time = 0.5, enabled = false, calls = {} }
	local function step(name, ...)
		owner.calls[#owner.calls + 1] = { name, ... }
		return not world.refuse[name]
	end
	owner.set_trigger_char = function(value) return step("set_trigger_char", value) end
	owner.user_code_scope_snapshot = function() return world.programmable end
	owner.user_code_scope_adopt = function(...) return step("programmable_adopt", ...) end
	owner.user_code_scope_restore = function(...) return step("programmable_restore", ...) end
	owner.set_user_code_time_activation = function(value) return step("time", value) end
	owner.user_code_time_activation = function() return owner.time end
	owner.set_user_code_enabled = function(value) return step("enabled", value) end
	owner.user_code_is_enabled = function() return owner.enabled end
	return owner
end

local function override_store(world)
	local store = { committed = { source = { status = "ok", content = "old" }, overrides = {} }, parsed = {} }
	function store.scope_snapshot() return world.snapshot end
	world.snapshot = store.committed
	function store.adopt_scope_source(_, source, publish)
		world.adopted[#world.adopted + 1] = source
		if world.refuse.adopt then return false end
		return publish() ~= false
	end
	function store.parse_override_content() return world.parsed end
	function store.delay_projection(_, base) world.base = base return function() return 0.5 end end
	function store.effective_delay(target) return target.delay end
	function store.get_override_path() return "overrides" end
	function store.acquire() return not world.refuse.acquire end
	function store.release() world.released = world.released + 1 return not world.refuse.release end
	function store.resolve() return { delay = 0.4 } end
	return store
end

local function override_file(world)
	return {
		new = function(spec)
			world.file_spec = spec
			local file = { staged = false }
			function file.prepare(rows)
				world.prepared_rows = rows
				if world.refuse.prepare then return false, "disk refused" end
				return true
			end
			function file.source() return world.file_source end
			function file.candidate() return world.candidate end
			function file.target() return "new-source" end
			function file.publish() world.published_files = world.published_files + 1 return true end
			function file.restore() world.restored_files = world.restored_files + 1 return true end
			function file.backup() return not world.refuse.backup, "no room" end
			function file.pending() return world.file_pending end
			return file
		end,
	}
end

local function fakes(world)
	package.loaded["settings.ui.menu.scoped_preferences"] = {
		new = function(ports)
			world.ports = ports
			return { pending = function() return world.pending end }
		end,
	}
	package.loaded["settings.engine.scope.transaction"] = {
		new = function(config)
			world.config = config
			return {
				pending = function() return world.pending end,
				apply = function() return not world.refuse.commit, "detail" end,
				revert = function() return not world.refuse.revert, "detail" end,
				retry_restore = function() return not world.refuse.retry end,
				release = function() return true end,
			}
		end,
	}
	package.loaded["settings.engine.scope.file"] = override_file(world)
	package.loaded["hotstrings.engine.scope_overrides"] = {
		FIELDS = { "delay" },
		plan = function(request)
			world.request = request
			return world.changes
		end,
		writer_rows = function() return {} end,
	}
	package.loaded["core.text.engine.toml_codec.writer"] = {
		read_classified = function() return world.content, world.content_status end,
		prepare_batch = function(path, rows, _, source)
			world.batch = { path = path, rows = rows, source = source }
			return "batch"
		end,
	}
end

--- Runs `body(world)` with a scope built over doubled owners.
--- @param body function
function M.run(body)
	helpers.with_fresh_modules(OWNED, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		local world = { refuse = {}, changes = {}, parsed = {}, adopted = {}, released = 0, starts = 0, stops = 0,
			published_files = 0, restored_files = 0, pending = false, content = "", content_status = "ok",
			file_source = { status = "ok", content = "old" }, candidate = "", programmable = {} }
		fakes(world)
		world.keymap, world.dynamic, world.store = engine(), dynamic_owner(world), override_store(world)
		world.state = { keymap = true, hotstrings = {}, delays = { autocorrection = 3, other = 2 } }
		world.editor = {}
		world.options = {
			path = "config", files = {}, state = world.state, keymap = world.keymap, config = world.store,
			dynamic = world.dynamic, is_personal = function(name) return name == "personal" end,
			editor = { set_trigger_char = function(value) world.editor[#world.editor + 1] = value end },
			start_engine = function() world.starts = world.starts + 1 return not world.refuse.start end,
			stop_engine = function() world.stops = world.stops + 1 return not world.refuse.stop end,
			remove = function() return true end, override_backup_path = function() return "backup" end,
		}
		world.owner = require("hotstrings.ui.menu.scope").new(world.options)
		world.scope = world.ports.transaction_factory({})
		body(world)
	end)
end

--- Prepares a batch as the transaction does, then captures the runtime.
--- @return table snapshot
function M.prepare(world, updates)
	local prepared, why = world.config.prepare_batch("config", updates or {}, {})
	assert(prepared == "batch", tostring(why))
	return world.ports.runtime.capture()
end

return M
