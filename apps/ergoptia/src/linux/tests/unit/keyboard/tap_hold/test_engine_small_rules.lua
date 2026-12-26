--- tests/unit/keyboard/tap_hold/test_engine_small_rules.lua

--- ==============================================================================
--- MODULE: Tap-Hold Engine's Small Rules (Linux)
--- DESCRIPTION:
--- The file migration binding, the catalogue check, the release pairs, the home
--- row attachment, table admission, the writer's start and the tap-dance slots.
--- ==============================================================================

local helpers = require("tests.helpers")

local Logger = require("core.logger.engine.shim")
local Outdated = require("settings.engine.migration.outdated")
local Codec = require("core.text.engine.toml_codec")
local Migration = require("tap_hold.engine.migration")
local CatalogCheck = require("tap_hold.engine.catalog_check")
local ReleasePartners = require("tap_hold.engine.release_partners")
local HomeRow = require("tap_hold.engine.home_row_keys")
local Shapes = require("tap_hold.engine.shapes")
local DanceConfig = require("tap_hold.engine.dance_config")
local Engine = require("tap_hold.engine.engine")

--- Runs `body` with fields of `module` replaced, and puts them back.
local function with(module, replaced, body)
	local kept = {}
	for name, value in pairs(replaced) do kept[name], module[name] = module[name], value end
	local ok, err = pcall(body)
	for name in pairs(replaced) do module[name] = kept[name] end
	if not ok then error(err, 0) end
end

--- The lines `body` sends to one logger variant, formatted.
local function logged(variant, body)
	local lines = {}
	with(Logger, { [variant] = function(tag, fmt, ...) lines[#lines + 1] = { tag, string.format(fmt, ...) } end }, body)
	return lines
end

helpers.describe("tap-hold file migration binding (engine-small-rules)", function()
	helpers.it("reads the registry once, until forgotten", function()
		Migration._reset_for_test()
		local first = Migration.registry()
		helpers.assert_eq(first.current, 1)
		helpers.assert_true(Migration.registry() == first)
		Migration._reset_for_test()
		helpers.assert_true(Migration.registry() ~= first)
		helpers.assert_eq({ Migration.META_SECTION, Migration.VERSION_KEY }, { "_meta", "schema_version" })
	end)

	helpers.it("drops a shipped delay from the document and from the file, and refuses an array for a table", function()
		local function document() return { tap_hold = { keys = { caps_lock = { time_activation_seconds = 0.35, tap_action = "copy" } } } } end
		local doc = document()
		helpers.assert_eq({ Migration.read_as_current(doc, nil, { caps_lock = 0.35 }) }, { "migrated", 0 })
		helpers.assert_eq(doc.tap_hold.keys.caps_lock, { tap_action = "copy" })
		local outcome, from, ops = Migration.file_operations(document(), nil, { caps_lock = 0.35 })
		helpers.assert_eq({ outcome, from, ops[1].section }, { "migrated", 0, "tap_hold.keys.caps_lock" })
		doc = document()
		helpers.assert_eq(Migration.read_as_current(doc, { arrays = { [doc.tap_hold] = true } }, { caps_lock = 0.35 }), "migrated")
		helpers.assert_eq(doc.tap_hold.keys.caps_lock.time_activation_seconds, 0.35, "an array owns no key")
		local listed = document()
		local _, _, kept = Migration.file_operations(listed, { arrays = { [listed.tap_hold.keys] = true } }, { caps_lock = 0.35 })
		for _, op in ipairs(kept) do helpers.assert_true(op.section ~= "tap_hold.keys.caps_lock") end
	end)
end)

helpers.describe("tap-hold catalogue check (engine-small-rules)", function()
	local function catalog()
		local out = {}
		for id in pairs(Engine.KEY_CODES) do out[#out + 1] = { id = id } end
		return out
	end

	helpers.it("takes exactly the keys the engine can remap", function()
		CatalogCheck.require_known_keys(catalog())
		local more = catalog()
		more[#more + 1] = { id = "nope" }
		local ok, err = pcall(CatalogCheck.require_known_keys, more)
		helpers.assert_true(not ok and err == "[tap_hold.catalog] lists 'nope', which the Linux engine cannot remap", tostring(err))
		local fewer = catalog()
		local gone = table.remove(fewer).id
		ok, err = pcall(CatalogCheck.require_known_keys, fewer)
		helpers.assert_true(not ok and err == "[tap_hold.catalog] has no Linux entry for the engine's key '" .. gone .. "'",
			tostring(err))
	end)

	helpers.it("warns of a tap no one runs, and names the file when the user wrote it", function()
		local keys = { a = { tap_action = "copy" }, b = { tap_action = "nope" }, c = { tap_action = "gone" },
			d = { tap_action = "none" }, e = { tap_action = "" }, f = { tap_action = "nope", enabled = false },
			g = { tap_action = 3 }, h = {} }
		local list = {}
		for _, id in ipairs({ "a", "b", "c", "d", "e", "f", "g", "h", "i" }) do list[#list + 1] = { id = id } end
		local reports = {}
		local warned
		with(Outdated, { report_in_file = function(...) reports[#reports + 1] = { ... } end }, function()
			warned = logged("warn", function()
				CatalogCheck.warn_unsupported_taps({ catalog = list, keys = keys, user_path = "u.toml",
					user_fields = { c = { tap_action = true }, b = {} } }, { copy = true })
			end)
		end)
		helpers.assert_eq(warned, { { "tap_hold.engine.catalog_check",
			"Tap-hold key 'b': tap action 'nope' has no Linux implementation — its tap does nothing." } })
		helpers.assert_eq(reports, { { "u.toml", { "tap_hold", "keys", "c", "tap_action" },
			"this driver runs no tap action 'gone'; the tap does nothing" } })
	end)
end)

helpers.describe("release pairs (engine-small-rules)", function()
	helpers.it("runs no pair's shortcut before the pairs are named", function()
		local kept = package.loaded["tap_hold.engine.release_partners"]
		package.loaded["tap_hold.engine.release_partners"] = nil
		local fresh = require("tap_hold.engine.release_partners")
		package.loaded["tap_hold.engine.release_partners"] = kept
		helpers.assert_eq({ fresh.live(), fresh.by_code }, { false, {} })
	end)

	helpers.it("names each key's partners, in place, and asks the switch at each call", function()
		local table_kept, on = ReleasePartners.by_code, false
		ReleasePartners.set({ a = 1, b = 2, c = 3 }, { { "a", "b" }, { "a", "c" }, { "a", "z" } }, function() return on end)
		helpers.assert_eq(ReleasePartners.by_code, { [1] = { 2, 3 }, [2] = { 1 }, [3] = { 1 } })
		helpers.assert_eq(ReleasePartners.live(), false)
		on = true
		helpers.assert_eq(ReleasePartners.live(), true)
		on = "yes"
		helpers.assert_eq(ReleasePartners.live(), false)
		ReleasePartners.set({}, {}, function() return false end)
		helpers.assert_true(ReleasePartners.by_code == table_kept)
		helpers.assert_eq(ReleasePartners.by_code, {})
		local ok, err = pcall(ReleasePartners.set, {}, {}, nil)
		helpers.assert_true(not ok and tostring(err):find("release partners need the Shortcuts switch", 1, true) ~= nil, tostring(err))
	end)
end)

helpers.describe("home row attachment (engine-small-rules)", function()
	local FileHead, SharedPaths = require("core.fs.engine.file_head"), require("core.fs.engine.paths")
	local function read_shared(path) return FileHead.read(SharedPaths.shared(path)) end

	helpers.it("builds no machine for a file that turns nothing on", function()
		local reads = {}
		local loaded = HomeRow.attach({ user_path = "u.toml", lone_tap_max_ms = 0 }, nil, nil, function(path)
			reads[#reads + 1] = path
			return read_shared(path)
		end)
		helpers.assert_eq(#reads, 1, "no key code table is read for a feature that is off")
		helpers.assert_eq({ loaded.home_row.enabled, loaded.home_row.layer_one_shots, loaded.home_row_machine }, { false, false })
	end)

	for _, switch in ipairs({ "enabled", "layer_one_shots" }) do
		helpers.it("builds the machine under evdev codes for " .. switch, function()
			local user = Codec.decode("[home_row]\n" .. switch .. " = true\n")
			local loaded = HomeRow.attach({ user_path = "u.toml", lone_tap_max_ms = 0 }, user, nil, read_shared)
			local machine = loaded.home_row_machine
			helpers.assert_true(machine ~= nil)
			helpers.assert_eq(machine.flow[57], true, "Space by its evdev code")
		end)
	end

	helpers.it("names the user's file for an entry it cannot use, and keeps an array out", function()
		local reports = {}
		with(Outdated, { report_in_file = function(file, path, detail) reports[#reports + 1] = { file, path, detail } end }, function()
			local user = { home_row = { keys = "no" } }
			HomeRow.attach({ user_path = "u.toml", lone_tap_max_ms = 0 }, user, nil, read_shared)
			local array = {}
			HomeRow.attach({ user_path = "v.toml", lone_tap_max_ms = 0 }, { home_row = array }, { arrays = { [array] = true } },
				read_shared)
		end)
		helpers.assert_eq({ #reports, reports[1][1], reports[#reports][1] }, { 2, "u.toml", "v.toml" })
	end)
end)

helpers.describe("table admission (engine-small-rules)", function()
	helpers.it("takes a dictionary and nothing else", function()
		local array = {}
		helpers.assert_eq({ Shapes.is_table({ a = 1 }), Shapes.is_table({}), Shapes.is_table({}, { arrays = {} }) }, { true, true, true })
		helpers.assert_eq({ Shapes.is_table({ 1 }), Shapes.is_table("x"), Shapes.is_table(array, { arrays = { [array] = true } }) },
			{ false, false, false })
		Shapes.require_table(nil, nil, "tap_hold")
		Shapes.require_table({}, nil, "tap_hold")
		local ok, err = pcall(Shapes.require_table, 3, nil, "tap_hold.keys")
		helpers.assert_true(not ok and tostring(err):find("tap_hold.keys is not a table; repair the stored entry before changing it",
			1, true) ~= nil, tostring(err))
	end)
end)

helpers.describe("tap-hold writer start (engine-small-rules)", function()
	helpers.it("gives the writer the manager's files, its doors and both layer folders", function()
		local loaded = package.loaded
		local writer, paths = loaded["tap_hold.engine.writer"], loaded["settings.engine.paths"]
		local given
		loaded["tap_hold.engine.writer"] = { init = function(options) given = options end }
		loaded["settings.engine.paths"] = { get_config_dir = function() return "cfg" end }
		local manager = { user_path = function() return "user" end, config_path = function() return "config" end,
			reload = function() end, is_tap_action = function() end, canonical_hold = function() end }
		local ok, err = pcall(require("tap_hold.engine.writer_start"), manager)
		loaded["tap_hold.engine.writer"], loaded["settings.engine.paths"] = writer, paths
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq({ given.path, given.config_path, given.layers.config_dir }, { "user", "config", "cfg" })
		helpers.assert_eq(given.layers.shared_root, require("core.fs.engine.paths").shared_root())
		helpers.assert_true(given.reload == manager.reload and given.is_tap_action == manager.is_tap_action
			and given.canonical_hold == manager.canonical_hold)
	end)
end)

local PICKER = { modifiers = { "ctrl", "shift" }, layers = { "nav" } }

local function fields() return require("tap_hold.engine.loader").tap_dance_fields() end

helpers.describe("tap-dance slots of a key (engine-small-rules)", function()
	helpers.it("drops a slot that is no string or empty, and spells each hold", function()
		local shared = fields()
		local holds, first = select(2, next(shared.holds)), shared.all[1]
		local told = {}
		local key = { [first] = 3 }
		DanceConfig.validate(key, shared, PICKER, function(field, reason) told[#told + 1] = { field, reason } end)
		helpers.assert_eq({ key, told }, { {}, { { first, "it must be a string; this tap-dance slot is ignored" } } })
		for written, want in pairs({ ["Shift+CTRL"] = "ctrl+shift", [" NAV "] = "nav", [" paste "] = "paste" }) do
			local spelled = { [holds] = written }
			DanceConfig.validate(spelled, shared, PICKER, error)
			helpers.assert_eq(spelled[holds], want)
		end
		-- A value that spells no modifier at all is left for the action check.
		local plus = { [holds] = "+" }
		DanceConfig.validate(plus, shared, PICKER, error)
		helpers.assert_eq(plus[holds], "+")
		local empty = { [holds] = "" }
		DanceConfig.validate(empty, shared, PICKER, error)
		helpers.assert_eq(empty, {})
	end)

	helpers.it("drops the shipped dance only of a key whose tap or hold changed", function()
		local shared = fields()
		local first = shared.all[1]
		local behaviour = { "tap_action", "hold_modifier" }
		local function merged(override)
			local key = { tap_action = "copy", [first] = "cut" }
			DanceConfig.drop_inherited(key, override, shared, behaviour)
			return key[first]
		end
		helpers.assert_eq(merged({}), "cut")
		helpers.assert_eq(merged({ tap_action = "copy", hold_modifier = "" }), "cut")
		helpers.assert_eq(merged({ tap_action = "paste" }), nil)
		helpers.assert_eq(merged({ hold_modifier = "ctrl" }), nil)
	end)
end)

helpers.describe("tap-dance notices (engine-small-rules)", function()
	helpers.it("refuses a slot no dance counts, naming the limit once", function()
		local shared = fields()
		local told = {}
		local beyond = shared.all[#shared.all]:gsub("%d+$", "99")
		local errors
		with(DanceConfig, { notify_limit = function(...) told[#told + 1] = { ... } end }, function()
			errors = logged("error", function()
				helpers.assert_eq(DanceConfig.refuses("u.toml", "caps_lock", beyond, shared, "t"), true)
				helpers.assert_eq(DanceConfig.refuses("u.toml", "caps_lock", beyond, shared, "t"), true)
				helpers.assert_eq(DanceConfig.refuses("u.toml", "tab", beyond, shared, "t"), true)
				helpers.assert_eq(DanceConfig.refuses("u.toml", "tab", "colour", shared, "t"), false)
			end)
		end)
		helpers.assert_eq(told, { { "caps_lock", beyond, shared.max_count, "t" }, { "tab", beyond, shared.max_count, "t" } })
		helpers.assert_eq(#errors, 3)
		helpers.assert_eq(errors[1], { "tap_hold.engine.dance_config", "'u.toml': [tap_hold.keys.caps_lock] " .. beyond
			.. " is refused — a tap dance counts at most " .. shared.max_count .. " taps, so this file may name "
			.. table.concat(shared.all, ", ") .. "." })
	end)

	helpers.it("warns of a dance on a risky key, told once, and of nothing else", function()
		local shared = fields()
		local risky = next(shared.risky)
		local key = { [shared.all[1]] = "copy" }
		local told = {}
		local warned
		with(DanceConfig, { notify_risky = function(...) told[#told + 1] = { ... } end }, function()
			warned = logged("warn", function()
				DanceConfig.warn_if_risky("u.toml", "not_risky", key, shared, "t")
				DanceConfig.warn_if_risky("u.toml", risky, {}, shared, "t")
				DanceConfig.warn_if_risky("u.toml", risky, { enabled = false, [shared.all[1]] = "copy" }, shared, "t")
				DanceConfig.warn_if_risky("u.toml", risky, key, shared, "t")
				DanceConfig.warn_if_risky("u.toml", risky, key, shared, "t")
			end)
		end)
		helpers.assert_eq({ #warned, told }, { 2, { { risky, "t" } } })
		helpers.assert_eq(warned[1][2], "'u.toml': the tap dance of '" .. risky
			.. "' can run by accident — that key is often pressed several times in a row.")
	end)

	helpers.it("hands both notices to the shared ones, as Linux warnings", function()
		local Notice = require("tap_hold.engine.tap_dance_notice")
		local seen = {}
		with(Notice, { notify_limit = function(...) seen.limit = { ... } end,
			notify_risky = function(...) seen.risky = { ... } end }, function()
			DanceConfig.notify_limit("tab", "f", 3, "t")
			DanceConfig.notify_risky("tab", "t")
		end)
		helpers.assert_eq(seen.limit, { "tab", "f", 3, "linux", { level = "warning" }, "t", Logger, "tap_hold.engine.dance_config" })
		helpers.assert_eq(seen.risky, { "tab", "linux", { level = "warning" }, "t", Logger, "tap_hold.engine.dance_config" })
	end)
end)
