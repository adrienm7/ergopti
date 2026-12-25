--- _shared/tests/lua/diagnostics/control_driver_control_blame_contract.lua

--- ==============================================================================
--- MODULE: Driver Control Policy Blame And Limits
--- DESCRIPTION:
--- A refused call is blamed on the line that made it, with its whole message, and
--- the smallest values each rule admits are admitted.
--- ==============================================================================

local TOKEN = string.rep("a1", 32)

--- A decoder answering a fixed value whatever the text.
local function answering(value)
	return function() return value end
end

--- A pending result with some fields replaced; false removes one.
local function fields(over)
	local result = { request_id = "r", state = "requested", driver_pid = 5, successor_pid = 6 }
	for key, value in pairs(over or {}) do result[key] = value ~= false and value or nil end
	return result
end

--- Every misuse of the request, session and folder calls, one call per line.
local function call_refusals(Policy, spec)
	return {
		{ function() Policy.folder(spec, "beos", os.getenv, "app", "/") end, "no folder for beos" },
		{ function() Policy.parse_request(spec, "{}", "no", answering({})) end, "the session token is malformed" },
		{ function() Policy.session_text(spec, "beos", 1, TOKEN) end, "unknown driver beos" },
		{ function() Policy.session_text(spec, "linux", 0, TOKEN) end, "the session needs a process id" },
		{ function() Policy.session_text(spec, "linux", 1, "no") end, "the session token is malformed" },
	}
end

--- Every inconsistent result, one call per line.
local function result_refusals(Policy, spec)
	return {
		{ function() Policy.result_text(spec, fields({ state = "done" })) end, "unknown result state done" },
		{ function() Policy.result_text(spec, fields({ request_id = "a b" })) end, "invalid result request id" },
		{ function() Policy.result_text(spec, fields({ request_id = false })) end,
			"only a refusal may lack its request id" },
		{ function() Policy.result_text(spec, fields({ driver_pid = 0 })) end,
			"the result needs the writing driver's process id" },
		{ function() Policy.result_text(spec, fields({ deadline = 0 })) end, "the deadline must be a positive integer" },
		{ function() Policy.result_text(spec, fields({ state = "refused" })) end, "a refused names no successor" },
		{ function() Policy.result_text(spec, fields({ state = "refused", successor_pid = false, deadline = 2 })) end,
			"a refused carries no deadline" },
		{ function() Policy.result_text(spec, fields({ state = "refused", successor_pid = false, reason = "x" })) end,
			"unknown refusal reason x" },
		{ function() Policy.result_text(spec, fields({ state = "timeout", successor_pid = false, reason = "busy" })) end,
			"reason busy does not fit a timeout" },
		{ function() Policy.result_text(spec, fields({ reason = "busy" })) end, "only a refusal carries a reason" },
		{ function() Policy.result_text(spec, fields({ successor_pid = false })) end,
			"a pending request carries its deadline" },
		{ function() Policy.result_text(spec, fields({ successor_pid = 0 })) end,
			"a requested result names its successor" },
		{ function() Policy.result_text(spec, fields({ state = "claimed", successor_pid = 5 })) end,
			"a claim keeps the deadline" },
		{ function() Policy.result_text(spec, fields({ deadline = 3 })) end, "a requested result carries no deadline" },
		{ function() Policy.result_text(spec, fields({ state = "completed" })) end,
			"completed is written by the successor itself" },
		{ function() Policy.result_text(spec, fields({ state = "completed", successor_pid = 5, deadline = 3 })) end,
			"a completed result carries no deadline" },
		{ function() Policy.result_text(spec, fields({ state = "completed", successor_pid = false })) end,
			"a completed result names its successor" },
	}
end

--- Every change the declaration refuses, one per line.
local DECLARATION_CHANGES = {
	{ function(s) s.extra = 1 end, "unknown declaration key extra" },
	{ function(s) s.schema = 2 end, "unsupported declaration schema" },
	{ function(s) s.max_request_bytes = 1 end, "max_request_bytes must be an integer of at least 128" },
	{ function(s) s.token_hex_length = 1 end, "token_hex_length must be 64" },
	{ function(s) s.request_id_pattern = "" end, "request_id_pattern differs from the policy this module enforces" },
	{ function(s) s.files = nil end, "files.session must be a plain file name" },
	{ function(s) s.folders = nil end, "folders.windows needs a base and segments" },
	{ function(s) s.windows_message = "" end, "windows_message must be named" },
	{ function(s) table.remove(s.states, 1) end, "state requested is not declared" },
	{ function(s) s.pending_ttl_seconds = 1 end, "pending_ttl_seconds must be an integer from 10 to 3600" },
	{ function(s) s.timeout_reason = "x" end, "timeout_reason must be a declared reason" },
}

--- The blame of a refused declaration.
local function declaration_blame(helpers, Policy, declaration, blamed)
	helpers.describe("driver control: who a refused declaration blames", function()
		helpers.it("names the validating call and gives the whole message", function()
			for _, case in ipairs(DECLARATION_CHANGES) do
				local spec = declaration()
				case[1](spec)
				blamed(function() Policy.validate(spec) end, case[2])
			end
			blamed(function() Policy.validate("x") end, "the declaration is not an object")
		end)

		helpers.it("names the validation itself for a bad list, with the whole message", function()
			local inside = debug.getinfo(Policy.validate, "S").short_src .. ":"
			for message, change in pairs({
				["states must be a nonempty list"] = function(s) s.states = {} end,
				["reasons holds an invalid or duplicate name"] = function(s) s.reasons[1] = "" end,
			}) do
				local spec = declaration()
				change(spec)
				local text = helpers.assert_throws(function() Policy.validate(spec) end)
				helpers.assert_eq(tostring(text):sub(1, #inside), inside)
				helpers.assert_contains(tostring(text), ": driver control: " .. message)
			end
		end)
	end)
end

--- The smallest values and the odd records each rule admits.
local function limit_cases(helpers, Policy, SPEC)
	helpers.describe("driver control: smallest admitted values", function()
		helpers.it("admits process id 1 as writer and as successor", function()
			helpers.assert_contains(Policy.result_text(SPEC, fields({ driver_pid = 1, successor_pid = 1 })),
				'"driver_pid":1,"successor_pid":1}')
		end)

		helpers.it("claims a pending record whose deadline is the first second", function()
			local pending = { schema = 1, request_id = "r", state = "requested", driver_pid = 3, deadline = 1 }
			local kind = Policy.resolve(SPEC, '{"successor_pid":null}', 7, 1, answering(pending))
			helpers.assert_eq(kind, "claimed")
		end)

		helpers.it("completes a pending record that still carries a reason", function()
			local record = { schema = 1, request_id = "r", state = "requested", driver_pid = 3, successor_pid = 7,
				reason = "busy" }
			helpers.assert_contains(Policy.completion(SPEC, "x", 7, answering(record)), '"state":"completed"')
		end)

		helpers.it("refuses a schema that only a later number in the text spells as the integer", function()
			local decoded = { schema = 1, token = TOKEN, request_id = "a" }
			local id, reason = Policy.parse_request(SPEC, '{"schema":true,"was":1}', TOKEN, answering(decoded))
			helpers.assert_eq({ id, reason }, { nil, "malformed" })
		end)
	end)
end

return function(helpers, shared_root)
	local Json = require("core.text.engine.json")
	local Policy = require("diagnostics.engine.control_driver_control")

	local path = shared_root .. "/diagnostics/data/control/driver_control.json"
	local function declaration()
		local file = assert(io.open(path, "rb"), path)
		local spec = assert(Json.decode(file:read("*a")))
		file:close()
		return spec
	end

	local SPEC = Policy.validate(declaration())

	--- The call written on one line is the one the error must name.
	local function blamed(call, message)
		local text = tostring(helpers.assert_throws(call))
		local line = debug.getinfo(call, "S").linedefined
		helpers.assert_contains(text, ":" .. line .. ": driver control: " .. message)
	end

	declaration_blame(helpers, Policy, declaration, blamed)
	limit_cases(helpers, Policy, SPEC)

	helpers.describe("driver control: who a refused call blames", function()
		helpers.it("names the calling line of each misuse, with the whole message", function()
			for _, list in ipairs({ call_refusals(Policy, SPEC), result_refusals(Policy, SPEC) }) do
				for _, case in ipairs(list) do blamed(case[1], case[2]) end
			end
		end)
	end)
end
