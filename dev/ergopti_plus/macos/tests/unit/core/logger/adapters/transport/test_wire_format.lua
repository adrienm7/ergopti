--- tests/unit/core/logger/adapters/transport/test_wire_format.lua

--- ==============================================================================
--- MODULE: Log Transport Preparation and Wire Format Tests
--- DESCRIPTION:
--- The native worker writes exactly the bytes this transport sends, and a line
--- can hold anything a user typed. These cases pin what each byte sequence
--- becomes, where a long line is cut, how much work one pump tick may do, and
--- the batch each tick sends within the datagram limit.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.log_transport_fixture")

local TODAY = "2026-05-06"
local LIMIT = 65536

--- Runs a body over a started transport whose calendar date is fixed.
--- @param options table|nil { config, prepare } fixture options.
--- @param body function Receives the context.
local function with_transport(options, body)
	options = options or {}
	Fixture.with_fixture(function()
		local original = os.date
		os.date = function(format)
			assert(format == "%Y-%m-%d", "only the calendar date is read")
			return TODAY
		end
		local ok, err = xpcall(function()
			local context = Fixture.new_context(options.config or { batch_records = 64 })
			context.options.prepare_line = options.prepare
			Fixture.configure(context)
			body(context)
		end, debug.traceback)
		os.date = original
		if not ok then error(err, 0) end
	end)
end

--- Runs one pump tick and returns the records it sent, or nil.
local function tick(context)
	local before = #context.state.sends
	context.state.clock = context.state.clock + 0.01
	context.state.pump()
	if #context.state.sends == before then return nil end
	return context:batch().records
end

--- Sends one line whole and returns the texts published for it.
local function published(context, line)
	context.transport.enqueue(line, "info")
	local texts = {}
	for _ = 1, 40 do
		for _, record in ipairs(tick(context) or {}) do texts[#texts + 1] = record.line end
		if context.transport.status().inflight_sequence then
			context:ack(context.transport.status().inflight_sequence)
		end
		if context.transport.status().queued == 0 then break end
	end
	return texts
end

helpers.describe("log transport UTF-8 rendering", function()
	helpers.it("keeps every valid sequence at its first and last code point", function()
		with_transport(nil, function(context)
			for _, bytes in ipairs({
				"\1", "\x7F", "\xC2\x80", "\xDF\xBF", "\xE0\xA0\x80", "\xE0\xBF\xBF", "\xE1\x80\x80", "\xEC\xBF\xBF",
				"\xED\x80\x80", "\xED\x9F\xBF", "\xEE\x80\x80", "\xEF\xBF\xBF", "\xF0\x90\x80\x80", "\xF0\xBF\xBF\xBF",
				"\xF1\x80\x80\x80", "\xF3\xBF\xBF\xBF", "\xF4\x80\x80\x80", "\xF4\x8F\xBF\xBF",
			}) do
				helpers.assert_eq(published(context, "a" .. bytes .. "z"), { "a" .. bytes .. "z" })
				helpers.assert_eq(published(context, bytes), { bytes })
				helpers.assert_eq(published(context, bytes .. "\xFF"), { bytes .. "\\xFF" },
					"a valid sequence hides no byte after it")
			end
		end)
	end)

	helpers.it("escapes each byte that starts no valid sequence, and only those", function()
		with_transport(nil, function(context)
			for _, case in ipairs({
				{ "\x80", "\\x80" }, { "\xBF", "\\xBF" }, { "\xC0\x80", "\\xC0\\x80" }, { "\xC1\xBF", "\\xC1\\xBF" },
				{ "\xC2z", "\\xC2z" }, { "\xC2\xC0", "\\xC2\\xC0" }, { "\xDF\x7F", "\\xDF\x7F" },
				{ "\xE0\x9F\x80", "\\xE0\\x9F\\x80" }, { "\xE0\xC0\x80", "\\xE0\\xC0\\x80" }, { "\xE0\xA0z", "\\xE0\\xA0z" },
				{ "\xE0\xA0\xC0", "\\xE0\\xA0\\xC0" }, { "\xE1\x7F\x80", "\\xE1\x7F\\x80" },
				{ "\xE1\xC0\x80", "\\xE1\\xC0\\x80" }, { "\xE1\x80\x7F", "\\xE1\\x80\x7F" },
				{ "\xE1\x80\xC0", "\\xE1\\x80\\xC0" }, { "\xED\xA0\x80", "\\xED\\xA0\\x80" },
				{ "\xED\x7F\x80", "\\xED\x7F\\x80" }, { "\xED\x80\x7F", "\\xED\\x80\x7F" },
				{ "\xED\x80\xC0", "\\xED\\x80\\xC0" }, { "\xEE\x80z", "\\xEE\\x80z" },
				{ "\xF0\x8F\x80\x80", "\\xF0\\x8F\\x80\\x80" }, { "\xF0\xC0\x80\x80", "\\xF0\\xC0\\x80\\x80" },
				{ "\xF0\x90z\x80", "\\xF0\\x90z\\x80" }, { "\xF0\x90\xC0\x80", "\\xF0\\x90\\xC0\\x80" },
				{ "\xF0\x90\x80z", "\\xF0\\x90\\x80z" }, { "\xF0\x90\x80\xC0", "\\xF0\\x90\\x80\\xC0" },
				{ "\xF1\x7F\x80\x80", "\\xF1\x7F\\x80\\x80" }, { "\xF1\xC0\x80\x80", "\\xF1\\xC0\\x80\\x80" },
				{ "\xF1\x80\x7F\x80", "\\xF1\\x80\x7F\\x80" }, { "\xF1\x80\xC0\x80", "\\xF1\\x80\\xC0\\x80" },
				{ "\xF1\x80\x80\x7F", "\\xF1\\x80\\x80\x7F" }, { "\xF1\x80\x80\xC0", "\\xF1\\x80\\x80\\xC0" },
				{ "\xF4\x90\x80\x80", "\\xF4\\x90\\x80\\x80" }, { "\xF4\x7F\x80\x80", "\\xF4\x7F\\x80\\x80" },
				{ "\xF4\x80\x7F\x80", "\\xF4\\x80\x7F\\x80" }, { "\xF4\x80\xC0\x80", "\\xF4\\x80\\xC0\\x80" },
				{ "\xF4\x80\x80\x7F", "\\xF4\\x80\\x80\x7F" }, { "\xF4\x80\x80\xC0", "\\xF4\\x80\\x80\\xC0" },
				{ "\xF5\x80\x80\x80", "\\xF5\\x80\\x80\\x80" }, { "\xFF", "\\xFF" },
				-- A sequence cut by the end of the text.
				{ "\xC2", "\\xC2" }, { "\xE0\xA0", "\\xE0\\xA0" }, { "\xE0", "\\xE0" }, { "\xE1\x80", "\\xE1\\x80" },
				{ "\xE1", "\\xE1" }, { "\xED\x80", "\\xED\\x80" }, { "\xED", "\\xED" }, { "\xF0\x90\x80", "\\xF0\\x90\\x80" },
				{ "\xF0\x90", "\\xF0\\x90" }, { "\xF0", "\\xF0" }, { "\xF1\x80\x80", "\\xF1\\x80\\x80" },
				{ "\xF1\x80", "\\xF1\\x80" }, { "\xF1", "\\xF1" }, { "\xF4\x80\x80", "\\xF4\\x80\\x80" },
				{ "\xF4\x80", "\\xF4\\x80" }, { "\xF4", "\\xF4" },
				{ "é\xFFé\xFE\xFDé", "é\\xFFé\\xFE\\xFDé" },
			}) do
				helpers.assert_eq(published(context, case[1]), { case[2] })
				helpers.assert_eq(published(context, "a" .. case[1]), { "a" .. case[2] })
			end
		end)
	end)
end)

helpers.describe("log transport fragments", function()
	local function fragment(index, total, text, date)
		return (date or TODAY) .. " 00:00:00:000 | INFO | log_transport | [fragment " .. index .. "/" .. total .. "] " .. text
	end

	helpers.it("sends 8000 bytes whole and cuts the 8001st, dated like its line", function()
		with_transport(nil, function(context)
			local whole = string.rep("a", 8000)
			helpers.assert_eq(published(context, whole), { whole })
			helpers.assert_eq(published(context, whole .. "b"), { fragment(1, 2, whole), fragment(2, 2, "b") })
			local dated = "2025-12-31 " .. string.rep("a", 7989)
			helpers.assert_eq(published(context, dated .. "b"),
				{ fragment(1, 2, dated, "2025-12-31"), fragment(2, 2, "b", "2025-12-31") })
			helpers.assert_eq(published(context, string.rep("a", 16000) .. "b"),
				{ fragment(1, 3, whole), fragment(2, 3, whole), fragment(3, 3, "b") })
		end)
	end)

	helpers.it("moves a character cut by the bound to the next fragment, whole", function()
		with_transport(nil, function(context)
			for _, character in ipairs({ "é", "€", "\u{1FC0}", "😀" }) do
				for inside = 1, #character - 1 do
					local head = string.rep("a", 8000 - inside)
					helpers.assert_eq(published(context, head .. character .. "z"),
						{ fragment(1, 2, head), fragment(2, 2, character .. "z") }, character .. inside)
				end
				local fitting = string.rep("a", 8000 - #character) .. character
				helpers.assert_eq(published(context, fitting .. "z"),
					{ fragment(1, 2, fitting), fragment(2, 2, "z") }, character)
			end
		end)
	end)

	helpers.it("does not move bytes that belong to no character", function()
		with_transport(nil, function(context)
			helpers.assert_eq(published(context, string.rep("a", 7996) .. string.rep("\x80", 5)),
				{ fragment(1, 2, string.rep("a", 7996) .. string.rep("\\x80", 4)), fragment(2, 2, "\\x80") })
			helpers.assert_eq(published(context, string.rep("a", 7999) .. "\xC2z"),
				{ fragment(1, 2, string.rep("a", 7999) .. "\\xC2"), fragment(2, 2, "z") })
		end)
	end)

	helpers.it("delivers the notification with the last fragment only", function()
		with_transport({ config = { batch_records = 1 } }, function(context)
			context.transport.enqueue(string.rep("a", 8001), "error").notification = { module_name = "m", message = "x" }
			for sequence = 1, 2 do
				tick(context)
				context:ack(sequence)
			end
			helpers.assert_nil(context.state.delivered[1].notification)
			helpers.assert_eq(context.state.delivered[2].notification, { module_name = "m", message = "x" })
		end)
	end)
end)

helpers.describe("log transport records", function()
	helpers.it("publishes and delivers exactly the fields of a record", function()
		with_transport(nil, function(context)
			context.transport.enqueue("2026-01-02 03:04:05:678 [WARNING] [t] careful", "WARN")
			context.transport.enqueue("2026-01-02T no date prefix", "info")
			local records = tick(context)
			local expected = {
				{ sequence = 1, calendar_date = "2026-01-02", variant = "warn",
					line = "2026-01-02 03:04:05:678 [WARNING] [t] careful" },
				{ sequence = 2, calendar_date = TODAY, variant = "info", line = "2026-01-02T no date prefix" },
			}
			helpers.assert_eq(records, expected)
			local batch = context:batch()
			helpers.assert_eq({ batch.v, batch.kind, batch.token, batch.session },
				{ 1, "batch", Fixture.TOKEN, Fixture.SESSION })
			local sent = context.state.sends[2]
			helpers.assert_eq({ sent.host, sent.port, sent.tag }, { "127.0.0.1", 49321, 2 })
			context:ack(2)
			expected[1].critical, expected[2].critical = true, false
			helpers.assert_eq(context.state.delivered, expected)
		end)
	end)

	helpers.it("sends nothing while nothing is queued", function()
		with_transport(nil, function(context)
			for _ = 1, 3 do helpers.assert_nil(tick(context)) end
			helpers.assert_eq(#context.state.sends, 1)
		end)
	end)
end)

--- Queues count lines and returns the batch size of each following tick.
local function batch_sizes(context, count, line, ticks, notification)
	for _ = 1, count do
		local record = context.transport.enqueue(line, "info")
		record.notification = notification
	end
	local sizes = {}
	for index = 1, ticks do
		local records = tick(context)
		sizes[index] = records and #records or 0
		if records then context:ack(records[#records].sequence) end
	end
	return sizes
end

local function same(line) return line end

helpers.describe("log transport tick budget", function()
	helpers.it("prepares 64 steps per tick, one more per record when lines are redacted", function()
		with_transport(nil, function(context)
			helpers.assert_eq(batch_sizes(context, 65, "x", 3), { 64, 1, 0 })
		end)
		with_transport({ prepare = same }, function(context)
			helpers.assert_eq(batch_sizes(context, 65, "x", 4), { 32, 32, 1, 0 })
		end)
		with_transport(nil, function(context)
			-- One step for the line, one per field and one to finish.
			helpers.assert_eq(batch_sizes(context, 33, "x", 4, { module_name = "m", message = "" }), { 16, 16, 1, 0 })
		end)
	end)

	helpers.it("scans at most 64 KiB per tick, redaction included", function()
		with_transport({ config = { batch_records = 64 } }, function(context)
			helpers.assert_eq(batch_sizes(context, 1, string.rep("x", LIMIT), 3), { 7, 2, 0 })
		end)
		with_transport({ prepare = same }, function(context)
			helpers.assert_eq(batch_sizes(context, 1, string.rep("x", LIMIT), 4), { 0, 7, 2, 0 })
		end)
		with_transport({ prepare = same }, function(context)
			-- 2 x 16384 bytes per record: the second one fills the tick exactly.
			local line = string.rep("x", 16384)
			helpers.assert_eq(batch_sizes(context, 3, line, 4), { 6, 3, 0, 0 })
			for _ = 1, 2 do context.transport.enqueue(line, "info") end
			helpers.assert_eq(batch_sizes(context, 1, "x", 2), { 6, 1 }, "not even one byte is left")
		end)
		with_transport({ prepare = same }, function(context)
			-- 767 bytes redacted then cut leave two for the second line: one to redact
			-- it, one to cut it. One byte more on the first line leaves none,
			-- not even to finish the first record.
			for _, case in ipairs({ { 767, 2, 0 }, { 768, 0, 2 } }) do
				context.transport.enqueue(string.rep("x", case[1]), "info").notification =
					{ module_name = "", message = string.rep("m", 64000) }
				context.transport.enqueue("x", "info")
				for index = 2, 3 do
					local records = tick(context) or {}
					helpers.assert_eq(#records, case[index])
					if #records > 0 then context:ack(records[#records].sequence) end
				end
			end
		end)
		with_transport({ prepare = same }, function(context)
			-- The second line no longer fits the budget the first one left.
			context.transport.enqueue(string.rep("x", 20000), "info")
			helpers.assert_eq(batch_sizes(context, 1, string.rep("y", 25537), 3), { 3, 4, 0 })
		end)
	end)
end)

helpers.describe("log transport redaction", function()
	helpers.it("redacts each line once, before it is cut, charging what it was", function()
		local seen = {}
		with_transport({ prepare = function(line)
			seen[#seen + 1] = #line
			return line:sub(1, 1) .. "!"
		end }, function(context)
			context.transport.enqueue(string.rep("a", 40000), "info")
			context.transport.enqueue(string.rep("b", 30000), "info")
			local first, second = tick(context), nil
			helpers.assert_eq({ #first, first[1].line }, { 1, "a!" })
			context:ack(1)
			second = tick(context)
			helpers.assert_eq({ #second, second[1].line }, { 1, "b!" })
			helpers.assert_eq(seen, { 40000, 30000 })
		end)
	end)

	helpers.it("retains a line its redactor refuses, and says so", function()
		for _, prepare in ipairs({
			function() return nil end, function() return "" end, function() return 5 end,
			function() return string.rep("x", LIMIT + 1) end, function() error("redactor") end,
		}) do
			with_transport({ prepare = prepare }, function(context)
				context.transport.enqueue("secret", "info")
				helpers.assert_nil(tick(context))
				helpers.assert_eq(context.state.failures, { "log privacy preparation refused" })
				helpers.assert_eq(context.transport.status().queued, 1)
			end)
		end
		with_transport({ prepare = function() return string.rep("x", LIMIT) end }, function(context)
			context.transport.enqueue("grows", "info")
			tick(context)
			helpers.assert_eq(context.state.failures, {}, "the bound itself is admitted")
		end)
	end)
end)

helpers.describe("log transport datagram limit", function()
	--- Encodes with the fixture's codec, counting batches and overriding some.
	local function intercept(context, override)
		local native, encoded = context.hs.json.encode, {}
		context.hs.json.encode = function(value)
			if value.kind ~= "batch" then return native(value) end
			encoded[#encoded + 1] = #value.records
			return override and override(#value.records, value) or native(value)
		end
		return encoded
	end

	helpers.it("collects at most 60000 bytes of text, whatever the number of lines", function()
		for _, case in ipairs({ { 8000, { 7, 1 } }, { 7500, { 7, 1 } }, { 7400, { 8 } } }) do
			with_transport(nil, function(context)
				local encoded = intercept(context)
				for _ = 1, 8 do context.transport.enqueue(string.rep("x", case[1]), "info") end
				local sizes = {}
				for _ = 1, #case[2] do
					local records = tick(context)
					sizes[#sizes + 1] = #records
					context:ack(records[#records].sequence)
				end
				helpers.assert_eq(sizes, case[2], tostring(case[1]))
				helpers.assert_eq(encoded[1], case[1] == 8000 and 7 or 8, "the text budget admits its exact bound")
				helpers.assert_eq(context.transport.status().queued, 0)
			end)
		end
	end)

	helpers.it("sends the largest prefix that fits, for every size of it", function()
		for fitting = 1, 9 do
			with_transport(nil, function(context)
				intercept(context, function(count) return string.rep("j", count <= fitting and 60000 or 60001) end)
				for index = 1, 10 do context.transport.enqueue("line " .. index, "info") end
				context.state.pump()
				helpers.assert_eq(context.transport.status().inflight_sequence, fitting)
				helpers.assert_eq(#context.state.sends[2].data, 60000)
				context:ack(fitting)
				helpers.assert_eq(context.transport.status().queued, 10 - fitting)
				helpers.assert_eq(#context.state.delivered, fitting)
				context.state.pump()
				helpers.assert_eq(context.transport.status().inflight_sequence, math.min(10, 2 * fitting),
					"the sequence continues after the prefix")
			end)
		end
	end)

	helpers.it("reports a batch that cannot be encoded and keeps its lines", function()
		local too_large = "log datagram is 60001 bytes; authenticated UDP limit is 60000 bytes"
		for _, case in ipairs({
			{ function() return string.rep("j", 60001) end, too_large },
			{ function() error("codec", 0) end, "log datagram JSON encoding failed: codec" },
			{ function() return 5 end, "log datagram JSON encoding failed: 5" },
			{ function(count) if count < 3 then error("half", 0) end return string.rep("j", 60001) end,
				"log datagram JSON encoding failed: half" },
		}) do
			with_transport(nil, function(context)
				intercept(context, case[1])
				for index = 1, 3 do context.transport.enqueue("line " .. index, "info") end
				context.state.pump()
				helpers.assert_eq(context.state.failures, { case[2] })
				helpers.assert_eq(#context.state.sends, 1)
				local status = context.transport.status()
				helpers.assert_eq({ status.queued, status.inflight_sequence }, { 3 })
			end)
		end
		with_transport(nil, function(context)
			context.transport.enqueue("line", "info")
			context.hs.json.encode = nil
			context.state.pump()
			helpers.assert_eq(context.state.failures, { "hs.json.encode is unavailable" })
		end)
	end)
end)

return true
