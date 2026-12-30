--- tests/unit/settings/scope/test_preferences_scope_mutation.lua

--- ==============================================================================
--- MODULE: Scoped Preferences Owner, Port By Port
--- DESCRIPTION:
--- The owner hands the shared transaction a set of ports. This suite records
--- them and drives each one alone, so what each admits, captures, applies and
--- restores is pinned without another owner hiding a refusal. The composed
--- behaviour over the real manifest and writer lives in preferences/test_scope.
--- ==============================================================================

local helpers = require("tests.helpers")

local TARGET = "settings.engine.scope.preferences_scope"
local OWNED = {
	TARGET, "menu.engine.manifest_reader", "settings.engine.scope.transaction",
	"settings.engine.preferences.preferences", "core.text.engine.toml_codec.writer",
}
local PREFIX = "gestures.action_parameters."

--- Splits a parameter key at its last separator, as the gesture owner does.
local function split_key(key)
	local binding, action = key:match("^(.*)__(.-)$")
	return binding, action
end

--- Runs one case over recorded neighbours.
--- @param body function Receives the context; f.new() builds an owner.
local function with_scope(body)
	helpers.with_fresh_modules(OWNED, function()
		local f = { calls = {}, plan = { presets = {} }, parameters = {}, specs = { open_url = "url", empty = "" } }
		package.loaded["menu.engine.manifest_reader"] = {
			scopes = function()
				return {
					shortcuts = { action_parameters = { domains = { "keyboard", "tap_key", "gesture" } } },
					remap = { action_parameters = { domains = { "tap_hold" } } },
					plain = {}, listless = { action_parameters = {} },
				}
			end,
			scope_inventory = function(scope, providers, owners)
				f.inventory = { scope = scope, parameters = providers.parameters(), native = providers.native(), owners = owners }
				table.sort(f.inventory.parameters)
				return { "inventory of " .. tostring(scope) }
			end,
			scope_plan = function(scope, mode)
				f.calls[#f.calls + 1] = "plan " .. scope .. " " .. mode
				if f.plan_error then error(f.plan_error, 0) end
				return f.plan
			end,
		}
		f.transaction = {
			pending = function() return f.is_pending == true end,
			retry_restore = function() return "retried" end,
			revert = function() return "reverted" end,
			release = function() return "released" end,
			apply = function(scope, mode)
				f.calls[#f.calls + 1] = "apply " .. scope .. " " .. mode
				return true, "transaction detail"
			end,
		}
		package.loaded["settings.engine.scope.transaction"] = { new = function(ports)
			f.ports = ports
			return f.transaction
		end }
		package.loaded["settings.engine.preferences.preferences"] = { prepare_gesture_updates = function(source, updates)
			f.gesture_updates = { source = source, updates = updates }
			return { "reconciled" }
		end }
		package.loaded["core.text.engine.toml_codec.writer"] = {
			read_classified = function(path, files)
				helpers.assert_eq({ path, files }, { "config", f.options.files })
				return f.content, f.status or "ok", f.read_detail
			end,
			prepare_batch = function(...)
				f.batch = { ... }
				return "prepared", "detail", "candidate", "source"
			end,
		}
		f.gestures = {
			SINGLE_SLOTS = { "tap_4" }, AXIS_SLOTS = { "swipe_3" },
			split_action_parameter_key = split_key,
			get_action_parameter_spec = function(action) return f.specs[action] end,
			get_all_action_parameters = function()
				local copy = {}
				for key, value in pairs(f.parameters) do copy[key] = value end
				return f.no_parameters and "none" or copy
			end,
			replace_action_parameters = function(parameters)
				f.replaced = parameters
				if f.replace_answer ~= nil then return f.replace_answer end
				return true
			end,
		}
		f.options = {
			path = "config", backup_path = "backup", files = { name = "files" }, gestures = f.gestures,
			select = function() return true end,
			capture = function(...) f.captured = { ... }; return f.native end,
			apply = function(...) f.applied = { ... }; return f.apply_answer end,
			restore = function(...) f.restored = { ... }; return f.restore_answer end,
		}
		f.new = function() return require(TARGET).new(f.options) end
		body(f)
	end)
end

--- Asserts one refusal by its whole message, after an optional position.
local function refused(message, body, ...)
	local ok, err = pcall(body, ...)
	helpers.assert_eq(ok, false, message)
	helpers.assert_eq(err:gsub("^%S+%.lua:%d+: ", ""), message)
end

helpers.describe("scoped preferences construction", function()
	helpers.it("names each missing owner or port", function()
		with_scope(function(f)
			local Scope = require(TARGET)
			refused("scope gesture owner is unavailable", Scope.new, nil)
			refused("scope gesture owner is unavailable", Scope.new, {})
			for _, name in ipairs({ "get_all_action_parameters", "replace_action_parameters",
				"split_action_parameter_key", "get_action_parameter_spec" }) do
				local native = f.gestures[name]
				f.gestures[name] = nil
				refused("scope gesture owner is incomplete: " .. name, f.new)
				f.gestures[name] = native
			end
			for _, name in ipairs({ "SINGLE_SLOTS", "AXIS_SLOTS" }) do
				local native = f.gestures[name]
				f.gestures[name] = nil
				refused("scope gesture slots are unavailable", f.new)
				f.gestures[name] = native
			end
			for _, name in ipairs({ "capture", "apply", "restore" }) do
				local native = f.options[name]
				f.options[name] = nil
				refused("scope native terminal ports are incomplete", f.new)
				f.options[name] = native
			end
			f.options.prepare_rows = {}
			refused("scope row preparation must be owned by a function", f.new)
			helpers.assert_nil(f.ports, "no refused construction reaches the transaction")
			f.options.prepare_rows = function(_, rows) return rows end
			f.new()
			helpers.assert_not_nil(f.ports)
		end)
	end)

	helpers.it("hands the transaction its files, selection and manifest", function()
		with_scope(function(f)
			local owner = f.new()
			helpers.assert_eq({ f.ports.path, f.ports.backup_path }, { "config", "backup" })
			helpers.assert_true(rawequal(f.ports.files, f.options.files) and rawequal(f.ports.select, f.options.select))
			helpers.assert_true(rawequal(f.ports.manifest, package.loaded["menu.engine.manifest_reader"]))
			helpers.assert_eq({ owner.pending(), owner.retry_restore(), owner.revert(), owner.release() },
				{ false, "retried", "reverted", "released" })
		end)
	end)
end)

helpers.describe("scoped preferences parameter domains", function()
	helpers.it("admits exactly the parameters a declared domain owns", function()
		with_scope(function(f)
			f.new()
			local domain = f.ports.owners.action_parameter_domain
			f.specs["_open"], f.specs["open_"], f.specs["Open"], f.specs["a"] = "url", "url", "url", "url"
			for key, expected in pairs({
				tap_4__open_url = "gesture", swipe_3__open_url = "gesture", keyboard__primary_k__open_url = "keyboard",
				tap_key__f1__a = "tap_key", tap_hold__left__open_url = "tap_hold",
				tap_4__unknown = false, tap_4__empty = false, tap_4__Open = false, tap_9__open_url = false,
				gesture__tap_9__open_url = false, script__quit__open_url = false, keyboard__Primary__open_url = false,
				keyboard___k__open_url = false, keyboard__k___open_url = false, keyboard__a__b__open_url = false,
				open_url = false,
			}) do
				helpers.assert_eq(domain(PREFIX .. key) or false, expected, key)
			end
			helpers.assert_nil(domain("gestures.modes.tap_4__open_url"))
			helpers.assert_nil(domain("tap_4__open_url"))
			helpers.assert_nil(domain(("x"):rep(#PREFIX) .. "tap_4__open_url"))
			-- The gesture owner answers the action it split, whatever its spelling.
			for _, action in ipairs({ "_open", "open_", 7, "a__b" }) do
				f.gestures.split_action_parameter_key = function() return "tap_4", action end
				f.specs[action] = "url"
				helpers.assert_nil(domain(PREFIX .. "any"), tostring(action))
			end
			f.gestures.split_action_parameter_key = function() return nil, "open_url" end
			helpers.assert_nil(domain(PREFIX .. "any"))
		end)
	end)

	helpers.it("lets the native owner decide a name before its spelling does", function()
		with_scope(function(f)
			local asked = {}
			f.options.parameter_name_owned = function(domain, name)
				asked[#asked + 1] = domain .. "/" .. name
				return ({ Quoted = true, plain = false })[name]
			end
			f.new()
			local domain = f.ports.owners.action_parameter_domain
			helpers.assert_eq(domain(PREFIX .. "keyboard__Quoted__open_url"), "keyboard")
			helpers.assert_nil(domain(PREFIX .. "keyboard__plain__open_url"))
			helpers.assert_eq(domain(PREFIX .. "keyboard__other__open_url"), "keyboard")
			helpers.assert_nil(domain(PREFIX .. "keyboard__Other__open_url"))
			helpers.assert_eq(asked, { "keyboard/Quoted", "keyboard/plain", "keyboard/other", "keyboard/Other" })
		end)
	end)
end)

helpers.describe("scoped preferences inventory", function()
	local DISK = '[gestures]\naction_parameters = { tap_4__open_url = "a", unknown = 1 }\n'

	helpers.it("lists the owned parameters of the disk and of the runtime for the applied scope", function()
		with_scope(function(f)
			f.content, f.parameters = DISK, { swipe_3__open_url = "b", foreign = "c" }
			local owner = f.new()
			helpers.assert_eq({ owner.apply("gestures", "clear") }, { true, "transaction detail" })
			helpers.assert_eq(f.ports.owned_paths(), { "inventory of gestures" })
			helpers.assert_eq(f.inventory.scope, "gestures")
			helpers.assert_eq(f.inventory.parameters, { PREFIX .. "swipe_3__open_url", PREFIX .. "tap_4__open_url" })
			helpers.assert_eq(f.inventory.native, {})
			helpers.assert_true(rawequal(f.inventory.owners, f.ports.owners))
			f.options.owned_paths = function() return { "native.path" } end
			f.ports.owned_paths()
			helpers.assert_eq(f.inventory.native, { "native.path" })
			f.options.owned_paths = function() return nil end
			f.ports.owned_paths()
			helpers.assert_eq(f.inventory.native, {})
		end)
	end)

	helpers.it("reads an absent file as an empty source and refuses an unreadable one", function()
		with_scope(function(f)
			f.new()
			f.status = "absent"
			f.ports.owned_paths()
			helpers.assert_eq(f.inventory.parameters, {})
			f.status, f.read_detail = "error", "volume gone"
			refused("scope source is unreadable: volume gone", f.ports.owned_paths)
			f.status, f.content = "ok", "gestures = [broken"
			refused("scope source is not valid TOML", f.ports.owned_paths)
			for _, source in ipairs({ "[gestures]\naction_parameters = 7\n" }) do
				f.content = source
				refused("scope parameter table is malformed", f.ports.owned_paths)
			end
			f.content = "[gestures]\naction_parameters = [1]\n"
			refused("scope parameter table must be a dictionary", f.ports.owned_paths)
			f.content, f.no_parameters = "", true
			refused("scope parameter inventory is unavailable", f.ports.owned_paths)
		end)
	end)

	helpers.it("prepares the candidate from the exact source it listed", function()
		with_scope(function(f)
			f.content = DISK
			f.new()
			f.ports.owned_paths()
			local source, updates = { status = "ok", content = DISK }, { "update" }
			helpers.assert_eq({ f.ports.prepare_batch("config", updates, "adapter") }, { "prepared", "detail", "candidate", "source" })
			helpers.assert_eq(f.gesture_updates, { source = source, updates = updates })
			helpers.assert_eq(f.batch, { "config", { "reconciled" }, "adapter", source })
			f.options.prepare_rows = function(given, rows) return { given.content, rows[1] } end
			f.ports.prepare_batch("config", updates, "adapter")
			helpers.assert_eq(f.batch[2], { DISK, "reconciled" })
		end)
	end)
end)

helpers.describe("scoped preferences runtime ports", function()
	helpers.it("captures both owners or refuses", function()
		with_scope(function(f)
			f.native, f.parameters = { "native" }, { tap_4__open_url = "a" }
			f.new()
			helpers.assert_eq(f.ports.capture("source", "candidate", "updates"),
				{ native = { "native" }, parameters = { tap_4__open_url = "a" } })
			helpers.assert_eq(f.captured, { "source", "candidate", "updates" })
			f.native = nil
			refused("scope native capture was not acknowledged", f.ports.capture)
			f.native, f.no_parameters = {}, true
			refused("scope parameter capture was not acknowledged", f.ports.capture)
		end)
	end)

	helpers.it("removes the owned parameters, then asks the native owner", function()
		with_scope(function(f)
			f.parameters, f.apply_answer = { tap_4__open_url = "a", swipe_3__open_url = "b" }, true
			f.new()
			local section = "gestures.action_parameters"
			local updates = {
				{ section = section, key = "tap_4__open_url", delete = true },
				{ section = "gestures", key = "enabled", value = false },
				{ section = section, key = "foreign", value = "kept elsewhere" },
			}
			helpers.assert_eq(f.ports.apply("decoded", updates, "source", "candidate"), true)
			helpers.assert_eq(f.replaced, { swipe_3__open_url = "b" })
			helpers.assert_eq(f.applied, { "decoded", updates, "source", "candidate" })
			f.apply_answer = "accepted"
			helpers.assert_eq(f.ports.apply("decoded", updates, "source", "candidate"), false)
			f.replace_answer, f.applied = "accepted", nil
			helpers.assert_eq(f.ports.apply("decoded", updates, "source", "candidate"), false)
			helpers.assert_nil(f.applied, "a refused parameter table stops the native owner")
			f.replaced = nil
			local ok, err = pcall(f.ports.apply, "decoded", { { section = section, key = "tap_4__open_url", value = "x" } })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "scope parameter restoration requires absence")
			helpers.assert_nil(f.replaced)
		end)
	end)

	helpers.it("restores the parameters, then the native snapshot", function()
		with_scope(function(f)
			f.restore_answer = true
			f.new()
			local snapshot = { native = { "native" }, parameters = { tap_4__open_url = "a" } }
			helpers.assert_eq(f.ports.restore(snapshot), true)
			helpers.assert_eq({ f.replaced, f.restored }, { snapshot.parameters, { snapshot.native } })
			f.restore_answer = "accepted"
			helpers.assert_eq(f.ports.restore(snapshot), false)
			f.replace_answer, f.restored = false, nil
			helpers.assert_eq(f.ports.restore(snapshot), false)
			helpers.assert_nil(f.restored)
		end)
	end)
end)

helpers.describe("scoped preferences application", function()
	helpers.it("refuses a pending transaction, an unplanned scope and a preset scope", function()
		with_scope(function(f)
			local owner = f.new()
			f.is_pending = true
			helpers.assert_eq(owner.pending(), true)
			helpers.assert_eq({ owner.apply("gestures", "clear") }, { false, "a configuration transaction is still pending" })
			helpers.assert_eq(f.calls, {})
			f.is_pending, f.plan_error = false, "unknown scope"
			helpers.assert_eq({ owner.apply("gestures", "clear") }, { false, "unknown scope" })
			f.plan_error, f.plan = nil, { presets = { {} } }
			helpers.assert_eq({ owner.apply("gestures", "clear") }, { false, "scope requires separate preset ownership" })
			helpers.assert_eq(f.calls, { "plan gestures clear", "plan gestures clear" })
			f.plan = { presets = {} }
			helpers.assert_eq({ owner.apply("gestures", "recommended") }, { true, "transaction detail" })
			helpers.assert_eq(f.calls[4], "apply gestures recommended")
		end)
	end)
end)
