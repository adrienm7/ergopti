--- tests/support/metrics/mutation/vault_world.lua

--- ==============================================================================
--- MODULE: Vault Ports World
--- DESCRIPTION:
--- Loads the Linux ports of the metrics vault over a scripted keyring, Secret
--- Service, random source, AES and private files, in a real temporary folder, so
--- a test reads what each port asked for and answered.
--- ==============================================================================

local Isolated = require("tests.support.metrics.mutation.isolated")
local Real = require("tests.support.metrics.engine.storage.real_store")

local M = {}

M.PENDING = "store-pending"
M.MISSING = "secret-tool is missing"
--- The deadlines the scripted registries answer, told apart by their size.
M.SILENT, M.ATTENDED = 11, 99

local function read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

local function store_of(world)
	return {
		probe_lock_async = function(deadline, on_answer)
			world.probes[#world.probes + 1] = deadline
			if world.hold_probe then world.answer_probe = on_answer return end
			on_answer(world.lock, world.detail)
		end,
		store_async = function(entry, token, deadline, on_answer)
			world.stored = { entry = entry, token = token, deadline = deadline }
			if world.store_refusal then return on_answer(nil, world.store_refusal) end
			world.items["ref-1"] = token
			on_answer("ref-1")
		end,
		lookup_many = function(references)
			world.looked_up = references[1]
			local tokens, reasons = {}, {}
			tokens[references[1]] = world.items[references[1]]
			reasons[references[1]] = world.lookup_reason
			return tokens, reasons
		end,
	}
end

local function stubs_of(world)
	return {
		["metrics.engine.privacy.vault_keyring"] = { FILE_NAME = "vault.key", PENDING = M.PENDING,
			new = function(ports)
				world.ports = ports
				return {
					load = function() world.loads = world.loads + 1 return world.state, world.reason end,
				}
			end },
		["core.crypto.engine.random_source"] = { bytes = function(count)
			if not world.no_random then return string.rep("\7", count) end
		end },
		["core.network.engine.openssl_cipher"] = {
			available = not world.no_aes,
			encrypt = function(key, iv, text)
				if world.sealed ~= nil then return world.sealed end
				return "bytes(" .. key .. "," .. iv .. "," .. text .. ")"
			end,
			encode_base64 = function(bytes) return "b64:" .. bytes end,
			decode_base64 = function(payload) return payload:match("^b64:(.*)$") end,
			decrypt = function(key, iv, bytes) return key .. "/" .. iv .. "/" .. bytes end,
		},
		["core.timing.engine.timings"] = { ms = function(section, key)
			assert(section == "keystats" and key == "vault_store_timeout_ms", "an unexpected delay was asked")
			return M.SILENT
		end },
		["core.ui.ui.native_dialog"] = { UNATTENDED_DIALOG_TIMEOUT_MS = M.ATTENDED },
		["core.process.adapters.shell_runner"] = { has_command = function(name, fresh)
			world.asked_command = { name, fresh }
			return world.has_tool
		end },
		["ai.engine.settings.api_token_store"] = setmetatable({ TOOL_MISSING = M.MISSING }, { __index = store_of(world) }),
		["settings.engine.paths"] = { state = function(name) return world.folder .. "/driver/" .. name end },
		["core.fs.engine.private_file"] = { replace = function(path, text)
			if world.refused_writes[path:match("[^/]+$")] then return nil, "no space left" end
			local handle = io.open(path, "wb")
			if not handle then return nil, "no such folder" end
			handle:write(text)
			handle:close()
			return true
		end },
	}
end

--- Loads the vault over a new world.
--- @param options table|nil { no_aes, real_store = use the driver's own key store }
--- @param body function (vault, world, log_lines)
function M.with(options, body)
	options = options or {}
	local folder = Real.temp_dir()
	assert(os.execute("mkdir -p '" .. folder .. "/state' '" .. folder .. "/driver'") )
	local world = { folder = folder, items = {}, probes = {}, loads = 0, state = "absent", lock = "unlocked",
		refused_writes = {}, has_tool = true, no_aes = options.no_aes, attached = nil }
	world.cipher = { attach_vault = function(keyring) world.attached = keyring end }
	world.read = function(name) return read(folder .. "/" .. name) end
	world.write = function(name, text)
		local handle = assert(io.open(folder .. "/" .. name, "wb"))
		handle:write(text)
		handle:close()
	end
	local ok, failure = pcall(Isolated.with, "metrics.engine.privacy.vault", stubs_of(world), function(Vault, lines)
		if not options.real_store then Vault._set_store_for_test(store_of(world), folder .. "/state") end
		body(Vault, world, lines)
	end)
	Real.remove(folder)
	if not ok then error(failure, 0) end
end

--- Opens the vault and records what it settled on.
function M.open(Vault, world, folder)
	world.settled = nil
	Vault.open(folder or world.folder, world.cipher, function(...) world.settled = { ... } end)
end

--- Asks for this device's key and records the answer.
function M.provision(Vault, world, asked)
	world.provisioned = nil
	Vault.provision(function(...) world.provisioned = { ... } end, asked)
end

return M
