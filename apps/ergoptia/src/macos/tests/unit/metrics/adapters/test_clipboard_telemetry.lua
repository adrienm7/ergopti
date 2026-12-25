--- tests/unit/metrics/adapters/test_clipboard_telemetry.lua

--- ==============================================================================
--- MODULE: Clipboard Copy and Paste Rows (macOS)
--- DESCRIPTION:
--- The rows written for a physical copy, cut or paste chord, from the flags of the
--- key to the application a later paste names.
---
--- WHY:
--- A copy refused for privacy must never name its application in the row of the
--- paste that follows.
--- ==============================================================================

local helpers = require("tests.helpers")
local MODULE, TIMINGS = "metrics.adapters.clipboard_telemetry", "core.timing.engine.timings"

--- Runs a body over the real module, its shared rule and a 100 ms window.
local function with_telemetry(body)
	helpers.with_stub_scope({ MODULE, TIMINGS }, function()
		local rows, asked = {}, {}
		package.loaded[TIMINGS] = { ms = function(section, name) asked[#asked + 1] = section .. "." .. name; return 100 end }
		body(require(MODULE), rows, function(...) rows[#rows + 1] = { ... } end, asked)
	end)
end

helpers.describe("clipboard telemetry: a chord", function()
	helpers.it("is a copy or a paste under the command key alone", function()
		with_telemetry(function(telemetry)
			for _, case in ipairs({
				{ "c", { cmd = true }, "copy" }, { "C", { cmd = true }, "copy" }, { "x", { cmd = true }, "copy" }, { "V", { cmd = true }, "paste" },
				{ "b", { cmd = true } }, { "v", {} }, { "v", { cmd = true, shift = true } }, { "v", { cmd = true, alt = true } },
				{ "v", { cmd = true, ctrl = true } }, { "v", { cmd = true, fn = true } }, { "v", { cmd = 1 } }, { "v", { cmd = true, shift = 1, alt = 1, ctrl = 1, fn = 1 }, "paste" },
				{ nil, { cmd = true } }, { 5, { cmd = true } }, { "v", nil }, { "v", "cmd" },
			}) do
				helpers.assert_eq({ telemetry.action(case[1], case[2]) }, { case[3] })
			end
		end)
	end)
end)

helpers.describe("clipboard telemetry: the rows", function()
	local COPY = { "clipboard_copy", "Mail", { content_type = "unknown" } }

	helpers.it("name the copy a paste comes from, then the burst", function()
		with_telemetry(function(telemetry, rows, sink, asked)
			telemetry.record("copy", "Mail", 10, sink)
			telemetry.record("paste", "Notes", 15, sink)
			helpers.assert_eq(rows, { COPY, { "clipboard_paste", "Notes", { copy_lag_ms = 5, source_app = "Mail" } } })
			for _ = 1, 4 do telemetry.record("paste", "Notes", 20, sink) end
			helpers.assert_eq({ #rows, rows[7] }, { 7, { "paste_burst", "Notes", { count = 5, window_ms = 100 } } })
			helpers.assert_eq(asked, { "keystats.paste_burst_window_ms" })
		end)
	end)

	helpers.it("name no application after a refused copy or a new run", function()
		local unknown = { "clipboard_paste", "Notes", { copy_lag_ms = -1, source_app = "" } }
		for _, case in ipairs({ { "c", unknown }, { "v", { "clipboard_paste", "Notes", { copy_lag_ms = 5, source_app = "Mail" } } }, { nil, unknown } }) do
			with_telemetry(function(telemetry, rows, sink)
				telemetry.record("copy", "Mail", 10, sink)
				if case[1] then telemetry.refuse(case[1], { cmd = true }) else telemetry.reset() end
				telemetry.record("paste", "Notes", 15, sink)
				helpers.assert_eq(rows, { COPY, case[2] })
			end)
		end
	end)

	helpers.it("need a known action and somewhere to go", function()
		with_telemetry(function(telemetry, rows, sink)
			for _, case in ipairs({ { "cut", sink, "not a clipboard chord: cut" }, { nil, sink, "not a clipboard chord: nil" },
				{ "copy", nil, "clipboard telemetry needs its sink" } }) do
				local ok, reason = pcall(telemetry.record, case[1], "Mail", 1, case[2])
				helpers.assert_eq({ ok, reason:sub(-#case[3]) }, { false, case[3] })
			end
			helpers.assert_eq(rows, {})
		end)
	end)
end)

return true
