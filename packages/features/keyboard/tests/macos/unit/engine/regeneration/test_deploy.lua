--- tests/unit/keyboard/engine/regeneration/test_deploy.lua

--- ==============================================================================
--- MODULE: Regeneration Deploy Tests
--- DESCRIPTION:
--- Pins what happens between the generator and karabiner.json. A build that
--- fails writes nothing; a write that fails reports its cause and fences the
--- generation whose rules may now be half published, and only that one; the
--- rules an older release left behind are kept for the cleanup offer until a
--- deploy succeeds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local activate = Fixture.activate
local assert_answered = Fixture.assert_answered
local recorder = Fixture.recorder
local with_remap = Fixture.with_remap

--- Requests one regeneration that must fail, and returns nothing on success.
--- @param remap table Real remap coordinator.
--- @param reason string Expected public reason.
--- @param label string Case label.
local function assert_fails(remap, reason, label)
	local on_done, answers = recorder()
	helpers.assert_eq(remap.regenerate(on_done), false, label)
	assert_answered(answers, false, reason, label)
end





-- ================================
-- ================================
-- ======= 1/ Build Failure =======
-- ================================
-- ================================

helpers.describe("rules that could not be built", function()
	helpers.it("are never written, and the cause is logged", function()
		for label, case in pairs({
			["raised"] = { build = function() error("combo without keys") end, logged = "combo without keys" },
			["refused"] = { build = function() return nil, "no such layer" end, logged = "no such layer" },
			["a word"] = { build = function() return "{}", "not a table" end, logged = "not a table" },
			["silent"] = { build = function() return nil end, logged = "JSON generation failed: nil" },
		}) do
			with_remap(nil, function(remap, calls, ports)
				activate(remap, calls)
				local deploys = #calls.deploy_tokens
				ports.generator.build_karabiner_json = case.build
				assert_fails(remap, "generation-failed", label)
				helpers.assert_eq(calls.log_count("error", case.logged), 1, label)
				helpers.assert_eq(#calls.deploy_tokens, deploys, label)
				helpers.assert_eq(#calls.stop_exact_tokens, 0, "the rules in force are intact: nothing to fence")
				helpers.assert_eq(calls.phase, "active", label)
			end)
		end
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Deploy Failure =======
-- =================================
-- =================================

helpers.describe("rules that could not be written", function()
	helpers.it("hand karabiner.json's writer the built rules and the legacy facts", function()
		with_remap(nil, function(remap, _, ports)
			local built, legacy_rules, legacy_context, received = {}, {}, {}, nil
			ports.generator.build_karabiner_json = function()
				return built, nil, legacy_rules, legacy_context
			end
			ports.generator.merge_and_deploy_config = function(...)
				received = table.pack(...)
				return true
			end
			helpers.assert_true(remap.regenerate())
			helpers.assert_true(received[1] == built)
			helpers.assert_contains(received[2], "karabiner.json")
			helpers.assert_true(received[3] == legacy_rules)
			helpers.assert_true(received[4] == legacy_context)
		end)
	end)

	helpers.it("report the cause and fence the generation in force once", function()
		for label, case in pairs({
			["raised"] = { deploy = function() error("disk full") end, logged = "disk full" },
			["refused"] = { deploy = function() return false, "file changed" end, logged = "file changed" },
			["unproven"] = { deploy = function() return "yes", "no proof" end, logged = "no proof" },
			["silent"] = { deploy = function() return nil end, logged = "karabiner.json': nil" },
		}) do
			with_remap({ defer_exact_stop = true }, function(remap, calls, ports)
				local token = activate(remap, calls)
				ports.generator.merge_and_deploy_config = case.deploy
				assert_fails(remap, "deploy-failed", label)
				helpers.assert_eq(calls.log_count("error", case.logged), 1, label)
				helpers.assert_eq(calls.stop_exact_tokens, { token }, label)
				helpers.assert_eq(calls.stop_reasons, { "deploy_publication_ambiguous" }, label)
				helpers.assert_eq(calls.log_count("success", "config regenerated"), 0, "a failed deploy never reads as done")
			end)
		end
	end)

	helpers.it("write Ergopti's own file, and no shared one, for the owned runtime", function()
		with_remap(nil, function(remap, calls, ports)
			local built, written = {}, nil
			remap._owned.paths = { RUNTIME_OWNED = "shared" }
			remap._owned.owner = {
				admitted = function() return true end,
				ensure_peers = function() return true end,
			}
			ports.generator.build_karabiner_json = function() return built, nil, {}, {} end
			ports.generator.deploy_owned_config = function(result, path)
				written = { result = result, path = path }
				return true, "ok"
			end
			helpers.assert_true(remap.regenerate())
			helpers.assert_true(written.result == built)
			helpers.assert_contains(written.path, "karabiner.json")
			helpers.assert_eq(#calls.deploy_tokens, 0)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Legacy Rules Left =======
-- ====================================
-- ====================================

helpers.describe("a deploy refused by rules an older release left", function()
	--- A deploy refusal as the merge describes it.
	--- @param kind string Refusal kind.
	--- @return function deploy
	local function refusing(kind)
		return function()
			return false, "untagged rules", nil, {
				kind = kind, count = 2, descriptions = { "Old A", "Old B" },
				conflicts = {
					{ profile_index = 1, rule_index = 1, description = "Old A" },
					{ profile_index = 1, rule_index = 2, description = "Old B" },
				},
			}
		end
	end

	helpers.it("keeps them for the cleanup offer until a deploy succeeds", function()
		with_remap(nil, function(remap, calls, ports)
			ports.generator.REFUSAL_LEGACY_CONFLICTS = "legacy_conflicts"
			local deploy = ports.generator.merge_and_deploy_config
			helpers.assert_true(remap.regenerate())
			Fixture.acknowledge(calls)
			helpers.assert_eq(calls.log_count("info", "no legacy rule blocks it any more"), 0,
				"an ordinary deploy announces no cleanup")

			calls.phase = "paused"
			ports.generator.merge_and_deploy_config = refusing("legacy_conflicts")
			assert_fails(remap, "deploy-failed", "legacy rules")
			helpers.assert_eq(remap.legacy_rule_conflicts(), { count = 2, descriptions = { "Old A", "Old B" } })

			ports.generator.merge_and_deploy_config = refusing("symlink")
			assert_fails(remap, "deploy-failed", "another refusal")
			helpers.assert_eq(remap.legacy_rule_conflicts().count, 2, "another refusal changes nothing about them")

			ports.generator.merge_and_deploy_config = deploy
			helpers.assert_true(remap.regenerate())
			helpers.assert_nil(remap.legacy_rule_conflicts())
			helpers.assert_eq(calls.log_count("info", "no legacy rule blocks it any more"), 1)
			Fixture.acknowledge(calls)
			helpers.assert_true(remap.regenerate())
			helpers.assert_eq(calls.log_count("info", "no legacy rule blocks it any more"), 1, "announced once")
		end)
	end)

	helpers.it("forgets them once the bridge is leaving", function()
		with_remap(nil, function(remap, _, ports)
			ports.generator.REFUSAL_LEGACY_CONFLICTS = "legacy_conflicts"
			ports.generator.merge_and_deploy_config = refusing("legacy_conflicts")
			assert_fails(remap, "deploy-failed", "legacy rules")
			helpers.assert_eq(remap.legacy_rule_conflicts().count, 2)
			remap.revoke("reload")
			helpers.assert_nil(remap.legacy_rule_conflicts())
		end)
	end)

	helpers.it("records nothing for any other refusal", function()
		for label, deploy in pairs({
			["another kind"] = refusing("symlink"),
			["no kind"] = function() return false, "file changed" end,
			["raised"] = function() error("disk full") end,
		}) do
			with_remap(nil, function(remap, _, ports)
				ports.generator.REFUSAL_LEGACY_CONFLICTS = "legacy_conflicts"
				ports.generator.merge_and_deploy_config = deploy
				assert_fails(remap, "deploy-failed", label)
				helpers.assert_nil(remap.legacy_rule_conflicts(), label)
			end)
		end
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ After The Deploy =======
-- ===================================
-- ===================================

helpers.describe("a deploy that succeeded", function()
	helpers.it("creates the key log's folder once, and only when it is missing", function()
		local folder = "/tmp/a user's $HOME/metrics"
		for label, case in pairs({
			["missing"] = { mode = nil, commands = 1 },
			["a file"] = { mode = "file", commands = 1 },
			["unreadable"] = { mode = "raise", commands = 1 },
			["present"] = { mode = "directory", commands = 0 },
		}) do
			with_remap(nil, function(remap, _, ports)
				local commands, asked = {}, {}
				ports.generator.KE_PHYSICAL_KC_LOG = folder .. "/physical.log"
				_G.hs.execute = function(command) commands[#commands + 1] = command; return "", true end
				_G.hs.fs = { attributes = function(path, attribute)
					asked[#asked + 1] = { path = path, attribute = attribute }
					if case.mode == "raise" then error("permission denied") end
					return case.mode
				end }
				helpers.assert_true(remap.regenerate())
				helpers.assert_true(remap.regenerate())
				helpers.assert_eq(asked, { { path = folder, attribute = "mode" } }, label)
				helpers.assert_eq(#commands, case.commands, label)
				if case.commands == 1 then
					helpers.assert_eq(commands[1], "/bin/mkdir -p '/tmp/a user'\\''s $HOME/metrics'", label)
				end
			end)
		end
	end)

	helpers.it("asks nothing of the disk when no key log is written", function()
		with_remap(nil, function(remap, _, ports)
			ports.generator.KE_PHYSICAL_KC_LOG = nil
			local asked = 0
			_G.hs.execute = function() asked = asked + 1; return "", true end
			_G.hs.fs = { attributes = function() asked = asked + 1; return "directory" end }
			helpers.assert_true(remap.regenerate())
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("reports how many combinations and keys the rules carry", function()
		local none = { tap = "none", hold = "none", combo = "none" }
		for label, case in pairs({
			["none bound"] = { configs = { none, none }, count = 0 },
			["a tap"] = { configs = { { tap = "escape", hold = "none", combo = "none" }, none }, count = 1 },
			["a hold"] = { configs = { none, { tap = "none", hold = "layer", combo = "none" } }, count = 1 },
			["a chord"] = { configs = { { tap = "none", hold = "none", combo = "escape" }, none }, count = 1 },
			["both"] = { configs = { { tap = "a", hold = "b", combo = "c" }, { tap = "a", hold = "none", combo = "c" } }, count = 2 },
			["damaged"] = { configs = { "escape", none }, count = 0 },
		}) do
			with_remap(nil, function(remap, calls, ports)
				remap.MOD_COMBOS = { { id = "first" }, { id = "second" } }
				local build = ports.generator.build_karabiner_json
				ports.generator.build_karabiner_json = function(state, ...)
					state.mod_combos_config = { first = case.configs[1], second = case.configs[2] }
					return build(state, ...)
				end
				helpers.assert_true(remap.regenerate())
				helpers.assert_eq(calls.log_count("success",
					"regenerated: " .. case.count .. " combo(s) + " .. #remap.TAP_HOLD_KEYS .. " tap/hold key(s)"), 1, label)
			end)
		end
	end)
end)

helpers.describe("a settings edit refused before any deploy", function()
	--- Refuses one edit whose previous settings cannot be written back yet.
	--- @param remap table Real remap coordinator.
	--- @param calls table Observations of the scenario.
	--- @param ports table Doubles of the scenario.
	local function leave_edit_unrestored(remap, calls, ports)
		activate(remap, calls)
		local edited = remap.snapshot_settings()
		edited.sticky_timeout_ms = 2000
		local status, writes = ports.lease.status, 0
		ports.config.save_user_config = function()
			writes = writes + 1
			return writes ~= 2
		end
		ports.lease.status = function()
			return "active", { token = calls.status_token, activation_blocked = true }
		end
		local on_done, answers = recorder()
		remap.restore_settings(edited, on_done)
		assert_answered(answers, false, "pause-intent-pending")
		helpers.assert_eq(writes, 2, "the previous settings could not be written back")
		ports.lease.status = status
	end

	helpers.it("deploys the previous settings again only if the edit was deployed meanwhile", function()
		for label, deployed in pairs({ ["untouched"] = false, ["deployed"] = true }) do
			with_remap(nil, function(remap, calls, ports)
				leave_edit_unrestored(remap, calls, ports)
				if deployed then helpers.assert_true(remap.regenerate()) end
				local deploys = #calls.deploy_tokens
				remap.revoke("reload")
				helpers.assert_eq(#calls.deploy_tokens - deploys, deployed and 1 or 0, label)
			end)
		end
	end)
end)
