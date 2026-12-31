--- tests/unit/metrics/adapters/storage/test_kept_ledger.lua

--- ==============================================================================
--- MODULE: The Former History File Kept During A Repair
--- DESCRIPTION:
--- Until the repaired history file was read back, the former one must be whole
--- under its second name; afterwards that name must go, or a full copy of the typed
--- text stays beside a file the vault sealed. Real files.
--- ==============================================================================

local helpers = require("tests.helpers")
local lfs = require("lfs")
local quote = require("core.text.engine.utils_core").shell_quote

local MODULES = { "metrics.adapters.kept_ledger", "core.fs.adapters.ledger_scrub", "core.fs.adapters.ledger_rewrite_files" }

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	file:write(text)
	file:close()
end

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("a")
	file:close()
	return text
end

--- @param body function fn(kept, ledger, second) over a folder of its own.
local function with_folder(body)
	local folder = os.tmpname()
	os.remove(folder)
	assert(lfs.mkdir(folder))
	local real_remove = os.remove
	local ok, failure = pcall(helpers.with_fresh_modules, MODULES, function()
		local kept = helpers.load_with_stubs("metrics.adapters.kept_ledger", {
			fs = { link = lfs.link, attributes = lfs.attributes }, json = require("core.text.engine.json") })
		body(kept, folder .. "/data.sql", folder .. "/data.sql.before-repair")
	end)
	os.remove = real_remove
	os.execute("rm -rf " .. quote(folder))
	if not ok then error(failure, 0) end
end

--- Refuses the removal of one path.
local function refuse_removal(path)
	local remove = os.remove
	os.remove = function(target)
		if target == path then return nil, "refused", 1 end
		return remove(target)
	end
end

helpers.describe("the former history file", function()
	helpers.it("is whole under its second name after the new one took its place", function()
		with_folder(function(kept, ledger, second)
			write(ledger, "former")
			write(second, "older still")
			helpers.assert_eq(kept.keep(ledger), true)
			write(ledger .. ".new", "repaired")
			assert(os.rename(ledger .. ".new", ledger))
			helpers.assert_eq({ read(ledger), read(second) }, { "repaired", "former" })
			kept.release_unused(ledger)
			helpers.assert_eq(read(second), "former", "it is still the one to go back to")
			helpers.assert_eq({ kept.release(ledger), read(second), read(ledger) }, { true, nil, "repaired" })
			helpers.assert_eq(kept.release(ledger), true, "nothing left to remove")
		end)
	end)

	helpers.it("loses its second name when no new one came", function()
		with_folder(function(kept, ledger, second)
			write(ledger, "former")
			helpers.assert_eq(kept.keep(ledger), true)
			kept.release_unused(ledger)
			helpers.assert_eq({ read(ledger), read(second) }, { "former" })
			kept.release_unused(ledger)
			helpers.assert_eq(read(ledger), "former")
		end)
	end)

	helpers.it("stays under its second name when the ledger itself is gone", function()
		with_folder(function(kept, ledger, second)
			write(second, "former")
			kept.release_unused(ledger)
			helpers.assert_eq(read(second), "former")
		end)
	end)

	helpers.it("is not said to be kept when the disk refuses", function()
		with_folder(function(kept, ledger, second)
			helpers.assert_eq(kept.keep(ledger), false, "without a ledger")
			write(ledger, "former")
			write(second, "older still")
			refuse_removal(second)
			helpers.assert_eq({ kept.keep(ledger), kept.release(ledger), read(second) }, { false, false, "older still" })
		end)
	end)
end)

helpers.describe("the cache built from the former history file", function()
	local SUFFIXES = { "", "-wal", "-shm" }

	helpers.it("goes with its journals", function()
		with_folder(function(kept, ledger)
			for _, suffix in ipairs(SUFFIXES) do write(ledger .. ".cache" .. suffix, "x") end
			helpers.assert_eq(kept.retire_cache(ledger .. ".cache"), true)
			for _, suffix in ipairs(SUFFIXES) do helpers.assert_eq(read(ledger .. ".cache" .. suffix), nil) end
			helpers.assert_eq(kept.retire_cache(ledger .. ".cache"), true, "there may be none")
		end)
	end)

	helpers.it("is not said to be gone when one of its files stays", function()
		for _, stays in ipairs(SUFFIXES) do
			with_folder(function(kept, ledger)
				for _, suffix in ipairs(SUFFIXES) do write(ledger .. ".cache" .. suffix, "x") end
				refuse_removal(ledger .. ".cache" .. stays)
				helpers.assert_eq(kept.retire_cache(ledger .. ".cache"), false, "stays: " .. stays)
				for _, suffix in ipairs(SUFFIXES) do
					helpers.assert_eq(read(ledger .. ".cache" .. suffix), suffix == stays and "x" or nil, suffix)
				end
			end)
		end
	end)

	helpers.it("loses its journal before itself: alone beside a new cache it would be replayed into it", function()
		with_folder(function(kept, ledger)
			local removed, remove = {}, os.remove
			for _, suffix in ipairs(SUFFIXES) do write(ledger .. ".cache" .. suffix, "x") end
			os.remove = function(path) removed[#removed + 1] = path:match("%.cache(.*)$") return remove(path) end
			kept.retire_cache(ledger .. ".cache")
			helpers.assert_eq(removed[#removed], "")
		end)
	end)
end)
