--- core/process/adapters/owned_program_runner.lua

--- ==============================================================================
--- MODULE: Owned Native Program Runner
--- DESCRIPTION:
--- Uses the bundled native tree supervisor, closed versioned receipts and exact
--- captured source proof. Helper exit alone never releases program ownership.
--- ==============================================================================

local M = {}
local Helper = require("keyboard.adapters.karabiner.lease_helper")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.logger")
local hs = hs
local LOG = "core.process.adapters.owned_program_runner"
M.MAX_PROTOCOL_BYTES = require("_generated.registry_limits").count("limits", "owned_program_protocol_bytes")
local MAX_PROTOCOL_BYTES = M.MAX_PROTOCOL_BYTES
local MAX_PROTOCOL_LINE = 64
-- The largest status a native 32-bit signed integer carries.
local INT32_MAX = math.maxinteger >> 32
M._active_tasks = {}

local function refused()
	local handle = {}
	function handle.start() return false end
	function handle.terminate() return true, "settled" end
	function handle.isSettled() return true end
	function handle.hasCleanupDebt() return false end
	function handle.onSettled(observer)
		if type(observer) ~= "function" then return false end
		pcall(observer)
		return true
	end
	return handle
end

--- Reports bundle-bound supervisor readiness without starting a process.
--- @return boolean available
function M.available()
	local ok, path = pcall(Helper.resolve)
	return ok and type(path) == "string" and type(hs) == "table"
		and type(hs.task) == "table" and type(hs.task.new) == "function"
end

local function literal(value)
	return type(value) == "string" and not value:find("\0")
end

local function absolute(value) return literal(value) and value:sub(1, 1) == "/" end

--- Constructs an exact native protocol owner using the existing pinned transport.
--- @param transport function Private native task constructor.
--- @param executable string Literal executable path.
--- @param arguments table Dense literal argument array.
--- @param terminal function Completion receiving only success and native status.
--- @param admitted function Exact captured admission predicate.
--- @param source table Captured source path and raw-byte SHA-256.
--- @return table handle Retained protocol and physical lifecycle owner.
function M.spawn(transport, executable, arguments, terminal, admitted, source)
	if type(transport) ~= "function" or type(admitted) ~= "function" or not absolute(executable)
		or type(arguments) ~= "table" or type(source) ~= "table" or not absolute(source.source_path)
		or type(source.source_sha256) ~= "string" or #source.source_sha256 ~= 64
		or not source.source_sha256:match("^[0-9a-f]+$") then return refused() end
	-- Every position but the first follows another one, so the array is dense.
	for key, value in pairs(arguments) do
		if key ~= 1 and (math.type(key) ~= "integer" or arguments[key - 1] == nil) or not literal(value) then return refused() end
	end
	local resolved, helper = pcall(Helper.resolve)
	if not resolved or type(helper) ~= "string" then return refused() end
	local encoded, request = pcall(Json.encode, { version = 1, executable = executable,
		arguments = Json.array(arguments), source_path = source.source_path, source_sha256 = source.source_sha256 })
	if not encoded or not request then return refused() end
	local handle, raw, observers = {}, nil, {}
	local buffer, queued, queued_bytes = "", {}, 0
	-- What this owner did, then what the helper proved. All are nil until then.
	local begun, start_dispatching, start_attempted, never_started, request_sent, activation_sent
	local cancelled, invalid, finalized
	local physical, helper_success, receipt, status, held_seen, active_seen, pending_seen
	local function settled()
		return finalized or (physical and receipt and (helper_success or never_started)
			and not invalid and buffer == "" and not start_dispatching) or false
	end
	local function notify()
		if finalized or not settled() then return end
		finalized = true
		M._active_tasks[handle] = nil
		-- Business completion runs while its action entry remains owned; observers
		-- may release that entry only after its admitted terminal callback returns.
		pcall(terminal, active_seen == true and not cancelled and status == 0, status)
		for _, observer in ipairs(observers) do pcall(observer) end
	end
	local function cancel()
		cancelled = true
		if not raw then return end
		if not start_attempted then
			local accepted = raw.terminate()
			physical, receipt, never_started = raw.isSettled() == true, true, true
			notify()
			return accepted
		end
		if physical then notify(); return settled() end
		-- EOF remains a cancellation authority even when a queued write refuses.
		return raw.close_input() == true
	end
	local function fail()
		-- Refused first: whatever the log line runs must not find a finished program.
		local repeated = invalid
		invalid = true
		if not repeated then Logger.error(LOG, "Private native supervisor protocol refused.") end
		cancel()
	end
	local function line(value)
		if invalid or receipt then fail(); return end
		if value == "V1 HELD" and request_sent and not held_seen then
			held_seen = true
			local ok, allowed = pcall(admitted)
			if not ok or allowed ~= true or cancelled then cancel(); return end
			activation_sent = true
			if raw.set_input("ACTIVATE\n") ~= true then cancel() end
		elseif value == "V1 ACTIVE" and activation_sent and not active_seen then
			active_seen = true
		elseif value:match("^V1 PENDING %d+$") and begun then
			local text = value:match("^V1 PENDING (%d+)$")
			local numeric = tonumber(text)
			if pending_seen or numeric > INT32_MAX or tostring(numeric) ~= text then fail(); return end
			pending_seen = true
			cancel()
		else
			local retired, refusal = value:match("^V1 RETIRED (%d+)$"), value:match("^V1 REFUSED (%d+)$")
			local numeric = tonumber(retired or refusal)
			if retired and tostring(numeric) == retired and numeric <= 255 and (request_sent or cancelled) then
				receipt, status = true, numeric
			elseif refusal and tostring(numeric) == refusal and numeric <= INT32_MAX and not held_seen and not pending_seen and begun then
				receipt = true
			else fail(); return end
		end
	end
	local function consume(stdout, stderr)
		if finalized then return end
		-- Nothing more is read of a refused helper, but its input is closed again.
		if invalid then cancel(); return end
		stdout = stdout or ""
		if (stderr or "") ~= "" or type(stdout) ~= "string" then fail(); return end
		if start_dispatching then
			queued_bytes = queued_bytes + #stdout
			if queued_bytes > MAX_PROTOCOL_BYTES then fail(); return end
			queued[#queued + 1] = stdout
			return
		end
		buffer = buffer .. stdout
		while true do
			local ending = buffer:find("\n")
			if not ending then break end
			local value = buffer:sub(1, ending - 1)
			buffer = buffer:sub(ending + 1)
			line(value)
		end
		if #buffer > MAX_PROTOCOL_LINE then fail() end
		notify()
	end
	raw = transport(helper, { "--owned-program-worker" }, function(code, stdout, stderr)
		consume(stdout, stderr)
		physical, helper_success = true, code == 0
		notify()
	end, function(_, stdout, stderr) consume(stdout, stderr); return true end, nil, true, true)
	if type(raw) ~= "table" or raw.isSettled() == true then return refused() end
	M._active_tasks[handle] = true
	raw.onSettled(function() physical = true end)
	function handle.start()
		if begun then return false end
		begun = true
		local ok, allowed = pcall(admitted)
		if not ok or allowed ~= true or cancelled then cancel(); return false end
		start_dispatching, start_attempted = true, true
		local started = raw.start() == true
		start_dispatching = false
		cancelled = cancelled or not started
		for _, value in ipairs(queued) do consume(value) end
		if not started then cancel(); return false end
		if cancelled then return false end
		request_sent = true
		if raw.set_input(request .. "\n") ~= true then cancel(); return false end
		return not cancelled
	end
	function handle.terminate()
		local accepted = cancel()
		return accepted, settled() and "settled" or accepted and "pending" or "refused"
	end
	function handle.isSettled() return settled() end
	--- Reports unresolved native cleanup without conflating healthy execution.
	--- @return boolean pending
	function handle.hasCleanupDebt()
		return not settled() and (cancelled or physical) == true
	end
	function handle.onSettled(observer)
		if type(observer) ~= "function" then return false end
		if settled() then pcall(observer) else observers[#observers + 1] = observer end
		return true
	end
	return handle
end

return M
