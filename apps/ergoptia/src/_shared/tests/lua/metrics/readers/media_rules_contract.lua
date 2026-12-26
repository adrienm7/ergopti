--- _shared/tests/lua/metrics/readers/media_rules_contract.lua

--- ==============================================================================
--- MODULE: Media Identity And Store Rules Contract
--- DESCRIPTION:
--- Every refusal of the media-key catalogue, of its in-memory aggregates and of
--- the SQL planned from them, each with its own message, and each limit at its
--- exact value.
--- ==============================================================================

local M = {}

local MAX = 2 ^ 53 - 1

-- Set by register().
local helpers, env, Identity, Store, Release

local function fails(message, body)
	local ok, failure = pcall(body)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil,
		"wanted: " .. message .. " got: " .. tostring(failure))
end

--- A fresh decoded copy of the shipped catalogue.
local function catalogue() return env.catalogue() end

--- The shipped catalogue with one change.
local function changed(change)
	local copy = catalogue()
	change(copy, copy.keys[1])
	return copy
end

local function press_entry(changes)
	local entry = { media_id = "media.play_pause", capture = "c", device = "1", app = "App",
		timestamp = "2026-01-02 03:04:05", hold_ms = 10 }
	for key, value in pairs(changes or {}) do entry[key] = value end
	return entry
end

local function row(changes)
	local out = { date = "2026-01-02", app = "App", media_id = "media.play_pause", count = 2, sum_ms = 30, max_ms = 20,
		tap_count = 1, hold_count = 1 }
	for key, value in pairs(changes or {}) do out[key] = value end
	return out
end




-- ================================
-- ================================
-- ======= 1/ Catalogue ===========
-- ================================
-- ================================

local function document_cases()
	helpers.it("(metrics-media) refuses a catalogue of another shape", function()
		local function refused(message, change) fails(message, function() Identity.new(changed(change)) end) end
		fails("Media identity requires an object", function() Identity.new(5) end)
		refused("Undeclared media identity field", function(c) c.extra = 1 end)
		refused("Unsupported media identity catalogue version", function(c) c.schema_version = 2 end)
		refused("Invalid media catalogue description", function(c) c._description = 5 end)
		for _, keys in ipairs({ 5, {} }) do
			refused("Media catalogue requires a nonempty array", function(c) c.keys = keys end)
		end
		for _, key in ipairs({ 1000, 0, 1.5, "x" }) do
			refused("Media catalogue requires a dense array", function(c, first) c.keys[key] = first end)
		end
		refused("Media catalogue row is missing", function(c) c.keys[2] = 5 end)
		refused("Media catalogue row is missing", function(c) c.keys[1] = 5 end)
		helpers.assert_type(Identity.new(changed(function(c) c.keys = { c.keys[1] } end)), "table", "one key")
		helpers.assert_type(Identity.new(changed(function(c) c._description = nil end)), "table")
	end)

	helpers.it("(metrics-media) refuses a key that names something else", function()
		local function refused(message, change)
			fails(message, function() Identity.new(changed(function(c, first) change(first, c) end)) end)
		end
		refused("Undeclared media identity field", function(key) key.extra = 1 end)
		for _, id in ipairs({ 5, "media.X", "xmedia.a_b", "media.a_bX", "media.a" }) do
			refused("Invalid semantic media identity", function(key) key.id = id end)
		end
		for _, label in ipairs({ 5, "sg_actions.X", "xsg_actions.ab", "sg_actions.abX" }) do
			refused("Invalid media identity label", function(key) key.label_key = label end)
		end
		refused("Media identity requires an object", function(key) key.hid = 5 end)
		refused("Undeclared media identity field", function(key) key.hid.extra = 1 end)
		for _, hid in ipairs({ { 11, 5 }, { 12, 0 }, { 12, 65536 }, { 12, 1.5 }, { 12, "5" } }) do
			refused("Invalid consumer media usage", function(key) key.hid = { page = hid[1], usage = hid[2] } end)
		end
		for _, name in ipairs({ 5, "play", "PLAy", "xPLAY", "P" }) do
			refused("Invalid native media name", function(key) key.macos_system = name end)
		end
		for _, code in ipairs({ 0, 768, 1.5, "5" }) do
			refused("Invalid evdev media code", function(key) key.linux_evdev = code end)
		end
		for _, field in ipairs({ "id", "hid", "macos_system", "linux_evdev" }) do
			refused("Duplicate media identity or native mapping", function(key, c) key[field] = c.keys[2][field] end)
		end
		for _, bound in ipairs({ { "usage", 1 }, { "usage", 65535 }, { "evdev", 1 }, { "evdev", 767 } }) do
			local copy = changed(function(_, key)
				if bound[1] == "usage" then key.hid.usage = bound[2] else key.linux_evdev = bound[2] end
			end)
			local policy = Identity.new(copy)
			local found = bound[1] == "usage" and policy.resolve_hid(12, bound[2]) or policy.resolve_evdev(bound[2])
			helpers.assert_eq(found, "media.play_pause", bound[1] .. " " .. bound[2])
		end
	end)

	helpers.it("(metrics-media) resolves each native name and nothing else", function()
		local policy = Identity.new(catalogue())
		for _, key in ipairs(catalogue().keys) do
			helpers.assert_eq(policy.resolve_hid(12, key.hid.usage), key.id)
			helpers.assert_eq(policy.resolve_system_name(key.macos_system), key.id)
			helpers.assert_eq(policy.resolve_evdev(key.linux_evdev), key.id)
			helpers.assert_eq(policy.label_key(key.id), key.label_key)
			helpers.assert_eq(policy.is_known(key.id), true)
			helpers.assert_eq(Store.is_known(key.id), true)
		end
		helpers.assert_nil(policy.resolve_hid(11, 205))
		for _, usage in ipairs({ -1, 205.5, "205", 65536 }) do helpers.assert_nil(policy.resolve_hid(12, usage)) end
		for _, code in ipairs({ -1, 164.5, "164", 768 }) do helpers.assert_nil(policy.resolve_evdev(code)) end
		helpers.assert_nil(policy.resolve_system_name(5))
		helpers.assert_eq({ policy.is_known(5), policy.is_known("media.other") }, { false, false })
		helpers.assert_eq({ Store.is_known(5), Store.is_known("media.other") }, { false, false })
	end)
end




-- ================================
-- ================================
-- ======= 2/ Aggregates ==========
-- ================================
-- ================================

local function event_cases()
	helpers.it("(metrics-media) refuses an event without its identity", function()
		local policy = Identity.new(catalogue())
		local function refused(message, changes, drop)
			local entry = press_entry(changes)
			if drop then entry[drop] = nil end
			fails(message, function() policy.aggregate_press({}, entry) end)
		end
		fails("Media press aggregate requires a bucket", function() policy.aggregate_press(nil, press_entry()) end)
		fails("Unknown semantic media identity", function() policy.aggregate_press({}, 5) end)
		refused("Unknown semantic media identity", { media_id = "media.other" })
		refused("Media identity cannot fabricate a virtual keycode", { keycode = 1 })
		for _, capture in ipairs({ 5, "" }) do refused("Media event requires capture ownership", { capture = capture }) end
		for _, device in ipairs({ 5, "", "0", "1a", "x1", "184467440737095516150", "18446744073709551616" }) do
			refused("Media event requires an exact device identifier", { device = device })
		end
		for _, device in ipairs({ "1", "18446744073709551615", "9999999999999999999" }) do
			helpers.assert_eq(policy.aggregate_press({}, press_entry({ device = device })).count, 1, device)
		end
		for _, app in ipairs({ 5, "" }) do refused("Media event requires its captured application", { app = app }) end
		for _, timestamp in ipairs({ 5, "2026-01-02", "x2026-01-02 03" }) do
			refused("Media event requires its captured timestamp", { timestamp = timestamp })
		end
		refused("Media event requires its captured timestamp", nil, "timestamp")
	end)

	helpers.it("(metrics-media) counts one press per day, application and key", function()
		local policy, bucket = Identity.new(catalogue()), {}
		policy.aggregate_press(bucket, press_entry())
		local first = policy.aggregate_press(bucket, press_entry())
		helpers.assert_eq(first, { date = "2026-01-02", app = "App", media_id = "media.play_pause", count = 2 })
		policy.aggregate_press(bucket, press_entry({ timestamp = "2026-01-03 00:00:00" }))
		policy.aggregate_press(bucket, press_entry({ app = "Other" }))
		policy.aggregate_press(bucket, press_entry({ media_id = "media.next_track" }))
		local rows = 0
		for _ in pairs(bucket) do rows = rows + 1 end
		helpers.assert_eq(rows, 4)
		for _, bad in ipairs({ { date = "x" }, { app = "x" }, { media_id = "x" }, { count = MAX }, { count = -1 } }) do
			local broken = { date = "2026-01-02", app = "App", media_id = "media.play_pause", count = 1 }
			for key, value in pairs(bad) do broken[key] = value end
			fails("Invalid media press aggregate", function()
				policy.aggregate_press({ ["2026-01-02\1App\1media.play_pause"] = broken }, press_entry())
			end)
		end
		fails("Invalid media press aggregate", function()
			policy.aggregate_press({ ["2026-01-02\1App\1media.play_pause"] = 5 }, press_entry())
		end)
		local full = { date = "2026-01-02", app = "App", media_id = "media.play_pause", count = MAX - 1 }
		helpers.assert_eq(policy.aggregate_press({ ["2026-01-02\1App\1media.play_pause"] = full }, press_entry()).count, MAX)
	end)
end

local function hold_cases()
	helpers.it("(metrics-media) adds each hold to its row and refuses a broken one", function()
		local policy, bucket = Identity.new(catalogue()), {}
		policy.aggregate_hold(bucket, press_entry({ hold_ms = 20 }), 15)
		helpers.assert_eq(policy.aggregate_hold(bucket, press_entry({ hold_ms = 10 }), 15), row())
		helpers.assert_eq(policy.aggregate_hold({}, press_entry({ hold_ms = 0 }), 15),
			row({ count = 1, sum_ms = 0, max_ms = 0, tap_count = 1, hold_count = 0 }))
		fails("Media hold aggregate requires a bucket", function() policy.aggregate_hold(nil, press_entry(), 1) end)
		for _, threshold in ipairs({ -1, 1.5, Release.MAX_HOLD_MS * 2 }) do
			fails("Invalid media tap threshold", function() policy.aggregate_hold({}, press_entry(), threshold) end)
		end
		local function into(existing)
			return policy.aggregate_hold({ ["2026-01-02\1App\1media.play_pause"] = existing }, press_entry(), 15)
		end
		for _, bad in ipairs({ { date = "x" }, { app = "x" }, { media_id = "x" } }) do
			fails("Invalid media hold identity", function() into(row(bad)) end)
		end
		fails("Invalid media hold identity", function() into(5) end)
		for _, name in ipairs({ "count", "tap_count", "hold_count" }) do
			fails("Invalid media hold counter", function() into(row({ [name] = MAX })) end)
		end
		fails("Invalid media hold duration aggregate", function() into(row({ sum_ms = MAX - 9 })) end)
		fails("Invalid media hold duration aggregate", function() into(row({ max_ms = Release.MAX_HOLD_MS * 2 })) end)
		for _, bad in ipairs({ { tap_count = 2 }, { sum_ms = 19 } }) do
			fails("Inconsistent media hold aggregate", function() into(row(bad)) end)
		end
		helpers.assert_eq(into(row({ sum_ms = MAX - 10 })).sum_ms, MAX)
		helpers.assert_eq(into(row({ sum_ms = 20 })).sum_ms, 30, "a sum equal to its longest hold")
		helpers.assert_eq(into(row({ count = MAX - 1, tap_count = MAX - 2, hold_count = 1 })).count, MAX)
	end)
end




-- ================================
-- ================================
-- ======= 3/ Store ===============
-- ================================
-- ================================

local function row_cases()
	helpers.it("(metrics-media) plans no SQL for a row it cannot trust", function()
		local function refused(plan, message, changes) fails(message, function() plan("dev", row(changes)) end) end
		for _, plan in ipairs({ Store.press_sql, Store.hold_sql }) do
			fails("Unsupported stored media identity", function() plan("dev", 5) end)
			refused(plan, "Unsupported stored media identity", { media_id = "media.other" })
			refused(plan, "Stored media cannot fabricate a keyboard position", { keycode = 1 })
			refused(plan, "Stored media cannot fabricate a keyboard position", { scancode = 1 })
			for _, date in ipairs({ 5, "x2026-01-02", "2026-01-02x" }) do refused(plan, "Invalid media date", { date = date }) end
			for _, app in ipairs({ 5, "" }) do refused(plan, "Invalid media application", { app = app }) end
			for _, device in ipairs({ 5, "" }) do
				fails("Media SQL requires nonempty text", function() plan(device, row()) end)
			end
		end
		for _, count in ipairs({ 0, 1.5, MAX + 2, "1" }) do
			refused(Store.press_sql, "Invalid media press counter", { count = count })
		end
		for _, bad in ipairs({ { count = 0 }, { sum_ms = -1 }, { sum_ms = MAX + 2 }, { max_ms = -1 },
			{ max_ms = Release.MAX_HOLD_MS * 2 } }) do
			refused(Store.hold_sql, "Invalid media hold counters", bad)
		end
		for _, bad in ipairs({ { tap_count = -1 }, { hold_count = -1 }, { tap_count = 2 }, { sum_ms = 19 },
			{ tap_count = 1.5, hold_count = 0.5 } }) do
			refused(Store.hold_sql, "Inconsistent media hold counters", bad)
		end
		for _, good in ipairs({ { count = 1, tap_count = 0, hold_count = 1 }, { count = 1, tap_count = 1, hold_count = 0 },
			{ sum_ms = 0, max_ms = 0 }, { sum_ms = MAX }, { sum_ms = 20 }, { max_ms = Release.MAX_HOLD_MS, sum_ms = MAX },
			{ count = MAX, tap_count = MAX - 1 } }) do
			helpers.assert_type(Store.hold_sql("dev", row(good)), "string")
		end
		helpers.assert_type(Store.press_sql("dev", row({ count = 1 })), "string")
		helpers.assert_type(Store.press_sql("dev", row({ count = MAX })), "string")
	end)

	helpers.it("(metrics-media) writes text as bytes and counts as whole numbers", function()
		local function hex(value) return "CAST(X\x27" .. value:gsub(".", function(b) return string.format("%02x", b:byte()) end)
			.. "\x27 AS TEXT)" end
		local keys = table.concat({ hex("d\0\n"), hex("2026-01-02"), hex("App"), hex("media.play_pause") }, ",")
		helpers.assert_eq(Store.press_sql("d\0\n", row()),
			"INSERT INTO ngram_media_keys (device_id,date,app,media_id,c) VALUES (" .. keys
			.. ",2) ON CONFLICT(device_id,date,app,media_id) DO UPDATE SET c=c+excluded.c;")
		local sql = Store.hold_sql("d\0\n", row())
		helpers.assert_true(sql:find("VALUES (" .. keys .. ",30,2,20,1,1) ", 1, true) ~= nil, sql)
		helpers.assert_eq(Store.project_press({ date = "2026-01-02", app = "App", media_id = "media.play_pause", c = 7 }), 7)
		helpers.assert_eq(Store.project_hold(row()), { s = 30, n = 2, m = 20, tap = 1, hold = 1 })
		fails("Inconsistent media hold counters", function() Store.project_hold(row({ tap_count = 2 })) end)
		fails("Invalid media press counter", function()
			Store.project_press({ date = "2026-01-02", app = "App", media_id = "media.play_pause" })
		end)
	end)
end

local function flush_cases()
	helpers.it("(metrics-media) keeps every row the writer did not accept", function()
		for _, answer in ipairs({ true, false, 1 }) do
			local batch = { media_ngram = { a = row() }, media_hold = { b = row() } }
			local sent = {}
			local drained = Store.flush(batch, "dev", function(sql)
				sent[#sent + 1] = sql
				return answer
			end)
			local kept = answer ~= true
			helpers.assert_eq(drained, not kept)
			helpers.assert_eq({ #sent, next(batch.media_ngram) ~= nil, next(batch.media_hold) ~= nil }, { 2, kept, kept })
		end
		local function nothing() end
		fails("Media flush requires batch and native executor", function() Store.flush(nil, "dev", nothing) end)
		fails("Media flush requires batch and native executor", function() Store.flush({}, "dev") end)
		fails("Media flush requires separate media buckets", function() Store.flush({ media_hold = {} }, "dev", nothing) end)
		fails("Media flush requires separate media buckets", function() Store.flush({ media_ngram = {} }, "dev", nothing) end)
	end)

	helpers.it("(metrics-media) admits only the complete five-key catalogue", function()
		helpers.assert_eq(Store.policy(catalogue()).resolve_evdev(164), "media.play_pause")
		fails("Media persistence requires the complete five-key catalogue",
			function() Store.policy(changed(function(c) c.keys[5] = nil end)) end)
		fails("Unsupported catalogue media persistence identity",
			function() Store.policy(changed(function(_, key) key.id = "media.other" end)) end)
		local transaction = Store.schema_transaction("CREATE TABLE a(b);")
		helpers.assert_eq(transaction, "BEGIN;\nCREATE TABLE a(b);\nCOMMIT;")
		for _, schema in ipairs({ 5, "  " }) do
			fails("Media schema source is unavailable", function() Store.schema_transaction(schema) end)
		end
	end)

	helpers.it("(metrics-media) stores a raw event with its release duration only", function()
		local seen
		local function encode(value) seen = value return "{}" end
		local entry = press_entry({ action = "physical_media_press" })
		local sql = Store.raw_sql("dev", 1, entry, encode)
		helpers.assert_eq(seen, { capture = "c", device = "1", app = "App", media_id = "media.play_pause" })
		helpers.assert_true(sql:find("INSERT INTO events_system (device_id,id,ts,date,action,metadata_json) VALUES (", 1, true) == 1)
		helpers.assert_true(sql:find(",1,CAST(", 1, true) ~= nil, sql)
		entry.action = "physical_media_release"
		Store.raw_sql("dev", MAX, entry, encode)
		helpers.assert_eq(seen.hold_ms, 10)
		for _, id in ipairs({ 0, 1.5, MAX + 2 }) do
			fails("Invalid media raw event identifier", function() Store.raw_sql("dev", id, entry, encode) end)
		end
		fails("Media raw metadata encoding failed", function() Store.raw_sql("dev", 1, entry, function() return nil end) end)
		entry.media_id = "media.other"
		fails("Unsupported raw media identity", function() Store.raw_sql("dev", 1, entry, encode) end)
		entry.action = "other"
		fails("Invalid media raw action", function() Store.raw_sql("dev", 1, entry, encode) end)
	end)
end

local function replay_cases()
	helpers.it("(metrics-media) replays raw actions into their own buckets", function()
		local policy = Store.policy(catalogue())
		local batch = { media_ngram = {}, media_hold = {} }
		Store.replay(policy, batch, { press_entry({ action = "physical_media_press" }),
			press_entry({ action = "physical_media_release", hold_ms = 5 }) }, 5)
		local _, counted = next(batch.media_ngram)
		local _, held = next(batch.media_hold)
		helpers.assert_eq({ counted.count, held.count, held.tap_count }, { 1, 1, 1 })
		local function refused(message, entries, threshold)
			fails(message, function() Store.replay(policy, batch, entries, threshold or 5) end)
		end
		refused("Media replay requires an event array", 5)
		for _, threshold in ipairs({ -1, Release.MAX_HOLD_MS * 2 }) do
			refused("Invalid media replay tap threshold", {}, threshold)
		end
		Store.replay(policy, batch, {}, 0)
		for _, key in ipairs({ 0, 2, "x" }) do
			refused("Media replay requires a dense event array", { [key] = press_entry() })
		end
		refused("Media replay event is missing", { 5 })
		refused("Unsupported replay media identity", { press_entry({ media_id = "media.other" }) })
		refused("Media replay cannot fabricate a scan code", { press_entry({ scancode = 1 }) })
		refused("Unsupported replay media action", { press_entry({ action = "other" }) })
	end)

	helpers.it("(metrics-media) rebuilds one partition within the tap threshold", function()
		local sql = Store.rebuild_sql("dev", Release.MAX_HOLD_MS)
		helpers.assert_true(sql:find("<=9223372036854 THEN 1", 1, true) ~= nil, sql)
		helpers.assert_type(Store.rebuild_sql("dev", 0), "string")
		for _, threshold in ipairs({ -1, 1.5, Release.MAX_HOLD_MS * 2 }) do
			fails("Invalid media rebuild tap threshold", function() Store.rebuild_sql("dev", threshold) end)
		end
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { catalogue = function() -> a fresh decoded metrics_media_keys.json }
function M.register(test_helpers, test_env)
	helpers, env = test_helpers, test_env
	Identity = require("metrics.engine.media.identity")
	Store = require("metrics.engine.media.store")
	Release = require("metrics.engine.capture.physical_release")
	helpers.describe("media identity and store rules (metrics-media)", function()
		document_cases()
		event_cases()
		hold_cases()
		row_cases()
		flush_cases()
		replay_cases()
	end)
end

return M
