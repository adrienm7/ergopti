--- tests/unit/settings/scope/test_tap_hold_scope_owner.lua

--- ==============================================================================
--- MODULE: Tap-Hold Scope Owner (Linux)
--- DESCRIPTION:
--- The owner's own state: what it holds after each refusal, when it removes the
--- layer it imported, which parameters are the Tap-Holds' own and what the
--- menu's door answers. The shared transaction, the layer import and every
--- port are doubles that record each call.
--- ==============================================================================

local helpers = require("tests.helpers")

local DOUBLES = { "tap_hold.engine.scope", "settings.engine.scope.transaction", "layouts.engine.layers.preset",
	"settings.engine.scope.registry", "core.text.engine.toml_codec.writer", "menu.engine.manifest_reader",
	"core.logger.engine.shim", "settings.engine.scope.participant", "settings.engine.paths", "tap_hold.engine.manager",
	"tap_hold.engine.loader", "tap_hold.engine.writer", "gestures.engine.manager", "core.fs.adapters.file_system" }

--- The layer import and the registry.
local function layer_doubles(w, note, doubles)
	local Preset = { IMPORTED = "imported" }
	function Preset.import_if_absent(options)
		note("import")
		w.import_options = options
		if w.import_raises then error("boom") end
		if w.import_refused then return nil, w.import_refused end
		return { status = w.imported, path = "d/layers.toml", detail = w.import_detail }
	end
	function Preset.undo(import)
		note("undo")
		w.undone = import
		if w.undo_raises then error("locked") end
		return w.undo_answer ~= false, "kept"
	end
	doubles["layouts.engine.layers.preset"] = Preset
	doubles["settings.engine.scope.registry"] = { register = function(name, pending) w.registry, w.registry_pending = name, pending end }
end

--- The writer, the manifest, the log and the driver's modules.
local function port_doubles(w, note, doubles)
	doubles["core.text.engine.toml_codec.writer"] = {
		read_classified = function() return w.config, w.config_status or "ok", "denied" end,
		prepare_batch = function(path, operations, adapter, source)
			w.prepared = { path, operations, adapter, source }
			return "batch"
		end,
	}
	doubles["menu.engine.manifest_reader"] = { scope_inventory = function(key, families, validators)
		w.inventory = { key = key, paths = families.parameters(), validators = validators }
		return "inventory"
	end }
	doubles["core.logger.engine.shim"] = setmetatable({}, { __index = function(_, variant)
		return function(tag, fmt, ...) w.logs[#w.logs + 1] = variant .. " " .. tag .. " " .. string.format(fmt, ...) end
	end })
	doubles["settings.engine.scope.participant"] = { synchronous = function(spec) return { spec = spec } end }
	doubles["settings.engine.paths"] = { config = function(name) return "d/" .. name end }
	doubles["tap_hold.engine.manager"] = {
		user_path = function() return "d/tap_hold.toml" end,
		defaults_path = function() return "defaults" end,
		restore_configuration = function(snapshot) note("restore") w.restored = snapshot return w.restore_answer ~= false end,
		configuration_snapshot = function() return w.snapshot == nil and { "keys" } or w.snapshot end,
		apply_configuration = function(decoded, shapes, config) w.applied = { decoded, shapes, config } return true end,
	}
	doubles["tap_hold.engine.loader"] = { preset_keys = function(path) w.preset_path = path return "preset" end }
	doubles["tap_hold.engine.writer"] = { render_scope = function(...) w.rendered = { ... } return "text" end }
end

--- The gesture manager's parameter configuration.
local function parameter_double(w, note)
	local parameters = {
		split_action_parameter_key = function(key) return key:match("^(.-)__(.+)$") end,
		get_action_parameter_spec = function(action) return action == "open_url" and "url" or nil end,
		acquire_parameter_configuration = function(owner)
			note("acquire")
			if w.acquire_raises then error("gone") end
			if w.held_by and w.held_by ~= owner then return false end
			w.held_by = owner
			return true
		end,
		release_parameter_configuration = function(owner)
			note("release")
			if w.release_raises then error("gone") end
			if w.release_refused or w.held_by ~= owner then return false end
			w.held_by = nil
			return true
		end,
		parameter_configuration_snapshot = function()
			if w.parameters_snapshot ~= nil then return w.parameters_snapshot end
			return { tap_hold__open_url = "a", tap_4__open_url = "b", tap_hold__unknown = "c" }
		end,
		apply_parameter_configuration = function(_, values)
			w.parameters_applied = values
			return w.apply_parameters_answer ~= false
		end,
		parameter_configuration_inventory = function(document, recognizes)
			w.document, w.recognizes = document, recognizes
			return { "gesture_parameters.tap_hold__open_url" }, { { "legacy" } }
		end,
	}
	return parameters
end

--- A world of doubles around one fresh scope module.
local function world()
	local w = { calls = {}, logs = {}, files = {}, imported = "imported", pending = false, committed = false,
		apply_answer = true, config = 'x = 1\n', held_by = nil }
	local function note(name) w.calls[#w.calls + 1] = name end
	local doubles = {}
	doubles["settings.engine.scope.transaction"] = { new = function(spec)
		w.spec = spec
		return {
			pending = function() return w.pending end,
			apply = function(group, mode)
				note("apply:" .. mode)
				w.group = group
				if w.on_apply then w.on_apply() end
				return w.apply_answer, w.apply_detail
			end,
			committed = function() return w.committed end,
			revert = function() note("revert") return w.revert_answer ~= false, w.revert_detail end,
			release = function() note("forget") end,
			retry_restore = function() note("retry") if w.retry_answer then w.pending = false end return w.retry_answer == true end,
		}
	end }
	doubles["gestures.engine.manager"] = parameter_double(w, note)
	doubles["core.fs.adapters.file_system"] = w.files
	layer_doubles(w, note, doubles)
	port_doubles(w, note, doubles)
	local kept = {}
	for _, name in ipairs(DOUBLES) do
		kept[name] = package.loaded[name]
		package.loaded[name] = doubles[name]
	end
	w.parameters = doubles["gestures.engine.manager"]
	w.Scope = require("tap_hold.engine.scope")
	function w.restore_modules()
		for _, name in ipairs(DOUBLES) do package.loaded[name] = kept[name] end
	end
	return w
end

local function case(name, body)
	helpers.it(name, function()
		local w = world()
		local ok, err = pcall(body, w)
		w.restore_modules()
		if not ok then error(err, 0) end
	end)
end

local OPTIONS = { path = "d/config.toml", backup_path = "d/config.bak", tap_hold_path = "d/tap_hold.toml",
	tap_hold_backup_path = "d/tap_hold.bak", shared_root = "shared" }

local function said(w) return table.concat(w.calls, " ") end

helpers.describe("tap-hold scope owner: what it is built from (scope-owner)", function()
	case("needs its four paths", function(w)
		local ok, err = pcall(w.Scope.new, nil)
		helpers.assert_true(not ok and tostring(err):find("tap-hold scope requires its options", 1, true) ~= nil, tostring(err))
		for _, name in ipairs({ "path", "backup_path", "tap_hold_path", "tap_hold_backup_path" }) do
			for _, value in ipairs({ "", false }) do
				local options = {}
				for key, kept in pairs(OPTIONS) do options[key] = kept end
				options[name] = value
				ok, err = pcall(w.Scope.new, options)
				helpers.assert_true(not ok and tostring(err):find("tap-hold scope requires " .. name, 1, true) ~= nil, tostring(err))
			end
		end
		w.Scope.new(OPTIONS)
		helpers.assert_eq(w.preset_path, "defaults")
		helpers.assert_eq(w.spec.files, w.files)
		helpers.assert_eq(w.spec.presets.tap_hold.render("clear", "doc", "rows", "shapes"), "text")
		helpers.assert_eq(w.rendered, { "clear", "doc", "rows", "preset", "shapes" })
	end)

	case("owns the parameters of a tap-hold binding and no other", function(w)
		w.Scope.new(OPTIONS)
		local owns = w.spec.owners.action_parameter_domain
		helpers.assert_eq(owns("gesture_parameters.tap_hold__open_url"), "tap_hold")
		helpers.assert_eq(owns("gesture_parameters.tap_hold__caps_lock__open_url"), nil)
		for _, path in ipairs({ "gesture_parameters.tap_4__open_url", "gesture_parameters.tap_hold__unknown",
			"gesture_parameters.plain", "other.tap_hold__open_url" }) do
			helpers.assert_eq(owns(path), nil, path)
		end
		helpers.assert_eq(w.spec.owned_paths(), "inventory")
		for binding, want in pairs({ tap_hold = true, tap_hold__caps_lock = true, tap_hold__A = false, tap_holdx = false }) do
			helpers.assert_eq(w.recognizes(binding), want, binding)
		end
		helpers.assert_eq(w.recognizes(nil), false)
		helpers.assert_eq(w.recognizes(3), false)
		local Keyboards = require("tap_hold.engine.keyboards")
		local parse = Keyboards.parse_binding
		Keyboards.parse_binding = function() return "keyboard" end
		local apart = w.recognizes("tap_hold__caps_lock")
		Keyboards.parse_binding = parse
		helpers.assert_eq(apart, false, "a key set apart on one keyboard keeps its parameter")
		helpers.assert_eq(w.inventory.paths, { "gesture_parameters.tap_hold__open_url" })
		helpers.assert_eq(w.document, { x = 1 })
	end)

	case("writes over the bytes it read, with the obsolete rows", function(w)
		w.Scope.new(OPTIONS)
		w.spec.owned_paths()
		helpers.assert_eq(w.spec.prepare_batch("p", { { "row" } }, "adapter"), "batch")
		helpers.assert_eq(w.prepared, { "p", { { "row" }, { "legacy" } }, "adapter", { status = "ok", content = "x = 1\n" } })
		w.config, w.config_status = nil, "absent"
		w.spec.owned_paths()
		helpers.assert_eq(w.document, {})
	end)

	case("refuses a tap-hold file outside a folder, and a configuration that decodes to nothing", function(w)
		local options = {}
		for key, value in pairs(OPTIONS) do options[key] = value end
		options.tap_hold_path = "tap_hold.toml"
		local owner = w.Scope.new(options)
		local ok, err = pcall(owner.apply, "recommended")
		helpers.assert_true(not ok and tostring(err):find("tap-hold scope needs tap_hold.toml inside a configuration folder",
			1, true) ~= nil, tostring(err))
		w.config = "[[["
		ok, err = pcall(w.spec.owned_paths)
		helpers.assert_true(not ok and tostring(err):find("tap-hold scope configuration is malformed", 1, true) ~= nil,
			tostring(err))
	end)

	case("refuses a configuration it cannot read", function(w)
		w.config_status = "error"
		w.Scope.new(OPTIONS)
		local ok, err = pcall(w.spec.owned_paths)
		helpers.assert_true(not ok and tostring(err):find("tap-hold scope configuration is unreadable: denied", 1, true) ~= nil,
			tostring(err))
	end)
end)

helpers.describe("tap-hold scope owner: capture and apply (scope-owner)", function()
	case("captures only two whole tables", function(w)
		w.Scope.new(OPTIONS)
		helpers.assert_eq(w.spec.capture(), { tap_hold = { "keys" },
			parameters = { tap_hold__open_url = "a", tap_4__open_url = "b", tap_hold__unknown = "c" } })
		w.snapshot = false
		helpers.assert_eq(w.spec.capture(), nil)
		w.snapshot, w.parameters_snapshot = nil, false
		helpers.assert_eq(w.spec.capture(), nil)
	end)

	case("applies the tap-holds without their old parameters, or refuses", function(w)
		w.Scope.new(OPTIONS)
		local presets = { tap_hold = { decoded = "decoded", shapes = "shapes" } }
		helpers.assert_eq(w.spec.apply("config", nil, nil, nil, presets), true)
		helpers.assert_eq(w.parameters_applied, { tap_4__open_url = "b", tap_hold__unknown = "c" })
		helpers.assert_eq(w.applied, { "decoded", "shapes", "config" })
		w.apply_parameters_answer, w.applied = false, nil
		helpers.assert_eq(w.spec.apply("config", nil, nil, nil, presets), false)
		helpers.assert_eq(w.applied, nil)
		w.parameters_snapshot = false
		helpers.assert_eq(w.spec.apply("config", nil, nil, nil, presets), false)
	end)

	case("restores the parameters before the engine", function(w)
		w.Scope.new(OPTIONS)
		helpers.assert_eq(w.spec.restore({ parameters = "old", tap_hold = "keys" }), true)
		helpers.assert_eq({ w.parameters_applied, w.restored }, { "old", "keys" })
		w.restore_answer = false
		helpers.assert_eq(w.spec.restore({ parameters = "old", tap_hold = "keys" }), false)
		w.apply_parameters_answer, w.restored = false, nil
		helpers.assert_eq(w.spec.restore({ parameters = "old", tap_hold = "keys" }), false)
		helpers.assert_eq(w.restored, nil)
	end)
end)

helpers.describe("tap-hold scope owner: apply (scope-owner)", function()
	case("imports the layer for a restore only, and holds nothing once committed", function(w)
		local owner = w.Scope.new(OPTIONS)
		helpers.assert_eq(owner.apply("recommended"), true)
		helpers.assert_eq(said(w), "acquire import apply:recommended release")
		helpers.assert_eq({ w.import_options.config_dir, w.import_options.shared_root }, { "d", "shared" })
		helpers.assert_eq(w.import_options.file_adapter, w.files)
		helpers.assert_eq(w.logs, { "info tap_hold.engine.scope Recommended navigation layer imported into 'd/layers.toml'." })
		helpers.assert_eq(owner.pending(), false)
		w.calls, w.logs = {}, {}
		owner.apply("clear")
		helpers.assert_eq(said(w), "acquire apply:clear release")
		helpers.assert_eq(owner.apply("other"), false)
		helpers.assert_eq(said(w), "acquire apply:clear release")
	end)

	case("says why a kept layer is kept, and nothing of a plain one", function(w)
		w.imported, w.import_detail = "kept", "yours"
		w.Scope.new(OPTIONS).apply("recommended")
		helpers.assert_eq(w.logs, { "warn tap_hold.engine.scope 'd/layers.toml' is kept as it is (yours): "
			.. "the restore never replaces a layer file." })
		w.logs, w.import_detail = {}, nil
		w.Scope.new(OPTIONS).apply("recommended")
		helpers.assert_eq(w.logs, {})
	end)

	case("applies nothing when the layer cannot be imported, and lets the parameters go", function(w)
		local owner = w.Scope.new(OPTIONS)
		w.import_refused = "read only"
		helpers.assert_eq({ owner.apply("recommended") }, { false, "the recommended navigation layer cannot be imported: read only" })
		helpers.assert_eq(said(w), "acquire import release")
		w.import_refused, w.import_raises = nil, true
		local ok, err = owner.apply("recommended")
		helpers.assert_true(ok == false and err:find("boom", 1, true) ~= nil, err)
		helpers.assert_eq(owner.pending(), false)
	end)
end)

helpers.describe("tap-hold scope owner: the imported layer (scope-owner)", function()
	case("removes the layer it imported when the transaction refuses", function(w)
		w.apply_answer, w.apply_detail = false, "no"
		local owner = w.Scope.new(OPTIONS)
		helpers.assert_eq({ owner.apply("recommended") }, { false, "no" })
		helpers.assert_eq(said(w), "acquire import apply:recommended undo release")
		helpers.assert_eq(w.undone.path, "d/layers.toml")
		helpers.assert_eq(owner.pending(), false)
		for _, line in ipairs(w.logs) do helpers.assert_true(line:find("error", 1, true) ~= 1, line) end
		w.calls = {}
		owner.apply("clear")
		helpers.assert_eq(said(w), "acquire apply:clear release", "a clear has no layer to remove")
	end)

	for _, way in ipairs({ "refused", "raised" }) do
		case("keeps a layer it could not remove (" .. way .. ") until a retry does", function(w)
			w.apply_answer = false
			if way == "refused" then w.undo_answer = false else w.undo_raises = true end
			local owner = w.Scope.new(OPTIONS)
			helpers.assert_eq({ owner.apply("recommended") }, { false, "tap-hold rollback remains pending" })
			helpers.assert_eq(owner.pending(), true)
			helpers.assert_true(w.logs[#w.logs]:find("error tap_hold.engine.scope The navigation layer 'd/layers.toml' "
				.. "a refused restore created could not be removed: ", 1, true) == 1, w.logs[#w.logs])
			helpers.assert_true(w.logs[#w.logs]:find(way == "refused" and "kept." or "locked", 1, true) ~= nil, w.logs[#w.logs])
			w.calls = {}
			helpers.assert_eq(owner.apply("clear"), false)
			helpers.assert_eq(owner.release(), false)
			helpers.assert_eq(said(w), "")
			w.undo_answer, w.undo_raises = nil, false
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq(said(w), "undo release", "the parameters are still held")
			helpers.assert_eq(owner.pending(), false)
			helpers.assert_eq(owner.release(), true)
			helpers.assert_eq(said(w), "undo release forget")
		end)
	end

	case("forgets the layer of an earlier restore when a later clear refuses", function(w)
		local owner = w.Scope.new(OPTIONS)
		owner.apply("recommended")
		w.apply_answer, w.calls = false, {}
		owner.apply("clear")
		helpers.assert_eq(said(w), "acquire apply:clear release")
	end)

	case("is pending while the transaction is, and retries nothing it cannot hold", function(w)
		local owner = w.Scope.new(OPTIONS)
		w.pending, w.held_by, w.retry_answer = true, "someone", true
		helpers.assert_eq(owner.pending(), true)
		helpers.assert_eq(owner.retry_restore(), false)
		helpers.assert_eq(said(w), "acquire")
	end)

	case("waits for the transaction's own restore before touching the layer", function(w)
		w.apply_answer = false
		w.on_apply = function() w.pending = true end
		local owner = w.Scope.new(OPTIONS)
		helpers.assert_eq({ owner.apply("recommended") }, { false, "tap-hold rollback remains pending" })
		helpers.assert_eq(said(w), "acquire import apply:recommended")
		helpers.assert_eq({ owner.revert() }, { false, "tap-hold rollback remains pending" })
		helpers.assert_eq(owner.retry_restore(), false)
		helpers.assert_eq(said(w), "acquire import apply:recommended retry")
		w.retry_answer = true
		helpers.assert_eq(owner.retry_restore(), true)
		helpers.assert_eq(said(w), "acquire import apply:recommended retry retry undo release")
	end)
end)

helpers.describe("tap-hold scope owner: held parameters (scope-owner)", function()
	case("takes the parameters back before a retry, or does not retry", function(w)
		w.on_apply = function() w.release_refused = true end
		w.apply_answer = false
		local owner = w.Scope.new(OPTIONS)
		helpers.assert_eq({ owner.apply("clear") }, { false, "tap-hold rollback remains pending" })
		helpers.assert_eq(owner.pending(), true)
		w.release_refused, w.release_raises = false, true
		helpers.assert_eq(owner.retry_restore(), false)
		w.release_raises = false
		w.calls = {}
		helpers.assert_eq(owner.retry_restore(), true)
		helpers.assert_eq(said(w), "release")
		helpers.assert_eq(owner.retry_restore(), true)
		helpers.assert_eq(said(w), "release", "nothing held, nothing to release")
	end)

	case("refuses while another owner holds the parameters, or the port fails", function(w)
		local owner = w.Scope.new(OPTIONS)
		w.held_by = "someone"
		helpers.assert_eq({ owner.apply("clear") }, { false, "tap-hold parameters are already owned" })
		helpers.assert_eq({ owner.revert() }, { false, "tap-hold parameters are already owned" })
		w.held_by, w.acquire_raises = nil, true
		helpers.assert_eq({ owner.apply("clear") }, { false, "tap-hold parameters are already owned" })
		helpers.assert_eq(owner.pending(), false)
	end)

	case("undoes a commit whose parameters cannot be released", function(w)
		w.release_refused = true
		local owner = w.Scope.new(OPTIONS)
		helpers.assert_eq({ owner.apply("recommended") }, { false, "tap-hold rollback remains pending" })
		helpers.assert_eq(said(w), "acquire import apply:recommended release revert undo release")
		helpers.assert_eq(owner.pending(), true)
		local again = w.Scope.new(OPTIONS)
		w.held_by, w.calls = nil, {}
		local released = 0
		local release = w.parameters.release_parameter_configuration
		w.parameters.release_parameter_configuration = function(holder)
			released = released + 1
			w.release_refused = released == 1
			return release(holder)
		end
		helpers.assert_eq({ again.apply("clear") }, { false, "tap-hold parameter fence release refused" })
		helpers.assert_eq(again.pending(), false)
	end)
end)

helpers.describe("tap-hold scope owner: revert (scope-owner)", function()
	case("removes the layer of a committed restore it reverts", function(w)
		local owner = w.Scope.new(OPTIONS)
		owner.apply("recommended")
		w.committed, w.revert_detail, w.calls = true, "done", {}
		helpers.assert_eq({ owner.revert() }, { true, "done" })
		helpers.assert_eq(said(w), "acquire revert undo release")
	end)

	case("leaves the layer alone when nothing was committed", function(w)
		local owner = w.Scope.new(OPTIONS)
		owner.apply("recommended")
		w.committed, w.revert_answer, w.calls = false, false, {}
		helpers.assert_eq((owner.revert()), false)
		helpers.assert_eq(said(w), "acquire revert release")
	end)

	case("reports a revert whose layer stays", function(w)
		local owner = w.Scope.new(OPTIONS)
		owner.apply("recommended")
		w.committed, w.undo_answer = true, false
		helpers.assert_eq({ owner.revert() }, { false, "tap-hold rollback remains pending" })
	end)
end)

helpers.describe("tap-hold scope: the menu's door (scope-owner)", function()
	case("refuses an unknown mode, and logs each request's end", function(w)
		helpers.assert_eq({ w.Scope.apply("other") }, { false, "invalid tap-hold scope mode" })
		helpers.assert_eq(w.spec, nil)
		helpers.assert_eq({ w.Scope.apply("clear") }, { true })
		helpers.assert_eq(w.group, require("settings._generated.keys").KEY.TAP_HOLDS)
		helpers.assert_eq(w.logs, { "start tap_hold.engine.scope Tap-hold scope clear started.",
			"success tap_hold.engine.scope Tap-hold scope clear completed." })
		w.logs, w.apply_answer, w.apply_detail = {}, false, "no"
		helpers.assert_eq({ w.Scope.apply("recommended") }, { false, "no" })
		helpers.assert_eq(w.logs[#w.logs], "error tap_hold.engine.scope Tap-hold scope recommended refused: no.")
	end)

	case("backs each request up under its own name", function(w)
		local stamps = {}
		for request = 1, 3 do
			if request == 3 then w.Scope._reset_for_test() end
			w.Scope.apply("clear")
			local config, tap = w.spec.backup_path, w.spec.presets.tap_hold.backup_path
			local stamp = config:match("^d/config%.toml%.tap_holds%-(%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-%d+)%.bak$")
			helpers.assert_true(stamp ~= nil, config)
			helpers.assert_eq(tap, "d/tap_hold.toml.tap_holds-" .. stamp .. ".bak")
			helpers.assert_eq({ w.spec.path, w.spec.presets.tap_hold.path }, { "d/config.toml", "d/tap_hold.toml" })
			stamps[#stamps + 1] = stamp:match("(%d+)$")
		end
		helpers.assert_eq(stamps, { "1", "2", "1" }, "a daemon started again counts from one")
	end)

	case("retries an owner left pending before it starts another", function(w)
		helpers.assert_eq(w.registry, "tap_hold_scope")
		helpers.assert_eq(w.registry_pending(), false)
		w.apply_answer = false
		w.on_apply = function() w.pending = true end
		w.Scope.apply("clear")
		helpers.assert_eq(w.registry_pending(), true)
		local spec = w.spec
		helpers.assert_eq({ w.Scope.apply("clear") }, { false, "tap-hold rollback is pending" })
		helpers.assert_true(w.spec == spec)
		w.retry_answer, w.apply_answer, w.on_apply = true, true, nil
		helpers.assert_eq({ w.Scope.apply("clear") }, { true })
		helpers.assert_eq(w.registry_pending(), false)
	end)

	case("takes part in a composed scope with the retained owner", function(w)
		local part = w.Scope.participant().spec
		helpers.assert_eq(part.owner(), nil)
		helpers.assert_eq({ part.apply("clear") }, { true })
		helpers.assert_eq(type(part.owner().revert), "function")
		w.Scope._reset_for_test()
		helpers.assert_eq(part.owner(), nil)
	end)
end)
