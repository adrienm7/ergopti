--- _shared/tests/lua/diagnostics/healthcheck_actions_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostics page actions, boundaries and refusals
--- DESCRIPTION:
--- The page is untrusted: every message is accepted with exactly the normalized
--- action below, or refused with exactly one reason code. Limits are tried just
--- below, at and above, so an off-by-one in a bound fails.
--- ==============================================================================

-- Set by the entry point below, before any case is registered.
local helpers

local Actions = require("diagnostics.engine.healthcheck.actions")

local SCHEMA = {
	max_export_bytes = 10,
	report = { name_prefix = "p-", name_suffix = ".md", name_max_length = 12, export_sequence_max = 100 },
	sections = {
		{ id = "paths", fields = {
			{ id = "logs_dir", type = "path" },
			{ id = "launcher", type = "path", platforms = { "macos" } },
			{ id = "both", type = "path", platforms = { "windows", "linux" } },
			{ id = "model", type = "text" },
		} },
		{ id = "empty" },
	},
	permissions = { macos = { acc = { settings = "x-settings:acc" }, bare = { fix = true }, flat = "x" } },
}

local TEMPLATES = { templates = { bug = { fields = { "version", "os", "diagnostics" }, report_field = "diagnostics" } } }

--- Asserts fn raises exactly message; located says the error blames this file's
--- caller rather than the module (error level).
local function raises_exactly(fn, message, located)
	local err = tostring(helpers.assert_throws(fn, message))
	helpers.assert_eq(err:sub(-#message), message)
	if located then helpers.assert_contains(err, "_behaviour_contract.lua:", "the error blames the caller") end
end

local function run(message, driver)
	return Actions.validate(message, { schema = SCHEMA, templates = TEMPLATES, driver = driver or "linux" })
end

local function accepts(message, expected, driver)
	local action, reason = run(message, driver)
	helpers.assert_eq(reason, nil, message.action)
	helpers.assert_eq(action, expected)
end

local function refuses(message, code, driver)
	local action, reason = run(message, driver)
	helpers.assert_eq(action, nil)
	helpers.assert_eq(reason, code)
end

--- Registers the "diagnostics actions: the call contract" cases.
local function describe_call_contract()
	helpers.describe("diagnostics actions: the call contract", function()
		helpers.it("raises without each part of the context, naming them", function()
			local good = { schema = SCHEMA, templates = TEMPLATES, driver = "linux" }
			for _, key in ipairs({ "schema", "templates", "driver" }) do
				local context = { schema = good.schema, templates = good.templates, driver = good.driver }
				context[key] = nil
				local err = helpers.assert_throws(function() Actions.validate({ action = "close" }, context) end, key)
				helpers.assert_contains(tostring(err), "needs the schema, the templates and the driver")
			end
			helpers.assert_throws(function() Actions.validate({ action = "close" }, nil) end)
		end)

		helpers.it("refuses what is not a message or names no action", function()
			refuses("close", "not_a_message")
			refuses({}, "unknown_action")
			refuses({ action = 3 }, "unknown_action")
			refuses({ action = "delete" }, "unknown_action")
		end)

		helpers.it("accepts cancel and close and drops every other key", function()
			accepts({ action = "cancel", path = "/etc" }, { action = "cancel" })
			accepts({ action = "close", path = "/etc" }, { action = "close" })
		end)
	end)
end

--- Registers the "diagnostics actions: text, day log and file names" cases.
local function describe_text_and_names()
	helpers.describe("diagnostics actions: text, day log and file names", function()
		helpers.it("copies 1 to max bytes of text and nothing else", function()
			accepts({ action = "copy", text = "a" }, { action = "copy", text = "a" })
			accepts({ action = "copy", text = "0123456789", day_log = false }, { action = "copy", text = "0123456789" })
			refuses({ action = "copy", text = "0123456789X" }, "bad_text")
			refuses({ action = "copy", text = "" }, "bad_text")
			refuses({ action = "copy", text = 12 }, "bad_text")
			refuses({ action = "copy", text = "a", day_log = true }, "bad_day_log")
			refuses({ action = "copy", text = "a", day_log = "no" }, "bad_day_log")
		end)

		helpers.it("takes exactly a boolean for the day log opt-in", function()
			accepts({ action = "day_log", enabled = true }, { action = "day_log", enabled = true })
			accepts({ action = "day_log", enabled = false }, { action = "day_log", enabled = false })
			refuses({ action = "day_log" }, "bad_enabled")
			refuses({ action = "day_log", enabled = 1 }, "bad_enabled")
			refuses({ action = "day_log", enabled = true, extra = 1 }, "bad_enabled")
			refuses({ action = "day_log", extra = 1 }, "bad_enabled")
		end)

		helpers.it("saves under a safe name, carrying day_log only when true", function()
			accepts({ action = "save", text = "t", name = "p-ab.1_-.md" },
				{ action = "save", text = "t", name = "p-ab.1_-.md" })
			local action = run({ action = "save", text = "t", name = "p-a.md", day_log = false })
			helpers.assert_eq(action.day_log, nil)
			accepts({ action = "save", text = "t", name = "p-a.md", day_log = true },
				{ action = "save", text = "t", name = "p-a.md", day_log = true })
			refuses({ action = "save", text = "t", name = "p-a.md", day_log = 1 }, "bad_day_log")
			refuses({ action = "save", text = "", name = "p-a.md" }, "bad_text")
		end)

		helpers.it("refuses every name that is not prefix, safe characters, suffix", function()
			-- 12 bytes is the limit: "p-" + 7 + ".md"
			accepts({ action = "save", text = "t", name = "p-1234567.md" },
				{ action = "save", text = "t", name = "p-1234567.md" })
			for _, name in ipairs({ "p-12345678.md", "p-.md", "q-a.md", "p-a.tx", "p-a/b.md", "p-a b.md", "p-../a\\.md" }) do
				refuses({ action = "save", text = "t", name = name }, "bad_name")
			end
			refuses({ action = "save", text = "t", name = 5 }, "bad_name")
			refuses({ action = "save", text = "t" }, "bad_name")
		end)
	end)
end

--- Registers the "diagnostics actions: report" cases.
local function describe_report()
	helpers.describe("diagnostics actions: report", function()
		helpers.it("keeps only the bug form's fields except the report field", function()
			accepts({ action = "report", text = "t", fields = { version = "1", os = "0123456789" } },
				{ action = "report", text = "t", fields = { version = "1", os = "0123456789" } })
			accepts({ action = "report", text = "t", fields = {}, day_log = true },
				{ action = "report", text = "t", fields = {}, day_log = true })
			refuses({ action = "report", text = "t", fields = { diagnostics = "x" } }, "unknown_field")
			refuses({ action = "report", text = "t", fields = { driver = "x" } }, "unknown_field")
			refuses({ action = "report", text = "t", fields = { version = "0123456789X" } }, "bad_fields")
			refuses({ action = "report", text = "t", fields = { version = "" } }, "bad_fields")
			refuses({ action = "report", text = "t", fields = "x" }, "bad_fields")
			refuses({ action = "report", text = "t" }, "bad_fields")
			refuses({ action = "report", text = "", fields = {} }, "bad_text")
			refuses({ action = "report", text = "t", fields = {}, day_log = "y" }, "bad_day_log")
		end)
	end)
end

--- Registers the "diagnostics actions: open_path and open_settings" cases.
local function describe_openers()
	helpers.describe("diagnostics actions: open_path and open_settings", function()
		helpers.it("opens only a path field of this driver", function()
			accepts({ action = "open_path", id = "logs_dir" }, { action = "open_path", id = "logs_dir" })
			accepts({ action = "open_path", id = "both" }, { action = "open_path", id = "both" })
			accepts({ action = "open_path", id = "launcher" }, { action = "open_path", id = "launcher" }, "macos")
			refuses({ action = "open_path", id = "launcher" }, "unknown_path")
			refuses({ action = "open_path", id = "model" }, "unknown_path")
			refuses({ action = "open_path", id = "/etc" }, "unknown_path")
			refuses({ action = "open_path" }, "unknown_path")
			refuses({ action = "open_path", id = 1 }, "unknown_path")
		end)

		helpers.it("opens only a settings URL the schema declares for this driver", function()
			accepts({ action = "open_settings", id = "acc" },
				{ action = "open_settings", id = "acc", url = "x-settings:acc" }, "macos")
			refuses({ action = "open_settings", id = "acc" }, "unknown_settings", "linux")
			refuses({ action = "open_settings", id = "bare" }, "unknown_settings", "macos")
			refuses({ action = "open_settings", id = "flat" }, "unknown_settings", "macos")
			refuses({ action = "open_settings", id = "other" }, "unknown_settings", "macos")
			refuses({ action = "open_settings" }, "unknown_settings", "macos")
		end)

		helpers.it("survives a schema without sections or permissions", function()
			local context = { schema = {}, templates = TEMPLATES, driver = "linux" }
			local action, reason = Actions.validate({ action = "open_path", id = "logs_dir" }, context)
			helpers.assert_eq({ action, reason }, { nil, "unknown_path" })
			action, reason = Actions.validate({ action = "open_settings", id = "acc" }, context)
			helpers.assert_eq({ action, reason }, { nil, "unknown_settings" })
		end)
	end)
end

--- Registers the "diagnostics actions: refresh and export_snapshot" cases.
local function describe_refresh_and_export()
	helpers.describe("diagnostics actions: refresh and export_snapshot", function()
		helpers.it("defaults both refresh flags to false and keeps each as given", function()
			accepts({ action = "refresh" }, { action = "refresh", detailed = false, extensive = false })
			accepts({ action = "refresh", detailed = true }, { action = "refresh", detailed = true, extensive = false })
			accepts({ action = "refresh", extensive = true }, { action = "refresh", detailed = false, extensive = true })
			refuses({ action = "refresh", detailed = 1 }, "bad_detailed")
			refuses({ action = "refresh", extensive = "x" }, "bad_extensive")
		end)

		helpers.it("takes a whole export sequence from 1 to the maximum", function()
			for _, sequence in ipairs({ 1, 100 }) do
				accepts({ action = "export_snapshot", export_sequence = sequence },
					{ action = "export_snapshot", export_sequence = sequence })
			end
			accepts({ action = "export_snapshot", export_sequence = 2, day_log = true },
				{ action = "export_snapshot", export_sequence = 2, day_log = true })
			for _, sequence in ipairs({ 0, -1, 101, 1.5, "1" }) do
				refuses({ action = "export_snapshot", export_sequence = sequence }, "bad_export_sequence")
			end
			refuses({ action = "export_snapshot" }, "bad_export_sequence")
			refuses({ action = "export_snapshot", export_sequence = 1, day_log = 0 }, "bad_day_log")
		end)

		helpers.it("admits page checks only with a bounded identity", function()
			local Share = require("diagnostics.engine.healthcheck.share")
			local original = Share.page_checks
			local seen
			Share.page_checks = function(results, schema)
				seen = { results, schema }
				if results == "bad" then return nil end
				return { accepted = results }
			end
			local ok, err = pcall(function()
				local base = { action = "export_snapshot", export_sequence = 1, page_checks = "good",
					generated_at = string.rep("g", 40), snapshot_revision = 100 }
				local function with(key, value)
					local copy = {}
					for k, v in pairs(base) do copy[k] = v end
					copy[key] = value
					return copy
				end
				accepts(base, { action = "export_snapshot", export_sequence = 1, generated_at = string.rep("g", 40),
					snapshot_revision = 100, page_check_observations = { accepted = "good" } })
				helpers.assert_true(seen[1] == "good" and seen[2] == SCHEMA)
				helpers.assert_eq(run(with("snapshot_revision", 1)).snapshot_revision, 1)
				refuses(with("page_checks", "bad"), "bad_page_checks")
				for _, case in ipairs({ { "generated_at", string.rep("g", 41) }, { "generated_at", "" },
					{ "snapshot_revision", 0 }, { "snapshot_revision", 101 }, { "snapshot_revision", 1.5 },
					{ "snapshot_revision", "1" } }) do
					refuses(with(case[1], case[2]), "bad_snapshot_identity")
				end
			end)
			Share.page_checks = original
			if not ok then error(err, 0) end
		end)
	end)
end

--- Registers the "diagnostics actions: exact errors and unusual report names" cases.
local function describe_exact_errors()
	helpers.describe("diagnostics actions: exact errors and unusual report names", function()
		helpers.it("blames the caller with the exact context error", function()
			raises_exactly(function() Actions.validate({ action = "close" }, {}) end,
				"actions.validate: the context needs the schema, the templates and the driver", true)
		end)

		helpers.it("checks only the part between prefix and suffix for safe characters", function()
			local schema = { max_export_bytes = 10,
				report = { name_prefix = "R (", name_suffix = ") md", name_max_length = 20 } }
			local action = Actions.validate({ action = "save", text = "t", name = "R (ab) md" },
				{ schema = schema, templates = TEMPLATES, driver = "linux" })
			helpers.assert_eq(action, { action = "save", text = "t", name = "R (ab) md" })
		end)
	end)
end

return function(contract_helpers)
	helpers = contract_helpers
	describe_call_contract()
	describe_text_and_names()
	describe_report()
	describe_openers()
	describe_refresh_and_export()
	describe_exact_errors()
end
