--- tests/unit/hotstrings/engine/catalogue/config_edges/test_config_save_refusals.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, A Save That Would Damage The File
--- DESCRIPTION:
--- The save reads the user's file again with its own scanner before it writes.
--- The reader, and the migration before it, refuse each file below today; should
--- they ever accept one, the save must still leave the bytes alone and say why.
--- Both are replaced to stand for that day; the scanner, the save and the file are
--- the real ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.override_config_world")

local eq = helpers.assert_eq
local FILE = "[rolls]\ncolor = \"#000000\"\n"
local UNPREPARED = "error Override source preparation refused: "
local UNFIT = "error Override save refused because the candidate schema is invalid: "

--- Runs the body with one function of a loaded module replaced.
local function with_replaced(module_name, name, replacement, body)
	local owner = require(module_name)
	local original = owner[name]
	owner[name] = replacement
	local ok, failure = pcall(body)
	owner[name] = original
	if not ok then error(failure, 0) end
end

--- Asks for one change of a file the reader is made to accept as `overrides`.
local function refused_change(content, overrides, body)
	World.with(content, function(w)
		local function change()
			eq(w.init(), true)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false, content)
			eq(w.writes, 0, content)
			eq(w.bytes(), content)
			body(w)
		end
		local function migrated() return { status = "current", content = content } end
		with_replaced("hotstrings.engine.overrides", "parse", function() return overrides end, function()
			with_replaced("hotstrings.engine.catalogue.common_autocorrection_migration", "run", migrated, change)
		end)
	end)
end

helpers.describe("hotstrings config: a save reads the file for itself", function()
	helpers.it("refuses a file it cannot patch without damage, and says why", function()
		local cases = {
			{ "foo = [\n", "unterminated TOML assignment" },
			{ "[a b]\npriority = 3\n", "unrecognized TOML table identity" },
			{ "[rolls]\npriority = 3\n[rolls]\nshow_tooltip = true\n", "duplicate override table" },
			{ "[rolls]\ncolor = \"#000000\"\ncolor = \"#222222\"\n", "duplicate override field" },
		}
		for _, case in ipairs(cases) do
			refused_change(case[1], {}, function(w)
				eq(w.logged(UNPREPARED .. case[2] .. "."), 1, case[1])
			end)
		end
	end)

	helpers.it("refuses what the record editor refuses, with its reason", function()
		World.with(FILE, function(w)
			with_replaced("core.text.engine.toml.record_editor", "patch_table_field",
				function() return nil, "no such record" end, function()
					eq(w.init(), true)
					eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
					eq(w.logged(UNPREPARED .. "no such record."), 1)
					eq(w.writes, 0)
					eq(w.bytes(), FILE)
				end)
		end)
	end)

	helpers.it("refuses a section that is no table, and says so", function()
		refused_change(FILE, { rolls = { sections = { aa = 4 } } }, function(w)
			eq(w.logged(UNFIT .. "override section entry must be a table."), 1)
		end)
	end)
end)

helpers.describe("hotstrings config: a tooltip choice that is not true or false", function()
	helpers.it("is refused, and the log says what it may be", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			eq(w.config.set_override("rolls", nil, "show_tooltip", "yes"), false)
			eq(w.logged("error set_override(): show_tooltip must be true or false."), 1)
			eq(w.writes, 0)
			eq(w.bytes(), FILE)
		end)
	end)
end)

helpers.describe("hotstrings config: a save after a read that failed", function()
	helpers.it("is refused, and the log says the read is the reason", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			w.read = function() return nil, "error", "disk gone" end
			eq(w.config.reload(), false)
			w.read = nil
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("error Override save refused because the source read did not commit."), 1)
			eq(w.writes, 0)
			eq(w.bytes(), FILE)
		end)
	end)
end)

helpers.describe("hotstrings config: a start that broke half-way", function()
	helpers.it("leaves the file alone: nothing was read, so nothing may be written", function()
		local WRITER = "core.text.engine.toml_codec.writer"
		World.with(FILE, function(w)
			local writer = require(WRITER)
			-- The recovery refuses a writer without its functions, and the start raises with it.
			package.loaded[WRITER] = {}
			local started, failure = pcall(w.init)
			package.loaded[WRITER] = writer
			eq(started, false)
			helpers.assert_contains(failure, "publication recovery requires the conditional writer")
			eq(w.config.scope_snapshot(), nil, "no committed state is offered")
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("error Override save refused because the source read did not commit."), 1)
			eq(w.writes, 0)
			eq(w.bytes(), FILE)
		end)
	end)
end)
