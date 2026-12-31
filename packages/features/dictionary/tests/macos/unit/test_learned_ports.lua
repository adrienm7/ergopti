--- tests/unit/dictionary/test_learned_ports.lua

--- ==============================================================================
--- MODULE: Learned Words, Ports (macOS)
--- DESCRIPTION:
--- The words the user types often on this Mac's disk: sealed, read again by the
--- next start with the key of the Keychain, and left alone when the Keychain
--- refuses or no longer has the key. The disk and the cipher are the real ones;
--- the Keychain is answered by the test.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Words = require("tests.lua.dictionary.packed_words")
local File = require("dictionary.engine.learned_file")

local PORTS = "dictionary.engine.learned_ports"
local KEYCHAIN = "ai.engine.api.token_crypto"
local PATHS = "settings.engine.paths"
local CRYPTO = "core.crypto.crypto"
local NAMES = { file = "learned.txt", key_entry = "learned_words" }
local TEXT = "2\t1\tzorblax\n"
local SUPPORT = require("core.fs._generated.app_dirs").macos.support_relative

require(PORTS)

--- The digest hs.hash gives, which the suite has no native library for.
local DIGEST = { sha256 = function(bytes)
	return (require("core.crypto.engine.sha256").digest(bytes):gsub(".", function(sign)
		return string.format("%02x", sign:byte())
	end))
end }

--- A Keychain in memory.
local function keychain_double()
	local keychain = { kept = {} }
	keychain.decrypt_async = function(reference, callback)
		if keychain.refusal then return callback(false, nil, keychain.refusal) end
		local key = keychain.kept[reference]
		callback(key ~= nil, key, key == nil and "absent" or nil)
	end
	keychain.encrypt_async = function(entry, key, callback)
		if keychain.full then return callback(false, nil, "user refused") end
		keychain.kept["keychain:" .. entry] = key
		callback(true, "keychain:" .. entry)
	end
	return keychain
end

--- Runs body(world) over an empty home; world.open() is a start of the driver.
local function on_disk(body)
	Words.with_folder(function(home)
		local world = { keychain = keychain_double(), support = home .. "/" .. SUPPORT }
		world.path = world.support .. "/" .. NAMES.file
		local getenv = os.getenv
		os.getenv = function(name) return name == "HOME" and home or getenv(name) end
		local ok, failure = pcall(Recorder.with_modules, { [PORTS] = false, [KEYCHAIN] = world.keychain, [CRYPTO] = DIGEST,
			[PATHS] = { ensure_dir = function(path)
				return not world.no_folder and os.execute("mkdir -p '" .. path .. "'") == true
			end } }, function()
			world.open = function() return require(PORTS).sealed_file(NAMES) end
			body(world)
		end)
		os.getenv = getenv
		if not ok then error(failure, 0) end
	end)
end

--- What a call that answers through a callback answered.
local function answered(call)
	local answer
	call(function(...) answer = { ... } end)
	return answer
end

local function loaded(file) return answered(function(done) file:load(done) end) end
local function saved(file, text) return answered(function(done) file:save(text, done) end) end

helpers.describe("learned words on the disk (macOS)", function()
	helpers.it("seals the words, and the next start reads them", function()
		on_disk(function(world)
			helpers.assert_eq(loaded(world.open()), { File.ABSENT }, "their folder does not exist yet")
			helpers.assert_eq(saved(world.open(), TEXT), { true })
			local sealed = Words.read(world.path)
			helpers.assert_true(#sealed > #TEXT and not sealed:find("zorblax", 1, true), "the disk never shows a word")
			helpers.assert_true(not sealed:find(world.keychain.kept["keychain:learned_words"], 1, true), "nor the key")
			helpers.assert_eq(loaded(world.open()), { File.READ, TEXT })
		end)
	end)

	helpers.it("deletes them, and is done when there is nothing to delete", function()
		on_disk(function(world)
			saved(world.open(), TEXT)
			helpers.assert_eq(world.open():remove(), true)
			helpers.assert_eq(loaded(world.open()), { File.ABSENT })
			helpers.assert_eq(world.open():remove(), true)
		end)
	end)

	helpers.it("leaves the words sealed when the Keychain refuses or lost the key", function()
		on_disk(function(world)
			saved(world.open(), TEXT)
			world.keychain.refusal = "user refused"
			helpers.assert_eq(loaded(world.open()), { File.UNREADABLE, "the key store of the system answered: user refused" })
			helpers.assert_eq(saved(world.open(), "other"), { false, "the key store of the system answered: user refused" })
			world.keychain.refusal = nil
			helpers.assert_eq(loaded(world.open()), { File.READ, TEXT })
			world.keychain.kept = {}
			helpers.assert_eq(loaded(world.open()), { File.UNREADABLE, "its key is gone" })
		end)
	end)

	helpers.it("writes nothing without a key or a folder", function()
		on_disk(function(world)
			world.keychain.full = true
			helpers.assert_eq(saved(world.open(), TEXT), { false, "user refused" })
			world.keychain.full, world.no_folder = false, true
			helpers.assert_eq(saved(world.open(), TEXT), { false, "not written" })
			helpers.assert_nil(Words.read(world.path))
		end)
	end)

	helpers.it("takes a file it cannot read for one that exists", function()
		on_disk(function(world)
			os.execute("mkdir -p '" .. world.path .. "'")
			helpers.assert_eq(loaded(world.open())[1], File.UNREADABLE)
			helpers.assert_eq(saved(world.open(), TEXT), { false, "not written" })
		end)
	end)
end)
