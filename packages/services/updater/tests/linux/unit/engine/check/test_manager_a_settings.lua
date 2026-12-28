--- tests/unit/updater/engine/check/test_manager_a_settings.lua

--- ==============================================================================
--- MODULE: Updater Settings And Records (Linux)
--- DESCRIPTION:
--- What the updater reads from config.toml and the storage, what it writes back,
--- and what it keeps quiet about when there is nothing to read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.updater.engine.check.manager_a_fixture")
local Transport = require("tests.support.updater.release_transport")
local TomlWriter = require("core.text.engine.toml_codec.writer")

local function with_config(content, body)
	local path = os.tmpname()
	os.remove(path)
	if content then
		local handle = assert(io.open(path, "w"))
		handle:write(content)
		handle:close()
	end
	local passed, err = pcall(body, path)
	os.remove(path)
	assert(passed, err)
end

--- Counts the storage writes of one key from now on.
local function writes_of(storage, key)
	local found = { 0 }
	local set = storage.set
	storage.set = function(name, value)
		if name == key then found[1] = found[1] + 1 end
		return set(name, value)
	end
	return found
end

helpers.describe("updater config.toml", function()
	helpers.it("(a-config-none) reads no file for an empty path and keeps the defaults", function()
		local h = Fixture.load()
		h.manager.init({ config_path = "" })
		for _, path in ipairs(h.reads) do helpers.assert_true(path ~= "" and path ~= "mutated", path) end
		helpers.assert_eq(h.manager.get_check_interval(), h.manager.DEFAULT_INTERVAL_SEC)
	end)

	helpers.it("(a-config-absent) says nothing about an absent file or absent keys", function()
		for _, content in ipairs({ false, "[updater]\n" }) do
			with_config(content, function(path)
				local h = Fixture.load()
				h.manager.init({ config_path = path })
				helpers.assert_eq(h.manager.get_check_interval(), h.manager.DEFAULT_INTERVAL_SEC)
				helpers.assert_eq({ h.count("warn"), h.count("error") }, { 0, 0 })
			end)
		end
	end)

	helpers.it("(a-config-mark) blames the caller of a bad mark_config_reads call", function()
		local m = Fixture.load().manager
		local line = debug.getinfo(1, "l").currentline + 2
		local function caller()
			m.mark_config_reads(nil, print)
		end
		local ok, err = pcall(function()
			caller()
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "test_manager_a_settings.lua:" .. line .. ": updater.mark_config_reads needs")
	end)

	helpers.it("(a-config-kept) does not rewrite the channel the file already names", function()
		with_config('[updater]\nchannel = "dev"\n', function(path)
			local h = Fixture.load()
			h.manager.init({ config_path = path })
			local written = 0
			Fixture.with(TomlWriter, "batch_write", function() written = written + 1; return true end, function()
				helpers.assert_eq(h.manager.set_channel("dev"), true)
			end)
			helpers.assert_eq(written, 0)
		end)
	end)

	helpers.it("(a-config-unset) refuses to save a channel without a config path", function()
		local h = Fixture.load()
		h.manager.init({ config_path = "" })
		local other = h.manager.get_channel() == "dev" and "main" or "dev"
		helpers.assert_eq(h.manager.set_channel(other), false)
		helpers.assert_true(h.said("error", "Update channel '" .. other
			.. "' cannot be saved: the updater has no config path (init not run)."))
	end)

	helpers.it("(a-config-write) names why the channel could not be written", function()
		with_config(false, function(path)
			local h = Fixture.load()
			h.manager.init({ config_path = path })
			local other = h.manager.get_channel() == "dev" and "main" or "dev"
			local prefix = "Update channel '" .. other .. "' could not be written to config.toml: "
			Fixture.with(TomlWriter, "batch_write", function() return false, "disk full" end, function()
				helpers.assert_eq(h.manager.set_channel(other), false)
			end)
			helpers.assert_true(h.said("error", prefix .. "disk full."))
			Fixture.with(TomlWriter, "batch_write", function() error("writer broke", 0) end, function()
				helpers.assert_eq(h.manager.set_channel(other), false)
			end)
			helpers.assert_true(h.said("error", prefix .. "writer broke."))
		end)
	end)
end)

helpers.describe("the update-check record", function()
	helpers.it("(a-record-init) init reads the record again and creates a missing seed", function()
		with_config(false, function(path)
			local h = Fixture.load()
			local key = h.manager.CHECK_STATE_KEY
			h.manager.init({ config_path = path })
			helpers.assert_true(h.storage.get(key).seed ~= nil, "init created the record")
			h.storage.set(key, { seed = "0000000a0000000b", failures = 3 })
			h.manager.init({ config_path = path })
			helpers.assert_eq(h.manager.check_record().failures, 3)
		end)
	end)

	helpers.it("(a-record-once) reads a stored record once", function()
		local h = Fixture.load()
		h.storage.set(h.manager.CHECK_STATE_KEY, { seed = "0000000a0000000b", failures = 1 })
		local reads, read_exact = 0, h.storage.read_exact
		h.storage.read_exact = function(key) reads = reads + 1; return read_exact(key) end
		h.manager.check_record()
		h.manager.check_record()
		helpers.assert_eq(reads, 1)
	end)

	helpers.it("(a-record-seed) spreads installs by their clock and processor time", function()
		local h = Fixture.load()
		h.manager._now = function() return 2 * 4294967296 + 5 end
		Fixture.with(os, "clock", function() return 5000.25 end, function() h.manager.check_record() end)
		helpers.assert_eq(h.storage.get(h.manager.CHECK_STATE_KEY).seed,
			"00000005" .. string.format("%08x", 5000250000 - 4294967296))
	end)
end)

helpers.describe("the stored release-list copies", function()
	local function answer(h, result)
		h.fetch()
		h.last().finish(result)
	end

	helpers.it("(a-copies-nothing) writes nothing when there is nothing to keep", function()
		local h = Transport.boot()
		local writes = writes_of(h.storage, h.manager.LIST_CACHE_KEY)
		answer(h, { ok = false, status = 500 })
		helpers.assert_eq(writes[1], 0)
	end)

	helpers.it("(a-copies-once) writes a list once however often it is read", function()
		local h = Transport.boot()
		local writes = writes_of(h.storage, h.manager.LIST_CACHE_KEY)
		answer(h, Transport.ok(Transport.page(2)))
		answer(h, Transport.ok(Transport.page(2)))
		helpers.assert_eq(writes[1], 1)
	end)

	helpers.it("(a-copies-changed) writes again when the validator and the address trade characters", function()
		local h = Transport.boot()
		local writes = writes_of(h.storage, h.manager.LIST_CACHE_KEY)
		local function paired(validator, url)
			return Transport.ok(Transport.page(2), function(r)
				r.etag_receipt.validator, r.etag_receipt.effective_url = validator, url
			end)
		end
		answer(h, paired("a", "bc"))
		answer(h, paired("ab", "c"))
		helpers.assert_eq(writes[1], 2)
	end)

	helpers.it("(a-copies-restored) reads the storage once and does not write back what it restored", function()
		local seeded = Transport.boot()
		answer(seeded, Transport.ok(Transport.page(20)))
		seeded.last().finish(Transport.ok(Transport.page(1, 21)))
		local key = seeded.manager.LIST_CACHE_KEY
		local stored = seeded.storage.get(key)
		helpers.assert_true(stored["main-page-1-size-20"] ~= nil, "a full page is kept")
		local h = Transport.boot({ stored = { [key] = stored }, etag = Transport.VALIDATOR })
		local writes, reads, get = writes_of(h.storage, key), 0, h.storage.get
		h.storage.get = function(name, default)
			if name == key then reads = reads + 1 end
			return get(name, default)
		end
		h.fetch()
		helpers.assert_eq(h.last().options.etag_expected_value, Transport.VALIDATOR, "a 20-entry copy is restored")
		for _ = 1, 2 do
			h.last().finish(Transport.unchanged(function(r)
				r.etag_receipt.associated, r.etag_receipt.validator = true, Transport.VALIDATOR
			end))
		end
		helpers.assert_eq({ writes[1], reads, #h.requests, #h.answers }, { 0, 1, 2, 1 })
		helpers.assert_true(not h.said("Dropped a stored release-list copy"))
		helpers.assert_true(h.said("debug Release-list copies restored from storage."))
	end)
end)
