--- tests/unit/metrics/engine/storage/test_hotstring_usage.lua

--- ==============================================================================
--- MODULE: Hotstring Usage Read Tests (Linux)
--- DESCRIPTION:
--- Counts the hotstrings of a real SQLite store sealed by a real vault, as the
--- typing dashboard's ranking asks: the range, the applications, the pages, and
--- what a locked vault leaves out.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_folder = require("tests.support.metrics.vault_folder")

local TRIGGER = "déclencheur secret"

local function fired(trigger, date, app, group)
	return { ts = date .. " 10:00:00.000", date = date, app = app, kind = "fired", trigger = trigger, replacement = "x",
		h_type = group, net_saved_chars = 4 }
end

local function read_all(read)
	local pages = 1
	while read.step() do pages = pages + 1 end
	return read.usage(), pages
end

helpers.describe("hotstring usage read (Linux)", function()
	helpers.it("(hotstring-ranking) counts a sealed store by range and application", function()
		with_folder(function(start)
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			assert(vault.keyring().create())
			assert(writer.insert_hotstring_events(device, {
				fired(TRIGGER, "2026-01-01", "editor", "magickey"), fired(TRIGGER, "2026-01-02", "editor", "magickey"),
				fired(TRIGGER, "2026-01-02", "browser", "magickey"), fired(TRIGGER, "2026-01-03", "editor", "magickey"),
			}))
			helpers.assert_nil(writer.query_rows("SELECT trigger FROM events_hotstring;")[1]:find(TRIGGER, 1, true),
				"the store holds the triggers sealed")
			local usage = read_all(keystats.open_hotstring_usage("2026-01-01", "2026-01-02", { "editor" }))
			helpers.assert_eq(usage, { rows = { { trigger = TRIGGER, family = "magickey", uses = 2, saved_chars = 8 } },
				unreadable = 0, locked = false, incomplete = false })
		end)
	end)

	helpers.it("(hotstring-ranking) counts every row once across pages", function()
		with_folder(function(start)
			local keystats, writer = start()
			local page_rows = require("core.timing.engine.timings").count("keystats", "hotstring_usage_page_rows")
			local device, left = keystats.ledger_status().device_id, page_rows + 1
			while left > 0 do
				local events = {}
				for index = 1, math.min(left, 100) do events[index] = fired("ok", "2026-01-01", "editor", "rolls") end
				assert(writer.insert_hotstring_events(device, events))
				left = left - #events
			end
			local usage, pages = read_all(keystats.open_hotstring_usage(nil, nil, nil))
			helpers.assert_eq(pages, 2)
			helpers.assert_eq(usage.rows[1].uses, page_rows + 1)
		end)
	end)

	helpers.it("(hotstring-ranking) a locked vault counts what it cannot open and logs no line per row", function()
		with_folder(function(start)
			local keystats, writer, vault = start()
			assert(vault.keyring().create())
			assert(writer.insert_hotstring_events(keystats.ledger_status().device_id,
				{ fired(TRIGGER, "2026-01-01", "editor", "magickey"), fired(TRIGGER, "2026-01-01", "editor", "magickey") }))
			keystats = start(true)
			local usage = read_all(keystats.open_hotstring_usage(nil, nil, nil))
			helpers.assert_eq(usage, { rows = {}, unreadable = 2, locked = true, incomplete = false })
		end)
	end)
end)
