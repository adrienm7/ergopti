--- tests/unit/ai/ui/menu/settings/test_scope_transaction_ports.lua

--- ==============================================================================
--- MODULE: LLM Scope Transaction Ports
--- DESCRIPTION:
--- Pins what the LLM preference scope hands the generic scoped owner: its
--- scope identity, the demotion keys, the profile shortcut paths it owns and
--- the batch it prepares from the exact bytes it read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codec = require("core.text.engine.toml_codec")

local MODULES = {
	"ai.ui.menu.scope", "menu.engine.manifest_reader", "settings.engine.preferences.preferences",
	"settings.engine.scope.transaction", "settings.ui.menu.scoped_preferences",
	"core.text.engine.toml_codec.writer", "ai.engine.settings.profile_registry_codec",
}

--- Runs a scenario over recording collaborators of the scope module.
local function with_scope(setup, body)
	setup = setup or {}
	helpers.with_fresh_modules(MODULES, function()
		local seen = { reads = {}, batches = {}, inventories = {}, transactions = {} }
		package.loaded["menu.engine.manifest_reader"] = {
			scope_inventory = function(scope, providers)
				seen.inventories[#seen.inventories + 1] = { scope = scope, paths = providers.profiles() }
				return "inventory"
			end,
		}
		package.loaded["settings.engine.preferences.preferences"] = {
			flat_key_for = function(path) return ({ ["llm.enabled"] = "llm_enabled", ["llm.x.y"] = "llm_y" })[path] end,
			prepare_llm_updates = function(source, rows) return { source = source, rows = rows } end,
		}
		package.loaded["core.text.engine.toml_codec.writer"] = {
			read_classified = function(path, files)
				seen.reads[#seen.reads + 1] = { path = path, files = files }
				return setup.content, setup.status or "ok"
			end,
			prepare_batch = function(path, updates, files, source)
				seen.batches[#seen.batches + 1] = { path = path, updates = updates, files = files, source = source }
				return "batch"
			end,
		}
		package.loaded["settings.engine.scope.transaction"] = {
			new = function(o) seen.transactions[#seen.transactions + 1] = o; return "transaction" end,
		}
		package.loaded["settings.ui.menu.scoped_preferences"] = {
			new = function(ports) seen.ports = ports; return "owner" end,
		}
		local options = {
			path = "cfg", files = { marker = true }, state = setup.state or {},
			profiles = setup.profiles or function() return {} end,
		}
		local owner = require("ai.ui.menu.scope").new(options)
		body(seen, options, owner)
	end)
end

--- Returns the sorted profile shortcut paths the scope claims.
local function owned(setup)
	local result
	with_scope(setup, function(seen)
		local transaction = {}
		seen.ports.transaction_factory(transaction)
		helpers.assert_eq(transaction.owned_paths(), "inventory")
		helpers.assert_eq(seen.inventories[1].scope, "llm")
		local paths = seen.inventories[1].paths
		table.sort(paths)
		result = table.concat(paths, " ")
	end)
	return result
end

local function refused(setup, fragment, decoding)
	with_scope(setup, function(seen)
		local transaction = {}
		seen.ports.transaction_factory(transaction)
		local ok, err = pcall(transaction.owned_paths)
		helpers.assert_eq(ok, false, fragment)
		if decoding then
			helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil, tostring(err))
		else
			helpers.assert_eq(tostring(err):gsub("^[^\n]-:%d+: ", ""), fragment)
		end
		helpers.assert_eq(#seen.inventories, 0)
	end)
end

local SHORT = "llm.profiles.shortcuts."

helpers.describe("LLM scope ports", function()
	helpers.it("forwards the caller's ports under the llm scope without mutating them", function()
		with_scope({}, function(seen, options, owner)
			helpers.assert_eq(owner, "owner")
			helpers.assert_eq(seen.ports.scope, "llm")
			helpers.assert_eq(seen.ports.demotion_feature, "ai")
			helpers.assert_eq(seen.ports.path, "cfg")
			helpers.assert_true(seen.ports.files == options.files)
			helpers.assert_true(seen.ports ~= options)
			helpers.assert_eq(options.scope, nil)
			helpers.assert_eq(options.demotion_feature, nil)
		end)
	end)

	helpers.it("maps demoted rows to flat preference keys, skipping unowned paths", function()
		with_scope({}, function(seen)
			local keys = seen.ports.demotion_keys({
				{ section = "llm", key = "enabled" }, { section = "llm.x", key = "y" }, { section = "llm", key = "none" },
			})
			helpers.assert_eq(keys.llm_enabled, true)
			helpers.assert_eq(keys.llm_y, true)
			local n = 0
			for _ in pairs(keys) do n = n + 1 end
			helpers.assert_eq(n, 2)
		end)
	end)

	helpers.it("hands the transaction its own options and prepares from the exact read source", function()
		with_scope({ content = "[llm]\nenabled = true\n" }, function(seen, options)
			local transaction = { other = 1 }
			helpers.assert_eq(seen.ports.transaction_factory(transaction), "transaction")
			helpers.assert_true(seen.transactions[1] == transaction)
			transaction.owned_paths()
			helpers.assert_eq(seen.reads[1].path, "cfg")
			helpers.assert_true(seen.reads[1].files == options.files)
			helpers.assert_eq(transaction.prepare_batch("target", "rows", "adapter"), "batch")
			local batch = seen.batches[1]
			helpers.assert_eq(batch.path, "target")
			helpers.assert_eq(batch.files, "adapter")
			helpers.assert_eq(batch.source.content, "[llm]\nenabled = true\n")
			helpers.assert_eq(batch.source.status, "ok")
			helpers.assert_true(batch.updates.source == batch.source)
			helpers.assert_eq(batch.updates.rows, "rows")
		end)
	end)

	helpers.it("treats an absent file as empty and refuses any other read status", function()
		helpers.assert_eq(owned({ status = "absent" }), "")
		refused({ status = "error", content = nil }, "LLM preference source is unavailable")
	end)
end)

helpers.describe("LLM profile shortcut ownership", function()
	helpers.it("claims mods and key of owned stored and live shortcuts only", function()
		local Registry = require("ai.engine.settings.profile_registry_codec")
		local stored = Registry.encode({ { id = "disk" } })
		local content = "[llm]\nuser_profiles = \"" .. stored .. "\"\n[llm.profiles]\nshortcuts = { disk = { key = \"a\" }, "
			.. "foreign = { key = \"b\" } }\n"
		local paths = owned({
			content = content,
			state = { llm_user_profiles = { { id = "mine" } }, llm_profile_shortcuts = { mine = {}, reg = {}, stranger = "x" } },
			profiles = function() return { { id = "reg" } } end,
		})
		local expected = {}
		for _, id in ipairs({ "disk", "mine", "reg" }) do
			expected[#expected + 1] = SHORT .. id .. ".key"
			expected[#expected + 1] = SHORT .. id .. ".mods"
		end
		helpers.assert_eq(paths, table.concat(expected, " "))
	end)

	helpers.it("owns no stored profile from an absent, non-text or outdated registry", function()
		for _, registry in ipairs({ "", "user_profiles = 4\n", "user_profiles = \"legacy list\"\n" }) do
			local content = "[llm]\n" .. registry .. "[llm.profiles]\nshortcuts = { disk = { key = \"a\" } }\n"
			helpers.assert_eq(owned({ content = content }), "", registry)
		end
	end)

	helpers.it("fails on a damaged registry", function()
		refused({ content = "[llm]\nuser_profiles = \"v1:!!\"\n" }, "base64", true)
	end)

	helpers.it("refuses a malformed ownership source", function()
		local unavailable = "LLM profile ownership is unavailable"
		local identity = "invalid LLM profile identity"
		refused({ content = "[llm]\nprofiles = 3\n" }, "LLM profile preferences are malformed")
		refused({ profiles = function() return nil end }, unavailable)
		refused({ state = { llm_user_profiles = "x" } }, unavailable)
		for _, bad in ipairs({ { "x" }, { { id = 3 } }, { { id = "" } }, { { id = "a.b" } }, { { id = ".a" } }, { {} } }) do
			refused({ profiles = function() return bad end }, identity)
		end
		refused({ state = { llm_profile_shortcuts = 3 } }, "LLM profile shortcut inventory is malformed")
		refused({ content = "[llm.profiles]\nshortcuts = 3\n" }, "LLM profile shortcut inventory is malformed")
		refused({ profiles = function() return { { id = "reg" } } end, state = { llm_profile_shortcuts = { reg = "x" } } },
			"owned LLM profile shortcut is malformed")
	end)

	helpers.it("reads an empty llm table when the file has none", function()
		helpers.assert_eq(owned({ content = "[metrics]\nenabled = true\n" }), "")
		helpers.assert_eq(owned({ content = nil, status = "ok" }), "")
		helpers.assert_eq(Codec.decode("").llm, nil)
	end)
end)
