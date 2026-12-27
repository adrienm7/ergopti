--- tests/support/gestures/dispatch_fixture.lua

--- ==============================================================================
--- MODULE: Action Dispatch Fixture
--- DESCRIPTION:
--- Extends the gesture actions fixture for the dispatcher's own contracts: every
--- log line is recorded, each action's answer is kept, the actions module can be
--- loaded again over other doubles, and the seven lifecycle children can each be
--- made to refuse, raise or call back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.actions_fixture")
local M = {}

local ACTIONS = "gestures.engine.actions"
local RECORDED_LEVELS = { "error", "warn", "info", "start", "success" }

-- The public lifecycle surface of each owner an action parent pauses.
local CHILDREN = {
	{ id = "native_switcher", module = "gestures.adapters.native_app_switcher_action",
		pause = "pause", resume = "resume", paused = "is_paused", pending = "has_pending" },
	{ id = "auxiliary", module = "gestures.engine.actions_aux_owner",
		pause = "pause", resume = "resume", paused = "is_paused", pending = "has_pending" },
	{ id = "text", module = "shortcuts.engine.actions.text",
		pause = "pause_text_actions", resume = "resume_text_actions",
		paused = "is_text_actions_paused", pending = "has_pending_text_action" },
	{ id = "mouse", module = "shortcuts.engine.actions.system_mouse",
		pause = "pause_mouse_actions", resume = "resume_mouse_actions",
		paused = "is_mouse_actions_paused", pending = "has_pending_mouse_action" },
	{ id = "apps", module = "shortcuts.engine.actions.apps",
		pause = "pause_apps_actions", resume = "resume_apps_actions",
		paused = "is_apps_actions_paused", pending = "has_pending_apps_action" },
	{ id = "pixel", module = "shortcuts.engine.actions.system_pixel",
		pause = "pause_pixel_actions", resume = "resume_pixel_actions",
		paused = "is_pixel_actions_paused", pending = "has_pending_pixel_action" },
	{ id = "screenshot", module = "shortcuts.engine.actions.screenshot_save",
		pause = "pause_screenshot_actions", resume = "resume_screenshot_actions",
		paused = "has_screenshot_pause_claim", pending = "has_pending_screenshot_action" },
}

--- The lifecycle children, in the order they are paused and resumed.
M.CHILD_IDS = {}
for index, child in ipairs(CHILDREN) do M.CHILD_IDS[index] = child.id end

--- Records every log line and the answer of every dispatched action.
--- @param world table
local function record_logger(world)
	local logger = package.loaded["core.logger.engine.logger"]
	for _, level in ipairs(RECORDED_LEVELS) do
		logger[level] = function(_, message, ...)
			local ok, text = pcall(string.format, message, ...)
			world.logs[#world.logs + 1] = { level = level, text = ok and text or tostring(message) }
		end
	end
	logger.callback = function(_, label, fn, ...)
		local result = table.pack(xpcall(fn, debug.traceback, ...))
		world.answers[#world.answers + 1] = { label = label, ok = result[1], value = result[2] }
		if not result[1] then logger.error("", "Callback '%s' raised: %s.", label, tostring(result[2])) end
		return table.unpack(result, 1, result.n)
	end
end

--- Counts the log lines of a level that hold every given word.
--- @param world table
--- @param level string
--- @param ... string Words, matched literally.
--- @return number
local function count_logs(world, level, ...)
	local count = 0
	for _, line in ipairs(world.logs) do
		local matches = line.level == level
		for _, word in ipairs({ ... }) do
			matches = matches and line.text:find(word, 1, true) ~= nil
		end
		if matches then count = count + 1 end
	end
	return count
end

--- Replaces the seven lifecycle children by doubles that pause, resume and
--- answer as real owners do, unless `world.faults["<id>.<edge>"]` answers instead.
--- @param world table
local function install_children(world)
	world.faults, world.trace, world.child_paused = {}, {}, {}
	for _, child in ipairs(CHILDREN) do
		local owner = require(child.module)
		local paused = {}
		world.child_paused[child.id] = paused
		local normal = {
			pause = function(parent) paused[parent] = true; return true end,
			resume = function(parent) paused[parent] = false; return true end,
			paused = function(parent) return paused[parent] == true end,
			pending = function() return false end,
		}
		for edge, answer in pairs(normal) do
			owner[child[edge]] = function(parent)
				world.trace[#world.trace + 1] = child.id .. "." .. edge
				world.parents[parent == nil and "missing" or parent] = true
				local fault = world.faults[child.id .. "." .. edge]
				if fault then return fault(parent, answer) end
				return answer(parent)
			end
		end
	end
end

--- Builds the world one scenario acts in.
--- @param fresh function The actions fixture's constructor.
--- @param options table|nil Its options.
--- @return table world
local function new_world(fresh, options)
	local world = { logs = {}, answers = {}, parents = {} }
	world.actions, world.calls = fresh(options)
	record_logger(world)
	function world.logged(level, ...) return count_logs(world, level, ...) end
	function world.install_children() install_children(world) end
	--- Forgets what the previous scenario of this world did.
	function world.begin()
		world.logs, world.answers, world.parents = {}, {}, {}
		world.faults, world.trace, world.resuming = {}, {}, nil
		world.calls.open = {}
	end
	--- Removes one edge of a child, or replaces it as is.
	function world.set_edge(id, edge, value)
		for _, child in ipairs(CHILDREN) do
			if child.id == id then package.loaded[child.module][child[edge]] = value end
		end
	end
	--- Loads the actions module again over the modules now in the cache.
	function world.reload()
		package.loaded[ACTIONS] = nil
		local ok, result = pcall(require, ACTIONS)
		if ok then world.actions = result end
		return ok, result
	end
	--- The last answer of a dispatched action.
	function world.answer() return (world.answers[#world.answers] or {}).value end
	return world
end

--- Runs one scenario and restores every module it loaded or replaced.
--- @param body function fn(world)
--- @param options table|nil Options of the actions fixture.
function M.with_world(body, options)
	local saved = {}
	for name, value in pairs(package.loaded) do saved[name] = value end
	local ok, err = xpcall(function()
		Fixture.with_fixture(function(fresh) body(new_world(fresh, options)) end)
	end, debug.traceback)
	for name in pairs(package.loaded) do
		if saved[name] == nil then package.loaded[name] = nil end
	end
	for name, value in pairs(saved) do package.loaded[name] = value end
	if not ok then error(err, 0) end
end

--- Registers a scenario over a fresh world.
--- @param name string Test case name.
--- @param body function fn(world)
--- @param options table|nil Options of the actions fixture.
function M.it(name, body, options)
	helpers.it(name, function() M.with_world(body, options) end)
end

--- Registers a scenario whose lifecycle children are doubles.
--- @param name string Test case name.
--- @param body function fn(world)
--- @param options table|nil Options of the actions fixture.
function M.children_it(name, body, options)
	M.it(name, function(world)
		world.install_children()
		body(world)
	end, options)
end

return M
