--- _shared/tests/lua/layouts/registry/registry_entries_contract.lua

--- ==============================================================================
--- MODULE: Layout Registry Entries Contract
--- DESCRIPTION:
--- Drives the shared entries (layouts/engine/registry/entries.lua) both Lua
--- layout registries install, over recording collaborators: which ports each
--- store is built with, which refusal reaches the caller when a layout cannot
--- be read, and which level each install outcome is logged at.
--- ==============================================================================

local Fixture = require("tests.lua.layouts.registry.registry_entries_fixture")

local M = {}

local function log_cases(helpers, run)
	local function levels(with_entries, call)
		local seen = {}
		local logger = Fixture.logger(seen)
		with_entries(function(env) call(env.Entries, logger) end)
		return seen
	end

	helpers.it("logs a missing network at INFO and every other refusal at ERROR", function()
		for _, case in ipairs({ { "offline", "info" }, { "error", "error" }, { nil, "error" } }) do
			local seen = levels(run, function(Entries, logger)
				Entries.log_install(logger, "tag", "ergol", false, "download", "why", true, case[1])
			end)
			helpers.assert_eq(#seen, 1)
			helpers.assert_eq(seen[1].level, case[2])
			helpers.assert_eq(seen[1].tag, "tag")
		end
	end)

	helpers.it("names the verification of an installed copy only when asked to", function()
		local result = { entry = { version = 3 }, source = "bundled", verified = "checksum-7" }
		for _, with_verified in ipairs({ true, false }) do
			local seen = levels(run, function(Entries, logger)
				Entries.log_install(logger, "tag", "ergol", true, result, nil, with_verified)
			end)
			helpers.assert_eq(seen[1].level, "success")
			helpers.assert_eq(seen[1].text:find("checksum-7", 1, true) ~= nil, with_verified)
			helpers.assert_true(seen[1].text:find("bundled", 1, true) ~= nil)
		end
	end)

	helpers.it("logs a composed install as a success or an error", function()
		for _, case in ipairs({ { true, "success" }, { false, "error" } }) do
			local seen = levels(run, function(Entries, logger)
				Entries.log_composed_install(logger, "tag", "composed", case[1], "write", "why")
			end)
			helpers.assert_eq(#seen, 1)
			helpers.assert_eq(seen[1].level, case[2])
		end
	end)
end

local function resolution_cases(helpers, run)
	helpers.it("scopes the given collaborators, else the defaults built from the settings", function()
		run(function(env)
			local given = { name = "given" }
			local scoped = env.helpers.resolve_deps(given)
			helpers.assert_true(scoped == given)
			helpers.assert_true(given.scoped)
			helpers.assert_eq(env.settings_reads, 0, "given collaborators need no settings")
			local built = env.helpers.resolve_deps(nil)
			helpers.assert_true(built == env.defaults and built.scoped == true)
			helpers.assert_true(env.defaults_settings == env.settings_value)
		end)
	end)

	helpers.it("answers the settings failure instead of building defaults", function()
		run(function(env)
			env.settings_value, env.settings_error = nil, "no settings"
			local resolved, reason = env.helpers.resolve_deps(nil)
			helpers.assert_nil(resolved)
			helpers.assert_eq(reason, "no settings")
			helpers.assert_nil(env.defaults_settings)
		end)
	end)

	helpers.it("refreshes the store with the freshness probe and the callback", function()
		run(function(env)
			local done, current, deps = function() end, function() return true end, {}
			helpers.assert_eq(env.helpers.refresh(done, deps, current), true)
			helpers.assert_eq(#env.refreshes, 1)
			local call = env.refreshes[1]
			helpers.assert_true(call[1] == deps and call[2] == current and call[3] == done)
		end)
	end)

	helpers.it("reports an unusable registry to the refresh caller, when there is one", function()
		run(function(env)
			env.settings_value, env.settings_error = nil, "broken defaults"
			local outcomes = {}
			helpers.assert_eq(env.helpers.refresh(function(outcome) outcomes[#outcomes + 1] = outcome end), false)
			helpers.assert_eq(#outcomes, 1)
			helpers.assert_nil(outcomes[1].index)
			helpers.assert_eq(outcomes[1].source, env.Catalogue.SOURCE_NONE)
			helpers.assert_eq(outcomes[1].error.code, env.Catalogue.ERROR_INVALID_INDEX)
			helpers.assert_eq(outcomes[1].error.detail, "broken defaults")
			helpers.assert_eq(env.helpers.refresh(nil), false)
			helpers.assert_eq(#env.refreshes, 0)
			helpers.assert_eq(env.seen[1].level, "error")
		end)
	end)
end

local function composer_cases(helpers, run)
	helpers.it("builds the composer over the collaborators and the driver", function()
		run(function(env)
			local deps = env.deps()
			local built = env.helpers.composer_operations(deps)
			helpers.assert_true(built == env.composer_built)
			local ports = built.ports
			helpers.assert_true(ports.settings == env.composer_settings)
			helpers.assert_eq(env.read_shared, "layouts/data/defaults.json")
			helpers.assert_eq(ports.max_file_bytes, 4096)
			helpers.assert_eq(ports.platform, "linux")
			helpers.assert_eq(ports.shortcuts, env.driver.shortcuts)
			helpers.assert_eq(ports.config_dir, "/deps-config/")
			helpers.assert_true(ports.decode_json == deps.decode_json)
			helpers.assert_true(ports.decode_toml == require("core.text.engine.toml_codec").decode)
			helpers.assert_true(ports.read == deps.read and ports.exists == deps.exists
				and ports.delete == deps.delete and ports.sha256 == deps.transport.sha256)
			helpers.assert_true(ports.active_id == env.driver.active_id)
			helpers.assert_true(ports.select_after_login == env.driver.select_after_login)
			local ok, reason = ports.write("/f", "body")
			helpers.assert_eq(ok, "written")
			helpers.assert_eq(reason, "note")
			helpers.assert_true(env.writes[1][1] == deps and env.writes[1][2] == "/f" and env.writes[1][3] == "body")
			ports.log("warn", "%s-%s", "a", "b")
			helpers.assert_eq(env.seen[1].level, "warn")
			helpers.assert_eq(env.seen[1].tag, "registry.tag")
			helpers.assert_eq(env.seen[1].text, "a-b")
		end)
	end)

	helpers.it("uses the driver configuration folder when the collaborators name none", function()
		run(function(env)
			local deps = env.deps()
			deps.config_dir = nil
			helpers.assert_eq(env.helpers.composer_operations(deps).ports.config_dir, "/ctx-config/")
		end)
	end)

	helpers.it("lists the installed layouts and the sources environment afresh", function()
		run(function(env)
			local deps = env.deps()
			local ports = env.helpers.composer_operations(deps).ports
			helpers.assert_eq(next(ports.installed()), nil, "no record means nothing installed")
			env.record = { layouts = { ergol = true } }
			helpers.assert_true(ports.installed() == env.record.layouts)
			local sources = ports.sources_env()
			helpers.assert_eq(sources.platform, "linux")
			helpers.assert_eq(sources.composer_id, "composed")
			helpers.assert_true(sources.bundled_index == env.bundled)
			helpers.assert_eq(sources.bundled_dir, "/bundled/")
			helpers.assert_eq(sources.local_dir, "/local/")
			helpers.assert_true(sources.installed == env.record.layouts)
			helpers.assert_true(sources.read == deps.read and sources.sha256 == deps.transport.sha256)
			helpers.assert_true(sources.log == ports.log)
		end)
	end)

end

local function composer_route_cases(helpers, run)
	helpers.it("routes install, uninstall and select to the driver with the same collaborators", function()
		run(function(env)
			local deps, done = env.deps(), function() end
			local ports = env.helpers.composer_operations(deps).ports
			helpers.assert_eq(ports.install("entry", "text", done), "installed")
			helpers.assert_eq(ports.uninstall("a", done), "removed")
			helpers.assert_eq(ports.select("b", done), "selected")
			helpers.assert_eq(#env.driver_calls, 3)
			local install, uninstall, select_call = env.driver_calls[1], env.driver_calls[2], env.driver_calls[3]
			helpers.assert_true(install[1] == "entry" and install[2] == "text" and install[3] == done and install[4] == deps)
			helpers.assert_true(uninstall[1] == "a" and uninstall[2] == done and uninstall[3] == deps)
			helpers.assert_true(select_call[1] == "b" and select_call[2] == done and select_call[3] == deps)
		end)
	end)

	helpers.it("answers the reason the composer cannot be built", function()
		run(function(env)
			env.defaults_json = nil
			local built, reason = env.helpers.composer_operations(env.deps())
			helpers.assert_nil(built)
			helpers.assert_eq(reason, "no shared defaults")
			env.defaults_json, env.composer_settings = {}, nil
			built, reason = env.helpers.composer_operations(env.deps())
			helpers.assert_nil(built)
			helpers.assert_eq(reason, "no composer settings")
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local function run(body) return Fixture.with_entries(body) end
	helpers.describe("layout registry entries: logs and collaborators (shared contract)", function()
		log_cases(helpers, run)
		resolution_cases(helpers, run)
	end)
	helpers.describe("layout registry entries: composer ports (shared contract)", function()
		composer_cases(helpers, run)
		composer_route_cases(helpers, run)
	end)
	require("tests.lua.layouts.registry.registry_entries_stores_contract").register(helpers)
end

return M
