--- tests/unit/dictionary/test_dictionary_settings_mutation.lua

--- ==============================================================================
--- MODULE: Dictionary Settings (Linux) — Exact Reads And Writes
--- DESCRIPTION:
--- The owner of `hotstrings.dictionary` over the real configuration writer, with
--- its answers replaced only to make a read or a write fail: each refused shape,
--- the cleanup marks, the cache, the write with its source precondition, and
--- every failure with the settings it leaves in force.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Paths = require("settings.engine.paths")
local Decode = require("core.text.engine.toml_codec").decode

local SETTINGS = "dictionary.engine.dictionary_settings"
local LOGGER = "core.logger.engine.shim"
local OUTDATED = "settings.engine.migration.outdated"
local WRITER = "core.text.engine.toml_codec.writer"
local MANIFEST = "menu.engine.manifest_reader"

-- Loaded now with the runner's own logger, so no dependency keeps a case's.
require(SETTINGS)

local HEADER = "[hotstrings.dictionary]\n"
local DEFAULTS = { autocorrect = false, completion = false, languages = { "fr" }, disabled_apps = {},
	next_word = { "en", "fr" } }
local PATHS = {
	autocorrect = "hotstrings.dictionary.autocorrect", completion = "hotstrings.dictionary.completion",
	languages = "hotstrings.dictionary.languages", disabled_apps = "hotstrings.dictionary.disabled_apps",
	next_word = "hotstrings.dictionary.next_word",
}





-- ========================
-- ========================
-- ======= 1/ World =======
-- ========================
-- ========================

--- Writes config.toml, or removes it when `text` is nil.
local function write_config(text)
	local path = Paths.config("config.toml")
	if text == nil then os.remove(path); return end
	os.execute("mkdir -p '" .. path:match("^(.*)/[^/]+$") .. "'")
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

--- The bytes of config.toml.
local function read_config()
	local handle = assert(io.open(Paths.config("config.toml"), "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- A module whose named functions are replaced, the rest being the real one's.
local function patched(name, overrides)
	return setmetatable(overrides or {}, { __index = require(name) })
end

--- Runs a body over a fresh settings owner, then removes config.toml.
--- @param options table { config = text|nil, writer = overrides, manifest = overrides }
--- @param body function body(Settings, lines, writer)
local function with_settings(options, body)
	write_config(options.config)
	local logger, lines = Recorder.logger()
	local writer, manifest = patched(WRITER, options.writer), patched(MANIFEST, options.manifest)
	local ok, err = pcall(Recorder.with_modules, {
		[SETTINGS] = false, [OUTDATED] = false, [LOGGER] = logger, [WRITER] = writer, [MANIFEST] = manifest,
	}, function() body(require(SETTINGS), lines, writer) end)
	write_config(nil)
	if not ok then error(err, 0) end
end

--- The warning of a refused entry.
local function warning(entry, why)
	return "warn config_outdated Outdated configuration entry '" .. entry .. "' ignored (" .. why
		.. "); it is offered for cleanup."
end
local REFUSED = "its owner no longer accepts this value"

--- The paths a cleanup scan marks in a document, sorted.
local function marks_of(Settings, document)
	local marked = {}
	Settings.mark_config_reads(Decode(document), function(...)
		marked[#marked + 1] = table.concat({ ... }, "/")
	end)
	table.sort(marked)
	return marked
end





-- ==========================
-- ==========================
-- ======= 2/ Reading =======
-- ==========================
-- ==========================

--- What a read returns and caches.
local function read_cases()
	helpers.it("dictionary settings name the path of each leaf", function()
		with_settings({}, function(Settings) helpers.assert_eq(Settings.PATH, PATHS) end)
	end)

	helpers.it("dictionary settings refresh reads the file, sorts its lists and says what is in force", function()
		with_settings({ config = HEADER
			.. 'autocorrect = true\ncompletion = true\nlanguages = ["fr", "en"]\ndisabled_apps = ["zed", "Gimp"]\n'
			.. 'next_word = ["fr"]\n' },
		function(Settings, lines)
			helpers.assert_eq(Settings.refresh(), true)
			helpers.assert_eq(Settings.current(), { autocorrect = true, completion = true, languages = { "en", "fr" },
				disabled_apps = { "Gimp", "zed" }, next_word = { "fr" } })
			helpers.assert_eq(lines, { "debug dictionary.settings Dictionary settings: autocorrect=true completion=true "
				.. "languages=en,fr disabled_apps=2 next_word=fr." })
		end)
	end)

	helpers.it("dictionary settings are read once until a refresh", function()
		local reads = 0
		with_settings({ config = HEADER .. "autocorrect = true\n" }, function(Settings, _, writer)
			local real = getmetatable(writer).__index
			writer.read_classified = function(...) reads = reads + 1; return real.read_classified(...) end
			local first = Settings.current()
			helpers.assert_true(rawequal(Settings.current(), first))
			helpers.assert_eq(reads, 1)
			write_config(HEADER .. "completion = true\n")
			helpers.assert_eq(Settings.current().autocorrect, true, "a changed file waits for a refresh")
			helpers.assert_eq(Settings.refresh(), true)
			helpers.assert_eq(Settings.current().autocorrect, false)
			helpers.assert_eq(Settings.current().completion, true)
			helpers.assert_eq(reads, 2)
			Settings._reset_for_tests()
			Settings.current()
			helpers.assert_eq(reads, 3, "a reset forgets the cache")
			local adopted = { autocorrect = true }
			Settings._adopt_for_tests(adopted)
			helpers.assert_true(rawequal(Settings.current(), adopted))
			helpers.assert_eq(reads, 3)
		end)
	end)
end

--- Refused shapes and cleanup marks.
local function read_shape_cases()
	helpers.it("dictionary settings refuse a value of the wrong shape and report it once", function()
		local cases = {
			{ "autocorrect", '"yes"' }, { "completion", "1" }, { "languages", '"fr"' }, { "languages", '["en", ""]' },
			{ "languages", "[1]" }, { "languages", '["en", 2]' }, { "disabled_apps", "true" },
			{ "disabled_apps", '{ gimp = "x" }' }, { "next_word", '"fr"' }, { "next_word", '["fr", 2]' },
		}
		for _, case in ipairs(cases) do
			local leaf, value = case[1], case[2]
			with_settings({ config = HEADER .. leaf .. " = " .. value .. "\n" }, function(Settings, lines)
				local label = leaf .. " = " .. value
				helpers.assert_eq(Settings.current(), DEFAULTS, label)
				helpers.assert_eq(lines[1], warning(PATHS[leaf], REFUSED), label)
				helpers.assert_eq(#lines, 2, label)
				helpers.assert_eq(marks_of(Settings, HEADER .. leaf .. " = " .. value .. "\n"), {}, label)
			end)
		end
	end)

	helpers.it("dictionary settings read a table of another shape as absent", function()
		for _, case in ipairs({
			{ "hotstrings = 3\n", warning("hotstrings", "a table of settings is expected here") },
			{ "[hotstrings]\ndictionary = 3\n", warning("hotstrings.dictionary", "a table of settings is expected here") },
		}) do
			with_settings({ config = case[1] }, function(Settings, lines)
				helpers.assert_eq(Settings.current(), DEFAULTS, case[1])
				helpers.assert_eq(lines[1], case[2])
			end)
		end
	end)

	helpers.it("dictionary settings keep a stored false over a default that is on", function()
		with_settings({ config = HEADER .. "autocorrect = false\n", manifest = {
			default_for = function(path)
				if path == PATHS.languages or path == PATHS.disabled_apps or path == PATHS.next_word then return {} end
				return true
			end,
		} }, function(Settings)
			helpers.assert_eq(Settings.current(),
				{ autocorrect = false, completion = true, languages = {}, disabled_apps = {}, next_word = {} })
		end)
	end)

	helpers.it("dictionary settings mark exactly the stored leaves they keep", function()
		with_settings({}, function(Settings)
			helpers.assert_eq(marks_of(Settings, HEADER .. "autocorrect = false\ncompletion = true\nlanguages = []\n"
				.. 'disabled_apps = ["gimp"]\nnext_word = []\nunknown = 1\n'), { "hotstrings/dictionary/autocorrect",
				"hotstrings/dictionary/completion", "hotstrings/dictionary/disabled_apps", "hotstrings/dictionary/languages",
				"hotstrings/dictionary/next_word" })
			helpers.assert_eq(marks_of(Settings, HEADER .. "completion = true\n"), { "hotstrings/dictionary/completion" })
			helpers.assert_eq(marks_of(Settings, ""), {})
		end)
	end)

	helpers.it("dictionary settings refuse a leaf the manifest does not declare", function()
		for _, path in pairs(PATHS) do
			with_settings({ manifest = {
				find_entry_by_path = function(asked) if asked == path then return nil end; return { path = asked } end,
			} }, function(Settings)
				helpers.assert_contains(helpers.assert_throws(function() Settings.mark_config_reads({}, function() end) end),
					"the feature manifest does not declare " .. path)
			end)
		end
	end)
end

helpers.describe("dictionary settings reads, exactly", function()
	read_cases()
	read_shape_cases()
end)





-- ==================================
-- ==================================
-- ======= 3/ Unreadable file =======
-- ==================================
-- ==================================

helpers.describe("dictionary settings over an unreadable file", function()
	helpers.it("dictionary settings keep the layer off and say why, once", function()
		local reads = 0
		with_settings({ writer = { read_classified = function()
			reads = reads + 1
			return nil, "error", "permission denied"
		end } }, function(Settings, lines)
			local off = { autocorrect = false, completion = false, languages = {}, disabled_apps = {}, next_word = {} }
			helpers.assert_eq(Settings.current(), off, "no language either: the defaults are not in force")
			helpers.assert_eq(#lines, 2)
			helpers.assert_contains(lines[1], "error dictionary.settings Dictionary configuration refresh refused: ")
			helpers.assert_contains(lines[1], "dictionary configuration is unreadable: permission denied.")
			helpers.assert_eq(lines[2], "error dictionary.settings Dictionary configuration is unreadable; "
				.. "the layer stays off until a refresh succeeds.")
			helpers.assert_eq(Settings.current(), off)
			helpers.assert_eq(reads, 1, "the typing path never retries the disk")
		end)
	end)

	helpers.it("dictionary settings refuse malformed TOML and keep what was in force", function()
		with_settings({ config = HEADER .. "completion = true\n" }, function(Settings, lines)
			helpers.assert_eq(Settings.refresh(), true)
			Recorder.take(lines)
			write_config("[hotstrings.dictionary\ncompletion = = 1\n")
			helpers.assert_eq(Settings.refresh(), false)
			helpers.assert_contains(lines[#lines], "Dictionary configuration refresh refused: ")
			helpers.assert_contains(lines[#lines], "dictionary configuration is malformed")
			helpers.assert_eq(Settings.current().completion, true)
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 4/ Writing =======
-- ==========================
-- ==========================

--- Refused and accepted writes.
local function write_cases()
	helpers.it("dictionary settings refuse an unknown name or a wrong value before any write", function()
		local writes = 0
		with_settings({ config = "", writer = { batch_write = function() writes = writes + 1; return true end } },
			function(Settings)
				for _, name in ipairs({ "language", "PATH" }) do
					helpers.assert_eq(Recorder.refusal_at_caller(function() Settings.set(name, true) end),
						"unknown dictionary setting " .. name)
				end
				for _, case in ipairs({
					{ "autocorrect", "true", "boolean" }, { "completion", nil, "boolean" }, { "languages", "fr", "table" },
					{ "languages", { "fr", "" }, "table" }, { "disabled_apps", { 1 }, "table" },
					{ "disabled_apps", { gimp = "gimp" }, "table" },
				}) do
					helpers.assert_eq(Recorder.refusal_at_caller(function() Settings.set(case[1], case[2]) end),
						"dictionary setting " .. case[1] .. " needs a " .. case[3])
				end
				helpers.assert_eq(writes, 0)
			end)
	end)

	helpers.it("dictionary settings write one sorted leaf over the exact source they read", function()
		local source = "# kept\n" .. HEADER .. "completion = true\n"
		with_settings({ config = source }, function(Settings, lines, writer)
			local real, written = getmetatable(writer).__index, nil
			writer.batch_write = function(...)
				written = { n = select("#", ...), ... }
				return real.batch_write(...)
			end
			local given = { "zed", "Gimp" }
			helpers.assert_eq(Settings.set("disabled_apps", given), true)
			helpers.assert_eq(given, { "zed", "Gimp" }, "the caller's list is left as it was")
			helpers.assert_eq(written[1], Paths.config("config.toml"))
			helpers.assert_eq(#written[2], 1, "one operation")
			helpers.assert_eq(written[3], nil)
			helpers.assert_eq(written[4], { status = "ok", content = source })
			helpers.assert_eq(Decode(read_config()).hotstrings.dictionary,
				{ completion = true, disabled_apps = { "Gimp", "zed" } })
			helpers.assert_contains(read_config(), "# kept")
			helpers.assert_eq(Settings.current().disabled_apps, { "Gimp", "zed" }, "in force at once")
			helpers.assert_eq(lines[#lines - 1], "info dictionary.settings hotstrings.dictionary.disabled_apps updated.")
		end)
	end)

	helpers.it("dictionary settings create the file for the first write", function()
		with_settings({}, function(Settings, _, writer)
			local real, source = getmetatable(writer).__index, nil
			writer.batch_write = function(...) source = select(4, ...); return real.batch_write(...) end
			helpers.assert_eq(Settings.set("autocorrect", true), true)
			helpers.assert_eq(source, { status = "absent" })
			helpers.assert_eq(Decode(read_config()), { hotstrings = { dictionary = { autocorrect = true } } })
			helpers.assert_eq(Settings.set("autocorrect", false), true)
			helpers.assert_eq(Settings.current().autocorrect, false)
			helpers.assert_true(not read_config():find("autocorrect", 1, true), "a default is stored as an absence")
		end)
	end)
end

--- Every write that does not persist.
local function write_failure_cases()
	helpers.it("dictionary settings report a refused write and keep what was in force", function()
		local cases = {
			{ function() return false, "disk full" end, "disk full" },
			{ function() return "written", "not confirmed" end, "not confirmed" },
			{ function() error("writer broken", 0) end, "writer broken" },
		}
		for _, case in ipairs(cases) do
			with_settings({ config = HEADER .. "completion = true\n", writer = { batch_write = case[1] } },
				function(Settings, lines)
					Settings.current()
					Recorder.take(lines)
					helpers.assert_eq(Settings.set("completion", false), false, case[2])
					helpers.assert_eq(lines, { "error dictionary.settings hotstrings.dictionary.completion was not persisted: "
						.. case[2] .. "." })
					helpers.assert_eq(Settings.current().completion, true)
				end)
		end
	end)

	helpers.it("dictionary settings do not write over a file they cannot read", function()
		local writes = 0
		with_settings({ writer = {
			read_classified = function() return nil, "error", "permission denied" end,
			batch_write = function() writes = writes + 1; return true end,
		} }, function(Settings, lines)
			helpers.assert_eq(Settings.set("completion", true), false)
			helpers.assert_eq(writes, 0)
			helpers.assert_contains(lines[1], "hotstrings.dictionary.completion was not persisted: ")
			helpers.assert_contains(lines[1], "permission denied.")
		end)
	end)

	helpers.it("dictionary settings refuse to call committed a write they cannot read back", function()
		with_settings({ config = "" }, function(Settings, _, writer)
			local real, reads = getmetatable(writer).__index, 0
			writer.read_classified = function(...)
				reads = reads + 1
				if reads > 1 then return nil, "error", "vanished" end
				return real.read_classified(...)
			end
			helpers.assert_eq(Settings.set("completion", true), false)
			helpers.assert_eq(reads, 2)
		end)
	end)
end

helpers.describe("dictionary settings writes, exactly", function()
	write_cases()
	write_failure_cases()
end)
