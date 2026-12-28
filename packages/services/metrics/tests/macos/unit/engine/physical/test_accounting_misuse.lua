--- tests/unit/metrics/engine/physical/test_accounting_misuse.lua

--- A misuse of the physical accounting is raised at the line that did it, with
--- both identities; nothing runs during a settlement; and every change of the
--- source leaves one record.
local helpers = require("tests.helpers")

local MODE = "metrics.engine.capture.physical_accounting_mode"
local TAG = "keystats.physical_accounting"
local OWNER, CAPTURE = "tap-hold", "capture-1"

--- Loads a fresh policy over a recording logger.
local function with_mode(body)
	helpers.with_fresh_modules({ MODE, "core.logger.engine.logger" }, function()
		local records = {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "warn" }) do
			logger[level] = function(tag, message, ...)
				records[#records + 1] = { level, tag, string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		body(require(MODE), records)
	end)
end

--- The whole failure of a one-line caller.
local function failure_of(mode, line)
	local caller = assert(load("local mode = ...\n" .. line, "@careless_owner.lua"))
	local ok, failure = pcall(function() caller(mode) end)
	helpers.assert_eq(ok, false, line)
	return failure
end

helpers.describe("physical accounting misuse", function()
	helpers.it("points at the caller and names both identities", function()
		with_mode(function(mode)
			local function raises(line, text)
				helpers.assert_eq(failure_of(mode, line), "careless_owner.lua:2: physical accounting: " .. text)
			end
			raises("mode.select_stream('')", "owner must be a non-empty string")
			raises("mode.admit('a', 'c', 'complete')", "admit without a selected stream")
			raises("mode.interrupt('a', 'c')", "interrupt without a selected stream")
			raises("mode.release('a')", "release without a selected stream")
			mode.select_stream(OWNER)
			raises("mode.select_stream('b')", "the stream is already selected by '" .. OWNER .. "'")
			raises("mode.release('b')", "release by 'b' while '" .. OWNER .. "' owns the stream")
			raises("mode.interrupt('" .. OWNER .. "', 'c')", "capture 'c' is not the admitted capture")
			mode.admit(OWNER, CAPTURE, mode.COMPLETE_COVERAGE)
			raises("mode.admit('" .. OWNER .. "', 'c', 'complete')", "capture '" .. CAPTURE .. "' is still admitted")
		end)
	end)

	helpers.it("refuses every operation while a settlement runs", function()
		with_mode(function(mode)
			local attempts, failures
			mode.bind_settlement({}, function()
				for _, line in ipairs(attempts or {}) do failures[#failures + 1] = failure_of(mode, line) end
				return true
			end)
			mode.select_stream(OWNER)
			mode.admit(OWNER, CAPTURE, mode.COMPLETE_COVERAGE)
			attempts, failures = { "mode.bind_settlement({}, print)", "mode.select_stream('b')",
				"mode.admit('" .. OWNER .. "', 'c', 'complete')",
				"mode.interrupt('" .. OWNER .. "', '" .. CAPTURE .. "')", "mode.release('" .. OWNER .. "')" }, {}
			helpers.assert_eq(mode.interrupt(OWNER, CAPTURE), true)
			helpers.assert_eq(#failures, 5)
			for _, failure in ipairs(failures) do
				helpers.assert_eq(failure, "careless_owner.lua:2: physical accounting: source transition is pending")
			end
			helpers.assert_eq(mode.credit_source(), mode.SOURCE_GAP)
		end)
	end)

	helpers.it("records each change of the source once", function()
		with_mode(function(mode, records)
			mode.select_stream(OWNER)
			mode.admit(OWNER, CAPTURE, mode.COMPLETE_COVERAGE)
			mode.interrupt(OWNER, CAPTURE)
			mode.release(OWNER)
			local source = "Physical accounting source: "
			helpers.assert_eq(records, {
				{ "info", TAG, source .. "legacy → gap (stream selected by '" .. OWNER .. "')." },
				{ "info", TAG, source .. "gap → stream (capture '" .. CAPTURE .. "' admitted)." },
				{ "warn", TAG, source .. "stream → gap (capture '" .. CAPTURE .. "' ended)." },
				{ "info", TAG, source .. "gap → legacy (released by '" .. OWNER .. "')." },
			})
		end)
	end)
end)
