--- tests/unit/hotstrings/engine/engine/test_repeat_key_refusals.lua

--- ==============================================================================
--- MODULE: Magic-Key Repeat Refusals
--- DESCRIPTION:
--- What the repeat owner answers, keeps and names when its configuration cannot
--- be read, adopted or written, so a refused change never reads as applied and
--- the log says which failure it was.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogRecorder = require("tests.support.hotstrings.log_recorder")

local OWNER = "hotstrings.engine.repeat_key"
local MANIFEST = "menu.engine.manifest_reader"
local SOURCE_NAME = "hotstrings.repeat_key"
local ENABLED = "[hotstrings]\nrepeat_key_enabled = true\n"

--- Replaces fields of a table and returns the call that puts them back.
--- @param target table
--- @param fields table Replacement values by name.
--- @return function restore
local function swap(target, fields)
	local previous = {}
	for name, value in pairs(fields) do
		previous[name] = target[name]
		target[name] = value
	end
	return function()
		for name in pairs(fields) do target[name] = previous[name] end
	end
end

--- Runs `body` over a fresh owner whose configuration is held in memory.
--- @param disk table { content, status, detail, refusal } the test may rewrite.
--- @param body function body(owner, said, disk)
local function with_owner(disk, body)
	require("settings.engine.migration.outdated").reset_for_tests()
	local Writer = require("core.text.engine.toml_codec.writer")
	LogRecorder.run(function(said)
		local lines = {}
		local restore_logger = swap(package.loaded["core.logger.engine.shim"], {
			debug = function(source, format, ...)
				lines[#lines + 1] = "debug " .. source .. " " .. format:format(...)
			end,
		})
		local restore_writer = swap(Writer, {
			read_classified = function() return disk.content, disk.status, disk.detail end,
			batch_write = function()
				if disk.refusal then return false, disk.refusal end
				return true
			end,
		})
		local ok, problem = pcall(function()
			body(helpers.fresh_module(OWNER), function()
				return said() .. "\n" .. table.concat(lines, "\n")
			end, disk)
		end)
		restore_writer()
		restore_logger()
		if not ok then error(problem, 0) end
	end)
end

--- Asserts that one log line of this owner holds every fragment.
--- @param log string
--- @param level string
--- @param ... string Plain fragments.
local function assert_line(log, level, ...)
	local prefix = level .. " " .. SOURCE_NAME .. " "
	for line in log:gmatch("[^\n]+") do
		local matches = line:sub(1, #prefix) == prefix
		for _, fragment in ipairs({ ... }) do
			matches = matches and line:find(fragment, 1, true) ~= nil
		end
		if matches then return end
	end
	helpers.assert_true(false, "no " .. level .. " line holds " .. table.concat({ ... }, " + ") .. " in: " .. log)
end

helpers.describe("repeat key refusals: reading the configuration", function()
	helpers.it("takes a missing file as the neutral default, not as a failure", function()
		with_owner({ status = "absent" }, function(owner)
			helpers.assert_eq(owner.refresh(), true)
			helpers.assert_eq(owner.is_enabled(), false)
		end)
	end)

	helpers.it("names an unreadable file and its cause", function()
		with_owner({ status = "error", detail = "injected read failure" }, function(owner, said)
			helpers.assert_eq(owner.refresh(), false)
			assert_line(said(), "error", "refresh refused", "repeat configuration is unreadable",
				"injected read failure")
		end)
	end)

	helpers.it("names a malformed file, then says repeat stays neutral", function()
		with_owner({ status = "ok", content = "[hotstrings\nbroken" }, function(owner, said)
			helpers.assert_eq(owner.is_enabled(), false)
			assert_line(said(), "error", "refresh refused", "repeat configuration is malformed")
			assert_line(said(), "error", "stays neutral until a refresh succeeds")
		end)
	end)

	helpers.it("warns why a value of another type is ignored", function()
		with_owner({ status = "ok", content = '[hotstrings]\nrepeat_key_enabled = "yes"\n' }, function(owner, said)
			helpers.assert_eq(owner.is_enabled(), false)
			helpers.assert_contains(said(), "'hotstrings.repeat_key_enabled' ignored (the value is not a boolean)")
		end)
	end)

	helpers.it("reports a scalar in place of the section under the section's name", function()
		with_owner({ status = "ok", content = "hotstrings = true\n" }, function(owner)
			local reported = require("settings.engine.migration.outdated").collect_reports(function()
				helpers.assert_eq(owner.refresh(), true)
			end)
			helpers.assert_eq(reported, { hotstrings = true })
		end)
	end)

	helpers.it("refuses a manifest whose default is not a boolean", function()
		local restore = swap(package.loaded, { [MANIFEST] = { default_for = function() return "off" end } })
		local ok, problem = pcall(with_owner, { status = "absent" }, function(owner, said)
			helpers.assert_eq(owner.adopt_configuration({}), false)
			assert_line(said(), "error", "Candidate repeat configuration refused",
				"the manifest default of repeat_key_enabled must be a boolean")
		end)
		restore()
		if not ok then error(problem, 0) end
	end)
end)

helpers.describe("repeat key refusals: scope candidates and restoration", function()
	helpers.it("keeps the running value when a candidate is refused", function()
		with_owner({ status = "ok", content = ENABLED }, function(owner, said)
			helpers.assert_eq(owner.is_enabled(), true)
			helpers.assert_eq(owner.adopt_configuration(nil), false)
			helpers.assert_eq(owner.is_enabled(), true)
			assert_line(said(), "error", "Candidate repeat configuration refused")
		end)
	end)

	helpers.it("restores a captured boolean and refuses anything else", function()
		with_owner({ status = "ok", content = ENABLED }, function(owner)
			helpers.assert_eq(owner.is_enabled(), true)
			helpers.assert_eq(owner.restore_configuration("false"), false)
			helpers.assert_eq(owner.is_enabled(), true)
			helpers.assert_eq(owner.restore_configuration(false), true)
			helpers.assert_eq(owner.is_enabled(), false)
		end)
	end)
end)

helpers.describe("repeat key refusals: choosing a value", function()
	helpers.it("says a pending hotstring scope is why nothing was written", function()
		with_owner({ status = "absent" }, function(owner, said)
			local preferences = require("hotstrings.engine.matcher.preferences")
			local holder = {}
			assert(preferences.acquire(holder))
			local ok, result = pcall(owner.set_enabled, true)
			assert(preferences.release(holder))
			helpers.assert_true(ok, tostring(result))
			helpers.assert_eq(result, false)
			assert_line(said(), "error", "a hotstring configuration scope is still pending")
		end)
	end)

	helpers.it("names the writer's refusal", function()
		with_owner({ status = "absent", refusal = "injected publication refusal" }, function(owner, said)
			helpers.assert_eq(owner.set_enabled(true), false)
			assert_line(said(), "error", "was not persisted", "injected publication refusal")
		end)
	end)

	helpers.it("toggles both ways and logs the state it reached", function()
		with_owner({ status = "absent" }, function(owner, said)
			helpers.assert_eq(owner.toggle(), true)
			helpers.assert_eq(owner.is_enabled(), true)
			assert_line(said(), "debug", "Magic-key repeat: on.")
			helpers.assert_eq(owner.toggle(), true)
			helpers.assert_eq(owner.is_enabled(), false)
			assert_line(said(), "debug", "Magic-key repeat: off.")
		end)
	end)
end)

helpers.describe("repeat key: a letter chosen as the magic key, and its window", function()
	helpers.it("does not double a letter magic key", function()
		local owner = helpers.fresh_module(OWNER)
		helpers.assert_nil(owner.resolve("abjj", "j"), "a second magic key is a trigger, not a repeat")
		helpers.assert_eq(owner.resolve("abj", "j").replacement, "b")
	end)

	helpers.it("takes its activation window from the magic-key category", function()
		helpers.assert_eq(helpers.fresh_module(OWNER).WINDOW_CATEGORY, "magickey")
	end)
end)
