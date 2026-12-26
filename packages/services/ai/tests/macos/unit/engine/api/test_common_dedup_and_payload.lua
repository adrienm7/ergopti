--- tests/unit/ai/engine/api/test_common_dedup_and_payload.lua

--- ==============================================================================
--- MODULE: llm.api_common Dedup, Summary and Payload Tests
--- DESCRIPTION:
--- Pins the edges of the dedup accumulator, the prediction summary, the
--- protected callback receipts and the streaming payload write.
--- ==============================================================================

local helpers = require("tests.helpers")
helpers.load_with_stubs("core.logger.engine.logger")
local Common = helpers.load_with_stubs("ai.engine.api.common")





-- =====================================
-- =====================================
-- ======= 1/ Dedup Edges ==============
-- =====================================
-- =====================================

helpers.describe("api_common.insert_prediction: accumulator edges", function()
	helpers.it("deduplicates only for a boolean true", function()
		local results = {}
		Common.insert_prediction(results, { to_type = "a" }, nil, 1)
		helpers.assert_eq(Common.insert_prediction(results, { to_type = "a" }, nil, 1), true)
		helpers.assert_eq(Common.insert_prediction(results, { to_type = "a" }, nil, nil), true)
		helpers.assert_eq(#results, 3)
	end)

	helpers.it("creates the counters of an empty stats table", function()
		local stats, results = {}, {}
		Common.insert_prediction(results, { to_type = "a" }, stats, true)
		Common.insert_prediction(results, { to_type = "a" }, stats, true)
		helpers.assert_eq(stats, { candidates = 2, kept = 1, duplicates = 1 })
		local raw = {}
		Common.insert_prediction({}, { to_type = "a" }, raw, false)
		helpers.assert_eq(raw, { candidates = 1, kept = 1 })
	end)

	helpers.it("compares the text form of to_type", function()
		local results = {}
		Common.insert_prediction(results, { to_type = 5 }, nil, true)
		helpers.assert_eq(Common.insert_prediction(results, { to_type = "5" }, nil, true), false)
		helpers.assert_eq(Common.insert_prediction(results, { to_type = "6" }, nil, true), true)
	end)

	helpers.it("drops a duplicate for a logger without debug", function()
		local results = { { to_type = "a" } }
		helpers.assert_eq(Common.insert_prediction(results, { to_type = "a" }, nil, true, {}, "ns"), false)
		helpers.assert_eq(#results, 1)
	end)

	helpers.it("logs at most 120 bytes of a dropped duplicate under the caller's name", function()
		local seen
		local logger = { debug = function(name, _, text) seen = { name, text } end }
		local long = string.rep("a", 120) .. "zzz"
		Common.insert_prediction({ { to_type = long } }, { to_type = long }, nil, true, logger, "ns")
		helpers.assert_eq(seen, { "ns", string.rep("a", 120) })
	end)

	helpers.it("refuses a non-table result list or prediction without counting it", function()
		local stats = Common.new_dedup_stats()
		helpers.assert_eq(Common.insert_prediction("x", {}, stats, true), false)
		helpers.assert_eq(Common.insert_prediction({}, "x", stats, true), false)
		helpers.assert_eq(stats.candidates, 0)
	end)
end)





-- =======================================
-- =======================================
-- ======= 2/ Summary and Receipts =======
-- =======================================
-- =======================================

helpers.describe("api_common: summary and callback receipts", function()
	local function summary(...)
		local seen
		Common.log_prediction_summary({ info = function(_, _, ...) seen = { ... } end }, "ns", ...)
		return seen
	end

	helpers.it("prints neutral values for unusable arguments", function()
		helpers.assert_eq(summary(nil, "x", nil, "3"), { "unknown", 0, 0, 0, 0 })
		helpers.assert_eq(summary("batch", "4", {}, 2), { "batch", 4, 0, 0, 2 })
	end)

	helpers.it("stays silent for a logger without info", function()
		Common.log_prediction_summary({}, "ns", "batch", 1, nil, 1)
		Common.log_prediction_summary(false, "ns", "batch", 1, nil, 1)
	end)

	helpers.it("tells a refused credential from another failure", function()
		helpers.assert_eq(Common.is_authentication_failure("HTTP 401"), true)
		helpers.assert_eq(Common.is_authentication_failure("HTTP 500"), false)
	end)

	helpers.it("returns the callback's receipt and result", function()
		local ok, result = Common.protected_call(function(a) return a + 1 end, "on_result", 1)
		helpers.assert_eq(ok, true)
		helpers.assert_eq(result, 2)
		helpers.assert_eq(Common.protected_call(function() error("boom") end, "on_result"), false)
		helpers.assert_eq(select("#", Common.protected_call(nil, "on_result")), 0)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Stream Payload ===========
-- =====================================
-- =====================================

--- Writes a payload through a replaced io.open.
--- @param open function The io.open double.
--- @return boolean written
--- @return string|nil detail
local function write_through(open)
	local native = io.open
	io.open = open
	local ok, written, detail = pcall(Common.write_stream_payload, "/payload", "{}")
	io.open = native
	assert(ok, written)
	return written, detail
end

--- A file double whose write and close behave as given; counts closes.
local function file_double(write, close)
	local file = { closes = 0 }
	function file:write(content)
		if write then return write(self, content) end
		return self
	end
	function file:close()
		self.closes = self.closes + 1
		if close then return close() end
		return true
	end
	return file
end

helpers.describe("api_common.write_stream_payload", function()
	helpers.it("writes the exact content to the path", function()
		local path = os.tmpname()
		local written, detail = Common.write_stream_payload(path, "{\"a\":1}")
		local fh = assert(io.open(path, "rb"))
		local content = fh:read("*a")
		fh:close()
		os.remove(path)
		helpers.assert_eq(written, true)
		helpers.assert_nil(detail)
		helpers.assert_eq(content, "{\"a\":1}")
	end)

	helpers.it("reports the native open error", function()
		local written, detail = write_through(function(path, mode)
			helpers.assert_eq(path, "/payload")
			helpers.assert_eq(mode, "w")
			return nil, "permission denied"
		end)
		helpers.assert_eq(written, false)
		helpers.assert_eq(detail, "permission denied")
	end)

	helpers.it("reports a raising open", function()
		local written, detail = write_through(function() error("open exploded", 0) end)
		helpers.assert_eq(written, false)
		helpers.assert_eq(detail, "open exploded")
	end)

	for label, case in pairs({
		["a refused write"] = { write = function() return nil, "disk full" end,
			detail = "payload write failed: disk full" },
		["a raising write"] = { write = function() error("write exploded", 0) end,
			detail = "payload write failed: write exploded" },
		["a refused close"] = { close = function() return nil, "quota" end,
			detail = "payload close failed: quota" },
		["a write acknowledging another value"] = { write = function() return true end,
			detail = "payload write failed: true" },
		["a false close"] = { close = function() return false end,
			detail = "payload close failed: false" },
		["a raising close"] = { close = function() error("close exploded", 0) end,
			detail = "payload close failed: close exploded" },
	}) do
		helpers.it("closes then fails on " .. label, function()
			local file = file_double(case.write, case.close)
			local written, detail = write_through(function() return file end)
			helpers.assert_eq(written, false)
			helpers.assert_eq(detail, case.detail)
			helpers.assert_eq(file.closes, 1)
		end)
	end
end)
