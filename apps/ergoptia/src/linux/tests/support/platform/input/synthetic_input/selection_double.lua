--- tests/support/platform/input/synthetic_input/selection_double.lua

--- ==============================================================================
--- MODULE: Selection Helper Double
--- DESCRIPTION:
--- The native selection transaction over a scripted accessibility helper, clock
--- and focused field, so a case decides what each step finds.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local MODULE = "clipboard.adapters.selection_transaction"
local ATSPI, CLOCK, LOGGER, TIMINGS = "platform.focus.atspi_focus", "core.logger.engine.monotonic", "core.logger.engine.shim", "core.timing.engine.timings"

--- One helper's operation, whose life the case drives.
--- @param world table
--- @return table operation
local function operation_of(world)
	local operation = { settled = false }
	function operation.is_settled(self)
		if world.settled_answer == "raise" then error("gone") end
		if world.settled_answer ~= nil then return world.settled_answer end
		return self.settled
	end
	function operation.cancel()
		world.cancels = world.cancels + 1
		if world.on_cancel then world.on_cancel() end
	end
	function operation.on_settled(_, listener)
		world.listener = listener
		if world.registered == "raise" then error("gone") end
		if type(world.registered) == "function" then return world.registered(listener) end
		if world.registered ~= nil then return world.registered end
		return true
	end
	if world.without then operation[world.without] = nil end
	return operation
end

--- Starts one helper, as the accessibility adapter would.
local function start_of(world)
	return function(field, options, callback)
		world.requests[#world.requests + 1] = { field = field, options = options }
		world.answer = callback
		if world.on_start then world.on_start() end
		if world.start then return world.start() end
		local operation = operation_of(world)
		world.operation = operation
		if world.inline then callback(world.inline); operation.settled = true end
		return operation
	end
end

--- Runs a case over a selection owner.
--- @param changes table|nil Fields of the world replaced: start, inline, without, registered, capture.
--- @param body function Receives (owner, world).
function M.run(changes, body)
	local world = { now = 1000, timeout = 50, focus = "atspi::1.5:/field", blocked = false, requests = {}, cancels = 0, logs = {},
		field = { native_bus_name = ":1.5", native_object_path = "/field", role = "text" } }
	for name, value in pairs(changes or {}) do world[name] = value end
	--- Ends the running helper and tells whoever listens.
	function world.settle()
		world.operation.settled = true
		world.listener()
	end
	local restore = helpers.keep_loaded({ ATSPI, CLOCK, LOGGER, TIMINGS })
	package.loaded[ATSPI] = { cached_snapshot = function() return world.field end, start_selection_capture = start_of(world) }
	package.loaded[CLOCK] = { now_ms = function() if world.on_clock then world.on_clock() end; return world.now end }
	package.loaded[TIMINGS] = { ms = function(group, name)
		assert(group == "privacy" and name == "atspi_probe_timeout_ms", "the probe's own time")
		return world.timeout
	end }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(source, text)
			assert(source == MODULE, "the log names its module")
			world.logs[#world.logs + 1] = level .. ": " .. text
		end
	end
	package.loaded[LOGGER] = logger
	local ok, err = pcall(function()
		world.module = helpers.fresh_module(MODULE)
		body(world.module.new({
			focus_id = function() if world.on_focus then world.on_focus() end; return world.focus end,
			privacy_guard = function() if world.on_guard then world.on_guard() end; return world.blocked end,
			capture_text_owner = world.capture,
		}), world)
	end)
	restore()
	if not ok then error(err, 0) end
end

return M
