--- tests/unit/metrics/engine/privacy/test_metrics_off_writes_nothing.lua

--- ==============================================================================
--- MODULE: Metrics Off Writes Nothing (Linux)
--- DESCRIPTION:
--- With the metrics off, typing, shortcuts, windows, hotstrings, suggestions,
--- the clipboard and the pointer add no row to the store and no file that holds
--- what was typed. A real collector runs over a real store and is then stopped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Home = require("tests.support.metrics.home_fixture")
local Native = require("tests.support.metrics.native_fixture")

--- What a query of the store prints, through the writer the collector opened.
--- @param sql string
--- @return table lines
local function rows(sql)
	return assert(require("metrics.engine.journal.sqlite_writer").query_rows(sql))
end

--- The tables of the store that hold any row of what the user did.
--- @return table names
local function filled_tables()
	local filled = {}
	local names = rows("SELECT name FROM sqlite_master WHERE type='table' AND "
		.. "(name LIKE 'events_%' OR name LIKE 'agg_%' OR name LIKE 'ngram_%') ORDER BY name;")
	assert(#names > 10, "the store's data tables were not found")
	for _, name in ipairs(names) do
		if rows("SELECT COUNT(*) FROM " .. name .. ";")[1] ~= "0" then filled[#filled + 1] = name end
	end
	return filled
end

--- Feeds every recording entry point the daemon calls.
--- @param k table The collector.
local function use_everything(k)
	local now = require("core.logger.engine.monotonic").now_ms()
	k.on_app_focus("editor", now - 5000)
	k.set_window_title("editor", "zebraword - notes", now - 4000)
	local index = 0
	for char in ("zebraword "):gmatch(".") do
		index = index + 1
		k.on_keydown(char, now - 3000 + index * 100, "editor", 30)
		k.record_physical_key("editor", 30, now - 3000 + index * 100, false)
		k.record_physical_release(30)
	end
	k.record_correction("editor", now)
	k.record_app_key("editor", "z", now)
	k.record_shortcut("editor", "Ctrl+S", now)
	k.record_hotstring("editor", "zb", "zebraword", now, "text", 2, false)
	k.record_suggestion("editor", "hotstring_suggested", now)
	k.record_synthetic_output("editor", "zebraword", "llm", now, 0, 2)
	k.record_hold("editor", 30, 120)
	k.record_media_press("editor", 30, "keyboard")
	k.record_media_release(30, "keyboard", 40)
	k.record_llm_event("editor", "generation", { count = 1 })
	k.record_network_event("internet_down")
	k.record_topology_event("window_move", {})
	k.record_clipboard_chord("editor", "copy", now, false)
	k.on_screen_lock(true, now)
	k.on_screen_lock(false, now + 100)
	k.on_app_focus("browser", now + 200)
end

helpers.describe("the metrics turned off (Linux)", function()

	Home.it("write nothing of what the user does (metrics-off-writes-nothing)", function()
		Native.with(function(collector)
			assert(collector.init(Home.options({ sqlite_path = Home.fresh_db(), metrics_dir = Home.path("metrics") })))
			helpers.assert_eq(collector.is_enabled(), false, "the metrics are off until the user consents")
			use_everything(collector)
			collector.flush_periodic()
			Native.flush(collector)
			helpers.assert_eq(filled_tables(), {})
			-- The store above proves the scan finds what is written
			require("tests.support.metrics.consent_fixture").enable(collector)
			use_everything(collector)
			Native.flush(collector)
			helpers.assert_true(#filled_tables() > 0, "the same actions are recorded with the metrics on")
		end)
	end)

	Home.it("leave no file of typed text at the stop (metrics-off-no-file)", function()
		Native.with(function(collector)
			assert(collector.init(Home.options({ sqlite_path = Home.fresh_db(), metrics_dir = Home.path("metrics") })))
			use_everything(collector)
			for _ = 1, 200 do
				if collector.stop() then break end
				require("luv").run("once")
				collector.pump_flush()
			end
			local found = io.popen("grep -rl zebraword '" .. Home.path() .. "' 2>/dev/null")
			local files = found:read("*a")
			found:close()
			helpers.assert_eq(files, "")
		end)
	end)

end)
