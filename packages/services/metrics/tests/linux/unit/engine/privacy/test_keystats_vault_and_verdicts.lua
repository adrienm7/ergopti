--- tests/unit/metrics/engine/privacy/test_keystats_vault_and_verdicts.lua

--- ==============================================================================
--- MODULE: Keystats Vault Upkeep and Field Verdicts (Linux)
--- DESCRIPTION:
--- When the collector lets the text already stored be sealed or exported, and
--- which news of a field or filter ends the context a touchpad press was begun
--- in. Also what the disabling of the statistics removes and resets.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Json = require("core.text.engine.json")

local APP, OTHER, PAD = "editor", "mail", "pad"

--- Runs a body with members of modules replaced by recorders.
--- @return table calls Name to count.
local function spying(list, body)
	local calls, restore = {}, {}
	for _, entry in ipairs(list) do
		local owner, name, label = require(entry[1]), entry[2], entry[3] or entry[2]
		local previous = owner[name]
		calls[label] = 0
		owner[name] = function(...)
			calls[label] = calls[label] + 1
			calls[label .. ":last"] = ...
			return entry[4]
		end
		restore[#restore + 1] = function() owner[name] = previous end
	end
	local ok, failure = pcall(body, calls)
	for _, undo in ipairs(restore) do undo() end
	if not ok then error(failure, 0) end
	return calls
end

local VAULT, MIGRATION = "metrics.engine.privacy.vault_pass", "metrics.engine.privacy.text_migration"
local LEDGER = "metrics.engine.journal.device_ledger"
local UPKEEP = {
	{ MIGRATION, "cancel" }, { MIGRATION, "start", "start", true }, { MIGRATION, "pump", "migrate" },
	{ MIGRATION, "get_progress", "progress", "progress" }, { VAULT, "request" }, { VAULT, "retry" },
	{ VAULT, "is_sealed", "sealed", true }, { LEDGER, "pump", "export" }, { LEDGER, "vault_opened" },
}

helpers.describe("keystats drives the upkeep of the stored text", function()
	World.it("seals, migrates and exports between writes, on this device's rows", function(w)
		-- A flush names this device: an earlier test may have given it an identity.
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_true(type(w.device) == "string" and w.device ~= "")
		local ticks = 0
		local Transfer = require("metrics.engine.transfer.host")
		local service = Transfer.service
		Transfer.service = function() return { keeper = { tick = function() ticks = ticks + 1 end } } end
		local ok, failure = pcall(spying, UPKEEP, function(calls)
			helpers.assert_eq(w.kl.migrate_stored_text(), true)
			helpers.assert_eq({ calls.cancel, calls.start }, { 1, 1 })
			helpers.assert_eq(calls["start:last"], w.device)
			w.kl.pump_migration()
			helpers.assert_eq({ calls.retry, calls.migrate, ticks }, { 1, 1, 1 })
			w.kl.pump_ledger()
			helpers.assert_eq(calls.export, 1)
			w.kl.vault_opened()
			helpers.assert_eq({ calls.request, calls.vault_opened }, { 1, 1 })
			helpers.assert_eq(w.kl.get_migration_progress(), "progress")
			w.kl.cancel_migration()
			helpers.assert_eq(calls.cancel, 2)
			helpers.assert_eq(w.kl.is_vault_sealed(), true)
		end)
		Transfer.service = service
		if not ok then error(failure, 0) end
	end)

	World.it("touches nothing while a write is owed", function(w)
		spying(UPKEEP, function(calls)
			w.mode = "hold"
			w.type(APP, "a")
			w.kl.flush()
			helpers.assert_eq(w.kl.migrate_stored_text(), false)
			w.kl.pump_migration()
			w.kl.pump_ledger()
			helpers.assert_eq({ calls.start, calls.retry, calls.migrate, calls.export }, { 0, 0, 0, 0 })
		end)
	end)

	World.it("touches nothing without a database", function(w)
		spying(UPKEEP, function(calls)
			helpers.assert_eq(w.kl.migrate_stored_text(), false)
			w.kl.pump_migration()
			w.kl.pump_ledger()
			helpers.assert_eq({ calls.start, calls.retry, calls.migrate, calls.export }, { 0, 0, 0, 0 })
			helpers.assert_eq(w.kl.is_vault_sealed(), false)
		end)
	end, { writer = { open_db = function() return false, "sqlite_unavailable" end,
		is_available = function() return false end } })

	World.it("starts no sealing while a settings change owns the preferences", function(w)
		spying(UPKEEP, function(calls)
			spying({ { "metrics.engine.preferences", "admit", "admit", false } }, function()
				helpers.assert_eq(w.kl.migrate_stored_text(), false)
			end)
			helpers.assert_eq({ calls.cancel, calls.start }, { 0, 0 })
		end)
	end)

	World.it("exports no more once stopping", function(w)
		spying(UPKEEP, function(calls)
			w.kl.stop()
			w.kl.pump_ledger()
			helpers.assert_eq(w.kl.migrate_stored_text(), false)
			helpers.assert_eq({ calls.export, calls.start }, { 0, 0 })
		end)
	end)

end)

helpers.describe("keystats once the statistics are turned off", function()
	World.it("removes the files of a stopped job when the statistics are turned off", function(w)
		spying({ { "metrics.engine.left_files", "sweep", "sweep", true } }, function(calls)
			w.kl.set_enabled(true)
			helpers.assert_eq(calls.sweep, 0)
			w.kl.set_enabled(false)
			helpers.assert_eq(calls.sweep, 1)
			helpers.assert_eq(calls["sweep:last"].store, w.db_path)
			local configuration = w.kl.configuration_snapshot()
			configuration.enabled = true
			w.kl.apply_configuration(configuration)
			helpers.assert_eq(calls.sweep, 1)
			configuration.enabled = false
			w.kl.apply_configuration(configuration)
			helpers.assert_eq(calls.sweep, 2)
		end)
	end)

	World.it("shows no live speed once the statistics are off", function(w)
		for _ = 1, 30 do w.kl.on_keydown("a", w.advance(200), APP) end
		w.kl.set_enabled(false)
		helpers.assert_eq(w.kl.get_live_stats(w.now).wpm, 0)
	end)
end)

helpers.describe("keystats ends a touch's context at real news of the field only", function()
	--- Lands a finger in the editor, delivers the news, moves to the mail and
	--- presses the clickpad; answers which application was credited.
	local function pressed_in(w, news)
		w.kl.bind_touchpads(function() return { path = "/dev/pad", name = "pad", units_x = 30, units_y = 30 } end,
			function() return { known = true, enabled = true, map = "lrm", source = "test" } end,
			function() return w.now end)
		w.kl.on_app_focus(APP, w.advance(10))
		w.kl.record_pointer("contact", 330, 1, PAD)
		news(w.kl)
		w.kl.on_app_focus(OTHER, w.advance(10))
		w.kl.record_pointer("press", 272, 1, PAD)
		w.kl.flush()
		local row = w.raw("typing")[1]
		return row and row.mouse_clicks == 1 and row.app or nil
	end

	for label, news in pairs({
		["no news"] = function() end,
		["a withdrawal that carries none"] = function(kl) kl.set_secure_field(false, false) end,
	}) do
		World.it("keeps the press where the touch began after " .. label, function(w)
			helpers.assert_eq(pressed_in(w, news), APP)
		end)
	end

	for label, news in pairs({
		["a field read"] = function(kl) kl.set_secure_field(false, true) end,
		["another withdrawal"] = function(kl) kl.set_secure_field(false) end,
		["a private window verdict"] = function(kl) kl.set_private_window(false) end,
		["the private filter being set"] = function(kl) kl.set_private_filter_enabled(true) end,
		["the secure filter being set"] = function(kl) kl.set_secure_filter_enabled(true) end,
	}) do
		World.it("counts the press where it happens after " .. label, function(w)
			helpers.assert_eq(pressed_in(w, news), OTHER)
		end)
	end
end)

helpers.describe("keystats records and ranges at their edges", function()
	World.it("records open sessions in the order of their applications", function(w)
		local apps = { "m", "c", "x", "a", "k", "b" }
		for _, app in ipairs(apps) do w.type(app, "ab") end
		w.kl.flush()
		local order = {}
		for _, record in ipairs(Json.decode(w.upserts("open_walk")[1][1])) do order[#order + 1] = record.app end
		helpers.assert_eq(order, { "a", "b", "c", "k", "m", "x" })
	end)

	World.it("exports physical keys as an object, even codes that read as an array", function(w)
		w.kl.record_physical_key(APP, 1, w.advance(10))
		w.kl.record_physical_key(APP, 2, w.advance(10))
		local text = w.kl.export_json()
		helpers.assert_true(text:find('"physical_scancodes":{', 1, true) ~= nil, text)
	end)

	World.it("takes a selection of empty names for no selection", function(w)
		w.type(APP, "a")
		helpers.assert_eq(w.kl.get_range_payload(nil, nil, { "", 4 }).today[APP].c.a.c, 1)
	end)
end)
