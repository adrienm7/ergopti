--- tests/unit/metrics/engine/storage/ledger/test_import_media.lua

--- ==============================================================================
--- MODULE: The Media Keys Of Another Computer (Linux)
--- DESCRIPTION:
--- Another computer's media keys travel in its ledger as raw rows. This computer
--- counts them from those rows, as macOS and Windows do, and a row it cannot read
--- costs the media counts of that computer alone, never its other statistics.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.ledger_store")
if not Store.available then return end

local Files = require("tests.support.metrics.engine.storage.import_files")
local FOREIGN, HEADER, EVENTS = Files.FOREIGN, Files.HEADER, Files.EVENTS
local batch, typing, write, drain = Files.batch, Files.typing, Files.write, Files.drain

--- One media row of the other computer, as every driver writes it.
local function media(id, action, metadata)
	return string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, date, action, metadata_json) VALUES "
		.. "('%s', %d, '2026-11-05 09:16:00.000', '2026-11-05', 'physical_media_%s', '%s');", FOREIGN, id, action, metadata)
end

local function pressed(id) return media(id, "press",
	'{"capture":"macos_hid","device":"1","app":"Music","media_id":"media.play_pause"}') end
local function released(id, held) return media(id, "release",
	'{"capture":"macos_hid","device":"1","app":"Music","media_id":"media.play_pause","hold_ms":' .. held .. '}') end

--- The presses, the taps, the holds and the typed characters shown of the device.
local function shown(f)
	local owner = " WHERE device_id='" .. FOREIGN .. "'"
	return Files.scalar(f.db, "SELECT (SELECT coalesce(sum(c), 0) FROM ngram_media_keys" .. owner .. ") || ' '"
		.. " || (SELECT coalesce(sum(tap_count) || '+' || sum(hold_count), 'none') FROM agg_app_day_media_hold" .. owner .. ") || ' '"
		.. " || (SELECT coalesce(sum(chars), 0) FROM agg_app_day" .. owner .. ");")
end

helpers.describe("another computer's media keys", function()
	helpers.it("import-media: are counted from its ledger, once", function()
		local f = Files.fixture()
		write(f.ledger, HEADER .. batch(typing(1, EVENTS), pressed(2), released(3, 80), pressed(4), released(5, 5000)))
		drain(f)
		helpers.assert_eq(shown(f), "2 1+1 6")
		write(f.ledger, batch(pressed(6), released(7, 80)), "ab")
		drain(f)
		helpers.assert_eq(shown(f), "3 2+1 6")
		helpers.assert_eq(f.warnings, {})
	end)

	helpers.it("import-media: a row nobody can read hides neither its words nor another computer", function()
		local f = Files.fixture()
		write(f.ledger, HEADER .. batch(typing(1, EVENTS), pressed(2), media(3, "press", '{"media_id":"media.unknown"}')))
		drain(f)
		helpers.assert_eq(shown(f), "0 none 6")
		helpers.assert_eq(#f.warnings, 1)
		helpers.assert_contains(f.warnings[1], "media keys")
	end)
end)
