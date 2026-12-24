--- tests/unit/keyboard/engine/runtime_owner/test_runtime_binding.lua

--- ==============================================================================
--- MODULE: How The Remap Bridge Reaches Its Runtime
--- DESCRIPTION:
--- Ergopti's own Karabiner runtime (ADR 011) is the only one: every path the
--- bridge writes, runs or cleans is its own, except the user's karabiner.json,
--- from which the boot removes the rules older builds merged there.
---
--- ROOT CAUSE ENCODED: an owned boot once promised that migration while no code
--- did it, so rules of an earlier build stayed active inside the user's
--- Karabiner-Elements. The boot, the migration and the refusals before the
--- runtime is admitted run through the real bridge here; what only its source
--- can show (where the owner is loaded, what a teardown gives back) is pinned
--- in source, the way the suite pins other boot paths.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_fixture = require("tests.support.remap_transaction_fixture")

--- Loads a fresh path module.
--- @return table KePaths
local function fresh_paths()
	package.loaded["keyboard.adapters.karabiner.ke_paths"] = nil
	return require("keyboard.adapters.karabiner.ke_paths")
end





-- ========================
-- ========================
-- ======= 1/ Paths =======
-- ========================
-- ========================

helpers.describe("Karabiner runtime paths", function()
	helpers.it("points every variable writer at the owned tool", function()
		local paths = fresh_paths()
		helpers.assert_eq(paths.CLI, paths.OWNED.CLI)
		-- The folder names come from the generated app_dirs data, the runtime's
		-- single source: typed copies kept the names the runtime rename replaced.
		local owned = require("core.fs.engine.app_dirs").owned_runtime
		local tools = "/Library/Application Support/" .. owned.macos_system_folder_name .. "/Runtime/bin/"
		helpers.assert_eq(paths.CLI:match("^(.*/)[^/]+$"), tools)
		helpers.assert_eq(paths.OWNED.CONFIG_FILE, "~/Library/Application Support/"
			.. owned.macos_folder_name .. "/" .. owned.macos_user_config_folder .. "/karabiner.json")
		helpers.assert_eq(paths.user_config_file(), "~/.config/karabiner/karabiner.json")
	end)

	helpers.it("never places the owned runtime under the official application's directory", function()
		local owned = {}
		for name, value in pairs(fresh_paths().OWNED) do
			if type(value) ~= "table" then value = { value } end
			for index, path in ipairs(value) do owned[name .. index] = path end
		end
		for name, path in pairs(owned) do
			helpers.assert_true(not path:find("org.pqrs", 1, true), name .. " must not name the official application")
			helpers.assert_true(not path:find("/.config/karabiner", 1, true), name .. " must not touch ~/.config")
		end
	end)
end)





-- =======================
-- =======================
-- ======= 2/ Boot =======
-- =======================
-- =======================

--- Runs a boot with ERGOPTI_KARABINER_OUT set to a value, nil for unset.
--- @param override string|nil
--- @param run function
local function with_output_override(override, run)
	local getenv = os.getenv
	os.getenv = function(name)
		if name == "ERGOPTI_KARABINER_OUT" then return override end
		return getenv(name)
	end
	local ok, err = pcall(run)
	os.getenv = getenv
	if not ok then error(err, 0) end
end

helpers.describe("the remap bridge boots its own runtime", function()
	helpers.it("removes an earlier build's rules from the user's own karabiner.json, and nothing else there", function()
		with_output_override(nil, function()
			with_fixture(function(fixture)
				local _, calls = fixture.load_enabled_remap()
				helpers.assert_eq(calls.init_result, true)
				helpers.assert_eq(calls.init_rule_removals, { fresh_paths().user_config_file() },
					"the marker-exact byte-span removal owner does the cleaning")
				helpers.assert_eq(calls.runtime.wanted, { true }, "a running Ergopti wants its runtime, once")
			end)
		end)
	end)

	helpers.it("leaves the user's file alone when ERGOPTI_KARABINER_OUT redirects the output", function()
		with_output_override("/ergopti-test/redirected.json", function()
			with_fixture(function(fixture)
				local remap, calls = fixture.load_enabled_remap()
				helpers.assert_eq(calls.init_rule_removals, {})
				local deployed_to
				calls.deploy_override = function(_, path) deployed_to = path; return true, "ok" end
				helpers.assert_true(remap.regenerate())
				helpers.assert_eq(deployed_to, "/ergopti-test/redirected.json")
			end)
		end)
	end)

	helpers.it("deploys to its own file and starts its user-side process before the lease", function()
		with_output_override(nil, function()
			with_fixture(function(fixture)
				local remap, calls = fixture.load_enabled_remap({ initially_enabled = false })
				local deployed_to
				calls.deploy_override = function(_, path)
					deployed_to = path
					helpers.assert_eq(calls.runtime.peers, 0, "the process must find its configuration on disk")
					return true, "ok"
				end
				helpers.assert_true(remap.set_enabled(true))
				helpers.assert_eq(deployed_to, fresh_paths().OWNED.CONFIG_FILE)
				helpers.assert_eq(calls.runtime.peers, 1)
				helpers.assert_eq(calls.start_paused, 1)
			end)
		end)
	end)
end)

helpers.describe("the remap bridge waits for its runtime", function()
	helpers.it("generates nothing until the owner admitted the runtime, and names it", function()
		with_fixture(function(fixture)
			local remap, calls = fixture.load_enabled_remap()
			calls.runtime.admitted = false
			local outcome = {}
			helpers.assert_eq(remap.regenerate(function(ok, reason) outcome = { ok, reason } end), false)
			helpers.assert_eq(outcome, { false, "owned-runtime-not-admitted" })
			helpers.assert_eq({ calls.build, calls.deploy }, { 0, 0 })
		end)
	end)

	helpers.it("reports the owner's reason when the user-side process does not start", function()
		with_fixture(function(fixture)
			local remap, calls = fixture.load_enabled_remap()
			calls.lease_phase = "prepared"
			calls.runtime.peers_refusal = "capture_start_refused"
			local outcome = {}
			remap.regenerate(function(ok, reason) outcome = { ok, reason } end)
			helpers.assert_eq(outcome, { false, "owned-runtime-capture_start_refused" })
			helpers.assert_eq(calls.start_paused, 0, "no lease starts without its runtime")
		end)
	end)

	helpers.it("saves a bulk edit for the admission instead of reverting it while ours is not admitted", function()
		-- Restore recommended on a Mac without the runtime reverted its edit and
		-- opened a blocking dialog (E2E, hardening-a/b, owned default).
		with_fixture(function(fixture)
			local remap, calls = fixture.load_enabled_remap()
			calls.runtime.admitted = false
			local outcome = {}
			helpers.assert_true(remap.clear_all_bindings(function(ok, reason) outcome = { ok, reason } end))
			helpers.assert_eq(outcome, { true, "persisted-owned-runtime-not-admitted" })
			helpers.assert_eq(calls.save, 1)
			helpers.assert_eq({ calls.build, calls.deploy }, { 0, 0 })
		end)
	end)
end)

helpers.describe("the remap bridge stops its runtime", function()
	helpers.it("stops its runtime on a pause and wants it again on a resume, whatever the integration switch", function()
		for _, enabled in ipairs({ true, false }) do
			with_fixture(function(fixture)
				local remap, calls = fixture.load_enabled_remap({ initially_enabled = enabled })
				remap.pause()
				remap.pause()
				helpers.assert_eq(calls.runtime.wanted, { true, false }, "a second pause asks for nothing")
				remap.resume()
				helpers.assert_eq(calls.runtime.wanted, { true, false, true })
			end)
		end
	end)

	helpers.it("gives a closed Karabiner back on a quit but never on a reload", function()
		for reason, restores in pairs({ hammerspoon_reload = 0, hammerspoon_quit = 1 }) do
			with_fixture(function(fixture)
				local remap, calls = fixture.load_enabled_remap()
				helpers.assert_true(remap.shutdown(reason))
				calls.finish_stop(true, "stopped")
				helpers.assert_eq({ calls.runtime.stops, calls.runtime.releases }, { 1, 1 }, reason)
				helpers.assert_eq(calls.runtime.restores, restores, reason)
			end)
		end
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Source Pins =======
-- ==============================
-- ==============================

--- Reads the remap bridge source.
--- @return string source
local function init_source()
	return assert(helpers.read_module_source("keyboard.engine"))
end

helpers.describe("the remap bridge binds the owner in one place", function()
	helpers.it("never requires the owner or its ports at load time", function()
		local source = init_source()
		local requires = 0
		for line in source:gmatch("[^\n]+") do
			if line:find("runtime_owner", 1, true) and line:find("require", 1, true) then
				requires = requires + 1
				helpers.assert_true(line:match("^%s") ~= nil, "a top-level require would load the owner before the boot: " .. line)
			end
		end
		helpers.assert_true(requires > 0, "the scan must find the owner require it guards")
		helpers.assert_true(source:find('require("keyboard.adapters.runtime.owner")', 1, true) ~= nil)
	end)

	helpers.it("binds the owner only inside the bind function", function()
		local source = init_source()
		local _, inits = source:gsub("Owner%.init%(", "")
		helpers.assert_eq(inits, 1)
		local bind = source:find("function M._owned.bind()", 1, true)
		local bound = source:find("Owner.init(", 1, true)
		helpers.assert_true(bind ~= nil and bound ~= nil and bind < bound)
		local reconcile = source:find("function M._owned.reconcile()", 1, true)
		helpers.assert_true(reconcile ~= nil and source:find("local activation = M._owned.bind()", reconcile, true) ~= nil)
	end)

	helpers.it("never ties the owned runtime to the Tap-Hold or integration switches", function()
		local source = init_source()
		for _, signature in ipairs({ "function M.set_tap_holds_enabled(value)", "function M.set_enabled(value, on_done)" }) do
			local first = assert(source:find(signature, 1, true), signature)
			local last = assert(source:find("\nend\n", first, true))
			helpers.assert_nil(source:sub(first, last):find("_owned", 1, true), signature)
		end
	end)

	helpers.it("stops the lease recovery instead of exhausting it while ours is not admitted", function()
		-- Issue #106: three refused regenerations ended in "auto-recovery
		-- exhausted", an error that hid the owner's named reason.
		local source = init_source()
		local attempt = source:find("local function finish_attempt(ok, reason)", 1, true)
		local stop = source:find('if reason == "owned-runtime-not-admitted" then', attempt, true)
		local cancel = source:find('cancel_lease_recovery("owned-runtime-not-admitted")', stop, true)
		local failed = source:find('"Karabiner lease auto-recovery attempt %d failed: %s."', attempt, true)
		helpers.assert_true(attempt ~= nil and stop ~= nil and cancel ~= nil and failed ~= nil
			and stop < cancel and cancel < failed,
			"the refusal before admission cancels the series before it counts as a failed attempt")
	end)
end)
