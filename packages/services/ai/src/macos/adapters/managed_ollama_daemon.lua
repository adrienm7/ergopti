--- ai/adapters/managed_ollama_daemon.lua

--- ==============================================================================
--- MODULE: Managed Ollama daemon transport binding
--- DESCRIPTION:
--- Binds the existing Mac transport budget and original physical predicate to
--- the shared lifecycle receiver. Native qualification remains with its owners.
--- ==============================================================================

local M = {}
local Logger = require("core.logger.engine.logger")
local LOG = "managed_ollama_daemon"
local Receipt = require("core.lifecycle.engine.core.managed_ollama_daemon_receipt")
local MAX_PROTOCOL_BYTES = require("core.process.adapters.owned_program_runner").MAX_PROTOCOL_BYTES
-- The serve owner writes one fixed refusal line on stderr; anything else there
-- (a traceback names paths) is never logged.
local REFUSAL_PATTERN = "Managed Ollama daemon admission refused: [%w_.:=, %-]+%."
local DIAGNOSTIC_LIMIT = 4096
-- The serve owner's sign-in relay decisions (ai/engine/ollama/managed_ollama_proxy_relay.py,
-- apps/ergoptia/docs/design/proxy-auth-relay.md): fixed words only, logged as they arrive.
local RELAY_PATTERN = "^Managed Ollama proxy sign%-in relay: ([a-z_]+) ?([a-z_]*)%.$"
local RELAY_WARNINGS = { not_installed = true, refused = true, receipt_failed = true }

--- Builds the per-daemon reader of the relay lines in the serve owner's stderr.
--- @return function feed Takes each stderr chunk; logs every complete relay line.
local function relay_reader()
	local pending = ""
	return function(stderr)
		if type(stderr) ~= "string" or stderr == "" then return end
		pending = (pending .. stderr):sub(-DIAGNOSTIC_LIMIT)
		while true do
			local line, rest = pending:match("^([^\n]*)\n(.*)$")
			if not line then return end
			pending = rest
			local event, word = line:match(RELAY_PATTERN)
			if event then
				local log = RELAY_WARNINGS[event] and Logger.warn or Logger.info
				log(LOG, "Managed Ollama proxy sign-in relay: %s.", word ~= "" and (event .. " " .. word) or event)
			end
		end
	end
end

--- Logs the serve owner's fixed refusal line once, when its stderr carries one.
--- @param status integer|nil Exit status of the serve owner.
--- @param stderr string Captured standard error, bounded.
local function log_refusal(status, stderr)
	local refusal = stderr:match(REFUSAL_PATTERN)
	if refusal then
		Logger.warn(LOG, "Managed Ollama daemon exited (status=%s): %s", tostring(status), refusal)
	end
end

--- Prepares observations without launching or acquiring native resources.
--- @param task table Original ShellRunner handle, retained by its caller.
--- @param nonce string Exact lowercase hexadecimal caller nonce.
--- @return table|nil receiver Fixed shared lifecycle observations.
--- @return string|nil reason Fixed protocol refusal.
function M.new(task, nonce)
	local method
	if type(task) == "table" then
		local ok, value = pcall(function() return task.isSettled end)
		if ok and type(value) == "function" then method = value end
	end
	local ports = {
		max_protocol_bytes = MAX_PROTOCOL_BYTES,
		is_settled = function(original)
			if not rawequal(original, task) or not method then return nil end
			return method()
		end,
	}
	local ok, attempted = pcall(function() return task and task.wasStartAttempted end)
	if ok and type(attempted) == "function" then
		ports.was_start_attempted = function(original)
			if not rawequal(original, task) then return nil end
			return attempted()
		end
	end
	return Receipt.new(task, nonce, ports)
end

--- Acquires one original foreground task, with stdin kept open by streaming.
--- No detach, inherited startup file, sibling task, or readiness timer is used.
function M.prepare(command, nonce, callbacks)
	local ShellRunner = require("core.process.adapters.shell_runner")
	local Lifecycle = require("core.lifecycle.engine.core.managed_ollama_daemon_lifecycle")
	local task, handle
	local acquiring = true
	local early_delivery = false
	local diagnostic = ""
	local read_relay = relay_reader()
	local function capture(stderr)
		read_relay(stderr)
		if type(stderr) == "string" and stderr ~= "" and #diagnostic < DIAGNOSTIC_LIMIT then
			diagnostic = (diagnostic .. stderr):sub(1, DIAGNOSTIC_LIMIT)
		end
	end
	local function done(status, stdout, stderr)
		capture(stderr)
		-- Field run 2026-10-30 17:37: the daemon exited before READY and the log
		-- named no reason, so the refusal line is logged before the join.
		if status ~= 0 then log_refusal(status, diagnostic) end
		if acquiring or not handle then early_delivery = true; return end
		handle.complete(status, stdout)
	end
	local function chunk(_, stdout, stderr)
		capture(stderr)
		if acquiring or not handle then early_delivery = true; return true end
		if type(stdout) == "string" and stdout ~= "" then handle.feed(stdout) end
		return true
	end
	task = ShellRunner.spawn("/bin/sh", { "-c", command }, done, chunk, nil, true, true)
	local start, cancel, settled, attempted, observe
	local capture_ok = pcall(function()
		start, cancel, settled, attempted, observe = task.start, task.terminate,
			task.isSettled, task.wasStartAttempted, task.onSettled
	end)
	if not capture_ok or type(start) ~= "function" or type(cancel) ~= "function"
		or type(settled) ~= "function" or type(attempted) ~= "function"
		or type(observe) ~= "function" or early_delivery then
		-- Return the exact partial transport to the caller for retained cleanup.
		return nil, "preparation", task
	end
	handle = Lifecycle.new(task, nonce, {
		max_protocol_bytes = MAX_PROTOCOL_BYTES,
		start = function(original) if rawequal(original, task) then return start() end end,
		cancel = function(original) if rawequal(original, task) then return cancel() end end,
		is_settled = function(original) if rawequal(original, task) then return settled() end end,
		was_start_attempted = function(original) if rawequal(original, task) then return attempted() end end,
		observe = function(original, callback)
			if rawequal(original, task) then return observe(callback) end
		end,
	}, setmetatable({
		on_released = function(_, reason)
			Logger.warn(LOG, "Owned Ollama daemon exited without publishing its port (%s); "
				.. "released from the pause without a retirement receipt.", tostring(reason))
		end,
	}, { __index = callbacks }))
	acquiring = false
	if not handle then return nil, "preparation", task end
	return handle, nil, nil
end

return M
