--- tests/support/core/http_output_target_fixture.lua

--- ==============================================================================
--- MODULE: Scripted HTTP Output Target World
--- DESCRIPTION:
--- One output lease and one native input whose method names and arguments are
--- those of updater/engine/archive_output.lua and
--- core/network/adapters/curl_http_client.lua. Every call is recorded and every
--- answer can be replaced, including by a native step that reenters the target.
--- ==============================================================================

local M = {}

local Target = require("core.network.engine.http_output_target")

--- One lease, its first target, one producer and one native input.
--- @param answers table|nil Method answers by name; a function runs with (world, ...).
--- @return table world { lease, input, target, producer, ticket, calls, settle }
function M.world_of(answers)
	local world = { ticket = { "ticket" }, producer = { "producer" }, calls = {}, settlers = {}, answers = {
		bind_input = true, write = true, write_pending = false, resume_admit = true, eof = true, bytes = 5,
		begin_continuation = { "next ticket" }, seal_sha256 = { "seal operation" }, pause = true, resume = true, live = true,
	} }
	for name, answer in pairs(answers or {}) do world.answers[name] = answer end
	--- Records one call and answers it.
	--- @param name string
	--- @return function
	local function method(name)
		return function(_, ...)
			world.calls[#world.calls + 1] = { name, ... }
			local answer = world.answers[name]
			if type(answer) == "function" then return answer(world, ...) end
			return answer
		end
	end
	world.lease, world.input = {}, {}
	for _, name in ipairs({ "bind_input", "write", "write_pending", "resume_admit", "eof", "cancel", "failure", "bytes",
		"begin_continuation", "seal_sha256", "base" }) do world.lease[name] = method(name) end
	function world.lease.on_settled(_, listener)
		world.settlers[#world.settlers + 1] = listener
		if world.answers.on_settled ~= nil then return world.answers.on_settled(listener) end
		return true
	end
	for _, name in ipairs({ "pause", "resume", "live", "write_ack" }) do world.input[name] = method(name) end
	world.result = { ok = false, status = 302, redirect_receipt = {} }
	function world.input.continuation_receipt(_, ...)
		world.calls[#world.calls + 1] = { "report", ... }
		if world.answers.report then return world.answers.report(world, ...) end
		local observed = { result = world.result, reader_eof = true, physical_settled = true, cancelled = false, received_bytes = 5 }
		for name, value in pairs(world.observed or {}) do observed[name] = value end
		return observed
	end
	--- The recorded calls of one name, each without its name.
	--- @param name string
	--- @return table
	function world.called(name)
		local found = {}
		for _, call in ipairs(world.calls) do if call[1] == name then found[#found + 1] = { select(2, unpack(call)) } end end
		return found
	end
	function world.settle() for _, listener in ipairs(world.settlers) do listener() end end
	return world
end

--- A world whose target exists and, unless told otherwise, is attached.
--- @param answers table|nil As for M.world_of.
--- @param detached boolean|nil
--- @return table world
function M.attached(answers, detached)
	local world = M.world_of(answers)
	world.target = assert(Target.create(world.lease, world.ticket))
	if not detached then world.sink = assert(Target.attach(world.target, world.producer, world.input)) end
	return world
end

return M
