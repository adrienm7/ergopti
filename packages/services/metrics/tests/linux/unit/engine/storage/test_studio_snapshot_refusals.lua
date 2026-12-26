--- tests/unit/metrics/engine/storage/test_studio_snapshot_refusals.lua

--- ==============================================================================
--- MODULE: A Saved Studio Read That Cannot Be Written
--- DESCRIPTION:
--- The saved read holds words the user typed. A write that stops at any step
--- answers false, keeps the previous read and leaves no staging file behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.ledger_store")

local MODULE = "metrics.engine.studio_snapshot"

local function contents(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Runs a body with a folder of its own and every logged error.
local function with_folder(body)
	local Logger = require("core.logger.engine.shim")
	local dir, saved, errors = Store.temp_dir(), Logger.error, {}
	Logger.error = function(_, message, ...) errors[#errors + 1] = string.format(message, ...) end
	local ok, reason = xpcall(function() body(helpers.fresh_module(MODULE), dir .. "/read.json", errors) end,
		debug.traceback)
	Logger.error = saved
	os.execute("rm -rf '" .. dir .. "'")
	if not ok then error(reason, 0) end
end

helpers.describe("saved Studio read: a write that succeeds", function()
	helpers.it("publishes the text and leaves no staging file, through the reader's own ports", function()
		with_folder(function(Snapshot, path, errors)
			local ports = Snapshot.ports()
			helpers.assert_eq(ports.write(path, "saved words"), true)
			helpers.assert_eq({ ports.read(path) }, { "saved words", "ok" })
			helpers.assert_nil(contents(path .. ".tmp"))
			helpers.assert_eq(errors, {})
		end)
	end)
end)

helpers.describe("saved Studio read: a write that stops", function()
	helpers.it("answers false where no private staging file can be made", function()
		with_folder(function(Snapshot, path, errors)
			assert(Snapshot.write(path, "before"))
			assert(os.execute("mkdir '" .. path .. ".tmp'"))
			helpers.assert_eq(Snapshot.write(path, "after"), false)
			helpers.assert_eq(contents(path), "before")
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(errors[1]:find("no private staging file", 1, true) ~= nil, errors[1])
		end)
	end)

	helpers.it("answers false and removes the part written when the disk refuses the text", function()
		with_folder(function(Snapshot, path)
			assert(Snapshot.write(path, "before"))
			local FileSystem = require("core.fs.adapters.file_system")
			local write = FileSystem.write
			FileSystem.write = function(temp)
				local handle = assert(io.open(temp, "wb"))
				handle:write("half of the wo")
				handle:close()
				return false
			end
			local ok, answer = pcall(Snapshot.write, path, "after")
			FileSystem.write = write
			assert(ok, answer)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(contents(path), "before")
			helpers.assert_nil(contents(path .. ".tmp"), "the part written holds typed words")
		end)
	end)

	for label, rename in pairs({
		["refuses"] = function() return nil, "device busy" end,
		["raises"] = function() error("device busy") end,
	}) do
		helpers.it("answers false, names the reason and removes the staging file when the rename " .. label, function()
			with_folder(function(Snapshot, path, errors)
				assert(Snapshot.write(path, "before"))
				local real = os.rename
				os.rename = rename
				local ok, answer = pcall(Snapshot.write, path, "after")
				os.rename = real
				assert(ok, answer)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(contents(path), "before")
				helpers.assert_nil(contents(path .. ".tmp"))
				helpers.assert_eq(#errors, 1)
				helpers.assert_true(errors[1]:find("device busy", 1, true) ~= nil, errors[1])
			end)
		end)
	end
end)
