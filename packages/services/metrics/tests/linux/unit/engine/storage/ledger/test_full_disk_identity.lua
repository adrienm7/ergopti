--- tests/unit/metrics/engine/storage/ledger/test_full_disk_identity.lua

--- ==============================================================================
--- MODULE: Full Disk At The First Start (Linux)
--- DESCRIPTION:
--- The first start of the statistics meets a full disk while it writes this
--- computer's device.json. The file kept the bytes that fitted, and every later
--- start refused the ledger over that cut identity, so the other computers never
--- received this one's statistics, even once the disk had room.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("metrics.engine.ledger")
local Real = require("tests.support.metrics.engine.storage.real_store")

local WRITER = "core.fs.engine.regular_file_writer"

--- Runs the body on a disk that takes only the first bytes of a new file.
local function full_disk(body)
	local restore = helpers.keep_loaded({ WRITER })
	local writer = require(WRITER)
	package.loaded[WRITER] = setmetatable({ open = function(...)
		local results = { writer.open(...) }
		local stream = results[1]
		if stream then
			results[1] = {
				write = function(_, text) stream:write(text:sub(1, 8)) return nil, "No space left on device" end,
				close = function() return stream:close() end,
			}
		end
		return unpack(results, 1, 7)
	end }, { __index = writer })
	local ok, failure = pcall(body)
	restore()
	if not ok then error(failure, 0) end
end

helpers.describe("Linux metrics ledger after a full disk at the first start", function()
	helpers.it("linux-ledger-identity-cut: takes a device identity again once the disk has room", function()
		local dir = Real.temp_dir()
		local ports = Ledger.native_ports()
		local function resolve()
			return Ledger.resolve_identity({ metrics_dir = dir, host_signature = "machine", hostname = "box",
				legacy_registered = function() return false end, recorded_id = function() return nil end,
				random_bytes = function(n) return string.rep("\1", n) end, now_ts = "NOW",
				list = ports.list, read = ports.read })
		end
		local ok, failure = pcall(function()
			local identity = assert(resolve())
			local function ledger()
				return Ledger.new({ metrics_dir = dir, identity = identity, fs = ports,
					store = { query_rows = function() return {} end, exec_sql = function() return true end },
					digest_stream = function()
						return { update = function() return true end, digest = function() return "" end }
					end,
					now_ts = function() return "NOW" end, after_purge = function() return true end,
					logger = { info = function() end, warn = function() end } })
			end
			full_disk(function()
				helpers.assert_eq(ledger():prepare(), false, "the full disk refuses the ledger")
			end)
			local again, reason = resolve()
			helpers.assert_true(again ~= nil, "the next start refuses the ledger: " .. tostring(reason))
		end)
		Real.remove(dir)
		if not ok then error(failure, 0) end
	end)
end)
