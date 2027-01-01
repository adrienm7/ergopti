--- tests/unit/hotstrings/engine/engine/test_word_reset_refusals.lua

--- ==============================================================================
--- MODULE: Word Reset Refusals — Unit Tests (Linux)
--- DESCRIPTION:
--- What the word-reset owner does, and says, when the configuration, the
--- shipped defaults or a requested change cannot be accepted: an unreadable or
--- malformed file, an outdated leaf, a broken manifest default, a partial
--- snapshot, a change while a scope owns the preferences and a failed write.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("tests.support.hotstrings.files")
local World = require("tests.support.hotstrings.word_reset_settings_world")

local TAG = "hotstrings.word_reset"

--- Whether one logger line holds every fragment.
local function said(world, ...)
	for line in world.said():gmatch("[^\n]+") do
		local found = true
		for _, fragment in ipairs({ ... }) do found = found and line:find(fragment, 1, true) ~= nil end
		if found then return true end
	end
	return false
end

local function assert_said(world, ...)
	helpers.assert_true(said(world, ...), table.concat({ ... }, " … ") .. " in:\n" .. world.said())
end

helpers.describe("word reset refusals: the configuration file", function()
	helpers.it("word reset refusals, reads an absent file as the defaults without a complaint", function()
		World.run(nil, nil, function(subject, world)
			helpers.assert_true(subject.refresh())
			helpers.assert_eq(subject.idle_seconds(), 3)
			helpers.assert_eq(world.said(), "")
		end)
	end)

	helpers.it("word reset refusals, names an unreadable file and keeps the defaults", function()
		local Writer = require("core.text.engine.toml_codec.writer")
		local Manifest = require("menu.engine.manifest_reader")
		World.run("[hotstrings]\nclick_resets_word = false\n", nil, function(subject, world)
			World.replacing(Writer, "read_classified", function() return nil, "error", "disk gone" end, function()
				helpers.assert_eq(subject.refresh(), false)
				assert_said(world, "error " .. TAG, "refresh refused", "word-reset configuration is unreadable: disk gone")
				helpers.assert_eq(subject.idle_seconds(), Manifest.default_for("hotstrings.idle_reset_seconds"))
				for _, key in ipairs({ "click_resets_word", "arrow_resets_word", "shortcut_resets_word",
					"tap_hold_resets_word", "backspace_restore_enabled", "magic_key_space_enabled",
					"quick_rates_daily" }) do
					helpers.assert_eq(subject[key](), Manifest.default_for("hotstrings." .. key), key)
				end
				assert_said(world, "error " .. TAG, "the defaults apply until a refresh succeeds")
			end)
		end)
	end)

	helpers.it("word reset refusals, names a malformed file and keeps the published values", function()
		World.run("[hotstrings]\nidle_reset_seconds = 8\n", nil, function(subject, world)
			helpers.assert_eq(subject.idle_seconds(), 8)
			Files.write(world.path, "[hotstrings\nidle_reset_seconds = 9\n")
			helpers.assert_eq(subject.refresh(), false)
			assert_said(world, "refresh refused", "word-reset configuration is malformed")
			helpers.assert_eq(subject.idle_seconds(), 8)
		end)
	end)

	helpers.it("word reset refusals, refuses a candidate that is no document", function()
		World.run(nil, nil, function(subject, world)
			local before = subject.snapshot()
			helpers.assert_eq(subject.adopt_configuration(nil), false)
			assert_said(world, "error " .. TAG, "Candidate word-reset configuration refused")
			helpers.assert_eq(subject.snapshot(), before)
		end)
	end)
end)

-- One stored value per leaf, with what the warning must say about it.
local OUTDATED = {
	{ leaf = "idle_reset_seconds", stored = 3601, say = { "the value is refused (", "3600 s)" } },
	{ leaf = "cascade_max_arrows", stored = 0, say = { "the value is not a whole number from 1 to 10" } },
	{ leaf = "backspace_restore_window_ms", stored = -5, say = { "the value is refused (", " ms)" } },
	{ leaf = "reminder_mode", stored = "loud", say = { "the value is none of its choices" } },
	{ leaf = "typed_sums", stored = true, say = { "the value is none of its choices" } },
	{ leaf = "click_resets_word", stored = "no", say = { "the value is not a boolean" } },
}

local LEAVES = { "idle_reset_seconds", "cascade_max_arrows", "backspace_restore_window_ms", "reminder_mode",
	"click_resets_word", "arrow_resets_word", "shortcut_resets_word", "tap_hold_resets_word",
	"backspace_restore_enabled", "magic_key_space_enabled", "typed_sums", "quick_units", "quick_currencies", "quick_times", "quick_dates", "quick_numbers",
	"quick_rates_daily" }

helpers.describe("word reset refusals: outdated values and ownership", function()
	for _, case in ipairs(OUTDATED) do
		helpers.it("word reset refusals, reads an outdated " .. case.leaf .. " as its default and says why", function()
			World.run(nil, nil, function(subject, world)
				helpers.assert_true(subject.adopt_configuration({ hotstrings = { [case.leaf] = case.stored } }))
				local adopted = subject.snapshot()
				assert_said(world, "warn", "hotstrings." .. case.leaf, unpack(case.say))
				helpers.assert_true(subject.adopt_configuration({}))
				helpers.assert_eq(adopted, subject.snapshot())
			end)
		end)
	end

	helpers.it("word reset refusals, names a [hotstrings] that is not a table", function()
		World.run(nil, nil, function(subject, world)
			helpers.assert_true(subject.adopt_configuration({ hotstrings = "old" }))
			assert_said(world, "'hotstrings'", "a table of settings is expected here")
		end)
	end)

	helpers.it("word reset refusals, marks every accepted leaf and no refused one", function()
		World.run(nil, nil, function(subject)
			local function marks(section)
				local seen = {}
				subject.mark_config_reads({ hotstrings = section }, function(table_name, leaf)
					seen[table_name .. "." .. leaf] = true
				end)
				return seen
			end
			local good = { idle_reset_seconds = 2, cascade_max_arrows = 2, backspace_restore_window_ms = 2000,
				reminder_mode = "strict", click_resets_word = false, arrow_resets_word = false,
				shortcut_resets_word = false, tap_hold_resets_word = false, backspace_restore_enabled = false,
				magic_key_space_enabled = true, typed_sums = "write", quick_units = "off", quick_currencies = "offer", quick_times = "off", quick_dates = "off", quick_numbers = "off",
				quick_rates_daily = true }
			local expected = {}
			for _, leaf in ipairs(LEAVES) do expected["hotstrings." .. leaf] = true end
			helpers.assert_eq(marks(good), expected)
			local refused = {}
			for _, case in ipairs(OUTDATED) do refused[case.leaf] = case.stored end
			helpers.assert_eq(marks(refused), {})
		end)
	end)
end)

helpers.describe("word reset refusals: a broken shipped default", function()
	local Manifest = require("menu.engine.manifest_reader")
	local BROKEN = {
		{ leaf = "idle_reset_seconds", say = "the manifest default of idle_reset_seconds must be valid" },
		{ leaf = "cascade_max_arrows", say = "the manifest default of cascade_max_arrows must be valid" },
		{ leaf = "backspace_restore_window_ms",
			say = "the manifest default of backspace_restore_window_ms must be valid" },
		{ leaf = "reminder_mode", say = "the manifest default of reminder_mode must be one of its choices" },
		{ leaf = "typed_sums", say = "the manifest default of typed_sums must be one of its choices" },
		{ leaf = "click_resets_word", say = "the manifest default of click_resets_word must be a boolean" },
	}
	for _, case in ipairs(BROKEN) do
		helpers.it("word reset refusals, fails loudly on a broken default of " .. case.leaf, function()
			local broken = setmetatable({ default_for = function(path)
				if path == "hotstrings." .. case.leaf then return "broken" end
				return Manifest.default_for(path)
			end }, { __index = Manifest })
			World.run(nil, { ["menu.engine.manifest_reader"] = broken }, function(subject)
				local ok, problem = pcall(subject.mark_config_reads, {}, function() end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(problem), case.say)
			end)
		end)
	end
end)

helpers.describe("word reset refusals: a restored snapshot", function()
	local SPOILED = { idle_seconds = -1, cascade_max_arrows = 0, backspace_restore_window_ms = -5,
		reminder_mode = "loud", click_resets_word = "yes" }
	for field, value in pairs(SPOILED) do
		helpers.it("word reset refusals, refuses a snapshot whose only fault is " .. field, function()
			World.run(nil, nil, function(subject)
				local before = subject.snapshot()
				local spoiled = subject.snapshot()
				spoiled[field] = value
				helpers.assert_eq(subject.restore_configuration(spoiled), false)
				helpers.assert_eq(subject.snapshot(), before)
			end)
		end)
	end
end)

-- Every setter with a value it refuses and what it says.
local REFUSED = {
	{ setter = "set_click_resets_word", value = "yes",
		say = "Invalid value 'yes' for hotstrings.click_resets_word refused." },
	{ setter = "set_idle_seconds", value = -1, say = "Invalid idle delay '-1' refused." },
	{ setter = "set_cascade_max_arrows", value = 0, say = "Invalid cascade arrow count '0' refused." },
	{ setter = "set_reminder_mode", value = "loud", say = "hotstrings.reminder_mode refused: 'loud' is none of its choices." },
	{ setter = "set_answer_mode", leaf = "typed_sums", value = true,
		say = "hotstrings.typed_sums refused: 'true' is none of its choices." },
	{ setter = "set_backspace_restore_window_ms", value = -5, say = "Invalid Backspace undo window '-5' refused." },
}

helpers.describe("word reset refusals: a requested change", function()
	for _, case in ipairs(REFUSED) do
		helpers.it("word reset refusals, warns and writes nothing for " .. case.setter, function()
			World.run(nil, nil, function(subject, world)
				helpers.assert_eq(subject[case.setter](case.leaf or case.value, case.leaf and case.value), false)
				assert_said(world, "warn " .. TAG, case.say)
				helpers.assert_nil(Files.read(world.path))
			end)
		end)
	end

	helpers.it("word reset refusals, writes nothing while a scope owns the preferences", function()
		local Preferences = require("hotstrings.engine.matcher.preferences")
		World.run(nil, nil, function(subject, world)
			local owner = {}
			helpers.assert_true(Preferences.acquire(owner))
			local ok, committed = pcall(subject.set_click_resets_word, false)
			helpers.assert_true(Preferences.release(owner))
			helpers.assert_true(ok, tostring(committed))
			helpers.assert_eq(committed, false)
			assert_said(world, "error " .. TAG, "a hotstring configuration scope is still pending")
			helpers.assert_nil(Files.read(world.path))
			helpers.assert_eq(subject.click_resets_word(), true)
		end)
	end)

	local Writer = require("core.text.engine.toml_codec.writer")
	for name, write in pairs({ refused = function() return false, "no space left" end,
		raised = function() error("no space left", 0) end }) do
		helpers.it("word reset refusals, reports why a " .. name .. " write was not persisted", function()
			World.run(nil, nil, function(subject, world)
				World.replacing(Writer, "batch_write", write, function()
					helpers.assert_eq(subject.set_click_resets_word(false), false)
				end)
				assert_said(world, "error " .. TAG, "Word-reset change was not persisted: no space left.")
				helpers.assert_eq(said(world, "set to"), false)
			end)
		end)
	end

	helpers.it("word reset refusals, publishes each accepted value to the file and the runtime", function()
		World.run(nil, nil, function(subject, world)
			helpers.assert_true(subject.set_idle_seconds(7))
			helpers.assert_eq(subject.idle_seconds(), 7)
			assert_said(world, "info " .. TAG, "hotstrings.idle_reset_seconds set to 7.")
			for _, leaf in ipairs({ "typed_sums", "quick_units", "quick_currencies", "quick_times", "quick_dates", "quick_numbers" }) do
				helpers.assert_true(subject.set_answer_mode(leaf, "write"))
				helpers.assert_eq(subject.answer_mode(leaf), "write")
			end
			helpers.assert_true(subject.set_reminder_mode("strict"))
			helpers.assert_eq(subject.reminder_mode(), "strict")
			local stored = require("core.text.engine.toml_codec").decode(Files.read(world.path)).hotstrings
			helpers.assert_eq(stored.idle_reset_seconds, 7)
			helpers.assert_eq(stored.reminder_mode, "strict")
		end)
	end)
end)

return helpers
