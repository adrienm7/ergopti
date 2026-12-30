--- _shared/tests/lua/metrics/transfer/vault_custody_contract.lua

--- ==============================================================================
--- MODULE: Vault Custody Contract
--- DESCRIPTION:
--- What a device holds of the vault and how it fails: a file, a copy or a store
--- that cannot be read is said so and never taken for an absent one, a write
--- counts only once it reads back, and former keys are never dropped.
--- ==============================================================================

local M = {}

local Custody = require("metrics.engine.privacy.vault_custody")
local File = require("metrics.engine.privacy.vault_file")
local Wrap = require("metrics.engine.privacy.vault_wrap")
local Codec = require("metrics.engine.privacy.vault_codec")

--- The store name every released device saved its key under.
local DEVICE_KEY_NAME = "ergopti-metrics-vault-device"

local FOLDER_KEY, OTHER_KEY, OLD_KEY = string.rep("F", 32), string.rep("O", 32), string.rep("p", 32)

local function hex(raw) return Codec.to_hex(raw) end

--- Ports over one in-memory device, with a reversible stand-in for AES.
local function world(over)
	local w = { store = {}, asked = {}, written = 0, warnings = {} }
	local digest = require("core.crypto.engine.sha256").digest
	local ports = {
		digest = digest,
		random = function(count) return string.rep("r", count) end,
		aes_encrypt = function(key_hex, _, text) return "A" .. key_hex:sub(1, 8) .. hex(text) end,
		aes_decrypt = function(_, _, payload) return Codec.from_hex(payload:sub(10)) end,
		store_get = function(name) w.asked[#w.asked + 1] = name return w.store[name] end,
		store_put = function(name, raw) w.store[name] = raw return true end,
		read_file = function() return w.text end,
		write_file = function(text) w.text = text return true end,
		read_copy = function() return w.copy end,
		write_copy = function(text) w.written = w.written + 1 w.copy = text return true end,
		warn = function(message) w.warnings[#w.warnings + 1] = message end,
	}
	for name, port in pairs(over or {}) do ports[name] = port end
	w.ports = ports
	--- A vault of `folder_key` with this device's line.
	function w.vault(folder_key)
		local id = Codec.key_id(folder_key, digest)
		local envelope = assert(Wrap.seal_key(ports, FOLDER_KEY, folder_key))
		local file = File.new(id, { salt = hex(string.rep("s", File.SALT_BYTES)), iterations = 1, envelope = envelope })
		assert(Custody.add_device(ports, file, folder_key))
		return file
	end
	function w.id(key) return Codec.key_id(key, digest) end
	--- Adds `former` to a file, sealed under its folder key.
	function w.former(file, key, former)
		File.add_former(file, w.id(former), assert(Wrap.seal_key(ports, Wrap.former_key(ports, key), former)))
	end
	return w
end

local function failing(reason) return function() return nil, reason end end
local function unreadable(reason) return function() return false, reason end end

--- Reading the file and its copy.
local function file_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_custody: the file and its copy", function()
		helpers.it("says why an unreadable copy or file cannot be used", function()
			for _, case in ipairs({ { "locked", "locked" }, { nil, "unreadable" } }) do
				helpers.assert_eq({ Custody.own_copy(world({ read_copy = unreadable(case[1]) }).ports) }, { nil, case[2] })
				helpers.assert_eq({ Custody.current_file(world({ read_file = unreadable(case[1]) }).ports) },
					{ nil, case[2] })
				helpers.assert_eq({ Custody.current_file(world({ read_copy = unreadable(case[1]) }).ports) },
					{ nil, case[2] })
			end
			helpers.assert_nil(Custody.own_copy(world().ports))
		end)

		helpers.it("tells an absent vault from a damaged one", function()
			helpers.assert_eq({ Custody.current_file(world().ports) }, { nil, "absent" })
			local w = world()
			w.text = "garbage\n"
			local _, reason = Custody.current_file(w.ports)
			helpers.assert_eq(reason, "unknown-format")
			w.text = ""
			helpers.assert_eq({ Custody.current_file(w.ports) }, { nil, "malformed" })
		end)

		helpers.it("heals from the copy, and says the file was lost", function()
			local w = world()
			w.copy = File.serialize(w.vault(OTHER_KEY))
			w.text = nil
			local file, reason, lost = Custody.current_file(w.ports)
			helpers.assert_eq({ file.folder_id, reason, lost }, { w.id(OTHER_KEY), nil, true })
		end)

		helpers.it("gives a file only for the folder key it holds", function()
			local w = world()
			helpers.assert_eq({ Custody.file_of(w.ports, "id") }, { nil, "absent" })
			w.text = File.serialize(w.vault(OTHER_KEY))
			helpers.assert_eq(Custody.file_of(w.ports, w.id(OTHER_KEY)).folder_id, w.id(OTHER_KEY))
			helpers.assert_eq({ Custody.file_of(w.ports, w.id(OLD_KEY)) }, { nil, "key-mismatch" })
		end)

		helpers.it("rewrites its copy only when it differs, and says a refused write", function()
			local w = world()
			Custody.keep_copy(w.ports, "text")
			Custody.keep_copy(w.ports, "text")
			helpers.assert_eq({ w.written, w.warnings }, { 1, {} })
			w = world({ write_copy = failing("disk full") })
			Custody.keep_copy(w.ports, "text")
			helpers.assert_eq(w.warnings, { "This device's copy of the vault file could not be written (disk full)." })
		end)

		helpers.it("publishes only what reads back", function()
			local file = world().vault(OTHER_KEY)
			helpers.assert_eq({ Custody.publish(world({ write_file = failing("read-only") }).ports, file) },
				{ nil, "read-only" })
			helpers.assert_eq({ Custody.publish(world({ write_file = failing(nil) }).ports, file) }, { nil, "write-failed" })
			helpers.assert_eq({ Custody.publish(world({ write_file = function() return true end }).ports, file) },
				{ nil, "write-not-verified" })
			local w = world()
			helpers.assert_eq(Custody.publish(w.ports, file), true)
			helpers.assert_eq(w.copy, w.text)
		end)
	end)
end

--- The device's own key.
local function device_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_custody: the device key", function()
		helpers.it("is kept under the name released devices used, and made only when asked", function()
			local w = world()
			helpers.assert_eq({ Custody.device_key(w.ports, false) }, { nil, "no-device-key" })
			helpers.assert_eq(w.asked, { DEVICE_KEY_NAME })
			helpers.assert_eq(w.store, {})
			local key = Custody.device_key(w.ports, true)
			helpers.assert_eq({ #key, w.store[DEVICE_KEY_NAME] }, { 32, key })
		end)

		helpers.it("says why there is no usable key", function()
			local function why(over) return { Custody.device_key(world(over).ports, true) } end
			helpers.assert_eq(why({ store_get = function() return "short" end }), { nil, "store-corrupt" })
			helpers.assert_eq(why({ store_get = failing("store locked") }), { nil, "store locked" })
			helpers.assert_eq(why({ random = function() return "" end }), { nil, "random-failed" })
			helpers.assert_eq(why({ store_put = failing("denied") }), { nil, "denied" })
			helpers.assert_eq(why({ store_put = failing(nil) }), { nil, "store-failed" })
		end)

		helpers.it("adds no line it could not wrap", function()
			local w = world({ aes_encrypt = function() return "" end })
			local file = File.new("id", {})
			helpers.assert_eq({ Custody.add_device(w.ports, file, FOLDER_KEY) }, { nil, "encrypt-failed" })
			helpers.assert_eq(file.order, {})
		end)
	end)
end

--- Former folder keys.
local function former_cases(helpers)
	local function wrapping(w) return assert(Custody.device_key(w.ports, false)) end

	helpers.describe("metrics.engine.privacy.vault_custody: former keys", function()
		helpers.it("lists a vault's key, then every former one", function()
			local w = world()
			local file = w.vault(OTHER_KEY)
			w.former(file, OTHER_KEY, OLD_KEY)
			helpers.assert_eq(Custody.keys_of(w.ports, file, wrapping(w)),
				{ { w.id(OTHER_KEY), OTHER_KEY }, { w.id(OLD_KEY), OLD_KEY } })
		end)

		helpers.it("lists none when a line cannot be opened", function()
			local w = world()
			local file = w.vault(OTHER_KEY)
			helpers.assert_eq({ Custody.keys_of(w.ports, file, string.rep("z", 32)) }, { nil, "needs-recovery" })
			local key = wrapping(w)
			w.former(file, OLD_KEY, OLD_KEY)
			local keys, reason = Custody.keys_of(w.ports, file, key)
			helpers.assert_eq({ keys, reason }, { nil, "unknown-key" })
		end)

		helpers.it("takes over the former lines of its copy of the same vault as they are", function()
			local w = world()
			local file, copy = w.vault(OTHER_KEY), w.vault(OTHER_KEY)
			helpers.assert_eq(Custody.keep_former(w.ports, file, OTHER_KEY, nil, wrapping(w)), false)
			helpers.assert_eq(Custody.keep_former(w.ports, file, OTHER_KEY, copy, wrapping(w)), false)
			w.former(copy, OTHER_KEY, OLD_KEY)
			File.add_former(copy, w.id(FOLDER_KEY), "kept verbatim")
			helpers.assert_eq(Custody.keep_former(w.ports, file, OTHER_KEY, copy, wrapping(w)), true)
			helpers.assert_eq(file.former, copy.former)
			helpers.assert_eq(Custody.keep_former(w.ports, file, OTHER_KEY, copy, wrapping(w)), false)
		end)

		helpers.it("seals another vault's keys under the current one", function()
			local w = world()
			local file, copy = w.vault(OTHER_KEY), w.vault(OLD_KEY)
			helpers.assert_eq(Custody.keep_former(w.ports, file, OTHER_KEY, copy, wrapping(w)), true)
			helpers.assert_eq(Wrap.open_key(w.ports, Wrap.former_key(w.ports, OTHER_KEY), file.former[w.id(OLD_KEY)],
				w.id(OLD_KEY)), OLD_KEY)
			helpers.assert_eq(Custody.keep_former(w.ports, file, OTHER_KEY, copy, wrapping(w)), false)
		end)

		helpers.it("says why another vault's keys cannot be kept", function()
			local w = world()
			local file, copy, key = w.vault(OTHER_KEY), w.vault(OLD_KEY), nil
			key = wrapping(w)
			helpers.assert_eq({ Custody.keep_former(w.ports, file, OTHER_KEY, copy, string.rep("z", 32)) },
				{ nil, "needs-recovery" })
			w.ports.aes_encrypt = function() return "" end
			helpers.assert_eq({ Custody.keep_former(w.ports, file, OTHER_KEY, copy, key) }, { nil, "encrypt-failed" })
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	file_cases(helpers)
	device_cases(helpers)
	former_cases(helpers)
end

return M
