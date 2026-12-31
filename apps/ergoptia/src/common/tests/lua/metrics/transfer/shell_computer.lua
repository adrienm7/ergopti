--- common/tests/lua/metrics/transfer/shell_computer.lua

--- ==============================================================================
--- MODULE: Shell Computer
--- DESCRIPTION:
--- A computer over a folder of its own, for the contracts that run the statistics
--- transfer or the backup file through the real shell, tar, gzip and openssl: its
--- vault, its ledgers and the ports the jobs share.
--- ==============================================================================

local M = {}

function M.quote(text) return "'" .. tostring(text):gsub("'", "'\\''") .. "'" end

function M.read(path, count)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read(count or "*a") or ""
	handle:close()
	return text
end

function M.write(path, text)
	local handle = io.open(path, "wb")
	if not handle then return false end
	handle:write(text)
	handle:close()
	return true
end

--- Runs a command; its output and whether it exited with 0, on both interpreters.
function M.capture(command)
	local pipe = assert(io.popen(command .. "; echo \"#$?\"", "r"))
	local output = pipe:read("*a")
	pipe:close()
	local body, code = output:match("^(.*)#(%d+)\n$")
	return code == "0", body
end

local quote, read, write, capture = M.quote, M.read, M.write, M.capture

--- One computer over its own folder.
--- @param env table { aes, json, random } of the driver.
--- @param root string
--- @return table machine { root, store, log, commands, keyring, cipher, ports, add(id, ledger, host) }
function M.new(env, root)
	local Keyring = require("metrics.engine.privacy.vault_keyring")
	local digest = require("core.crypto.engine.sha256").digest
	assert(capture("mkdir -p " .. quote(root .. "/metrics/by_device") .. " " .. quote(root .. "/work")))
	local machine = { root = root, store = {}, log = {}, commands = {} }
	local function slot(name)
		return function() return machine.store[name] end, function(text) machine.store[name] = text return true end
	end
	local read_file, write_file = slot("file")
	local read_copy, write_copy = slot("copy")
	machine.cipher = { digest = digest, random = env.random, aes_encrypt = env.aes.encrypt, aes_decrypt = env.aes.decrypt }
	local vault_ports = {
		store_get = function() return machine.store.key end,
		store_put = function(_, raw) machine.store.key = raw return true end,
		read_file = read_file, write_file = write_file, read_copy = read_copy, write_copy = write_copy, warn = error,
	}
	for name, port in pairs(machine.cipher) do vault_ports[name] = port end
	machine.keyring = Keyring.new(vault_ports)
	machine.keyring.load()
	function machine.add(id, ledger, host)
		local folder = root .. "/metrics/by_device/" .. id
		assert(capture("mkdir -p " .. quote(folder)))
		write(folder .. "/data.sql", ledger)
		write(folder .. "/device.json", env.json.encode({ device_id = id, name = "Vieil ordinateur", host_signature = host }))
		write(folder .. "/today.log", "never transferred")
	end
	machine.ports = {
		keyring = function() return machine.keyring end,
		tool = function(name)
			local ok, path = capture("command -v " .. name)
			assert(ok, name)
			return quote((path:gsub("\n", "")))
		end,
		run = function(script, args, on_done)
			local command = "/bin/sh -c " .. quote(script) .. " sh"
			for _, value in ipairs(args) do command = command .. " " .. quote(value) end
			machine.commands[#machine.commands + 1] = command
			on_done(capture(command .. " 2>/dev/null"))
		end,
		work_folder = function()
			local path = root .. "/work/job"
			return capture("mkdir -m 700 " .. quote(path)) and path or nil
		end,
		remove_work = function(path) capture("rm -rf " .. quote(path)) end,
		write = write,
		read = read,
		random = env.random,
		metrics_dir = function() return root .. "/metrics" end,
		devices = function()
			local devices = {}
			local _, names = capture("ls " .. quote(root .. "/metrics/by_device"))
			for id in names:gmatch("[^\n]+") do
				local folder = root .. "/metrics/by_device/" .. id
				devices[#devices + 1] = { id = id, folder = folder, bytes = #assert(read(folder .. "/data.sql")) }
			end
			return devices
		end,
		json = env.json,
		log = function(message) machine.log[#machine.log + 1] = message end,
	}
	return machine
end

return M
