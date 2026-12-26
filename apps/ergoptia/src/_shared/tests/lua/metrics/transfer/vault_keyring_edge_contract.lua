--- _shared/tests/lua/metrics/transfer/vault_keyring_edge_contract.lua

--- ==============================================================================
--- MODULE: Vault Keyring Edge Contract
--- DESCRIPTION:
--- Every refusal of a creation, an opening with the code and a code renewal is
--- told and publishes nothing; what a sync lost is put back and said; a former
--- vault is carried over or, when it cannot be, kept in the device's copy.
--- ==============================================================================

local M = {}

local Keyring = require("metrics.engine.privacy.vault_keyring")
local Codec = require("metrics.engine.privacy.vault_codec")
local File = require("metrics.engine.privacy.vault_file")
local Wrap = require("metrics.engine.privacy.vault_wrap")

--- A device over its own store and a synced file, with every port replaceable.
--- `shared` is the synced folder; devices given the same one share the vault.
local function device(shared, seed)
	local digest = require("core.crypto.engine.sha256").digest
	local d = { shared = shared or {}, store = {}, warnings = {}, writes = 0, override = {} }
	local counter = 0
	local ports = {
		digest = digest,
		random = function(count)
			counter = counter + 1
			local out = ""
			while #out < count do out = out .. digest((seed or "a") .. ":" .. counter .. ":" .. #out) end
			return out:sub(1, count)
		end,
		aes_encrypt = function(key_hex, _, text) return "A" .. key_hex:sub(1, 8) .. Codec.to_hex(text) end,
		aes_decrypt = function(_, _, payload) return Codec.from_hex(payload:sub(10)) end,
		store_get = function(name) return d.store[name] end,
		store_put = function(name, raw) d.store[name] = raw return true end,
		read_file = function() return d.shared.text end,
		write_file = function(text) d.writes = d.writes + 1 d.shared.text = text return true end,
		read_copy = function() return d.copy end,
		write_copy = function(text) d.copy = text return true end,
		warn = function(message) d.warnings[#d.warnings + 1] = message end,
	}
	d.ports = {}
	for name, port in pairs(ports) do
		d.ports[name] = function(...)
			local override = d.override[name]
			if override then return override(...) end
			return port(...)
		end
	end
	d.ring = Keyring.new(d.ports)
	--- The same device after a restart.
	function d.restart() d.ring = Keyring.new(d.ports) return d.ring.load() end
	return d
end

local function created(seed, shared)
	local d = device(shared, seed)
	d.code = assert(d.ring.create())
	d.id = select(2, d.ring.active())
	return d
end

local function fails(reason) return function() return nil, reason end end
local function unreadable(reason) return function() return false, reason end end

--- Each way a command can be refused, and that nothing was published.
local function refusals(helpers, make, command, cases)
	for index, case in ipairs(cases) do
		local d = make()
		case[1](d)
		local published = d.shared.text
		local result, reason = command(d)
		helpers.assert_nil(result, index)
		helpers.assert_eq(reason, case[2], index)
		helpers.assert_eq(d.shared.text, published, index)
	end
end

local function override(name, port) return function(d) d.override[name] = port end end

--- Commands and their refusals.
local function command_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_keyring: refused commands", function()
		helpers.it("needs every port", function()
			local ok, failure = pcall(Keyring.new, "ports")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "a vault keyring needs its ports")
			for name in pairs(device().ports) do
				local ports = device().ports
				ports[name] = nil
				ok, failure = pcall(Keyring.new, ports)
				helpers.assert_eq(ok, false, name)
				helpers.assert_contains(tostring(failure), "a vault keyring needs the port " .. name)
			end
		end)

		helpers.it("serves no command of an open vault while it is not open", function()
			local d = device()
			for _, name in ipairs({ "renew_recovery", "transfer_vault", "seal_text" }) do
				helpers.assert_eq({ d.ring[name]("text") }, { nil, "locked" }, name)
			end
		end)

		helpers.it("says why no vault is created, and writes none", function()
			refusals(helpers, device, function(d) return d.ring.create() end, {
				{ override("read_file", unreadable("locked file")), "locked file" },
				{ override("read_file", unreadable(nil)), "unreadable" },
				{ function(d) d.shared.text = "anything" end, "exists" },
				{ override("read_copy", unreadable("locked copy")), "locked copy" },
				{ function(d) d.copy = "junk\n" end, "unknown-format" },
				{ override("random", function() return nil end), "random-failed" },
				{ function(d)
					local calls = 0
					d.override.random = function(count)
						calls = calls + 1
						return calls == 1 and string.rep("k", count) or nil
					end
				end, "random-failed" },
				{ override("store_put", fails("store refused")), "store refused" },
				{ override("write_file", fails("disk full")), "disk full" },
			})
		end)
	end)
end

local function command_more_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_keyring: refused commands", function()
		helpers.it("says why the code opens nothing here, and writes nothing", function()
			local shared, code = {}, nil
			local function second()
				shared = {}
				code = created("a", shared).code
				return device(shared, "b")
			end
			refusals(helpers, second, function(d) return d.ring.unlock_with_recovery(code) end, {
				{ function(d) d.override.read_file = unreadable("locked file") end, "locked file" },
				{ override("store_get", fails("store locked")), "store locked" },
				{ override("read_copy", unreadable("locked copy")), "locked copy" },
				{ override("store_put", fails("store refused")), "store refused" },
				{ override("write_file", fails("disk full")), "disk full" },
			})
			local d = second()
			helpers.assert_eq({ d.ring.unlock_with_recovery("junk") }, { nil, "malformed" })
		end)

		helpers.it("says why the code is not renewed, and keeps the file", function()
			refusals(helpers, function() return created("a") end, function(d) return d.ring.renew_recovery() end, {
				{ override("read_file", unreadable("locked file")), "locked file" },
				{ override("random", function() return nil end), "random-failed" },
				{ override("write_file", fails("disk full")), "disk full" },
			})
		end)

		helpers.it("opens with the code over a damaged copy of its own", function()
			local shared = {}
			local first = created("a", shared)
			local d = device(shared, "b")
			d.copy = "ergopti-vault 9\njunk\n"
			helpers.assert_eq(d.ring.unlock_with_recovery(first.code), nil, "a copy of a later format is kept")
			d.copy = ""
			helpers.assert_eq(d.ring.unlock_with_recovery(first.code), true)
		end)

		helpers.it("carries no vault it holds no key of any more", function()
			local old = created("old")
			local shared = {}
			local first = created("a", shared)
			local d = device(shared, "b")
			d.copy = old.copy
			helpers.assert_eq(d.ring.unlock_with_recovery(first.code), true)
			helpers.assert_eq(d.ring.known_ids(), first.id)
		end)
	end)
end

--- A port that fails its first call only, then behaves.
local function once(d, name, ...)
	local answer = { ... }
	d.override[name] = function(...)
		d.override[name] = nil
		if #answer == 0 then return nil end
		return answer[1], answer[2]
	end
end

--- A step that fails once stops its command, even where a later one would pass.
local function passing_failure_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_keyring: one failed step", function()
		helpers.it("stops a creation at each draw that fails", function()
			for failing = 1, 3 do
				local d = device()
				local counted = 0
				d.override.random = function(count)
					counted = counted + 1
					if counted == failing then return nil end
					return string.rep(string.char(96 + counted), count)
				end
				helpers.assert_eq({ d.ring.create() }, { nil, "random-failed" }, failing)
				helpers.assert_nil(d.shared.text, failing)
			end
		end)

		helpers.it("stops an opening with the code when the store or the cipher failed", function()
			local function second()
				local shared = {}
				local first = created("a", shared)
				return device(shared, "b"), first.code, shared.text
			end
			local d, code, published = second()
			once(d, "store_get", nil, "store locked")
			helpers.assert_eq({ d.ring.unlock_with_recovery(code) }, { nil, "store locked" })
			helpers.assert_eq(d.shared.text, published)

			d, code, published = second()
			once(d, "aes_encrypt")
			helpers.assert_eq({ d.ring.unlock_with_recovery(code) }, { nil, "encrypt-failed" })
			helpers.assert_eq(d.shared.text, published, "no file without this device's line")

			d, code, published = second()
			d.copy = created("old").copy
			d.store = created("old").store
			once(d, "aes_encrypt")
			helpers.assert_eq({ d.ring.unlock_with_recovery(code) }, { nil, "encrypt-failed" })
			helpers.assert_eq(d.shared.text, published, "the former key is not dropped")
		end)

		helpers.it("lists every folder key it opened, and no old reason once open", function()
			local shared = {}
			local first = created("a", shared)
			local old = created("old")
			local d = device(shared, "b")
			d.copy, d.store = old.copy, old.store
			helpers.assert_eq(d.ring.load(), "locked")
			helpers.assert_eq(d.ring.unlock_with_recovery(first.code), true)
			helpers.assert_eq({ d.ring.state() }, { "unlocked" })
			local ids = { first.id, old.id }
			table.sort(ids)
			helpers.assert_eq(d.ring.known_ids(), ids[1] .. "," .. ids[2])
		end)
		helpers.it("stays locked, without an error, when its copy cannot open either", function()
			local shared = {}
			local first = created("a", shared)
			local d = device(shared, "b")
			d.store["ergopti-metrics-vault-device"] = string.rep("q", 32)
			local bare = { d.ring.load() }
			d.copy = first.copy
			helpers.assert_eq({ d.ring.load() }, bare, "the copy holds no line for this key")
			helpers.assert_eq(bare[1], "locked")
			helpers.assert_true(type(bare[2]) == "string")
			local same = created("c")
			same.override.aes_decrypt = function() return nil end
			helpers.assert_eq({ same.ring.load() }, { "locked", "decrypt-failed" }, "the cipher program fails")
		end)
	end)
end

--- Loading: what is healed, carried over and said.
local function load_cases(helpers)
	local restored = "The vault file had lost entries of this device; they were restored from its copy."

	helpers.describe("metrics.engine.privacy.vault_keyring: loading", function()
		helpers.it("starts again from what a restart finds, without a warning", function()
			local d = created("a")
			local writes = d.writes
			helpers.assert_eq(d.restart(), "unlocked")
			helpers.assert_eq({ d.ring.state() }, { "unlocked" })
			helpers.assert_eq({ d.writes, d.warnings, d.ring.known_ids() }, { writes, {}, d.id })
		end)

		helpers.it("creates no key while it only reads", function()
			local shared = {}
			created("a", shared)
			local d = device(shared, "b")
			helpers.assert_eq({ d.ring.load() }, { "locked", Keyring.NEEDS_RECOVERY })
			helpers.assert_eq(d.store, {})
		end)

		helpers.it("forgets every key once the file is gone", function()
			local d = created("a")
			d.shared.text, d.copy = nil, nil
			helpers.assert_eq(d.ring.load(), "absent")
			helpers.assert_eq({ d.ring.known_ids(), d.ring.active() }, { "", nil })
			helpers.assert_nil(d.ring.key_hex_for(d.id))
		end)

		helpers.it("puts back a lost file, and says whether it could", function()
			local d = created("a")
			d.shared.text = nil
			d.restart()
			helpers.assert_eq(d.warnings, { restored })
			helpers.assert_eq(d.shared.text, d.copy)
			d.shared.text = nil
			d.override.write_file = fails("disk full")
			d.warnings = {}
			d.restart()
			helpers.assert_eq(d.warnings, { "The vault file could not be healed (disk full)." })
		end)

		helpers.it("says a copy it cannot use", function()
			local d = created("a")
			d.override.read_copy = unreadable("locked copy")
			d.restart()
			helpers.assert_eq(d.warnings[1], "This device's copy of the vault file is unusable (locked copy).")
		end)
	end)
end

local function load_more_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_keyring: loading", function()
		helpers.it("names a former key it cannot open, and opens without it", function()
			local d = created("a")
			local file = File.parse(d.shared.text)
			local former = string.rep("0d", 8)
			File.add_former(file, former, Wrap.seal_key(d.ports, string.rep("z", 32), string.rep("y", 32)))
			d.shared.text, d.copy = File.serialize(file), File.serialize(file)
			helpers.assert_eq(d.restart(), "unlocked")
			helpers.assert_eq(d.warnings,
				{ "The former folder key " .. former .. " could not be opened (unknown-key)." })
			helpers.assert_eq(d.ring.known_ids(), d.id)
		end)

		helpers.it("keeps its copy of a vault whose keys it cannot carry over", function()
			local shared = {}
			local d = created("a", shared)
			local own = d.copy
			local other = created("other")
			local file = File.parse(other.shared.text)
			-- The other vault took the folder, with a line for this device
			local wrapping = d.store["ergopti-metrics-vault-device"]
			local other_key = assert(require("metrics.engine.privacy.vault_custody").open_line(other.ports,
				file, other.store["ergopti-metrics-vault-device"]))
			File.set_device(file, Codec.key_id(wrapping, d.ports.digest), Wrap.seal_key(d.ports, wrapping, other_key))
			shared.text = File.serialize(file)
			d.override.aes_encrypt = function() return nil end
			helpers.assert_eq(d.restart(), "unlocked")
			helpers.assert_eq(d.warnings,
				{ "The former vault of this device could not be carried over (encrypt-failed)." })
			helpers.assert_eq(d.copy, own, "the last trace of that key")
			d.override.aes_encrypt = nil
			d.restart()
			helpers.assert_true(d.copy ~= own)
		end)

		helpers.it("refreshes its copy when another device changed the file", function()
			local shared = {}
			local d = created("a", shared)
			local second = device(shared, "b")
			assert(second.ring.unlock_with_recovery(d.code))
			helpers.assert_true(d.copy ~= shared.text)
			d.restart()
			helpers.assert_eq(d.copy, shared.text)
			helpers.assert_eq(d.warnings, {})
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	command_cases(helpers)
	command_more_cases(helpers)
	passing_failure_cases(helpers)
	load_cases(helpers)
	load_more_cases(helpers)
end

return M
