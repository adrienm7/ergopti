--- tests/unit/updater/engine/check/test_manager_check_record.lua

--- ==============================================================================
--- MODULE: Stored Update-Check Record (Linux)
--- DESCRIPTION:
--- The record of past checks is read exactly, never overwritten when it cannot
--- be read, repaired field by field, and kept for the session when it cannot be
--- saved.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")
local Json = require("core.text.engine.json")

local function boot(change)
	local h = Transport.boot()
	h.manager._now = function() return 1000000 end
	h.key = h.manager.CHECK_STATE_KEY
	if change then change(h) end
	return h
end

helpers.describe("stored update-check record", function()
	helpers.it("(record-seed) creates and saves the install seed once", function()
		local h = boot()
		local first = h.manager._load_check_state()
		helpers.assert_true(first.seed:match("^%x+$") ~= nil and #first.seed >= 16)
		helpers.assert_eq(first.seed:sub(1, 8), string.format("%08x", 1000000))
		helpers.assert_eq(h.storage.get(h.key).seed, first.seed)
		helpers.assert_eq(h.manager._load_check_state(), first)
		helpers.assert_true(h.said("debug Update-check record loaded (last check never, failures 0)."))
	end)

	helpers.it("(record-kept) keeps a stored seed and drops only the invalid fields", function()
		local h = boot(function(h)
			h.storage.set(h.key, { seed = "abc", failures = -3, last_check_at = 7 })
		end)
		local state = h.manager._load_check_state()
		helpers.assert_eq({ state.seed, state.last_check_at, state.failures ~= -3 }, { "abc", 7, true })
		helpers.assert_true(h.said("warn Dropped the invalid 'failures' of the stored update-check record."))
		helpers.assert_eq(h.manager.check_record(), { last_check_at = 7, failures = state.failures })
	end)

	helpers.it("(record-unreadable) reports an unreadable record and leaves it alone", function()
		for _, broken in ipairs({ false, function() return false end, function() error("locked") end }) do
			local saves = 0
			local h = boot(function(h)
				h.storage.read_exact = broken or nil
				h.storage.set = function() saves = saves + 1; return true end
			end)
			helpers.assert_nil(h.manager._load_check_state())
			helpers.assert_nil(h.manager.check_record())
			helpers.assert_eq(saves, 0)
			helpers.assert_true(h.said(broken and "error The update-check record could not be read"
				or "error The update-check storage cannot perform an exact read."))
		end
	end)

	helpers.it("(record-refused) keeps the record for the session when the save is refused", function()
		local h = boot(function(h) h.storage.set = function() return "yes" end end)
		local state = h.manager._load_check_state()
		helpers.assert_true(h.said("error The update-check record could not be saved; this session keeps its copy."))
		helpers.assert_eq(h.manager._load_check_state(), state)
	end)
end)

helpers.describe("shared defaults refusals", function()
	helpers.it("(defaults-exact) refuses with the reason alone", function()
		local path = require("core.fs.engine.paths").shared("updater/data/defaults.json")
		local handle = assert(io.open(path, "rb"))
		local text = handle:read("*a")
		handle:close()
		for _, case in ipairs({
			{ function(d) d.update_check = nil end, "updater defaults do not declare update_check.releases_url" },
			{ function(d) d.check_state.storage_key = "" end, "updater defaults do not declare check_state.storage_key" },
			{ function(d) d.check_state.list_storage_key = "" end,
				"updater defaults do not declare a distinct check_state.list_storage_key" },
			{ function(d) d.release_assets.linux_appimage = 7 end,
				"updater defaults do not declare a safe release_assets.linux_appimage" },
			{ function(d) d.release_assets.linux_bundle = 7 end,
				"updater defaults do not declare a safe release_assets.linux_bundle" },
		}) do
			local defaults = Json.decode(text)
			case[1](defaults)
			local h = Transport.boot({ defaults = Json.encode(defaults), may_fail = true })
			helpers.assert_eq(h.load_error, case[2])
		end
	end)
end)
