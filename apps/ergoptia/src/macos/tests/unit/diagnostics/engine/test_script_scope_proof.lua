--- tests/unit/diagnostics/engine/test_script_scope_proof.lua

--- The Script-scope proof may only report complete when the real participant
--- applied, reverted and left no alias, file or runtime view behind.
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local world_of = require("tests.support.diagnostics.script_scope_world")

local NONCE = "0123456789abcdef0123456789abcdef"

local function run(options, callback)
	world_of.scope(options or {}, function(world, probe)
		callback(world, probe)
	end)
end

--- Runs the probe and returns the receipt it published.
local function receipt(options, inspect)
	local found
	run(options, function(world, probe)
		helpers.assert_eq(probe.run("/private/receipt", "/private/source.toml", NONCE), NONCE)
		found = Json.decode(world.files["/private/receipt"])
		if inspect then inspect(world, found) end
	end)
	return found
end

--- The receipt is incomplete and names the given reason.
local function refused(options, fragment)
	local found = receipt(options)
	helpers.assert_eq(found.complete, false, fragment)
	local reasons = table.concat(found.errors, "\n")
	helpers.assert_true(reasons:find(fragment, 1, true) ~= nil, reasons)
	return found
end

local FLAGS = { "sdk_void_set", "sdk_readback", "sdk_clear", "participant_applied",
	"participant_reverted", "source_restored", "native_aliases_restored", "runtime_restored" }

helpers.describe("native Script-scope proof receipt", function()
	helpers.it("proves apply and revert and names everything it touched", function()
		receipt(nil, function(world, found)
			helpers.assert_eq(found.complete, true, table.concat(found.errors, "\n"))
			for _, flag in ipairs(FLAGS) do helpers.assert_eq(found[flag], true, flag) end
			helpers.assert_eq(found.errors, {})
			helpers.assert_eq({ found.schema_version, found.contract, found.nonce, found.pid },
				{ 1, "script.scope-native", NONCE, 7001 })
			helpers.assert_eq({ found.executable, found.bundle_id, found.version },
				{ "/private/Hammerspoon", "org.hammerspoon.Hammerspoon", "1.1.1" })
			helpers.assert_eq(#found.aliases, #world_of.FIELDS)
			local row = found.aliases[1]
			helpers.assert_eq(row.alias, "scope_probe." .. NONCE .. ".alias_1")
			helpers.assert_eq(row.key, "ergopti." .. row.alias)
			helpers.assert_eq(row.publication, { present = true, value = "de" })
			helpers.assert_eq(found.runtime_views.before, found.runtime_views.restored)
			helpers.assert_eq(found.runtime_views.applied.locale, "de")
			helpers.assert_eq(next(world.settings), nil, "Nothing may stay in the native settings")
			helpers.assert_eq(_G[world_of.KEY], nil)
			helpers.assert_eq(world.released, 1)
		end)
	end)

	helpers.it("claims the exact keys before the first effect", function()
		receipt(nil, function(world)
			local claim = Json.decode(world.files["/private/source.toml.settings-claim.json"])
			helpers.assert_eq(claim.contract, "script.scope-claim")
			helpers.assert_eq(claim.nonce, NONCE)
			helpers.assert_eq(#claim.entries, #world_of.FIELDS + 1)
			helpers.assert_eq(claim.entries[1], { key = "ergopti.scope_probe." .. NONCE .. ".sdk_primitive",
				before = { present = false }, allowed_values = { NONCE } })
			helpers.assert_eq(claim.entries[2].allowed_values, { "de" })
			helpers.assert_eq(claim.entries[2].before, { present = false })
			helpers.assert_eq(world.injected, "en", "The native locale owner is initialized first")
			helpers.assert_eq(world.files["/private/receipt"]:sub(-2), "}\n")
			helpers.assert_eq(world.effects_before_claim, 0)
		end)
	end)

	helpers.it("compares the neutral stored locale with the system language", function()
		local found = receipt({ locale_value = "" })
		helpers.assert_eq(found.complete, true, table.concat(found.errors, "\n"))
	end)

	helpers.it("accepts a single declared alias", function()
		local found = receipt({ only = "error_dialog" })
		helpers.assert_eq(found.complete, true, table.concat(found.errors, "\n"))
	end)

	helpers.it("takes a deleted row's value from the declared default", function()
		local found = receipt({ deleted_field = "error_dialog" })
		helpers.assert_eq(found.complete, true, table.concat(found.errors, "\n"))
		helpers.assert_eq(found.aliases[3].publication, { present = true, value = true })
	end)
end)

helpers.describe("native Script-scope proof arguments", function()
	helpers.it("refuses unusable paths and nonces before owning anything", function()
		local good = { "/private/receipt", "/private/source.toml", NONCE }
		local cases = { { 1, "" }, { 1, 5 }, { 1, "a\0b" }, { 2, "" }, { 2, 5 }, { 2, "/private/receipt" },
			{ 2, "a\0b" }, { 1, "\0ab" }, { 2, "\0ab" }, { 3, 5 }, { 3, "abc" }, { 3, string.rep("G", 32) }, { 3, string.rep("a", 33) } }
		for _, case in ipairs(cases) do
			run({}, function(_, probe)
				local arguments = { good[1], good[2], good[3] }
				arguments[case[1]] = case[2]
				local ok, detail = pcall(probe.run, table.unpack(arguments))
				helpers.assert_eq(ok, false)
				if case[1] == 3 then helpers.assert_true(tostring(detail):find("Invalid native Script probe nonce", 1, true) ~= nil) end
				helpers.assert_eq(_G[world_of.KEY], nil)
			end)
		end
	end)

	helpers.it("refuses a second participant and keeps a failed owner", function()
		run({ source_exists = true }, function(_, probe)
			probe.run("/private/receipt", "/private/source.toml", NONCE)
			helpers.assert_true(_G[world_of.KEY] ~= nil)
			local ok, detail = pcall(probe.run, "/private/receipt2", "/private/source2", NONCE)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("already owns its participant", 1, true) ~= nil)
		end)
	end)

	helpers.it("raises when its own receipt cannot be published or read back", function()
		for fault, fragment in pairs({ publish_refused = "Diagnostic publication refused",
			cleanup_pending = "publication cleanup remains pending", readback = "receipt readback differs",
			readback_status = "receipt readback differs" }) do
			run({ fault = fault, fault_path = "/private/receipt" }, function(_, probe)
				local ok, detail = pcall(probe.run, "/private/receipt", "/private/source.toml", NONCE)
				helpers.assert_eq(ok, false, fault)
				helpers.assert_true(tostring(detail):find(fragment, 1, true) ~= nil, tostring(detail))
			end)
		end
	end)
end)

helpers.describe("native Script-scope proof refusals", function()
	helpers.it("refuses a session that already holds the product driver or the private source", function()
		refused({ managed = "hotstrings.engine.expander" }, "must not own this standalone native probe")
		refused({ managed = "menu.ui" }, "must not own this standalone native probe")
		refused({ source_exists = true }, "must initially be absent")
		local replaced = refused({ replaced_provider = true }, "Native settings provider differs")
		helpers.assert_eq(#replaced.errors, 1, "Nothing was attempted, so nothing may need cleaning")
	end)

	helpers.it("publishes every unproven flag as false after an early refusal", function()
		local found = refused({ managed = "menu.ui" }, "must not own")
		for _, flag in ipairs(FLAGS) do
			helpers.assert_eq(found[flag], flag == "source_restored", flag)
		end
		helpers.assert_eq(#found.errors, 1)
		local unread = refused({ managed = "menu.ui", source_read_raises_twice = true }, "must not own")
		helpers.assert_eq(unread.source_restored, false, "An unread source is not a restored one")
		helpers.assert_eq(unread.native_aliases_restored, false)
	end)

	helpers.it("claims no restoration when its claim was never published", function()
		run({ fault = "publish_refused", fault_path = "/private/source.toml.settings-claim.json" }, function(world, probe)
			probe.run("/private/receipt", "/private/source.toml", NONCE)
			local found = Json.decode(world.files["/private/receipt"])
			helpers.assert_eq(found.native_aliases_restored, false)
			helpers.assert_eq(found.complete, false)
		end)
	end)
end)

helpers.describe("native Script-scope proof views", function()
	helpers.it("refuses native views that are not declared values", function()
		for _, case in ipairs({
			{ { bad = { get_locale = "" } }, "assertion failed" },
			{ { bad = { get_locale = string.rep("a", 65) } }, "assertion failed" },
			{ { bad = { get_locale = 5 } }, "assertion failed" },
			{ { bad = { current_locale = "de" } }, "Native locale getters disagree" },
			{ { bad = { log_level = "2" } }, "assertion failed" },
			{ { bad = { log_level = 0 / 0 } }, "assertion failed" },
			{ { bad = { log_level = 99 } }, "not declared scalars" },
			{ { bad = { is_enabled = "yes" } }, "not declared scalars" },
			{ { bad = { confirm_quit = 1 } }, "not declared scalars" },
			{ { bad = { dock_icon = "no" } }, "not declared scalars" },
			{ { bad = { reading_font = "" } }, "not a declared scalar" },
			{ { bad = { reading_font = 3 } }, "not a declared scalar" },
			{ { bad = { reading_spacing = string.rep("a", 65) } }, "not a declared scalar" },
		}) do
			local found = refused(case[1], case[2])
			helpers.assert_eq(#found.errors, 1, "An unread view must not be compared again")
			helpers.assert_eq(found.runtime_views.before, nil)
		end
	end)

	helpers.it("refuses an infinite log level even when it is declared", function()
		for _, extreme in ipairs({ math.huge, -math.huge }) do
			local found = refused({ bad = { log_level = extreme }, levels = extreme }, "assertion failed")
			helpers.assert_eq(found.runtime_views.before, nil)
		end
	end)

	helpers.it("accepts views at the edges of their declared length", function()
		for _, views in ipairs({
			{ reading_font = string.rep("a", 64), reading_spacing = "b" },
			{ locale = "a" }, { locale = string.rep("a", 64) },
		}) do
			local found = receipt({ bad = views, keep = true })
			helpers.assert_eq(found.complete, true, table.concat(found.errors, "\n"))
		end
	end)
end)

helpers.describe("native Script-scope proof settings", function()
	helpers.it("refuses a runtime view that does not show the published value", function()
		for _, field in ipairs(world_of.FIELDS) do
			local found = refused({ ignores = field }, "assertion failed")
			helpers.assert_eq(found.participant_applied, true, field)
			helpers.assert_eq(found.participant_reverted, true, field)
		end
		refused({ unknown_provider = true }, "no diagnostic getter")
		refused({ alias_mismatch = true }, "Actual native alias publication differs")
	end)

	helpers.it("refuses keys that already exist and names the foreign successor", function()
		refused({ preset = { "ergopti.scope_probe." .. NONCE .. ".sdk_primitive" } }, "primitive key already exists")
		refused({ preset = { "ergopti.scope_probe." .. NONCE .. ".alias_2" } }, "alias already exists")
		refused({ successor_at_claim = true }, "acquired a foreign successor")
		refused({ replaced_after_claim = true }, "provider changed after claim publication")
		refused({ no_paths = true }, "alias metadata unavailable")
	end)

	helpers.it("refuses a settings SDK that does not answer as expected", function()
		for fault, expected in pairs({
			set_returns = "void setter or exact readback differs",
			set_loses = "void setter or exact readback differs",
			clear_answers_nil = "did not return its Boolean receipt",
			clear_keeps = "did not return its Boolean receipt",
		}) do
			local found = refused({ sdk = fault }, expected)
			helpers.assert_eq(found.complete, false, fault)
		end
	end)

	helpers.it("preserves a foreign primitive successor", function()
		run({ sdk = "foreign_successor" }, function(world, probe)
			probe.run("/private/receipt", "/private/source.toml", NONCE)
			local found = Json.decode(world.files["/private/receipt"])
			local reasons = table.concat(found.errors, "\n")
			helpers.assert_true(reasons:find("Foreign primitive successor preserved", 1, true) ~= nil, reasons)
			helpers.assert_eq(world.settings["ergopti.scope_probe." .. NONCE .. ".sdk_primitive"], "foreign")
			helpers.assert_eq(found.native_aliases_restored, false)
		end)
	end)

	helpers.it("refuses a preference source that does not classify as absent", function()
		refused({ loaded = "ok" }, "private source classification differs")
	end)
end)

helpers.describe("native Script-scope proof participant failures", function()
	helpers.it("refuses a participant that does not apply, revert or release", function()
		local unapplied = refused({ participant = { apply = false } }, "publication refused")
		helpers.assert_eq(unapplied.participant_reverted, false, "Nothing applied, nothing reverted")
		helpers.assert_eq(#unapplied.errors, 1)
		refused({ participant = { pending_after_apply = true } }, "publication refused")
		refused({ participant = { revert = false } }, "inverse refused")
		refused({ participant = { release = false } }, "finalization refused")
		refused({ participant = { pending_after_revert = true } }, "inverse refused")
		refused({ participant = { pending_after_release = true } }, "finalization refused")
		refused({ participant = { admission_dirty = true } }, "changed before participant admission")
	end)

	helpers.it("retries the participant's own compensation and releases it", function()
		local seen
		run({ participant = { pending_after_apply = true } }, function(world, probe)
			probe.run("/private/receipt", "/private/source.toml", NONCE)
			seen = world
		end)
		helpers.assert_eq(seen.retried, 1)
		helpers.assert_eq(seen.released, 1)
		helpers.assert_eq(next(seen.settings), nil)
	end)

	helpers.it("reports a compensation that stays pending", function()
		refused({ participant = { pending_after_apply = true, retry = false } }, "compensation remains pending")
		refused({ participant = { apply = false, release = false } }, "cleanup remains pending")
		refused({ participant = { revert = false, keeps_values = true } }, "retained inverse refused")
	end)

	helpers.it("treats an already restored state as reverted without reverting twice", function()
		local found = receipt({ participant = { revert_raises_first = true } }, function(world)
			helpers.assert_eq(world.reverts, 1)
		end)
		helpers.assert_eq(found.participant_reverted, true)
		helpers.assert_eq(found.complete, false)
	end)

	helpers.it("does not revert again once the participant acknowledged its inverse", function()
		receipt({ participant = { release = false, view_left = true } }, function(world)
			helpers.assert_eq(world.reverts, 1)
		end)
	end)
end)

helpers.describe("native Script-scope proof restoration", function()
	helpers.it("is incomplete when one runtime view is not back", function()
		for _, field in ipairs(world_of.FIELDS) do
			local found = receipt({ participant = { view_left = field } })
			helpers.assert_eq(found.errors, {}, field)
			helpers.assert_eq(found.participant_reverted, true, field)
			helpers.assert_eq(found.runtime_restored, false, field)
			helpers.assert_eq(found.complete, false, field)
		end
	end)

	helpers.it("reports a final observation that fails", function()
		local found = refused({ getters_fail_once_released = true }, "independent getter exception")
		helpers.assert_eq(found.runtime_restored, false)
	end)

	helpers.it("does not count an unrestored state as reverted", function()
		for _, left in ipairs({ { source_left = true }, { alias_left = true }, { view_left = true } }) do
			left.revert_raises_first = true
			left.revert = false
			local found = refused({ participant = left }, "retained inverse refused")
			helpers.assert_eq(found.participant_reverted, false)
		end
	end)

	helpers.it("removes its own primitive if it came back, and refuses a removal it cannot confirm", function()
		local removed = receipt({ participant = { primitive_returns = NONCE } }, function(world)
			helpers.assert_eq(next(world.settings), nil)
		end)
		helpers.assert_eq(removed.complete, true, table.concat(removed.errors, "\n"))
		for _, case in ipairs({
			{ sdk = "clear_answers_nil" }, { sdk = "clear_keeps" }, { provider_changes_on_clear = true },
		}) do
			case.participant = { primitive_returns = NONCE }
			local found = refused(case, case.sdk and "did not return its Boolean receipt" or "Native primitive cleanup refused")
			helpers.assert_eq(found.complete, false)
		end
	end)

	helpers.it("is incomplete on a cleanup refusal even when every proof passed", function()
		local found = receipt({ participant = { primitive_returns = NONCE }, clear_unconfirmed = true })
		for _, flag in ipairs(FLAGS) do helpers.assert_eq(found[flag], true, flag) end
		helpers.assert_eq(#found.errors, 1)
		helpers.assert_eq(found.complete, false)
	end)

	helpers.it("never clears through a provider that replaced the native one", function()
		refused({ participant = { replaces_provider = true } }, "provider changed before primitive cleanup")
	end)

	helpers.it("bounds the errors it records", function()
		local found = refused({ long_error = true }, "x")
		helpers.assert_eq(#found.errors[1], 4096)
	end)
end)
