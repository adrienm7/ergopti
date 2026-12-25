--- _shared/tests/lua/diagnostics/day_log_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Day Log Attachment Behaviour
--- DESCRIPTION:
--- The limits, refusals and preview boundaries of the day log attachment that
--- the shared vectors leave open: each invalid limit, the size cap on both
--- sides, code point cutting, the head and tail split and the timestamps.
--- ==============================================================================

local ELLIPSIS = "\226\128\166"
local CONTEXT = { home = "/home/zed", user = "zed", config_dir = "/home/zed/.config/app", case_insensitive = false }

--- @param over table|nil Limits replaced.
--- @return table limits Small limits the cases can reach.
local function limits(over)
	local result = { max_bytes = 1000, preview_head_lines = 2, preview_tail_lines = 2, preview_line_max_chars = 4 }
	for key, value in pairs(over or {}) do result[key] = value end
	return result
end

--- Binds the module under test to the shared redaction rules.
--- @param shared_root string Shared tree of the driver.
--- @return table DayLog
--- @return function collect (raw, over, size) collects one log.
--- @return table rules The decoded redaction rules.
local function subject(shared_root)
	local DayLog = require("diagnostics.engine.day_log")
	local Json = require("core.text.engine.json")

	local handle = assert(io.open(shared_root .. "/diagnostics/data/redaction.json", "rb"))
	local rules = assert(Json.decode(handle:read("*a")))
	handle:close()

	local function collect(raw, over, size)
		return DayLog.collect(raw, size or (raw and #raw or 0), rules, CONTEXT, limits(over))
	end
	return DayLog, collect, rules
end

--- The limits, refusals and size cap.
--- @param helpers table Test helpers.
--- @param shared_root string Shared tree of the driver.
local function admission(helpers, shared_root)
	local DayLog, collect, RULES = subject(shared_root)

	local function raises(fragment, fn)
		helpers.assert_contains(tostring(helpers.assert_throws(fn)), fragment)
	end

	helpers.describe("day log: behaviour", function()
		helpers.it("admits positive integer limits and returns the same table", function()
			local minimal = { max_bytes = 1, preview_head_lines = 1, preview_tail_lines = 1, preview_line_max_chars = 1 }
			helpers.assert_true(rawequal(DayLog.check_limits(minimal), minimal))
		end)

		helpers.it("refuses limits that are not the decoded declaration", function()
			raises("day_log: the limits must be the decoded day_log.json", function() DayLog.check_limits(nil) end)
			for _, key in ipairs({ "max_bytes", "preview_head_lines", "preview_tail_lines", "preview_line_max_chars" }) do
				for _, bad in ipairs({ 0, -1, 0.5, 1.5, "3", false }) do
					raises("day_log: " .. key .. " must be a positive integer",
						function() DayLog.check_limits(limits({ [key] = bad })) end)
				end
			end
			raises("max_bytes must be a positive integer", function() collect("a\n", { max_bytes = 0 }) end)
		end)

		helpers.it("refuses an unknown size and a missing text", function()
			for _, size in ipairs({ -1, "4" }) do
				raises("day_log: the file size is unknown", function() collect("a\n", nil, size) end)
			end
			raises("day_log: the file size is unknown", function() DayLog.collect("a", nil, RULES, CONTEXT, limits()) end)
			raises("day_log: the log text is missing", function() collect(nil, nil, 1000) end)
		end)

		helpers.it("admits a file at the cap and refuses one byte over it unread", function()
			helpers.assert_true(collect("ab\n", { max_bytes = 3 }, 3).ok)
			helpers.assert_eq(collect(nil, { max_bytes = 3 }, 4), { ok = false, reason = "too_large", bytes = 4, cap_bytes = 3 })
		end)

		helpers.it("measures the redacted text against the cap, the added newline included", function()
			helpers.assert_eq(collect("abc", { max_bytes = 3 }, 3), { ok = false, reason = "too_large", bytes = 4, cap_bytes = 3 })
			helpers.assert_eq(collect("abc", { max_bytes = 4 }, 3).bytes, 4)
		end)

		helpers.it("reports an empty file, and drops only a leading byte order mark", function()
			helpers.assert_eq(collect("", nil, 0), { ok = false, reason = "empty", bytes = 0, cap_bytes = 1000 })
			helpers.assert_eq(collect("\239\187\191a\239\187\191\r\nb\rc\n").text, "a\239\187\191\nb\rc\n")
		end)
	end)
end

--- The timestamps, the head and tail split and the line cutting.
--- @param helpers table Test helpers.
--- @param shared_root string Shared tree of the driver.
local function preview(helpers, shared_root)
	local _, collect = subject(shared_root)

	helpers.describe("day log: preview behaviour", function()
		helpers.it("takes the first and last timestamps that open a line", function()
			local result = collect("x 2020-01-01 00:00:00\n2026-01-02 03:04:05 a\nnone\n2026-01-02 03:04:06 b\nlast\n")
			helpers.assert_eq(result.first_time, "2026-01-02 03:04:05")
			helpers.assert_eq(result.last_time, "2026-01-02 03:04:06")
			helpers.assert_eq(result.lines, 5)
		end)

		helpers.it("shows a log of exactly head plus tail lines whole, and splits one line more", function()
			local exact = collect("1\n2\n3\n4\n")
			helpers.assert_eq(exact.head, { "1", "2", "3", "4" })
			helpers.assert_eq(exact.tail, {})
			local more = collect("1\n2\n3\n4\n5\n", { preview_head_lines = 1 })
			helpers.assert_eq(more.head, { "1" })
			helpers.assert_eq(more.tail, { "4", "5" })
		end)

		helpers.it("cuts preview lines after the limit in code points, in the head and the tail", function()
			local result = collect("abcd\nabcde\nxx\n\195\169\195\169\195\169\195\169\195\169\nabcdef\n",
				{ preview_head_lines = 2, preview_tail_lines = 2 })
			helpers.assert_eq(result.head, { "abcd", "abcd" .. ELLIPSIS })
			helpers.assert_eq(result.tail, { "\195\169\195\169\195\169\195\169" .. ELLIPSIS, "abcd" .. ELLIPSIS })
			helpers.assert_eq(result.text, "abcd\nabcde\nxx\n\195\169\195\169\195\169\195\169\195\169\nabcdef\n",
				"the attached text is never cut")
		end)

		helpers.it("counts a character once whatever its continuation bytes", function()
			for _, pair in ipairs({ "\194\191", "\195\128" }) do
				local line = pair:rep(4)
				helpers.assert_eq(collect(line .. "\n").head, { line })
			end
			helpers.assert_eq(collect("\127\127\127\127\127\n").head, { "\127\127\127\127" .. ELLIPSIS })
		end)
	end)
end

return function(helpers, shared_root)
	admission(helpers, shared_root)
	preview(helpers, shared_root)
end
