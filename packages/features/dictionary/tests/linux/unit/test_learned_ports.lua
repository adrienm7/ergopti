--- tests/unit/dictionary/test_learned_ports.lua

--- ==============================================================================
--- MODULE: Learned Words, Ports (Linux)
--- DESCRIPTION:
--- The words the user types often on this computer's disk: sealed, read again by
--- the next start with the key of the Secret Service, and left alone when that
--- service is locked or no longer knows the key. The disk and the cipher are the
--- real ones; the Secret Service is answered by the test.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Words = require("tests.lua.dictionary.packed_words")
local File = require("dictionary.engine.learned_file")

local PORTS = "dictionary.engine.learned_ports"
local STORE = "ai.engine.settings.api_token_store"
local PATHS = "settings.engine.paths"
local NAMES = { file = "learned.txt", key_reference_file = "learned.key", key_entry = "learned_words" }
local TEXT = "2\t1\tzorblax\n"
local TIMEOUT = require("core.timing.engine.timings").ms("keystats", "vault_store_timeout_ms")

require(PORTS)

--- A Secret Service in memory, which names each key it keeps itself.
local function service_double()
	local service = { state = "unlocked", kept = {}, stores = {} }
	service.probe_lock_async = function(timeout, callback)
		service.probed = timeout
		callback(service.state, "detail")
	end
	service.lookup_many = function(references)
		local tokens, reasons = {}, {}
		for _, reference in ipairs(references) do
			tokens[reference] = service.kept[reference]
			if not tokens[reference] then reasons[reference] = service.lost or "absent" end
		end
		return tokens, reasons
	end
	service.store_async = function(entry, token, timeout, callback)
		service.stores[#service.stores + 1] = { entry, timeout }
		if service.full then return callback(nil, "refused by the service") end
		local reference = "secret:" .. #service.stores
		service.kept[reference] = token
		callback(reference)
	end
	return service
end

--- Runs body(world) over an empty state folder; world.open() is a start of the driver.
local function on_disk(body)
	Words.with_folder(function(folder)
		local service = service_double()
		local world = { service = service, folder = folder, path = folder .. "/" .. NAMES.file,
			reference = folder .. "/" .. NAMES.key_reference_file }
		Recorder.with_modules({ [PORTS] = false, [STORE] = service,
			[PATHS] = { state = function(name) return folder .. "/" .. name end } }, function()
			world.open = function() return require(PORTS).sealed_file(NAMES) end
			body(world)
		end)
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

local function kept_cases()
	helpers.it("seals the words, and the next start reads them", function()
		on_disk(function(world)
			helpers.assert_eq(loaded(world.open()), { File.ABSENT })
			helpers.assert_eq(saved(world.open(), TEXT), { true })
			local sealed = Words.read(world.path)
			helpers.assert_true(#sealed > #TEXT and not sealed:find("zorblax", 1, true), "the disk never shows a word")
			helpers.assert_eq(Words.read(world.reference), "secret:1\n", "the key itself is not on the disk")
			helpers.assert_eq(world.service.stores, { { NAMES.key_entry, TIMEOUT } })
			helpers.assert_eq(world.service.probed, TIMEOUT)
			helpers.assert_eq(loaded(world.open()), { File.READ, TEXT })
		end)
	end)

	helpers.it("writes over them with the key this computer has", function()
		on_disk(function(world)
			saved(world.open(), TEXT)
			helpers.assert_eq(saved(world.open(), "3\t2\twibbly\n"), { true })
			helpers.assert_eq(#world.service.stores, 1, "no second key")
			helpers.assert_eq(loaded(world.open()), { File.READ, "3\t2\twibbly\n" })
		end)
	end)

	helpers.it("deletes them, and is done when there is nothing to delete", function()
		on_disk(function(world)
			saved(world.open(), TEXT)
			helpers.assert_eq(world.open():remove(), true)
			helpers.assert_nil(Words.read(world.path))
			helpers.assert_eq(world.open():remove(), true)
		end)
	end)
end

local function refusal_cases()
	helpers.it("asks for no password: a service that is locked or absent leaves the words sealed", function()
		for _, state in ipairs({ "locked", "none" }) do
			on_disk(function(world)
				saved(world.open(), TEXT)
				world.service.state = state
				helpers.assert_eq(loaded(world.open()), { File.UNREADABLE, "the key store of the system answered: " .. state })
				helpers.assert_eq(saved(world.open(), "other"), { false, "the key store of the system answered: " .. state })
				world.service.state = "unlocked"
				helpers.assert_eq(loaded(world.open()), { File.READ, TEXT })
			end)
		end
	end)

	helpers.it("says that the key is gone, refused or no key", function()
		for _, case in ipairs({
			{ function(service) service.kept = {} end, "its key is gone" },
			{ function(service) service.kept, service.lost = {}, "the service timed out" end, "the key store of the system answered: the service timed out" },
			{ function(service) service.kept["secret:1"] = "not hexadecimal" end, "the key store of the system answered: no key" },
		}) do
			on_disk(function(world)
				saved(world.open(), TEXT)
				case[1](world.service)
				helpers.assert_eq(loaded(world.open()), { File.UNREADABLE, case[2] })
			end)
		end
	end)

	helpers.it("writes nothing when the service keeps no key", function()
		on_disk(function(world)
			world.service.full = true
			helpers.assert_eq(saved(world.open(), TEXT), { false, "refused by the service" })
			helpers.assert_eq(Words.names(world.folder), {})
			world.service.full, world.service.state = false, "locked"
			helpers.assert_eq(saved(world.open(), TEXT), { false, "the key store of the system answered: locked" })
			helpers.assert_eq(Words.names(world.folder), {})
		end)
	end)

	helpers.it("takes a file it cannot read for one that exists", function()
		on_disk(function(world)
			os.execute("mkdir '" .. world.path .. "'")
			helpers.assert_eq(loaded(world.open()), { File.UNREADABLE, "read failed" })
		end)
		on_disk(function(world)
			-- A file where the folder should be: the path leads nowhere, which is no missing file.
			os.execute("rm -rf '" .. world.folder .. "' && touch '" .. world.folder .. "'")
			local answer = loaded(world.open())
			helpers.assert_eq(answer[1], File.UNREADABLE)
			helpers.assert_true(answer[2]:find(world.path, 1, true) ~= nil, answer[2])
		end)
	end)
end

helpers.describe("learned words on the disk (Linux)", function()
	kept_cases()
	refusal_cases()
end)
