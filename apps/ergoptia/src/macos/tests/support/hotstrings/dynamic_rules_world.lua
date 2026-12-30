--- tests/support/hotstrings/dynamic_rules_world.lua

--- ==============================================================================
--- MODULE: Dynamic rules engine world
--- DESCRIPTION:
--- Loads the real rules engine over the real shared engine, with a recording
--- keymap and recording output sinks, so a test reads what reached the screen,
--- the metrics, the registry and the log.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.MAGIC = utf8.char(0x2605)
M.ENGINE = "hotstrings.engine.dynamic.rules_engine"

local OWNED = {
	M.ENGINE,
	"hotstrings.engine.dynamic.core",
	"hotstrings.engine.dynamic.user_code",
	"hotstrings.engine.expander.utils",
	"hotstrings.engine.expander.language_filter",
	"metrics.engine",
	"platform.input.synthetic_input",
	"diagnostics.engine.hid_diagnostic_mailbox",
	"core.logger.engine.logger",
	"core.i18n.engine.locale",
}

--- A logger recording every formatted line per level.
local function recording_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		world.log[level] = {}
		logger[level] = function(module, format, ...)
			world.modules[module] = true
			local lines = world.log[level]
			lines[#lines + 1] = string.format(format, ...)
		end
	end
	return logger
end

local function record(world, name, ...)
	world.calls[#world.calls + 1] = { name = name, args = table.pack(...) }
end

--- Every recorded call of one name, in order.
function M.calls(world, name)
	local out = {}
	for _, call in ipairs(world.calls) do
		if call.name == name then out[#out + 1] = call.args end
	end
	return out
end

--- Whether one log level holds a line containing the fragment.
function M.logged(world, level, fragment)
	for _, line in ipairs(world.log[level]) do
		if line:find(fragment, 1, true) then return true end
	end
	return false
end

local function fake_keymap(world)
	local keymap = {
		is_group_enabled = function(group)
			record(world, "is_group_enabled", group)
			return world.group_on
		end,
		is_section_enabled = function(group, section)
			record(world, "is_section_enabled", group, section)
			return world.disabled[section] ~= true
		end,
		register_interceptor = function(fn) world.interceptor = fn end,
		register_preview_provider = function(fn) world.provider = fn end,
		registry_transaction = function(label, mutation)
			record(world, "registry_transaction", label)
			return mutation() == true
		end,
		register_lua_group = function(...) record(world, "register_lua_group", ...) end,
		set_post_load_hook = function(group, hook)
			record(world, "set_post_load_hook", group)
			world.post_load = hook
		end,
		set_group_context = function(group) record(world, "set_group_context", group or "nil") end,
		sort_mappings = function() record(world, "sort_mappings") end,
		add = function(...) record(world, "add", ...) end,
		disable_group = function(group)
			record(world, "disable_group", group)
			return world.disable_answer
		end,
		enable_group = function(group)
			record(world, "enable_group", group)
			return world.enable_answer
		end,
		invalidate_hotstring_preview = function()
			record(world, "invalidate_preview")
			return world.revoke
		end,
		owns_visible_magic_action = function(token, buffer)
			record(world, "owns_visible", token, buffer)
			return world.owns(token, buffer)
		end,
		dynamic_rule_within_delay = function(section, elapsed)
			record(world, "within_delay", section, elapsed)
			return world.within_delay
		end,
		inject_dynamic = function(n_back, result, emitter, source, private)
			record(world, "inject", n_back, result, source, private)
			world.emitted = table.pack(emitter())
			return world.inject_answer
		end,
	}
	return keymap
end

local function install_stubs(world)
	package.loaded["core.logger.engine.logger"] = recording_logger(world)
	package.loaded["hotstrings.engine.dynamic.user_code"] = {
		request = function(buffer)
			record(world, "user_request", buffer)
			return world.user_answer
		end,
		preview = function(buffer)
			record(world, "user_preview", buffer)
			return world.user_preview
		end,
	}
	package.loaded["hotstrings.engine.expander.utils"] = {
		emit_text = function(text)
			record(world, "emit_text", text)
			if world.emit_error then error(world.emit_error, 0) end
			return "emitted"
		end,
	}
	package.loaded["hotstrings.engine.expander.language_filter"] = {
		runs = function(personal)
			record(world, "language_runs", personal)
			return world.language_runs
		end,
	}
	package.loaded["metrics.engine"] = {
		log_private_hotstring = function(...) record(world, "log_private", ...) end,
		notify_synthetic = function(...) record(world, "notify_synthetic", ...) end,
	}
	package.loaded["platform.input.synthetic_input"] = {
		emit_key_strokes = function(text)
			record(world, "key_strokes", text)
			return world.strokes_answer
		end,
		emit_key_stroke = function(mods, key, delay)
			record(world, "key_stroke", #mods, key, delay)
			return world.stroke_answer
		end,
	}
	package.loaded["diagnostics.engine.hid_diagnostic_mailbox"] = {
		report_resolver_failure = function(rule)
			record(world, "resolver_failure", rule.suffix)
			return true
		end,
	}
	package.loaded["core.i18n.engine.locale"] = {
		get = function(key) return world.locale[key] or "" end,
	}
end

--- Builds a world, runs the body with the engine loaded, then stops the engine
--- and restores every module it replaced.
--- @param body function (world, engine)
--- @param missing string[]|nil Optional collaborators whose require must fail.
function M.run(body, missing)
	local world = {
		log = {}, calls = {}, locale = {}, disabled = {}, modules = {},
		group_on = true, within_delay = true, inject_answer = true,
		disable_answer = true, enable_answer = true, revoke = true,
		language_runs = true, strokes_answer = true, stroke_answer = true,
		owns = function() return false end,
	}
	helpers.with_fresh_modules(OWNED, function()
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		install_stubs(world)
		local previous_hs = rawget(_G, "hs")
		for _, name in ipairs(missing or {}) do
			package.loaded[name] = nil
			package.preload[name] = function() error("absent", 0) end
		end
		local loaded, engine = pcall(helpers.load_with_stubs, M.ENGINE)
		for _, name in ipairs(missing or {}) do package.preload[name] = nil end
		assert(loaded, engine)
		world.keymap = fake_keymap(world)
		world.shared = require("hotstrings.engine.dynamic.core")
		local ok, err = xpcall(body, debug.traceback, world, engine)
		pcall(engine.stop)
		_G.hs = previous_hs
		if not ok then error(err, 0) end
	end)
end

--- Starts the engine on the world's keymap.
function M.start(world, engine)
	assert(engine.start(world.keymap) == true, "the world's engine must start")
end

--- Presses the magic key over a buffer.
--- @param ctx table|nil Extra context fields.
function M.press(world, buffer, ctx, chars)
	local context = { chars = chars or M.MAGIC, flags = {}, start_is_word_boundary = true }
	for key, value in pairs(ctx or {}) do context[key] = value end
	local event = {
		getFlags = function() return {} end,
		getCharacters = function() return context.chars end,
	}
	return world.interceptor(event, buffer, context)
end

return M
