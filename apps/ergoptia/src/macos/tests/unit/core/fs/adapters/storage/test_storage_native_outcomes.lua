--- tests/unit/core/fs/adapters/storage/test_storage_native_outcomes.lua

--- ==============================================================================
--- MODULE: Storage Native Outcomes
--- DESCRIPTION:
--- Every preference of the app goes through this adapter. Each public method is
--- driven over an hs.settings double with the documented returns (set answers
--- nothing, clear answers whether the key existed), then over every refusal of
--- each native step, so a caller always gets the exact outcome, the native calls
--- stay inside the ergopti. prefix, and a failure is logged once as an error.
--- ==============================================================================

local helpers = require("tests.helpers")
local ConfigKeys = require("settings._generated.keys")

local MODULE = "core.fs.adapters.storage"
local LOGGER = "core.logger.engine.logger"
-- The oldest former name of the app, which one historical key starts with.
local FORMER = require("core.fs._generated.app_dirs").migration.former_macos
local OLDEST_NAME = FORMER[#FORMER]
local MARKER = "ergopti.settings_namespace_migration_v1"

--- Runs a fresh adapter over one settings store.
--- `state.override[name]` replaces a native call; `state.calls` records them.
--- @param values table Physical key -> value.
--- @param body function Receives the adapter, the state and the store.
local function with_storage(values, body)
	local saved_hs = rawget(_G, "hs")
	local ok, err = xpcall(function()
		helpers.with_fresh_modules({ MODULE, LOGGER }, function()
			local state = { calls = {}, override = {}, logs = {} }
			local natives = {
				get = function(key) return values[key] end,
				set = function(key, value) values[key] = value end,
				clear = function(key) local existed = values[key] ~= nil; values[key] = nil; return existed end,
				-- Native builds expose dense values and name lookups together.
				getKeys = function()
					local keys = {}
					for key in pairs(values) do keys[#keys + 1] = key end
					for index = 1, #keys do keys[keys[index]] = true end
					return keys
				end,
			}
			local settings = {}
			for name, native in pairs(natives) do
				settings[name] = function(...)
					state.calls[#state.calls + 1] = name .. (select("#", ...) > 0 and " " .. tostring((...)) or "")
					local override = state.override[name]
					if override then
						local handled = table.pack(override(...))
						if handled.n > 0 then return table.unpack(handled, 1, handled.n) end
					end
					return native(...)
				end
			end
			_G.hs = { settings = settings }
			local logger = helpers.make_logger_stub()
			for _, level in ipairs({ "error", "warn", "info", "debug" }) do
				logger[level] = function(module, format, ...)
					assert(module == "core.fs.adapters.storage", "a foreign log module: " .. tostring(module))
					state.logs[#state.logs + 1] = { level, format:format(...) }
				end
			end
			--- Returns the recorded native calls and log levels, and forgets them.
			function state.take()
				local calls, levels = state.calls, {}
				for index, log in ipairs(state.logs) do levels[index] = log[1] end
				state.last = state.logs[#state.logs] and state.logs[#state.logs][2]
				state.calls, state.logs = {}, {}
				return calls, levels
			end
			package.loaded[LOGGER] = logger
			body(require(MODULE), state, values)
		end)
	end, debug.traceback)
	_G.hs = saved_hs
	if not ok then error(err, 0) end
end

local function raise() error("native refusal", 0) end
local function answer_false() return false end

--- Asserts one call: its packed results, the native calls and the log levels.
local function check(state, results, expected, calls, levels, label)
	helpers.assert_eq(results, expected, label)
	local seen_calls, seen_levels = state.take()
	helpers.assert_eq(seen_calls, calls, label)
	helpers.assert_eq(seen_levels, levels, label)
end

helpers.describe("Storage key admission", function()
	helpers.it("refuses every invalid key before any native call, once, as an error", function()
		with_storage({}, function(storage, state)
			for _, key in ipairs({ "", 42, false, "ergopti.", "ergopti.key" }) do
				for _, case in ipairs({
					{ "set", { false, n = 1 } }, { "get", { "fallback", n = 1 } }, { "read_exact", { false, nil, n = 2 } },
					{ "delete", { false, n = 1 } }, { "delete_exact", { false, n = 1 } }, { "has", { false, n = 1 } },
				}) do
					check(state, table.pack(storage[case[1]](key, "fallback")), case[2], {}, { "error" },
						case[1] .. " " .. tostring(key))
					helpers.assert_contains(state.last, case[1] .. "()")
				end
			end
		end)
	end)

	helpers.it("tells an empty key from an already namespaced one", function()
		with_storage({}, function(storage, state)
			storage.set("", 1); state.take()
			helpers.assert_contains(state.last, "non-empty string")
			storage.set("ergopti.key", 1); state.take()
			helpers.assert_contains(state.last, "not already namespaced")
		end)
	end)

	helpers.it("admits a key that only resembles the prefix", function()
		with_storage({}, function(storage, state, values)
			for _, key in ipairs({ "ergopti", "ergoptix", "x.ergopti.y", storage.PHYSICAL_PREFIX:upper() .. "a" }) do
				helpers.assert_eq(storage.set(key, 1), true, key)
				helpers.assert_eq(values["ergopti." .. key], 1, key)
			end
			helpers.assert_eq(storage.PHYSICAL_PREFIX, "ergopti.")
		end)
	end)
end)

helpers.describe("Storage reads and writes", function()
	helpers.it("answers stored, false and absent values exactly", function()
		with_storage({ ["ergopti.text"] = "v", ["ergopti.off"] = false }, function(storage, state)
			for _, case in ipairs({
				{ "get", "text", "v" }, { "get", "off", false }, { "get", "none", "fallback" },
				{ "has", "text", true }, { "has", "off", true }, { "has", "none", false },
			}) do
				check(state, table.pack(storage[case[1]](case[2], "fallback")), { case[3], n = 1 },
					{ "get ergopti." .. case[2] }, {}, case[1] .. " " .. case[2])
			end
			for key, value in pairs({ text = { true, "v", n = 2 }, off = { true, false, n = 2 }, none = { true, nil, n = 2 } }) do
				check(state, table.pack(storage.read_exact(key)), value, { "get ergopti." .. key }, {}, key)
			end
			helpers.assert_nil(storage.get("none"), "no default is nil")
		end)
	end)

	helpers.it("reports a raising read once and falls back", function()
		with_storage({ ["ergopti.a"] = 1 }, function(storage, state)
			state.override.get = raise
			check(state, table.pack(storage.get("a", "fallback")), { "fallback", n = 1 }, { "get ergopti.a" }, { "error" })
			check(state, table.pack(storage.read_exact("a")), { false, nil, n = 2 }, { "get ergopti.a" }, { "error" })
			check(state, table.pack(storage.has("a")), { false, n = 1 }, { "get ergopti.a" }, { "error" })
		end)
	end)

	helpers.it("writes once and refuses a raising or false setter", function()
		with_storage({}, function(storage, state, values)
			check(state, table.pack(storage.set("a", 7)), { true, n = 1 }, { "set ergopti.a" }, {})
			helpers.assert_eq(values, { ["ergopti.a"] = 7 })
			for _, native in ipairs({ raise, answer_false }) do
				state.override.set = native
				check(state, table.pack(storage.set("a", 8)), { false, n = 1 }, { "set ergopti.a" }, { "error" })
			end
			helpers.assert_eq(values, { ["ergopti.a"] = 7 })
		end)
	end)
end)

helpers.describe("Storage deletions", function()
	helpers.it("deletes a present key and accepts an absent one, in silence", function()
		with_storage({ ["ergopti.a"] = 1, ["ergopti.b"] = 2 }, function(storage, state, values)
			check(state, table.pack(storage.delete("a")), { true, n = 1 }, { "clear ergopti.a" }, {})
			check(state, table.pack(storage.delete("a")), { true, n = 1 }, { "clear ergopti.a", "get ergopti.a" }, {})
			check(state, table.pack(storage.delete_exact("b")), { true, n = 1 }, { "clear ergopti.b", "get ergopti.b" }, {})
			helpers.assert_eq(storage.delete_exact("b"), true)
			helpers.assert_eq(values, {})
		end)
	end)

	helpers.it("refuses, once, a clear that raises or leaves the key there", function()
		for _, method in ipairs({ "delete", "delete_exact" }) do
			with_storage({ ["ergopti.a"] = 1 }, function(storage, state)
				state.override.clear = raise
				check(state, table.pack(storage[method]("a")), { false, n = 1 }, { "clear ergopti.a" }, { "error" }, method)
				state.override.clear = answer_false
				check(state, table.pack(storage[method]("a")), { false, n = 1 }, { "clear ergopti.a", "get ergopti.a" },
					{ "error" }, method)
				-- A false clear whose readback raises proves no absence.
				state.override.get = raise
				check(state, table.pack(storage[method]("a")), { false, n = 1 }, { "clear ergopti.a", "get ergopti.a" },
					{ "error" }, method)
			end)
		end
	end)

	helpers.it("a readback that raises nothing useful is no absence", function()
		with_storage({ ["ergopti.a"] = 1 }, function(storage, state)
			state.override.clear = answer_false
			state.override.get = function() error(nil) end
			helpers.assert_eq(storage.delete("a"), false, "a nil error is not a nil value")
		end)
	end)

	helpers.it("delete_exact refuses what it cannot verify", function()
		with_storage({ ["ergopti.a"] = 1 }, function(storage, state)
			local reads = { "clear ergopti.a", "get ergopti.a" }
			state.override.get = raise
			check(state, table.pack(storage.delete_exact("a")), { false, n = 1 }, reads, { "error" }, "readback raises")
		end)
		-- A clear that succeeded: only the readback can refuse.
		with_storage({ ["ergopti.a"] = 1 }, function(storage, state)
			local reads = { "clear ergopti.a", "get ergopti.a" }
			state.override.get = function() return false end
			check(state, table.pack(storage.delete_exact("a")), { false, n = 1 }, reads, { "error" }, "a stored false remains")
		end)
	end)
end)

helpers.describe("Storage key catalogue", function()
	helpers.it("lists owned logical keys once, sorted", function()
		with_storage({ ["ergopti.b"] = 1, ["ergopti.a"] = 1, ["ergoptiXc"] = 1, foreign = 1, ["ergopti."] = 1 },
			function(storage, state)
				helpers.assert_eq(storage.keys(), { "", "a", "b" })
				state.override.getKeys = function() return { "ergopti.dense", ["ergopti.named"] = 5, [7] = 12, [true] = "ergopti.odd" } end
				helpers.assert_eq(storage.keys(), { "dense", "named", "odd" })
				local _, levels = state.take()
				helpers.assert_eq(levels, {})
			end)
	end)

	helpers.it("reports an unreadable catalogue instead of an empty one", function()
		for _, case in ipairs({ { raise, "native refusal" }, { function() return nil end, "not a table" },
			{ function() return "keys" end, "not a table" } }) do
			with_storage({ ["ergopti.a"] = 1 }, function(storage, state, values)
				state.override.getKeys = case[1]
				check(state, table.pack(storage.keys()), { {}, n = 1 }, { "getKeys" }, { "error" })
				helpers.assert_contains(state.last, case[2])
				check(state, table.pack(storage.clear()), { false, n = 1 }, { "getKeys" }, { "error" })
				check(state, table.pack(storage.migrate_legacy_namespace()), { false, n = 1 },
					{ "get " .. MARKER, "getKeys" }, { "error" })
				helpers.assert_eq(values, { ["ergopti.a"] = 1 })
			end)
		end
	end)

	helpers.it("clears every owned key in order and stops at the first refusal", function()
		with_storage({ ["ergopti.a"] = 1, ["ergopti.b"] = 2, ["ergopti.c"] = 3, foreign = 4 }, function(storage, state, values)
			state.override.clear = function(key) if key == "ergopti.b" then return false end end
			local refused = storage.clear()
			local calls, levels = state.take()
			helpers.assert_eq(refused, false)
			helpers.assert_eq(calls, { "getKeys", "clear ergopti.a", "get ergopti.a", "clear ergopti.b", "get ergopti.b" })
			helpers.assert_eq(levels, { "error", "error" }, "the deletion and the clear are both reported")
			helpers.assert_eq(values, { ["ergopti.b"] = 2, ["ergopti.c"] = 3, foreign = 4 })
			state.override.clear = nil
			helpers.assert_eq(storage.clear(), true)
			_, levels = state.take()
			helpers.assert_eq(levels, { "debug" })
			helpers.assert_eq(state.last, "clear(): removed 2 key(s).")
			helpers.assert_eq(values, { foreign = 4 })
		end)
	end)
end)

helpers.describe("Storage legacy namespace migration", function()
	helpers.it("moves every historical key to its own logical name", function()
		local renamed = {
			ergopti_hs_boot_ready_v1 = "hs_boot_ready_v1", ergopti_reload_in_progress = "reload_in_progress",
			ergopti_ui_restore_state = "ui_restore_state",
			[OLDEST_NAME .. ".synthetic_input.next_tag_sequence_v2"] = "synthetic_input.next_tag_sequence_v2",
		}
		for _, key in ipairs({ "i18n_locale", ConfigKeys.KEY.LLM_ENABLED, "llm_backend", "llm_debounce", "llm_max_words",
			"llm_min_words", "llm_temperature", "llm_context_length", "llm_pred_indent", "llm_nav_modifiers",
			"llm_val_modifiers", "llm_api_entries", "llm_api_entry_id", "llm_api_state_v1", "llm_api_keychain_cleanup_v1",
			"magickey_repeat_enabled", "hotstrings_section_red", "hotstrings_section_", "keyboard_shortcut_cmd_a" }) do
			renamed[key] = key
		end
		-- Names close to an owned one belong to another configuration.
		local values = { foreign = 1, xhotstrings_section_a = 2, hotstrings_sectionb = 3, llm_other = 4 }
		local expected = { foreign = 1, xhotstrings_section_a = 2, hotstrings_sectionb = 3, llm_other = 4, [MARKER] = true }
		for legacy, logical in pairs(renamed) do
			values[legacy], expected["ergopti." .. logical] = "of " .. legacy, "of " .. legacy
		end
		with_storage(values, function(storage, state)
			helpers.assert_eq(storage.migrate_legacy_namespace(), true)
			helpers.assert_eq(values, expected)
			local _, levels = state.take()
			helpers.assert_eq(levels, { "info" })
			check(state, table.pack(storage.migrate_legacy_namespace()), { true, n = 1 }, { "get " .. MARKER }, {},
				"a committed migration reads its marker only")
		end)
	end)

	helpers.it("runs again while its marker is anything but true", function()
		with_storage({ [MARKER] = "true", i18n_locale = "fr" }, function(storage, _, values)
			helpers.assert_eq(storage.migrate_legacy_namespace(), true)
			helpers.assert_eq(values, { [MARKER] = true, ["ergopti.i18n_locale"] = "fr" })
		end)
	end)

	helpers.it("moves a table by value and refuses a readback that differs", function()
		local source = { list = { 1, { deep = true } }, name = "n" }
		source.self = source
		local function copy(value, seen)
			if type(value) ~= "table" then return value end
			seen = seen or {}
			if seen[value] then return seen[value] end
			local out = {}
			seen[value] = out
			for key, child in pairs(value) do out[key] = copy(child, seen) end
			return out
		end
		for label, spoil in pairs({
			same = false,
			["another leaf"] = function(out) out.list[2].deep = false end,
			["another kind"] = function(out) out.name = 5 end,
			["a missing key"] = function(out) out.name = nil end,
			["an extra key"] = function(out) out.extra = 1 end,
			["no table"] = function() return "text" end,
			["a number"] = function() return 5 end,
		}) do
			with_storage({ llm_api_entries = source }, function(storage, state, values)
				state.override.set = function(key, value)
					if key == "ergopti.llm_api_entries" then
						local out = copy(value)
						values[key] = spoil and spoil(out) or out
						return nil
					end
				end
				local committed = storage.migrate_legacy_namespace()
				helpers.assert_eq(committed, spoil == false, label)
				helpers.assert_eq(values.llm_api_entries == nil, spoil == false, "the old value leaves only once copied: " .. label)
				helpers.assert_eq(values[MARKER], spoil == false and true or nil, label)
				local _, levels = state.take()
				helpers.assert_eq(levels, { spoil and "error" or "info" }, label)
			end)
		end
	end)
end)

helpers.describe("Storage legacy namespace migration refusals", function()
	helpers.it("stops at each refused native step, with its cause, and keeps the old value", function()
		local LEGACY, TARGET = "i18n_locale", "ergopti.i18n_locale"
		--- Refuses the nth call that names one key.
		local function nth(wanted, count, action)
			local seen = 0
			return function(key)
				if key ~= wanted then return end
				seen = seen + 1
				if seen == count then return action() end
			end
		end
		for _, case in ipairs({
			{ "marker read raises", "get", MARKER, 1, raise, "native refusal", true },
			{ "legacy read raises", "get", LEGACY, 1, raise, "native refusal", true },
			{ "target read raises", "get", TARGET, 1, raise, "native refusal", true },
			{ "target write raises", "set", TARGET, 1, raise, "native refusal", true },
			{ "target write answers false", "set", TARGET, 1, answer_false, "false", true },
			{ "target readback raises", "get", TARGET, 2, raise, "native refusal", true },
			{ "target readback differs", "get", TARGET, 2, function() return "en" end, "readback mismatch", true },
			{ "legacy clear raises", "clear", LEGACY, 1, raise, "native refusal", true },
			{ "legacy clear answers false", "clear", LEGACY, 1, answer_false, "false", true },
			{ "legacy readback raises", "get", LEGACY, 2, raise, "native refusal", false },
			{ "legacy remains", "get", LEGACY, 2, function() return "fr" end, "remained after clear", false },
			{ "marker write raises", "set", MARKER, 1, raise, "native refusal", false },
			{ "marker write answers false", "set", MARKER, 1, answer_false, "false", false },
			{ "marker readback raises", "get", MARKER, 2, raise, "readback failed", false },
			{ "marker readback differs", "get", MARKER, 2, function() return 1 end, "readback failed", false },
		}) do
			with_storage({ [LEGACY] = "fr" }, function(storage, state, values)
				state.override[case[2]] = nth(case[3], case[4], case[5])
				helpers.assert_eq(table.pack(storage.migrate_legacy_namespace()), { false, n = 1 }, case[1])
				local _, levels = state.take()
				helpers.assert_eq(levels, { "error" }, case[1])
				helpers.assert_contains(state.last, case[6])
				helpers.assert_eq(values[LEGACY], case[7] and "fr" or nil, case[1])
				-- The next boot finishes what this one could not.
				state.override = {}
				helpers.assert_eq(storage.migrate_legacy_namespace(), true, case[1] .. ", retried")
				helpers.assert_eq(values, { [TARGET] = "fr", [MARKER] = true }, case[1])
			end)
		end
	end)

	helpers.it("refuses a number that reads back as a table", function()
		with_storage({ llm_debounce = 5 }, function(storage, state, values)
			state.override.set = function(key)
				if key == "ergopti.llm_debounce" then values[key] = { 5 }; return true end
			end
			helpers.assert_eq(storage.migrate_legacy_namespace(), false)
			helpers.assert_eq(values.llm_debounce, 5)
			helpers.assert_nil(values[MARKER])
		end)
	end)

	helpers.it("does nothing while an owner holds one of its keys or its marker", function()
		for _, alias in ipairs({ "settings_namespace_migration_v1", "i18n_locale", "reload_in_progress" }) do
			with_storage({ i18n_locale = "fr" }, function(storage, state, values)
				assert(storage.acquire_owned({}, { alias }))
				state.take()
				check(state, table.pack(storage.migrate_legacy_namespace()), { false, n = 1 },
					{ "get " .. MARKER, "getKeys" }, {}, alias)
				helpers.assert_eq(values, { i18n_locale = "fr" })
			end)
		end
	end)
end)

helpers.describe("Storage aliases held by an owner", function()
	helpers.it("stop a migration that already began when the alias was acquired", function()
		with_storage({ i18n_locale = "fr", llm_backend = "mlx" }, function(storage, state, values)
			state.override.set = function(key)
				if key == "ergopti.i18n_locale" then assert(storage.acquire_owned({}, { "llm_backend" })) end
			end
			helpers.assert_eq(storage.migrate_legacy_namespace(), false)
			helpers.assert_eq(values, { ["ergopti.i18n_locale"] = "fr", llm_backend = "mlx" })
			local _, levels = state.take()
			helpers.assert_eq(levels, { "error" })
			helpers.assert_contains(state.last, "alias is acquired")
		end)
	end)

	helpers.it("refuse every direct change before any native call", function()
		with_storage({ ["ergopti.a"] = 1 }, function(storage, state, values)
			local owner = {}
			assert(storage.acquire_owned(owner, { "a" }))
			for _, method in ipairs({ "set", "delete", "delete_exact" }) do
				check(state, table.pack(storage[method]("a", 2)), { false, n = 1 }, {}, {}, method)
			end
			check(state, table.pack(storage.clear()), { false, n = 1 }, {}, {})
			helpers.assert_eq(storage.get("a"), 1, "reading stays allowed")
			assert(storage.release_owned(owner))
			helpers.assert_eq(storage.set("a", 2), true)
			helpers.assert_eq(values["ergopti.a"], 2)
		end)
	end)
end)

return true
