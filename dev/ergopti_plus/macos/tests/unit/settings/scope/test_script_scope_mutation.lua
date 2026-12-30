--- tests/unit/settings/scope/test_script_scope_mutation.lua

--- ==============================================================================
--- MODULE: Direct Script Scope, Exact Composition
--- DESCRIPTION:
--- The module binds seven declared rows to their native owners, forwards the
--- configured-row authority and composes the fenced transaction. Each neighbour
--- is recorded at its module boundary; the composed behaviour over real
--- consumers lives in the shared scope_script contract.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.script_scope_fixture")
local ALIASES = Fixture.ALIASES
local with_scope = Fixture.with_scope


helpers.describe("script scope aliases", function()
	helpers.it("names the native alias and the field owner of each declared row", function()
		with_scope(function(f)
			local names, bound = {}, {}
			for path, owner in pairs(ALIASES) do
				names[path] = { alias = owner[1] }
				bound[path] = { alias = owner[1], native = { module = owner[2] } }
			end
			helpers.assert_eq(f.scope.alias_names(), names)
			helpers.assert_eq(f.scope.native_aliases(), bound)
		end)
	end)
end)

helpers.describe("script scope configured rows", function()
	helpers.it("adopts the configured rows through the shared authority", function()
		with_scope(function(f)
			helpers.assert_eq({ f.scope.adopt_configured() }, { "adopt answer", "adopt detail" })
			local names = f.scope.alias_names()
			helpers.assert_eq(f.asked, { n = 1, {
				path = "path of ConfigTomlPath", file_adapter = f.files, manifest = f.manifest, platform = "hs",
				aliases = names, storage = f.storage, present_owned = { ["script.log_level"] = true },
				logger = { module = "core.logger.engine.logger" }, log = "script_scope",
			} })
		end)
	end)

	helpers.it("rewrites a declared row, logged or owned, and refuses another", function()
		with_scope(function(f)
			local request = { path = "path of ConfigTomlPath", file_adapter = f.files, manifest = f.manifest,
				key = "script.confirm_quit", value = false }
			helpers.assert_eq({ f.scope.rewrite_configured("script.confirm_quit", false) }, { "rewrite_logged answer", "rewrite_logged detail" })
			helpers.assert_eq(f.asked, { n = 3, request, { module = "core.logger.engine.logger" }, "script_scope" })
			helpers.assert_eq({ f.scope.rewrite_configured_owned("script.confirm_quit", false) }, { "rewrite_owned answer", "rewrite_owned detail" })
			helpers.assert_eq(f.asked, { n = 1, request })
			f.asked = nil
			for _, rewrite in ipairs({ f.scope.rewrite_configured, f.scope.rewrite_configured_owned }) do
				local ok, err = pcall(rewrite, "script.other", false)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "not a native script row: script.other")
			end
			helpers.assert_nil(f.asked)
		end)
	end)

	helpers.it("forwards the exact receipt of a rewrite", function()
		with_scope(function(f)
			for name, port in pairs({ restore_rewrite = f.scope.restore_configured_rewrite, verify_rewrite = f.scope.verify_configured_rewrite }) do
				helpers.assert_eq({ port("receipt") }, { name .. " answer", name .. " detail" })
				helpers.assert_eq(f.asked, { n = 1, "receipt" })
			end
		end)
	end)
end)

--- The owners required and the transaction composed.
local function composition_cases()
	helpers.it("requires its menu owners", function()
		with_scope(function(f)
			for _, options in ipairs({ "text", {}, { storage_backup_path = "path" } }) do
				local ok, err = pcall(f.scope.new, options)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "script scope requires current native menu owners")
			end
			helpers.assert_nil(f.runtime_options)
		end)
	end)

	helpers.it("binds the runtime to the native owners, or to the caller's", function()
		with_scope(function(f)
			f.scope.new(f.options)
			local token = f.runtime_options.token
			helpers.assert_eq(f.runtime_options, {
				manifest = f.manifest, platform = "hs", aliases = f.scope.native_aliases(), storage = f.storage,
				token = token, files = "menu files", storage_backup_path = f.options.storage_backup_path,
			})
			f.options.aliases, f.options.storage = { "aliases" }, { "storage" }
			f.scope.new(f.options)
			helpers.assert_eq({ f.runtime_options.aliases, f.runtime_options.storage }, { { "aliases" }, { "storage" } })
		end)
	end)

	helpers.it("composes the primary transaction over the global scope", function()
		with_scope(function(f)
			f.options.checkpoint = "checkpoint"
			local owner = f.scope.new(f.options)
			helpers.assert_eq(owner.name, "owner")
			helpers.assert_eq({ f.ports.path, f.ports.checkpoint, f.ports.scope }, { "config", "checkpoint", "global" })
			helpers.assert_true(rawequal(f.ports.runtime, f.runtime))
			helpers.assert_nil(f.options.scope, "the caller's options stay untouched")
			local token, adapter = f.runtime_options.token, f.fenced.transaction
			helpers.assert_eq({ token.pending(), adapter.committed() }, { false, false }, "no transaction yet")
			adapter.release()
			helpers.assert_true(rawequal(f.ports.transaction_factory({ mode = "clear" }), f.transaction))
			helpers.assert_eq(f.request, { mode = "clear", manifest = f.runtime.manifest })
			f.transaction_pending = true
			helpers.assert_eq({ token.pending(), adapter.committed() }, { true, false })
			f.transaction_pending, f.transaction_committed = false, true
			helpers.assert_eq({ token.pending(), adapter.committed() }, { false, true })
		end)
	end)

	helpers.it("hands the fence its scope, claims and primary operations", function()
		with_scope(function(f)
			f.scope.new(f.options)
			helpers.assert_eq({ f.fenced.scope, f.fenced.fences, f.fenced.owner }, { "global", { "fence" }, {} })
			helpers.assert_true(rawequal(f.fenced.native_token, f.runtime_options.token))
			local adapter = f.fenced.transaction
			helpers.assert_eq({ adapter.apply("global", "clear") }, { "applied", "apply detail" })
			helpers.assert_eq({ adapter.revert(), adapter.pending(), adapter.retry_restore() }, { "reverted", "primary pending", "retried" })
			local ok, err = pcall(adapter.apply, "shortcuts", "clear")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "script owner cannot acquire included categories")
			helpers.assert_eq(f.log, { "apply clear" })
		end)
	end)
end

--- Availability, release and the forgotten snapshot.
local function release_cases()
	helpers.it("is available only while the configuration may be written", function()
		with_scope(function(f)
			f.scope.new(f.options)
			helpers.assert_eq(f.fenced.available(), true)
			helpers.assert_eq(f.asked, "config")
			f.read_only = "written by a newer version"
			helpers.assert_eq(f.fenced.available(), false)
		end)
	end)

	helpers.it("refuses a release that leaves a committed inverse", function()
		with_scope(function(f)
			f.scope.new(f.options)
			f.ports.transaction_factory({})
			f.fenced.transaction.release()
			f.transaction_committed = true
			local ok, err = pcall(f.fenced.transaction.release)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "script primary inverse release refused")
			helpers.assert_eq(f.log, { "primary release", "primary release" })
		end)
	end)

	helpers.it("forgets the native snapshot only after the fence released", function()
		with_scope(function(f)
			local owner = f.scope.new(f.options)
			for _, case in ipairs({
				{ false, true, false, { "fenced release" } }, { "released", true, false, { "fenced release" } },
				{ true, "forgotten", false, { "fenced release", "forget" } }, { true, true, true, { "fenced release", "forget" } },
			}) do
				f.log, f.release_answer, f.forget_answer = {}, case[1], case[2]
				helpers.assert_eq(owner.release(), case[3])
				helpers.assert_eq(f.log, case[4])
			end
		end)
	end)
end

helpers.describe("script scope owner", function()
	composition_cases()
	release_cases()
end)
