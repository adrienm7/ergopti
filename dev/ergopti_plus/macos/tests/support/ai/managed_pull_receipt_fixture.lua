--- tests/support/ai/managed_pull_receipt_fixture.lua

--- ==============================================================================
--- MODULE: Managed Pull Receipt Fixture
--- DESCRIPTION:
--- Runs the pull adapter over a modelled receipt file and names the handle,
--- task and receipt values its preparation and retirement cases share.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

local PYTHON = "/native/python3"
local RETRY = "CURL_CONNECT_TIMEOUT_SEC=30\nCURL_STALL_SEC=60\nCURL_MAX_TIME_SEC=600\n"
M.PYTHON, M.RETRY = PYTHON, RETRY

local SCOPE = { "ai.adapters.managed_ollama_pull", "core.fs.adapters.file_system", "core.logger.engine.logger" }

--- The scripted native answers and the logger that counts its errors.
local function new_world()
	local world = { files = {}, temps = 0, nonces = 0, exists = {}, errors = 0, removals = {},
		policy = '{"max_proxy_bytes":4096}', retry = RETRY }
	local logger = helpers.make_logger_stub()
	logger.error = function() world.errors = world.errors + 1 end
	package.loaded["core.logger.engine.logger"] = logger
	return world
end

--- Installs the private file system port.
local function install_files(world)
	package.loaded["core.fs.adapters.file_system"] = {
		exists = function(path) world.exists[#world.exists + 1] = path; return world.missing ~= path:match("[^/]+$") end,
		read_with_status = function(path, failure)
			world.failure = failure
			local name = path:match("[^/]+$")
			if world.read_raise == name then error("refused") end
			if name == "proxy_policy.json" then world.policy_path = path; return world.policy, world.policy_status or "ok" end
			if name == "network-retry.sh" then return world.retry, world.retry_status or "ok" end
			if world.on_read then world.on_read(path) end
			local file = world.files[path]
			if not file then return nil, "absent" end
			return file.bytes, world.receipt_status or "ok"
		end,
		create_secure_temp_file = function()
			if world.temp_raise then error("refused") end
			if world.temp_value then return world.temp_value end
			world.temps = world.temps + 1
			local path = "/private/r" .. world.temps
			world.files[path] = { bytes = "", ino = 100 + world.temps, dev = 1, mode = "file" }
			if world.on_temp then world.on_temp(world.files[path]) end
			return path
		end,
		classify_no_follow = function(path)
			if world.classify_raise then error("refused") end
			if world.answer then return world.answer[1], world.answer[2] end
			local file = world.files[path]
			if not file then return nil, "absent" end
			return { mode = file.mode, dev = file.dev, ino = file.ino, size = file.size or #file.bytes },
				world.classification or "ok"
		end,
		remove_if_unchanged = function(path, expected, failure, fence)
			world.removals[#world.removals + 1] = { path = path, expected = expected, fence = fence() }
			if world.remove then return world.remove(path) end
			world.files[path] = nil
			return true
		end,
	}
end

--- Loads the adapter over the installed ports and the scripted host.
local function load_adapter(world)
	package.loaded["ai.adapters.managed_ollama_pull"] = nil
	local adapter = helpers.load_with_stubs("ai.adapters.managed_ollama_pull", { host = { uuid = function()
		if world.uuid_raise then error("refused") end
		if world.uuid_value then return world.uuid_value end
		world.nonces = world.nonces + 1
		return string.format("%08d-abcd-4321-abcd-123456789abc", world.nonces)
	end } })
	return adapter
end

--- Runs body over an in-memory file system; `world` scripts native answers.
function M.with_pull(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = new_world()
		install_files(world)
		body(load_adapter(world), world)
	end)
end

function M.prepare(adapter, model, port, python)
	return adapter.prepare(model or "owned/model:tiny", port or 11434, python or PYTHON)
end

function M.proof(nonce, changes)
	local value = { version = 1, nonce = nonce, state = "retired", worker_status = 0, source_admitted = true,
		listener_bound = true, request_reaped = true, daemon_operation_retired = true,
		operation = string.rep("a", 32), source_commit = string.rep("b", 40),
		binary_sha256 = string.rep("c", 64), asset_sha256 = string.rep("d", 64) }
	for key, change in pairs(changes or {}) do value[key] = change end
	return Json.encode(value)
end

function M.task(accept)
	local value = {}
	function value:setInput(input)
		self.input = input
		if accept == "raise" then error("refused") end
		if accept == false then return false end
		return self
	end
	return value
end

function M.nonce_of(handle) return Json.decode(handle.input).nonce end
function M.receipt_path(handle) return Json.decode(handle.input).receipt_path end

return M
