--- tests/unit/shortcuts/engine/bindings/bindings_desk.lua

--- ==============================================================================
--- MODULE: Shortcut Bindings Desk
--- DESCRIPTION:
--- Loads the real Bindings registry over recording action owners. Each child
--- keeps its real posture (paused, pending), every lifecycle call lands in one
--- ordered log, the hotkey factories return counted handles, and a case chooses
--- what any boundary answers or does while it runs.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = {
	"shortcuts.engine.bindings", "shortcuts.engine.actions.text",
	"shortcuts.engine.actions.apps", "shortcuts.engine.actions.system",
	"shortcuts.engine.tap_keys", "shortcuts.engine.refusal_retry",
	"gestures.engine.actions", "core.logger.engine.logger",
}

M.CHILDREN = {
	{ id = "text", facade = "text", pause = "pause_text_actions", resume = "resume_text_actions",
		stop = "stop_text_actions", is_paused = "is_text_actions_paused",
		has_pending = "has_pending_text_action" },
	{ id = "apps", facade = "apps", pause = "pause_apps_actions", resume = "resume_apps_actions",
		stop = "stop_apps_actions", is_paused = "is_apps_actions_paused",
		has_pending = "has_pending_apps_action" },
	{ id = "mouse", facade = "system", pause = "pause_mouse_actions", resume = "resume_mouse_actions",
		stop = "stop_mouse_actions", is_paused = "is_mouse_actions_paused",
		has_pending = "has_pending_mouse_action" },
	{ id = "pixel", facade = "system", pause = "pause_pixel_actions", resume = "resume_pixel_actions",
		stop = "stop_pixel_actions", is_paused = "is_pixel_actions_paused",
		has_pending = "has_pending_pixel_action" },
	{ id = "screenshot", facade = "system", pause = "pause_screenshot_actions",
		resume = "resume_screenshot_actions", stop = "stop_screenshot_actions",
		is_paused = "has_screenshot_pause_claim", has_pending = "has_pending_screenshot_action" },
}

--- Records one boundary and resolves what the case wants it to answer.
--- @return boolean overridden
--- @return any answer
local function boundary(desk, key)
	desk.calls[#desk.calls + 1] = key
	local hook = desk.hooks[key]
	if hook then hook() end
	local answer = desk.answers[key]
	if answer == "raise" then error("RAISED:" .. key) end
	if answer == "nil" then return true, nil end
	if answer ~= nil then return true, answer end
	return false
end

--- Adds one child owner's five lifecycle functions to its facade.
local function add_child(desk, facades, child)
	local state = { paused = false, pending = false }
	desk.state[child.id] = state
	local facade = facades[child.facade]
	local function edge(name, paused)
		facade[child[name]] = function(claim)
			desk.claims[child.id .. "." .. name] = claim or "(none)"
			state.paused, state.pending = paused, false
			local overridden, answer = boundary(desk, child.id .. "." .. name)
			if overridden then return answer end
			return true
		end
	end
	edge("pause", true)
	edge("resume", false)
	edge("stop", true)
	for _, query in ipairs({ "is_paused", "has_pending" }) do
		facade[child[query]] = function(claim)
			desk.claims[child.id .. "." .. query] = claim or "(none)"
			local hook = desk.hooks[child.id .. "." .. query]
			if hook then hook() end
			local answer = desk.answers[child.id .. "." .. query]
			if answer == "raise" then error("RAISED:" .. child.id .. "." .. query) end
			if answer == "nil" then return nil end
			if answer ~= nil then return answer end
			if query == "is_paused" then return state.paused end
			return state.pending
		end
	end
end

--- Builds one native handle; its release answers what the case chose.
local function handle(desk, id, args)
	local native = { id = id, args = args, released = false }
	local method = desk.disable_only and "disable" or "delete"
	native[method] = function()
		local overridden, answer = boundary(desk, id .. ".release")
		if overridden then
			if answer ~= false and answer ~= nil then native.released = true end
			return answer
		end
		native.released = true
		return true
	end
	desk.handles[#desk.handles + 1] = native
	desk.live[id] = native
	return native
end

local function build_system(desk, system)
	for _, id in ipairs({ "tap_keys", "wrap_text_if_selected" }) do
		system["bind_" .. id] = function(...)
			local overridden, answer = boundary(desk, id .. ".factory")
			local made = handle(desk, id, { ... })
			if overridden then
				desk.live[id] = nil
				if answer == "refused" then return nil, "REFUSED_BY_MACOS" end
				return answer
			end
			return made
		end
	end
	for _, name in ipairs({ "pause_awake", "resume_awake", "stop_awake" }) do
		system[name] = function()
			local overridden, answer = boundary(desk, "awake." .. name)
			if overridden then return answer end
			return true
		end
	end
end

--- Runs a scenario over a freshly loaded registry.
--- @param options table|nil `without` lists functions that do not exist
--- ("system.pause_awake"), `assigned` makes a tap key assigned at load,
--- `disable_only` gives handles a disable() and no delete().
--- @param scenario function Receives (bindings, desk).
function M.with_bindings(options, scenario)
	options = options or {}
	local desk = { calls = {}, hooks = {}, answers = {}, state = {}, claims = {}, handles = {},
		live = {}, errors = {}, warnings = {}, retry = { scheduled = 0, cancelled = 0 },
		assigned = options.assigned == true, disable_only = options.disable_only }
	helpers.with_stub_scope(OWNED, function()
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		local facades = { text = {}, apps = {}, system = {} }
		for _, child in ipairs(M.CHILDREN) do add_child(desk, facades, child) end
		build_system(desk, facades.system)
		for _, entry in ipairs(options.without or {}) do
			local facade, name = entry:match("^(%a+)%.(.+)$")
			facades[facade][name] = nil
		end
		desk.facades = facades
		package.loaded["shortcuts.engine.actions.text"] = facades.text
		package.loaded["shortcuts.engine.actions.apps"] = facades.apps
		package.loaded["shortcuts.engine.actions.system"] = facades.system
		package.loaded["shortcuts.engine.tap_keys"] = {
			ensure_loaded = function(check) desk.loaded_with = check end,
			has_assignments = function()
				boundary(desk, "tap_keys.has_assignments")
				assert(desk.loaded_with, "the assignments were asked before they were loaded")
				return desk.assigned
			end,
			decide = function(keycode, keyboard_type)
				if keycode == desk.tap_keycode then return "copy", "tap_key__" .. tostring(keyboard_type) end
				return nil, nil
			end,
		}
		desk.is_assignable = function() return true end
		package.loaded["gestures.engine.actions"] = {
			is_assignable = desk.is_assignable,
			execute_single = function(action, binding) return action .. "@" .. binding end,
		}
		local logger = helpers.make_logger_stub()
		for level, sink in pairs({ error = desk.errors, warn = desk.warnings }) do
			logger[level] = function(tag, message, ...)
				sink[#sink + 1] = tag .. ": " .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["shortcuts.engine.refusal_retry"] = {
			new = function(tag, attempt)
				desk.retry.tag, desk.retry.attempt = tag, attempt
				return {
					schedule = function() desk.retry.scheduled = desk.retry.scheduled + 1 end,
					cancel = function() desk.retry.cancelled = desk.retry.cancelled + 1 end,
				}
			end,
		}
		scenario(helpers.load_with_stubs("shortcuts.engine.bindings"), desk)
	end)
end

--- Runs a scenario over a started layer holding the wrap tap, with the
--- records of the start forgotten.
--- @param options table|nil As for with_bindings().
--- @param scenario function Receives (bindings, desk).
function M.started(options, scenario)
	M.with_bindings(options, function(bindings, desk)
		helpers.assert_eq(bindings.enable("wrap_text_if_selected"), true)
		helpers.assert_eq(bindings.start(), true)
		M.forget(desk)
		scenario(bindings, desk)
	end)
end

--- Forgets the calls, handles and lines recorded so far, in place.
--- @param desk table
function M.forget(desk)
	desk.calls, desk.handles = {}, {}
	for _, lines in ipairs({ desk.errors, desk.warnings }) do
		for index = #lines, 1, -1 do lines[index] = nil end
	end
end

--- The calls made since the last take, comma-separated, without the queries.
--- @param desk table
--- @return string
function M.take(desk)
	local kept = {}
	for _, call in ipairs(desk.calls) do
		if call ~= "tap_keys.has_assignments" then kept[#kept + 1] = call end
	end
	desk.calls = {}
	return table.concat(kept, ",")
end

--- One child edge for every child, in registry order or reversed.
--- @param edge string pause|resume|stop
--- @param reverse boolean|nil
--- @return string
function M.edges(edge, reverse)
	local names = {}
	for index, child in ipairs(M.CHILDREN) do
		names[reverse and (#M.CHILDREN - index + 1) or index] = child.id .. "." .. edge
	end
	return table.concat(names, ",")
end

--- Whether one line of the list holds the text.
--- @return boolean
function M.logged(lines, text)
	for _, line in ipairs(lines) do
		if line:find(text, 1, true) then return true end
	end
	return false
end

return M
