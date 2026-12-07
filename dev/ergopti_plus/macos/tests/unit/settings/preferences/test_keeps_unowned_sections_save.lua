--- tests/unit/settings/preferences/test_keeps_unowned_sections_save.lua

--- ==============================================================================
--- MODULE: Preferences Keep Sections They Do Not Own
--- DESCRIPTION:
--- Preferences.save serialised only its own sections and replaced config.toml
--- wholesale, so [_meta] (the schema version the boot migration stamps), the
--- expert [script] and [features] overrides config_overrides reads, and any
--- other top-level table vanished at the first menu change. The next boot then
--- took the file for an unstamped one and migrated it again. These tests pin
--- that a save keeps every top-level table outside the sections it owns, that
--- the sections it owns still come from the state, and that a file it can no
--- longer decode is never replaced by the owned sections alone.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.infra.preferences.preferences_keeps_unowned_sections_fixture"] = nil
local Fixture = require("tests.support.infra.preferences.preferences_keeps_unowned_sections_fixture")
local PATH = Fixture.PATH
local SOURCE = Fixture.SOURCE
local TomlCodec = Fixture.TomlCodec
local TomlWriter = Fixture.TomlWriter
local load_preferences = Fixture.load_preferences





helpers.describe("Preferences.save keeps what it does not own (preferences-unowned-sections)", function()
	helpers.it("keeps [_meta], [script], [features] and every other foreign table", function()
		local disk = { [PATH] = SOURCE }
		local preferences = load_preferences(disk)
		preferences.load(PATH)
		helpers.assert_eq(preferences.save(PATH, {}, {}, {}), true)
		local decoded = TomlCodec.decode(disk[PATH])
		helpers.assert_eq(decoded._meta, { schema_version = 3 }, "the schema stamp survives a save")
		helpers.assert_eq(decoded.script, { log_level = "DEBUG" }, "the expert [script] layer survives")
		helpers.assert_eq(decoded.features, { preview_star_enabled = false }, "the expert [features] layer survives")
		helpers.assert_eq(decoded.another_reader, { kept = 1, child = { deep = { "a", "b" } } },
			"a table another reader owns survives with its sub-tables")
	end)

	helpers.it("updates owned leaves without discarding unknown siblings", function()
		local disk = { [PATH] = SOURCE }
		local preferences = load_preferences(disk)
		preferences.load(PATH)
		helpers.assert_eq(preferences.save(PATH, { gestures = false }, {}, {}), true)
		local decoded = TomlCodec.decode(disk[PATH])
		helpers.assert_nil(decoded.gestures.enabled, "neutral absence represents the desired false value")
		helpers.assert_eq(decoded.gestures.stale_owned_key, "x",
			"owning a feature does not authorize deleting an unknown sibling")
	end)

	helpers.it("never replaces a file it can no longer decode with its own sections alone", function()
		local path = "/virtual/preferences_unowned/corrupt.toml"
		local corrupt = "[script\nlog_level = \"DEBUG\"\n"
		local disk = { [path] = corrupt }
		local preferences, writes = load_preferences(disk)
		helpers.assert_eq(select(2, preferences.load(path)), "corrupt")
		helpers.assert_eq(preferences.save(path, { gestures = false }, {}, {}), false,
			"a save that cannot keep the other tables must not publish")
		helpers.assert_eq(#writes, 0, "nothing reaches the adapter")
		helpers.assert_eq(disk[path], corrupt, "the file keeps its exact bytes")
	end)

	helpers.it("stamps a file it creates with the rows the boot migration registered", function()
		local path = "/virtual/preferences_unowned/created.toml"
		local disk = {}
		local preferences = load_preferences(disk)
		helpers.assert_eq(select(2, preferences.load(path)), "absent")
		TomlWriter.set_create_rows(path, { { section = "_meta", key = "schema_version", value = 3 } })
		helpers.assert_eq(preferences.save(path, {}, {}, {}), true)
		helpers.assert_eq(TomlCodec.decode(disk[path])._meta, { schema_version = 3 },
			"a file this build creates is at this build's version")
	end)

	helpers.it("refuses to save over a file this session must not write", function()
		local path = "/virtual/preferences_unowned/refused.toml"
		local disk = { [path] = SOURCE }
		local preferences, writes = load_preferences(disk)
		preferences.load(path)
		TomlWriter.refuse_writes(path, "the file declares a newer schema")
		helpers.assert_eq(preferences.save(path, {}, {}, {}), false)
		helpers.assert_eq(#writes, 0, "nothing reaches the adapter")
		helpers.assert_eq(disk[path], SOURCE)
	end)
end)

helpers.describe("A leftover section-order table is not a preference", function()
	local LeafRows = require("core.text.engine.toml_codec.leaf_rows")
	local Outdated = require("settings.engine.migration.outdated")
	-- The user-facing section reordering was removed (config v26 deletes the
	-- table). Until that migration runs, the table is foreign data: loading must
	-- not adopt it into state and a save must neither rewrite nor drop it.
	local source = '[hotstrings.groups]\nautocorrection = false\n[hotstrings.order_overrides]\nalpha = ["two", "one"]\n[future]\nkeep = "independent"\n'

	helpers.it("loads no section order, marks nothing and keeps the table through a save", function()
		helpers.with_stub_scope({ "settings.engine.preferences.preferences", "core.fs.adapters.file_system", "core.logger.engine.logger", "core.logger.engine.shim" }, function()
			local errors = {}
			local logger = helpers.make_logger_stub()
			logger.error = function(_, fmt, ...) errors[#errors + 1] = string.format(fmt, ...) end
			package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
			package.loaded["core.fs.adapters.file_system"] = nil
			Outdated.reset_for_tests()
			local preferences = helpers.load_with_stubs("settings.engine.preferences.preferences")
			local path = os.tmpname()
			local file = assert(io.open(path, "wb")); assert(file:write(source)); assert(file:close())
			local ok, err = xpcall(function()
				local state, status = preferences.load(path)
				helpers.assert_eq(status, "ok")
				helpers.assert_eq(state.hotstrings.autocorrection, false, "the owned neighbour was read")
				helpers.assert_nil(state.sections_order_overrides, "no state key owns the retired table")
				helpers.assert_nil(preferences.build_initial_state({}, {}, {}).sections_order_overrides)
				local decoded, shapes = LeafRows.decode_source(source)
				local marks = {}
				preferences.mark_config_reads(decoded, function(...)
					marks[require("core.text.engine.toml_codec.key_path").render({ ... })] = true
				end, shapes)
				for mark in pairs(marks) do
					helpers.assert_nil(mark:find("order_overrides", 1, true), "retired path is not read: " .. mark)
				end
				state.gestures = true
				helpers.assert_eq(preferences.save(path, state, {}, {}), true)
				local current = assert(io.open(path, "rb")); local written = assert(current:read("*a")); assert(current:close())
				local saved = TomlCodec.decode(written)
				helpers.assert_eq(saved.hotstrings.order_overrides, { alpha = { "two", "one" } },
					"the retired table is left to its migration, not rewritten by a save")
				helpers.assert_eq(saved.future, { keep = "independent" })
				helpers.assert_eq(#errors, 0)
			end, debug.traceback)
			os.remove(path)
			if not ok then error(err, 0) end
		end)
	end)
end)

helpers.describe("Obsolete scalar user-model list preservation", function()
	local LeafRows = require("core.text.engine.toml_codec.leaf_rows")
	local Outdated = require("settings.engine.migration.outdated")
	local Manifest = require("menu.engine.manifest_reader")
	local tail = '[llm.models]\nuser_models = TOKEN\nactive_backend = "ollama"\n[future]\nkeep = "independent"\nempty = []\nitems = [1, 2]\n"literal.dot" = { stamp = 2026-10-05T10:20:30Z, child = [] }\n'

	local function with_file(source, body)
		helpers.with_stub_scope({ "settings.engine.preferences.preferences", "core.fs.adapters.file_system", "core.logger.engine.logger", "core.logger.engine.shim" }, function()
			local warnings, errors = {}, {}
			local logger = helpers.make_logger_stub()
			logger.warn = function(_, fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end
			logger.error = function(_, fmt, ...) errors[#errors + 1] = string.format(fmt, ...) end
			package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
			package.loaded["core.fs.adapters.file_system"] = nil
			Outdated.reset_for_tests()
			local preferences = helpers.load_with_stubs("settings.engine.preferences.preferences")
			local path = os.tmpname()
			local function write(bytes)
				local file = assert(io.open(path, "wb")); assert(file:write(bytes)); assert(file:close())
			end
			local function read()
				local file = assert(io.open(path, "rb")); local bytes = assert(file:read("*a"))
				assert(file:close()); return bytes
			end
			write(source)
			local ok, err = xpcall(function() body(preferences, path, read, write, warnings, errors) end, debug.traceback)
			os.remove(path)
			if not ok then error(err, 0) end
		end)
	end

	local function neutral_state(preferences, path)
		local saved, status = preferences.load(path)
		helpers.assert_eq(status, "ok")
		helpers.assert_eq(saved.llm_user_models, nil, "obsolete list never enters native runtime")
		local state = { llm_user_models = Manifest.default_for("llm.models.user_models"), gestures = true }
		helpers.assert_eq(state.llm_user_models, {}, "consume the published native default")
		preferences.merge_saved_data(state, saved)
		return state
	end

	local function clear_rows()
		local rows = {}
		for _, row in ipairs(Manifest.scope_operations("llm", "clear")) do
			if row.section == "llm.models" and row.key == "user_models" then rows[#rows + 1] = row end
		end
		helpers.assert_eq(#rows, 1, "actual published scope must own the exact optional list")
		helpers.assert_eq(rows[1].delete, true)
		return rows
	end

	for _, vector in ipairs({
		{ id = "false", token = "false", value = false }, { id = "true", token = "true", value = true },
		{ id = "integer", token = "42", value = 42 }, { id = "float", token = "1.25", value = 1.25 },
		{ id = "text", token = '"obsolete"', value = "obsolete" },
	}) do
		helpers.it("preserves the complete file model for " .. vector.id .. " during a default-carried unrelated save", function()
			with_file(tail:gsub("TOKEN", vector.token), function(preferences, path, read, _, warnings, errors)
				local state = neutral_state(preferences, path)
				local marks = {}
				local document, shapes = LeafRows.decode_source(read())
				preferences.mark_config_reads(document, function(...) marks[table.concat({ ... }, ".")] = true end, shapes)
				helpers.assert_eq(marks["llm.models.user_models"], nil, "cleanup retains ownership of the obsolete leaf")
				helpers.assert_eq(#warnings, 1, "load and cleanup-read warn once through the same policy")
				helpers.assert_contains(warnings[1], "llm.models.user_models")
				helpers.assert_eq(preferences.save(path, state, {}, {}), true)
				helpers.assert_eq(TomlCodec.decode(read()), {
					llm = { models = { user_models = vector.value, active_backend = "ollama" } },
					future = { keep = "independent", empty = {}, items = { 1, 2 },
						["literal.dot"] = { stamp = "2026-10-05T10:20:30Z", child = {} } },
					gestures = { enabled = true }, hotstrings = { modules = {} }, shortcuts = { keys = {} },
				}, "independent complete preserved-source model")
				helpers.assert_contains(read(), "empty = []")
				helpers.assert_contains(read(), "2026-10-05T10:20:30Z")
				helpers.assert_eq(#errors, 0)
			end)
		end)
	end

	for _, source in ipairs({
		'llm = { models = { user_models = false, active_backend = "ollama" }, future = { keep = [] } }\n',
		'llm.models.user_models = false\nllm.models.active_backend = "ollama"\n',
		'["llm"."models"]\n"user_models" = false\nactive_backend = "ollama"\n',
	}) do
		helpers.it("preserves an admitted equivalent scalar source spelling through ordinary save and actual neutral scope", function()
			with_file(source, function(preferences, path, read, _, warnings)
				local state = neutral_state(preferences, path)
				helpers.assert_eq(preferences.save(path, state, {}, {}), true)
				local snapshot = preferences.source_snapshot(path)
				local rows = preferences.prepare_llm_updates(snapshot, clear_rows())
				helpers.assert_eq(TomlWriter.batch_write(path, rows, require("core.fs.adapters.file_system"), snapshot), true)
				helpers.assert_eq(TomlCodec.decode(read()).llm.models, { user_models = false, active_backend = "ollama" })
				helpers.assert_eq(#warnings, 1)
			end)
		end)
	end

	helpers.it("preserves the obsolete leaf while the real neutral scope updates a valid sibling", function()
		with_file('[llm.models]\nuser_models = false\nactive_backend = "mlx"\n[future]\nempty = []\n', function(preferences, path, read)
			neutral_state(preferences, path)
			local snapshot = preferences.source_snapshot(path)
			local rows = clear_rows(); rows[#rows + 1] = { section = "llm.models", key = "active_backend", value = "ollama" }
			local prepared = preferences.prepare_llm_updates(snapshot, rows)
			helpers.assert_eq(#prepared, 1, "only the declared neutral list delete is suppressed")
			helpers.assert_eq(TomlWriter.batch_write(path, prepared, require("core.fs.adapters.file_system"), snapshot), true)
			helpers.assert_eq(TomlCodec.decode(read()), { llm = { models = { user_models = false, active_backend = "ollama" } }, future = { empty = {} } })
			helpers.assert_contains(read(), "empty = []")
		end)
	end)

	helpers.it("refuses nonneutral complete snapshots and scope replacements before publication", function()
		with_file(tail:gsub("TOKEN", "false"), function(preferences, path, read, _, _, errors)
			neutral_state(preferences, path)
			local original = read()
			for _, candidate in ipairs({ { { backend = "ollama", name = "new-valid-model" } }, false, 9, { named = "unsupported" } }) do
				helpers.assert_eq(preferences.save(path, { llm_user_models = candidate, gestures = true }, {}, {}), false)
				helpers.assert_eq(read(), original)
				helpers.assert_contains(errors[#errors], "llm.models.user_models")
				helpers.assert_contains(errors[#errors], "manual source cleanup")
				local err = helpers.assert_throws(function()
					preferences.prepare_llm_updates(preferences.source_snapshot(path),
						{ { section = "llm.models", key = "user_models", value = candidate } })
				end)
				helpers.assert_contains(tostring(err), "manual source cleanup")
				helpers.assert_eq(read(), original)
			end
		end)
	end)

	helpers.it("admits a valid model edit only after explicit source repair and reload", function()
		with_file('[llm.models]\nuser_models = false\n[future]\nempty = []\n', function(preferences, path, read, write)
			neutral_state(preferences, path)
			local state = { llm_user_models = { { backend = "ollama", name = "new-valid-model" } } }
			helpers.assert_eq(preferences.save(path, state, {}, {}), false)
			write('[llm.models]\nuser_models = []\n[future]\nempty = []\n')
			helpers.assert_eq(select(2, preferences.load(path)), "ok")
			helpers.assert_eq(preferences.save(path, state, {}, {}), true)
			helpers.assert_eq(TomlCodec.decode(read()), { llm = { models = { user_models = { { backend = "ollama", name = "new-valid-model" } } } },
				future = { empty = {} }, hotstrings = { modules = {} }, shortcuts = { keys = {} } })
		end)
	end)

	helpers.it("refuses a stale snapshot and preserves the newer obsolete generation on ordinary retry", function()
		with_file('[llm.models]\nuser_models = false\n[future]\nempty = []\n', function(preferences, path, read, write)
			local state = neutral_state(preferences, path)
			local later = '[llm.models]\nuser_models = 19\n[future]\nempty = []\nkeep = "later"\n'
			write(later)
			helpers.assert_eq(preferences.save(path, state, {}, {}), false)
			helpers.assert_eq(read(), later, "source mismatch never overwrites the newer file")
			helpers.assert_eq(preferences.save(path, state, {}, {}), true)
			helpers.assert_eq(TomlCodec.decode(read()), { llm = { models = { user_models = 19 } },
				future = { empty = {}, keep = "later" }, gestures = { enabled = true }, hotstrings = { modules = {} }, shortcuts = { keys = {} } })
		end)
	end)

	for _, source in ipairs({ '[llm.models]\nuser_models = []\n', '[llm.models.user_models]\n' }) do
		helpers.it("retains the valid empty-array and historical empty-header runtime contracts", function()
			with_file(source, function(preferences, path, _, _, warnings)
				local saved, status = preferences.load(path)
				helpers.assert_eq(status, "ok"); helpers.assert_eq(saved.llm_user_models, {})
				helpers.assert_eq(preferences.save(path, { llm_user_models = {} }, {}, {}), true)
				helpers.assert_eq(#warnings, 0)
			end)
		end)
	end
end)
