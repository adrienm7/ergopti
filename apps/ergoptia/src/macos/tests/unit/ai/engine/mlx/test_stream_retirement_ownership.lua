--- tests/unit/ai/engine/mlx/test_stream_retirement_ownership.lua

--- ==============================================================================
--- MODULE: MLX Stream Retirement Ownership
--- DESCRIPTION:
--- Drives the retirement owner with scripted ShellRunner handles. The stream may
--- drop a curl only when the handle proves its exit, one observer is registered
--- for each handle, and a replacement stream is never released by the old one.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Builds one handle. The script fields override each native answer.
--- @param script table|nil { settled, on_settled, terminate }.
--- @return table task
local function handle(script)
	script = script or {}
	local task = { observers = {}, signals = 0, settled = script.settled }
	function task.isSettled() return task.settled end
	function task.onSettled(observer)
		task.observers[#task.observers + 1] = observer
		if script.on_settled then return script.on_settled() end
		return true
	end
	function task.terminate()
		task.signals = task.signals + 1
		if script.terminate then return script.terminate(task) end
		return true
	end
	return task
end

--- Runs a scenario against a fresh owner.
local function with_owner(callback)
	helpers.with_fresh_modules({ "ai.engine.local_servers.mlx_stream_retirement" }, function()
		local owner = require("ai.engine.local_servers.mlx_stream_retirement")
		callback(function(stream, task) return table.pack(owner.cancel(stream, task)) end)
	end)
end

local SETTLED, PENDING, REFUSED = { n = 2, true, "settled" }, { n = 2, false, "pending" }, { n = 2, false, "refused" }

helpers.describe("MLX stream retirement ownership", function()
	helpers.it("releases a stream whose curl already exited without signalling it", function()
		with_owner(function(cancel)
			local task = handle({ settled = true })
			local stream = { task = task, has_chunks = true }
			helpers.assert_eq(cancel(stream, task), SETTLED)
			helpers.assert_eq(stream, { has_chunks = false })
			helpers.assert_eq(task.signals, 0)
			helpers.assert_eq(#task.observers, 0)
		end)
	end)

	helpers.it("keeps a signalled curl until its exit is observed", function()
		with_owner(function(cancel)
			local task = handle()
			local stream = { task = task, has_chunks = true }
			helpers.assert_eq(cancel(stream, task), PENDING)
			helpers.assert_eq(task.signals, 1)
			helpers.assert_eq(stream.task, task)
			helpers.assert_eq(stream.has_chunks, true)
			task.observers[1]()
			helpers.assert_eq(stream, { has_chunks = false })
		end)
	end)

	helpers.it("signals again on a retry but registers one observer", function()
		with_owner(function(cancel)
			local task = handle()
			local stream = { task = task }
			cancel(stream, task)
			helpers.assert_eq(cancel(stream, task), PENDING)
			helpers.assert_eq(task.signals, 2)
			helpers.assert_eq(#task.observers, 1)
		end)
	end)

	helpers.it("releases at once when the signal itself ends the curl", function()
		with_owner(function(cancel)
			local task = handle({ terminate = function(self) self.settled = true; return true end })
			local stream = { task = task, has_chunks = true }
			helpers.assert_eq(cancel(stream, task), SETTLED)
			helpers.assert_eq(stream, { has_chunks = false })
		end)
	end)
end)

helpers.describe("MLX stream retirement refusals", function()
	helpers.it("reports a refused signal and keeps the curl", function()
		for label, terminate in pairs({
			["false"] = function() return false end,
			["truthy"] = function() return 1 end,
			["throw"] = function() error("gone") end,
			["thrown true"] = function() error(true, 0) end,
		}) do
			with_owner(function(cancel)
				local task = handle({ terminate = terminate })
				local stream = { task = task }
				helpers.assert_eq(cancel(stream, task), REFUSED, label)
				helpers.assert_eq(stream.task, task, label)
			end)
		end
	end)

	helpers.it("never signals a curl whose exit it could not observe, and registers again later", function()
		for label, answer in pairs({
			["false"] = function() return false end,
			["truthy"] = function() return 1 end,
			["throw"] = function() error("no observer") end,
			["thrown true"] = function() error(true, 0) end,
		}) do
			with_owner(function(cancel)
				local script = { on_settled = answer }
				local task = handle(script)
				local stream = { task = task }
				helpers.assert_eq(cancel(stream, task), REFUSED, label)
				helpers.assert_eq(task.signals, 0, label)
				helpers.assert_eq(stream.task, task, label)
				script.on_settled = nil
				helpers.assert_eq(cancel(stream, task), PENDING, label)
				helpers.assert_eq(#task.observers, 2, label)
			end)
		end
	end)

	helpers.it("refuses a handle that cannot prove its exit", function()
		with_owner(function(cancel)
			local task = handle()
			task.onSettled = nil
			helpers.assert_eq(cancel({ task = task }, task), REFUSED)
			helpers.assert_eq(task.signals, 0)
			local blind = handle()
			blind.isSettled = nil
			local stream = { task = blind }
			helpers.assert_eq(cancel(stream, blind), PENDING, "without a proof the curl counts as alive")
			helpers.assert_eq(stream.task, blind)
		end)
	end)

	helpers.it("reads only the literal true as an exit", function()
		for label, answer in pairs({
			["truthy"] = function() return 1 end,
			["thrown true"] = function() error(true, 0) end,
		}) do
			with_owner(function(cancel)
				local task = handle()
				task.isSettled = answer
				helpers.assert_eq(cancel({ task = task }, task), PENDING, label)
			end)
		end
	end)
end)

helpers.describe("MLX stream retirement and other handles", function()
	helpers.it("leaves a replacement stream alone when the old curl exits", function()
		with_owner(function(cancel)
			local old, successor = handle(), handle()
			local stream = { task = old }
			cancel(stream, old)
			stream.task, stream.has_chunks = successor, true
			old.observers[1]()
			helpers.assert_eq(stream.task, successor)
			helpers.assert_eq(stream.has_chunks, true)
		end)
	end)

	helpers.it("does not keep a dropped curl handle in memory", function()
		with_owner(function(cancel)
			local dropped = setmetatable({}, { __mode = "v" })
			do
				local task = handle()
				dropped[1] = task
				cancel({ task = task }, task)
			end
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(dropped[1])
		end)
	end)
end)
