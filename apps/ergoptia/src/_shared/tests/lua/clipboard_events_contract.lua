--- _shared/tests/lua/clipboard_events_contract.lua

--- ==============================================================================
--- MODULE: Clipboard Copy/Paste Burst Contract
--- DESCRIPTION:
--- Replays keystats.clipboard_events on both Lua drivers: the Windows paste
--- chords, the Windows burst rule and the copy provenance a paste carries, the
--- Windows kinds and burst threshold read from metrics/engine/capture/clipboard.ahk and
--- metrics/engine/journal/sql.ahk, and the INSERT's columns against the shared schema.
--- ==============================================================================

local M = {}

local unpack = table.unpack or unpack

local function read(path)
	local handle = assert(io.open(path, "rb"), "cannot open " .. path)
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Registers the clipboard checks in a driver's existing owner.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	local ClipboardEvents = require("metrics.engine.capture.clipboard_events")
	local Paths = require("core.fs.engine.paths")
	local Timings = require("core.timing.engine.timings")
	local paste_window_ms = Timings.ms("keystats", "paste_burst_window_ms")

	helpers.describe("clipboard copy/paste bursts (clipboard-events)", function()
		helpers.it("clipboard-chords: the Windows paste pair, copy keys, nothing under another modifier", function()
			local cases = {
				{ "v", { primary = true }, "paste" },
				{ "insert", { shift = true }, "paste" },
				{ "c", { primary = true }, "copy" },
				{ "x", { primary = true }, "copy" },
				{ "insert", { primary = true }, "copy" },
				{ "v", { primary = true, shift = true }, nil },
				{ "v", { primary = true, alt = true }, nil },
				{ "v", { primary = true, other = true }, nil },
				{ "insert", { primary = true, shift = true }, nil },
				{ "v", {}, nil },
				{ "s", { primary = true }, nil },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(ClipboardEvents.classify_chord(case[1], case[2]), case[3], case[1])
			end
		end)

		helpers.it("clipboard-burst: the fifth paste within the window is a burst and empties the ring", function()
			local tracker = ClipboardEvents.new({ window_ms = paste_window_ms })
			for index = 1, 4 do
				helpers.assert_eq(#tracker.paste(index * 1000, "kate"), 1, "paste " .. index .. " alone")
			end
			local rows = tracker.paste(5000, "kate")
			helpers.assert_eq(rows[2], { kind = "paste_burst", meta = { count = 5, window_ms = paste_window_ms } })
			helpers.assert_eq(#tracker.paste(5100, "kate"), 1, "the ring restarts after a burst")
		end)

		helpers.it("clipboard-burst-window: a paste older than the window leaves the ring, the edge stays", function()
			local tracker = ClipboardEvents.new({ window_ms = paste_window_ms })
			tracker.paste(0, "kate")
			for at = 20000, 23000, 1000 do tracker.paste(at, "kate") end
			helpers.assert_eq(#tracker.paste(30000, "kate"), 2, "20000 is exactly one window before 30000")
			local stale = ClipboardEvents.new({ window_ms = paste_window_ms })
			for at = 0, 3000, 1000 do stale.paste(at, "kate") end
			helpers.assert_eq(#stale.paste(10001, "kate"), 1, "0 is past the window")
		end)

		helpers.it("clipboard-provenance: a paste carries the last copy, a refused copy clears it", function()
			local tracker = ClipboardEvents.new({ window_ms = paste_window_ms })
			helpers.assert_eq(tracker.paste(100, "kate")[1].meta, { copy_lag_ms = -1, source_app = "" })
			helpers.assert_eq(tracker.copy(1000, "firefox"),
				{ { kind = "clipboard_copy", meta = { content_type = ClipboardEvents.CONTENT_UNKNOWN } } })
			helpers.assert_eq(tracker.paste(2200, "kate")[1],
				{ kind = "clipboard_paste", meta = { copy_lag_ms = 1200, source_app = "firefox" } })
			tracker.invalidate()
			helpers.assert_eq(tracker.paste(3000, "kate")[1].meta, { copy_lag_ms = -1, source_app = "" })
		end)

		helpers.it("clipboard-lag: whole milliseconds since the copy, never negative", function()
			local tracker = ClipboardEvents.new({ window_ms = paste_window_ms })
			tracker.copy(1000, "firefox")
			helpers.assert_eq(tracker.paste(1500.75, "kate")[1].meta.copy_lag_ms, 500)
			helpers.assert_eq(tracker.paste(900, "kate")[1].meta.copy_lag_ms, 0, "a clock read before the copy")
		end)

		helpers.it("clipboard-meta: every field a row carries is listed for storage, and no other", function()
			local tracker = ClipboardEvents.new({ window_ms = paste_window_ms })
			local rows = { tracker.copy(0, "firefox")[1] }
			for at = 1, ClipboardEvents.PASTE_BURST_THRESHOLD do
				for _, row in ipairs(tracker.paste(at, "kate")) do rows[#rows + 1] = row end
			end
			helpers.assert_eq(rows[#rows].kind, "paste_burst")
			for _, row in ipairs(rows) do
				local carried, listed = {}, {}
				for key in pairs(row.meta) do carried[key] = true end
				for _, key in ipairs(ClipboardEvents.KINDS[row.kind]) do listed[key] = true end
				helpers.assert_eq(listed, carried, row.kind)
			end
		end)

		--- Runs a refused call and checks the refusal says why.
		local function refused(why, fn, ...)
			local arguments = { ... }
			local ok, failure = pcall(function() fn(unpack(arguments)) end)
			helpers.assert_true(not ok and tostring(failure):find(why, 1, true) ~= nil,
				why .. " expected, got " .. tostring(failure))
			return failure
		end

		helpers.it("clipboard-inputs: an unreadable chord is no action, a bad observation is refused", function()
			helpers.assert_eq(ClipboardEvents.classify_chord(nil, { primary = true }), nil)
			helpers.assert_eq(ClipboardEvents.classify_chord("v", nil), nil)
			helpers.assert_eq(ClipboardEvents.classify_chord("insert", { primary = true, alt = true }), nil)
			helpers.assert_eq(ClipboardEvents.classify_chord("insert", {}), nil)
			for _, opts in ipairs({ false, {}, { window_ms = "5" }, { window_ms = 0 }, { window_ms = -1 } }) do
				local failure = refused("window_ms", ClipboardEvents.new, opts)
				helpers.assert_true(tostring(failure):find("clipboard_events_contract", 1, true) ~= nil,
					"the refusal points at the caller: " .. tostring(failure))
			end
			ClipboardEvents.new({ window_ms = 1 })
			local tracker = ClipboardEvents.new({ window_ms = paste_window_ms })
			for name, method in pairs({ copy = tracker.copy, paste = tracker.paste }) do
				local why = "clipboard " .. name .. " needs a time and an app"
				refused(why, method, "1000", "kate")
				refused(why, method, 1000, nil)
			end
		end)

		helpers.it("clipboard-insert-refusals: no row is rendered from a value the column cannot hold", function()
			local function row(field, value)
				local out = { device_id = "d", id = 7, ts = "2026-11-10 10:00:00.000", date = "2026-11-10",
					kind = "clipboard_copy", app = "a", meta_json = "{}", utc_offset_min = -91 }
				out[field] = value
				return out
			end
			helpers.assert_true(ClipboardEvents.insert_sql(row("id", 0)):match("VALUES %('d', 0,.*, %-91%);$") ~= nil)
			for field, case in pairs({
				id = { "integer id", -1, 1.5, "7" },
				utc_offset_min = { "offset is whole minutes", 1.5, "60" },
				device_id = { "needs text columns", 4 }, ts = { "needs text columns", false },
				date = { "needs text columns", {} }, app = { "needs text columns", 1 },
				meta_json = { "needs text columns", 2 }, kind = { "not an events_clipboard kind", "clipboard_cut" },
			}) do
				for index = 2, #case do refused(case[1], ClipboardEvents.insert_sql, row(field, case[index])) end
			end
			refused("not an events_clipboard kind: nil", ClipboardEvents.insert_sql, nil)
		end)

		helpers.it("clipboard-windows-parity: the AHK kinds and threshold are this module's", function()
			local windows = Paths.shared("") .. "/../windows/metrics/engine/"
			local clip = read(windows .. "capture/clipboard.ahk")
			local threshold = clip:match("PASTE_BURST_THRESHOLD%s*:=%s*(%d+)")
			helpers.assert_eq(tonumber(threshold), ClipboardEvents.PASTE_BURST_THRESHOLD)
			local sql = read(windows .. "journal/sql.ahk")
			local dispatch = sql:match('case ("clipboard_copy"[^:]-):%s*return %[KL_BuildInsertClipboardEvent')
			helpers.assert_true(dispatch ~= nil, "journal/sql.ahk routes the clipboard kinds")
			local kinds = {}
			for kind in dispatch:gmatch('"([%w_]+)"') do kinds[kind] = true end
			local ours = {}
			for kind in pairs(ClipboardEvents.KINDS) do ours[kind] = true end
			helpers.assert_eq(ours, kinds)
		end)

		helpers.it("clipboard-insert: the INSERT names exactly the schema's events_clipboard columns", function()
			local schema = read(Paths.shared("metrics/data/db/schema.sql"))
			local body = assert(schema:match("CREATE TABLE IF NOT EXISTS events_clipboard %((.-)\n%);"))
			local columns = {}
			for line in body:gmatch("[^\n]+") do
				local name = line:match("^%s*([%w_]+)%s+[A-Z]")
				if name and name ~= "PRIMARY" then columns[#columns + 1] = name end
			end
			helpers.assert_eq(ClipboardEvents.COLUMNS, columns)
			local sql = ClipboardEvents.insert_sql({ device_id = "d", id = 7, ts = "2026-11-10 10:00:00.000",
				date = "2026-11-10", kind = "paste_burst", app = "l'app", meta_json = "{}", utc_offset_min = 60 })
			helpers.assert_eq(sql, "INSERT OR IGNORE INTO events_clipboard (device_id, id, ts, date, kind, app, meta_json, "
				.. "utc_offset_min) VALUES ('d', 7, '2026-11-10 10:00:00.000', '2026-11-10', 'paste_burst', 'l''app', '{}', 60);")
			helpers.assert_true(ClipboardEvents.insert_sql({ device_id = "d", id = 8, ts = "2026-11-10 10:00:00.000",
				date = "2026-11-10", kind = "paste_burst", app = "a", meta_json = "{}" }):match(", NULL%);$") ~= nil,
				"a row without an offset stores NULL (KMD-1)")
			helpers.assert_true(not pcall(ClipboardEvents.insert_sql, { kind = "clipboard_cut", id = 1 }),
				"an unknown kind is refused")
		end)
	end)
end

return M
