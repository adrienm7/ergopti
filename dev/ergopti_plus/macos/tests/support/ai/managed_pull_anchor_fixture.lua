--- tests/support/ai/managed_pull_anchor_fixture.lua

--- ==============================================================================
--- MODULE: Anchored Managed Pull Fixture
--- DESCRIPTION:
--- Runs the version two pull adapter over an in-memory private file system and
--- builds the anchored operation a settlement or a cleanup worker reads.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

local PYTHON = "/native/python3"
local UID = 501
local OPERATION = string.rep("a", 32)
M.PYTHON, M.UID, M.OPERATION = PYTHON, UID, OPERATION

local SCOPE = { "ai.adapters.managed_ollama_pull", "core.fs.adapters.file_system", "core.fs.engine.dir",
	"core.crypto.crypto", "core.logger.engine.logger" }

local function digest(bytes)
	local sum = #bytes
	for index = 1, #bytes do sum = (sum * 31 + bytes:byte(index)) % 2147483647 end
	return string.format("%064x", sum)
end
M.digest = digest

--- The in-memory private directory every native port reads.
local function new_world()
	local world = { files = {}, temps = 0, nonces = 0, inode = 100, removals = {}, rmdirs = {}, device = 1,
		read_status = {}, remove_calls = 0 }
	function world.put(path, bytes, changes)
		world.inode = world.inode + 1
		local file = { bytes = bytes, ino = world.inode, dev = world.device, mode = "file", uid = UID, nlink = 1,
			permissions = "rw-------" }
		for key, value in pairs(changes or {}) do file[key] = value end
		world.files[path] = file
		return file
	end
	return world
end

--- Installs the logger, digest and directory census ports.
local function install_census(world)
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["core.crypto.crypto"] = { sha256_bytes = function(bytes)
		if world.digest then return world.digest(bytes) end
		return digest(bytes)
	end }
	package.loaded["core.fs.engine.dir"] = { collect_private = function(path, maximum)
		if world.listing then return world.listing(path, maximum) end
		local names = {}
		for name in pairs(world.files) do
			local leaf = name:sub(1, #path + 1) == path .. "/" and name:sub(#path + 2)
			if leaf and not leaf:find("/", 1, true) then names[#names + 1] = leaf end
		end
		table.sort(names)
		return { names = names, truncated = #names > maximum }
	end }
end

--- Installs the private file system port.
local function install_files(world)
	package.loaded["core.fs.adapters.file_system"] = {
		exists = function(path) return world.missing ~= path:match("[^/]+$") end,
		read_with_status = function(path)
			local name = path:match("[^/]+$")
			if name == "proxy_policy.json" then return '{"max_proxy_bytes":4096}', "ok" end
			if name == "network-retry.sh" then
				return "CURL_CONNECT_TIMEOUT_SEC=30\nCURL_STALL_SEC=60\nCURL_MAX_TIME_SEC=600\n", "ok"
			end
			local file = world.files[path]
			if not file then return nil, "absent" end
			local bytes, status = file.bytes, world.read_status[path] or "ok"
			if world.raw and world.raw[path] then bytes = world.raw[path] end
			if world.on_read then world.on_read(path) end
			return bytes, status
		end,
		create_secure_temp_file = function()
			world.temps = world.temps + 1
			if world.temp_refused == world.temps then error("refused") end
			local path = world.paths and world.paths[world.temps] or "/private/r" .. world.temps
			world.put(path, "", world.temp_shape and world.temp_shape[world.temps])
			return path
		end,
		classify_no_follow = function(path)
			if world.on_classify then world.on_classify(path) end
			if world.classify and world.classify[path] then return table.unpack(world.classify[path], 1, 2) end
			local file = world.files[path]
			if not file then return nil, "absent" end
			return { mode = file.mode, dev = file.dev, ino = file.ino, uid = file.uid, nlink = file.nlink,
				permissions = file.permissions, size = file.size or #(file.bytes or "") }, "ok"
		end,
		remove_if_unchanged = function(path, expected, _, fence)
			world.remove_calls = world.remove_calls + 1
			if world.refuse_removal == path then return false end
			if world.on_remove then world.on_remove(path) end
			if world.remove and world.remove[path] then return world.remove[path]() end
			local file = world.files[path]
			if not file or file.bytes ~= expected.content or not fence() then return false end
			world.removals[#world.removals + 1] = path
			world.files[path] = nil
			return true
		end,
	}
end

--- Loads the adapter over the installed ports and the scripted host.
local function load_adapter(world)
	package.loaded["ai.adapters.managed_ollama_pull"] = nil
	local adapter = helpers.load_with_stubs("ai.adapters.managed_ollama_pull", { host = { uuid = function()
		if world.uuid then return world.uuid() end
		world.nonces = world.nonces + 1
		return string.format("%08d-abcd-4321-abcd-123456789abc", world.nonces)
	end } })
	hs.fs.rmdir = function(path)
		if world.rmdir_refused then return false end
		world.rmdirs[#world.rmdirs + 1] = path
		world.files[path] = nil
		return true
	end
	return adapter
end

--- Runs body over the adapter and its scripted world.
function M.with_pull(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = new_world()
		install_census(world)
		install_files(world)
		body(load_adapter(world), world)
	end)
end

function M.task(accept)
	local value = {}
	function value:setInput(input)
		self.input = input
		if accept == false then return false end
		return self
	end
	return value
end

--- Prepares, binds and dispatches one owned pull.
function M.dispatched(adapter, world)
	local handle = adapter.prepare_owned("owned/model:tiny", 11434, PYTHON)
	local exact = M.task()
	helpers.assert_true(handle.bind_input(exact))
	helpers.assert_true(adapter.mark_start_attempted(exact))
	local input = Json.decode(handle.input)
	local pull = { handle = handle, task = exact, nonce = input.nonce, receipt = input.receipt_path,
		anchor = input.anchor.path, directory = input.anchor.path .. ".operation" }

	--- Writes the original worker receipt into its reserved file.
	function pull.receipt_write(changes)
		local value = { version = 1, nonce = pull.nonce, state = "retired", worker_status = 0, source_admitted = true,
			listener_bound = true, request_reaped = true, daemon_operation_retired = true, operation = OPERATION,
			source_commit = string.rep("b", 40), binary_sha256 = string.rep("c", 64), asset_sha256 = string.rep("d", 64) }
		for key, change in pairs(changes or {}) do value[key] = change end
		world.files[pull.receipt].bytes = Json.encode(value)
	end

	--- Writes the operation directory and seals the anchor over it.
	function pull.seal(changes)
		changes = changes or {}
		world.put(pull.directory, nil, { mode = "directory", permissions = "rwx------" })
		local refs = {}
		for _, name in ipairs({ "authority", "window" }) do
			local path = pull.directory .. "/" .. name .. ".json"
			local file = world.put(path, name .. " content")
			refs[name] = { path = path, device = "1", inode = tostring(file.ino), sha256 = digest(file.bytes) }
		end
		local directory = world.files[pull.directory]
		local value = { version = 1, nonce = pull.nonce, operation = OPERATION,
			directory = { path = pull.directory, device = "1", inode = tostring(directory.ino) },
			authority = refs.authority, window = refs.window }
		if changes.value then changes.value(value) end
		world.files[pull.anchor].bytes = Json.encode(value)
		pull.authority, pull.window = pull.directory .. "/authority.json", pull.directory .. "/window.json"
	end
	return pull
end

function M.refused(adapter, pull, status, expected)
	local settled, reason = adapter.retire(pull.task, status)
	helpers.assert_eq(settled, false, expected)
	helpers.assert_eq(reason, expected)
end

--- Dispatches one owned pull over a sealed directory and an accepted receipt.
function M.sealed(body, arrange)
	M.with_pull(function(adapter, world)
		if arrange then arrange(world) end
		local pull = M.dispatched(adapter, world)
		pull.seal()
		pull.receipt_write()
		body(adapter, world, pull)
	end)
end

--- Expects the retirement of an exit zero to be refused.
function M.unsettled(adapter, pull)
	helpers.assert_eq(adapter.retire(pull.task, 0), false)
end

return M
