--- _shared/tests/lua/settings_migration/migrate_registry_mutation_contract.lua

--- ==============================================================================
--- MODULE: Migration Registry Contract
--- DESCRIPTION:
--- What a migration registry may write: every field each op needs, every op it
--- refuses with the reason it gives, and the chain of steps from the oldest
--- supported version to the current one.
--- ==============================================================================

local helpers

local Engine = require("settings.engine.migration.migrate")
local Writer = require("core.text.engine.toml_codec.writer")
local ScratchPath = require("tests.lua.core.scratch_path")
local OP_PREFIX = "step 'v1_to_v2' op 1: "

-- One complete op per kind: its required fields, then the optional ones.
local COMPLETE = {
	rename = { { section = "a", key = "b" }, { to_section = "c", to_key = "d" } },
	rename_prefix = { { section = "a", prefix = "old_", to_prefix = "new_" }, {} },
	copy_if_absent = { { section = "a", key = "b" }, { to_section = "c", to_key = "d" } },
	move_ergopti_variant = { { section = "a", key = "b", to_key = "c", base_key = "d", alt_gr_key = "e",
		source_key = "f", false_variant = "plain", true_variant = "plus" }, { neutral_variant = "none" } },
	move_chord_action = { { section = "a", key = "b", to_section = "c", action = "copy", conditional_key = "d",
		disabled_action = "none", platform = "macos" }, {} },
	move_section = { { section = "a", to_section = "c" }, {} },
	merge_into = { { section = "a", to_section = "c" }, {} },
	map_value = { { section = "a", key = "b", map = { { from = 1, to = "one" } } }, {} },
	wrap_value = { { section = "a", key = "b", to_key = "enabled" }, {} },
	rebuild_map = { { section = "a", key = "b" }, { member_fields = { "x" } } },
	encode_value = { { section = "a", key = "b", to_section = "c", to_key = "d", encoding = "user_profile_registry" }, {} },
	delete = { { section = "a" }, { key = "b" } },
	delete_when = { { section = "a", key = "b", when_key = "c", when_value = false }, {} },
	set_if_absent = { { section = "a", key = "b", value = true }, {} },
	set_if_absent_when = { { section = "a", key = "b", value = true,
		when = { { section = "a", key = "c", value = 1 } } }, {} },
	import_companion = { { file = "tap_hold.toml", section = "a", to_section = "c" }, { key = "b" } },
}

--- The complete op of one kind with some fields replaced.
local function op_of(kind, changes)
	local op = { op = kind }
	for _, fields in ipairs(COMPLETE[kind]) do
		for field, value in pairs(fields) do op[field] = value end
	end
	for field, value in pairs(changes or {}) do op[field] = value end
	return op
end

--- A copy of an op without one field.
local function without(op, field)
	local out = {}
	for name, value in pairs(op) do if name ~= field then out[name] = value end end
	return out
end

local function step(from, ops)
	return { from = from, to = from + 1, drivers = { "hs", "linux" }, reason = "Contract.", ops = ops or {} }
end

--- The registry (or its refusal) of one step holding one op.
local function validate_op(op)
	return Engine.validate_registry({ registry = { current_version = 2, unstamped_version = 1 },
		steps = { v1_to_v2 = step(1, { op }) } })
end

local function assert_accepted(op, label)
	local registry, detail = validate_op(op)
	helpers.assert_eq(detail, nil, label)
	helpers.assert_eq(registry.steps[1].ops, { op }, label)
end

local function assert_refused(op, reason)
	local registry, detail = validate_op(op)
	helpers.assert_nil(registry, "accepted instead of: " .. reason)
	helpers.assert_eq(detail, OP_PREFIX .. reason)
end

--- The registry (or its refusal) of a [registry] table and steps.
local function validate(versions, steps) return Engine.validate_registry({ registry = versions, steps = steps }) end

--- Registers the cases of "the fields of an op".
local function cases_the_fields_of_an_op()
	for kind, fields in pairs(COMPLETE) do
		helpers.it(kind .. " takes its fields and no other", function()
			assert_accepted(op_of(kind), "with every field")
			local bare = op_of(kind)
			for field in pairs(fields[2]) do bare = without(bare, field) end
			-- A rename or a copy needs one of its two optional targets.
			if kind == "rename" or kind == "copy_if_absent" then
				assert_refused(bare, kind .. " needs to_section or to_key")
				for field, value in pairs(fields[2]) do
					local one = without(bare, "none")
					one[field] = value
					assert_accepted(one, "with only " .. field)
				end
			else
				assert_accepted(bare, "without its optional fields")
			end
			for field in pairs(fields[1]) do
				assert_refused(without(op_of(kind), field), kind .. " needs '" .. field .. "'")
			end
			assert_refused(op_of(kind, { extra = 1 }), kind .. " does not take 'extra'")
		end)
	end

	helpers.it("refuses what is no op of the closed set", function()
		assert_refused("rename", "an op must be a table")
		assert_refused({ op = "erase", section = "a" }, "unknown op 'erase'")
		assert_refused({ section = "a" }, "unknown op 'nil'")
	end)

	helpers.it("reads a section as a dotted path of bare segments", function()
		for _, path in ipairs({ "a", "a.b", "a-1.b_2.C" }) do
			assert_accepted(op_of("move_section", { section = path }), path)
			assert_accepted(op_of("move_section", { to_section = path }), path)
		end
		for _, path in ipairs({ "", ".", "a.", ".a", "a..b", "a b", "a.\"b\"", 5, { "a" }, true }) do
			assert_refused(op_of("move_section", { section = path }),
				"'section' must be a dotted path of bare segments")
			assert_refused(op_of("move_section", { to_section = path }),
				"'to_section' must be a dotted path of bare segments")
		end
	end)

	helpers.it("reads a key as one bare segment", function()
		for _, key in ipairs({ "b", "b-1_C" }) do assert_accepted(op_of("rename", { key = key }), key) end
		for _, key in ipairs({ "", "a.b", "a b", 5, { "a" } }) do
			assert_refused(op_of("rename", { key = key }), "'key' must be one bare segment")
			assert_refused(op_of("rename", { to_key = key }), "'to_key' must be one bare segment")
			assert_refused(op_of("move_chord_action", { conditional_key = key }),
				"'conditional_key' must be one bare segment")
		end
	end)
end


--- Registers the cases of "the values of an op" (part 1 of 2).
local function cases_the_values_of_an_op_1()
	helpers.it("encodes with the one known encoding", function()
		assert_refused(op_of("encode_value", { encoding = "base64" }), "encode_value names no known encoding")
	end)

	helpers.it("renames a prefix into one that never matches it again", function()
		assert_accepted(op_of("rename_prefix", { prefix = "ab", to_prefix = "ac" }), "a shared start is no extension")
		assert_accepted(op_of("rename_prefix", { prefix = "xab", to_prefix = "yab" }), "a shared end is no extension")
		assert_accepted(op_of("rename_prefix", { prefix = "b", to_prefix = "ab" }), "containing is not extending")
		for _, text in ipairs({ "", "a.", 5 }) do
			assert_refused(op_of("rename_prefix", { prefix = text }), "'prefix' and 'to_prefix' must be bare key text")
			assert_refused(op_of("rename_prefix", { to_prefix = text }), "'prefix' and 'to_prefix' must be bare key text")
		end
		for _, pair in ipairs({ { "ab", "abc" }, { "abc", "ab" }, { "ab", "ab" } }) do
			assert_refused(op_of("rename_prefix", { prefix = pair[1], to_prefix = pair[2] }),
				"rename_prefix prefixes must not extend each other")
		end
	end)

	helpers.it("moves a layout variant between distinct bare names", function()
		for _, field in ipairs({ "base_key", "alt_gr_key", "source_key", "false_variant", "true_variant" }) do
			assert_refused(op_of("move_ergopti_variant", { [field] = "a b" }),
				"variant intent fields must be declared bare identifiers")
		end
		local distinct = "variant handoff requires distinct source, destination and choices"
		assert_refused(op_of("move_ergopti_variant", { to_key = "b" }), distinct)
		assert_refused(op_of("move_ergopti_variant", { true_variant = "plain" }), distinct)
		for _, neutral in ipairs({ "a b", 5, "plain", "plus" }) do
			assert_refused(op_of("move_ergopti_variant", { neutral_variant = neutral }),
				"neutral variant must be a distinct declared bare identifier")
		end
		for field, taken in pairs({ base_key = "b", alt_gr_key = "c", source_key = "d" }) do
			assert_refused(op_of("move_ergopti_variant", { [field] = taken }), "variant intent participants must be distinct")
		end
		assert_refused(op_of("move_ergopti_variant", { source_key = "e" }), "variant intent participants must be distinct")
	end)

	helpers.it("moves a chord action to another section of macOS", function()
		assert_refused(op_of("move_chord_action", { platform = "linux" }), "move_chord_action requires platform macos")
		for _, field in ipairs({ "action", "disabled_action" }) do
			assert_refused(op_of("move_chord_action", { [field] = "a b" }), "'" .. field .. "' must be an action id")
		end
		assert_refused(op_of("move_chord_action", { to_section = "a" }), "move_chord_action must change section")
	end)

	helpers.it("rebuilds a map of tables from distinct bare fields", function()
		assert_accepted(op_of("rebuild_map", { member_fields = { "x", "y" } }), "two fields")
		for _, fields in ipairs({ "x", {}, { x = "x" } }) do
			assert_refused(op_of("rebuild_map", { member_fields = fields }),
				"rebuild_map member_fields must be a non-empty array")
		end
		for _, fields in ipairs({ { "x", "a b" }, { "x", "x" }, { "x", 5 } }) do
			assert_refused(op_of("rebuild_map", { member_fields = fields }),
				"rebuild_map member_fields must be distinct bare keys")
		end
	end)

	helpers.it("maps scalars to scalars", function()
		assert_accepted(op_of("map_value", { map = { { from = "a", to = 1 }, { from = false, to = true } } }), "scalars")
		for _, map in ipairs({ "x", {}, { from = 1, to = 2 } }) do
			assert_refused(op_of("map_value", { map = map }), "map_value needs a non-empty map")
		end
		for _, pair in ipairs({ 5, "x", { to = 1 }, { from = 1 }, { from = {}, to = 1 }, { from = 1, to = {} },
			{ from = 1, to = 2, note = "x" } }) do
			assert_refused(op_of("map_value", { map = { { from = 1, to = 2 }, pair } }),
				"each map entry is { from, to } with scalar values")
		end
	end)
end

--- Registers the cases of "the values of an op" (part 2 of 2).
local function cases_the_values_of_an_op_2()
	helpers.it("deletes on a scalar witness beside the key", function()
		assert_refused(op_of("delete_when", { when_value = {} }), "delete_when compares a scalar when_value")
		for _, key in ipairs({ "a b", 5, "b" }) do
			assert_refused(op_of("delete_when", { when_key = key }), "delete_when needs a bare when_key other than its key")
		end
	end)

	helpers.it("sets a scalar or an array of scalars", function()
		for _, value in ipairs({ "text", 0, false, {}, { 1, "a", true } }) do
			assert_accepted(op_of("set_if_absent", { value = value }), type(value))
		end
		assert_refused(op_of("set_if_absent", { value = { a = 1 } }), "set_if_absent writes a scalar or an array")
		assert_refused(op_of("set_if_absent", { value = { 1, {} } }), "set_if_absent arrays hold scalars only")
	end)

	helpers.it("gives the refusal of a condition", function()
		assert_refused(op_of("set_if_absent_when", { value = {} }), "set_if_absent_when writes a scalar")
		assert_refused(op_of("set_if_absent_when", { when = {} }), "set_if_absent_when needs a non-empty when")
	end)

	helpers.it("names a companion file bare", function()
		assert_accepted(op_of("import_companion", { file = "tap-hold_2.toml" }), "a bare name")
		for _, file in ipairs({ 5, true, "tap_hold", "tap_hold.json", "a/tap_hold.toml", "../tap_hold.toml", ".toml",
			"tap_hold.toml.bak" }) do
			assert_refused(op_of("import_companion", { file = file }), "import_companion names its file bare, as name.toml")
		end
	end)
end


--- Registers the cases of "the chain of steps" (part 1 of 2).
local function cases_the_chain_of_steps_1()
	helpers.it("returns the steps in order with what each one declares", function()
		local steps = {}
		local expected = {}
		for from = 3, 40 do
			steps["v" .. from .. "_to_v" .. (from + 1)] = step(from, { { op = "delete", section = "s" .. from } })
			expected[#expected + 1] = { from = from, to = from + 1, drivers = { hs = true, linux = true },
				reason = "Contract.", ops = { { op = "delete", section = "s" .. from } } }
		end
		local registry, detail = validate({ current_version = 41, unstamped_version = 2, oldest_version = 3 }, steps)
		helpers.assert_eq(detail, nil)
		helpers.assert_eq(registry, { current = 41, unstamped = 2, oldest = 3, steps = expected })
	end)

	helpers.it("starts at the unstamped version when none is squashed", function()
		helpers.assert_eq(validate({ current_version = 1, unstamped_version = 1 }),
			{ current = 1, unstamped = 1, oldest = 1, steps = {} })
		helpers.assert_eq(validate({ current_version = 4, unstamped_version = 2, oldest_version = 4 }),
			{ current = 4, unstamped = 2, oldest = 4, steps = {} })
	end)

	helpers.it("holds its versions as integers whatever the number was written as", function()
		local steps = { v2_to_v3 = step(2) }
		steps.v2_to_v3.from, steps.v2_to_v3.to = 4 / 2, 6 / 2
		local registry = assert(validate({ current_version = 6 / 2, unstamped_version = 2 / 2, oldest_version = 4 / 2 }, steps))
		helpers.assert_eq(tostring(registry.current), "3")
		helpers.assert_eq(tostring(registry.unstamped), "1")
		helpers.assert_eq(tostring(registry.oldest), "2")
		helpers.assert_eq(select(2, validate({ current_version = 8 / 2, unstamped_version = 2 / 2 })),
			"the steps do not chain v1 to v4")
	end)

	helpers.it("takes whole versions from one to the largest exact integer", function()
		local message = "current_version and unstamped_version must be integers with 1 <= unstamped <= current"
		local largest = 2 ^ 53 - 1
		helpers.assert_eq(validate({ current_version = largest, unstamped_version = largest }).steps, {})
		for _, versions in ipairs({
			{ unstamped_version = 1 }, { current_version = 1 }, { current_version = "2", unstamped_version = 1 },
			{ current_version = 2, unstamped_version = 0 }, { current_version = 2.5, unstamped_version = 1 },
			{ current_version = 2, unstamped_version = 1.5 }, { current_version = 2, unstamped_version = 3 },
			{ current_version = 2 ^ 53, unstamped_version = 2 ^ 53 },
		}) do
			local registry, detail = validate(versions)
			helpers.assert_nil(registry)
			helpers.assert_eq(detail, message)
		end
	end)

	helpers.it("keeps the oldest version between the unstamped and the current one", function()
		for _, oldest in ipairs({ 1, 4, 2.5, "2" }) do
			local registry, detail = validate({ current_version = 3, unstamped_version = 2, oldest_version = oldest })
			helpers.assert_nil(registry)
			helpers.assert_eq(detail, "oldest_version must be an integer with unstamped <= oldest <= current")
		end
	end)

	helpers.it("refuses an unknown table, key or shape", function()
		for _, decoded in ipairs({ "text", { registry = 1 }, {} }) do
			local registry, detail = Engine.validate_registry(decoded)
			helpers.assert_nil(registry)
			helpers.assert_eq(detail, "the registry has no [registry] table")
		end
		helpers.assert_eq(select(2, Engine.validate_registry({ registry = { current_version = 1, unstamped_version = 1 }, notes = {} })),
			"the registry has an unknown table [notes]")
		helpers.assert_eq(select(2, validate({ current_version = 1, unstamped_version = 1, version = 1 })),
			"[registry] has an unknown key 'version'")
		helpers.assert_eq(select(2, validate({ current_version = 1, unstamped_version = 1 }, "none")),
			"steps must be [steps.v<N>_to_v<N+1>] tables")
	end)
end

--- Registers the cases of "the chain of steps" (part 2 of 2).
local function cases_the_chain_of_steps_2()
	helpers.it("refuses a step it cannot run, and names it", function()
		local versions = { current_version = 2, unstamped_version = 1 }
		local function refused(changes, reason)
			local changed = step(1)
			for field, value in pairs(changes) do changed[field] = value end
			local registry, detail = validate(versions, { v1_to_v2 = changed })
			helpers.assert_nil(registry, "accepted instead of: " .. reason)
			helpers.assert_eq(detail, "step 'v1_to_v2' " .. reason)
		end
		helpers.assert_eq(select(2, validate(versions, { v1_to_v2 = 5 })), "step 'v1_to_v2' must go from N to N + 1")
		for _, changes in ipairs({ { from = "1" }, { from = 0, to = 1 }, { to = 3 }, { to = 1 } }) do
			refused(changes, "must go from N to N + 1")
		end
		refused({ note = "x" }, "has an unknown field 'note'")
		refused({ from = 2, to = 3 }, "is misnamed")
		for _, drivers in ipairs({ "hs", {}, { hs = true } }) do refused({ drivers = drivers }, "names no driver") end
		refused({ drivers = { "hs", "windows" } }, "names unknown driver 'windows'")
		for _, reason in ipairs({ 5, "", " \t" }) do refused({ reason = reason }, "has no reason") end
		refused({ ops = "none" }, "has no ops array")
		refused({ ops = { op = "delete" } }, "has no ops array")
		local two = { { op = "delete", section = "a" }, { op = "delete" } }
		refused({ ops = two }, "op 2: delete needs 'section'")
	end)

	helpers.it("refuses a chain with a missing or misplaced step", function()
		local versions = { current_version = 4, unstamped_version = 1 }
		helpers.assert_eq(select(2, validate(versions, { v1_to_v2 = step(1), v2_to_v3 = step(2) })),
			"the steps do not chain v1 to v4")
		helpers.assert_eq(select(2, validate(versions, { v1_to_v2 = step(1), v2_to_v3 = step(2), v4_to_v5 = step(4) })),
			"the chain has a gap at v4")
		helpers.assert_eq(select(2, validate(versions,
			{ v1_to_v2 = step(1), v2_to_v3 = step(2), v3_to_v4 = step(3), v4_to_v5 = step(4) })),
			"the steps do not chain v1 to v4")
	end)

	helpers.it("accepts every driver a step may name", function()
		for _, driver in ipairs({ "ahk", "hs", "linux" }) do
			local changed = step(1)
			changed.drivers = { driver }
			local registry = assert(validate({ current_version = 2, unstamped_version = 1 }, { v1_to_v2 = changed }))
			helpers.assert_eq(registry.steps[1].drivers, { [driver] = true })
		end
	end)
end


--- Loads a registry through an adapter answering one exact read.
local function load(content, status, detail)
	local asked = {}
	local registry, reason = Engine.load_registry("/r/migrations.toml", { read_with_status = function(path)
		asked[#asked + 1] = path
		return content, status, detail
	end })
	helpers.assert_eq(asked, { "/r/migrations.toml" })
	return registry, reason
end

--- Registers the cases of "reading the file".
local function cases_reading_the_file()
	helpers.it("reads the path it is given, through the driver's adapter", function()
		helpers.assert_eq(load("[registry]\ncurrent_version = 2\nunstamped_version = 2\n", "ok"),
			{ current = 2, unstamped = 2, oldest = 2, steps = {} })
		local path = ScratchPath.new("migrate_registry", ".toml")
		local file = assert(io.open(path, "wb"))
		file:write("[registry]\ncurrent_version = 5\nunstamped_version = 5\n")
		file:close()
		local registry, detail = Engine.load_registry(path)
		os.remove(path)
		helpers.assert_eq(detail, nil)
		helpers.assert_eq(registry.current, 5)
	end)

	helpers.it("needs a path", function()
		for _, path in ipairs({ "", 5, false }) do
			local registry, detail = Engine.load_registry(path)
			helpers.assert_nil(registry)
			helpers.assert_eq(detail, "no registry path")
		end
	end)

	helpers.it("says why the registry could not be read", function()
		local registry, detail = load(nil, "error", "disk gone")
		helpers.assert_nil(registry)
		helpers.assert_eq(detail, "the registry '/r/migrations.toml' could not be read (disk gone)")
		registry, detail = load(nil, "absent")
		helpers.assert_nil(registry)
		helpers.assert_eq(detail, "the registry '/r/migrations.toml' could not be read (absent)")
		-- A reader that fails with bytes, or succeeds without them, has read nothing.
		local original = Writer.read_classified
		for status, answer in pairs({ ok = false, error = "[registry]\ncurrent_version = 1\nunstamped_version = 1\n" }) do
			Writer.read_classified = function() return answer or nil, status end
			local called, loaded, reason = pcall(Engine.load_registry, "/r/migrations.toml")
			Writer.read_classified = original
			helpers.assert_eq(called, true)
			helpers.assert_nil(loaded)
			helpers.assert_eq(reason, "the registry '/r/migrations.toml' could not be read (" .. status .. ")")
		end
		registry, detail = load("[registry\n", "ok")
		helpers.assert_nil(registry)
		helpers.assert_eq(detail, "the registry '/r/migrations.toml' is not valid TOML")
		registry, detail = load("[registry]\ncurrent_version = 1\n", "ok")
		helpers.assert_nil(registry)
		helpers.assert_eq(detail,
			"current_version and unstamped_version must be integers with 1 <= unstamped <= current")
	end)
end


--- Registers the cases of "published names".
local function cases_published_names()
	helpers.it("keeps the names the other drivers and the locales share", function()
		helpers.assert_eq(Engine.REGISTRY_PATH, "settings/data/config_schema/migrations.toml")
		helpers.assert_eq(Engine.META_SECTION, "_meta")
		helpers.assert_eq(Engine.VERSION_KEY, "schema_version")
		helpers.assert_eq(Engine.DRIVERS, { ahk = true, hs = true, linux = true })
		helpers.assert_eq(os.date(Engine.STAMP_FORMAT, os.time({ year = 2026, month = 9, day = 4, hour = 10, min = 15, sec = 7 })),
			"20260904-101507")
		helpers.assert_eq(Engine.NEWER_SCHEMA_NOTICE_KEY, "config.read_only.newer_schema")
		helpers.assert_eq(Engine.OLDER_SCHEMA_NOTICE_KEY, "config.read_only.older_schema")
	end)
end




--- Registers the contract on a driver's test helpers.
--- @param test_helpers table The driver's helpers module.
return function(test_helpers)
	helpers = test_helpers
	helpers.describe("migration registry: the fields of an op", function()
		cases_the_fields_of_an_op()
	end)
	helpers.describe("migration registry: the values of an op", function()
		cases_the_values_of_an_op_1()
		cases_the_values_of_an_op_2()
	end)
	helpers.describe("migration registry: the chain of steps", function()
		cases_the_chain_of_steps_1()
		cases_the_chain_of_steps_2()
	end)
	helpers.describe("migration registry: reading the file", function()
		cases_reading_the_file()
	end)
	helpers.describe("migration registry: published names", function()
		cases_published_names()
	end)
end
