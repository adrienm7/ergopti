--- tests/unit/keyboard/engine/generator_managed_lease/test_publication.lua

--- ==============================================================================
--- MODULE: Managed Lease Generator Publication
--- DESCRIPTION:
--- Proves that the generator publishes the file of Ergopti's own Karabiner
--- runtime through the proven filesystem writer: one exact read, one conditional
--- write, no publication of what is already on disk, and a named refusal for
--- every rule set or path it cannot vouch for.
--- ==============================================================================

local helpers = require("tests.helpers")
local support = require("tests.support.generator_managed_lease_fixture")
local TOKEN = support.TOKEN
local OLD_TOKEN_A = support.OLD_TOKEN_A
local managed_rule = support.managed_rule
local generated_config = support.generated_config
local with_fixture = support.with_fixture

local OUT = "/owned/karabiner.json"
-- What another writer left at the path: any bytes that are not the generated ones.
local FOREIGN = '{"profiles":[]}'

--- The generated document of one current rule.
--- @return table config
local function incoming()
	return generated_config({ managed_rule(TOKEN, "normal", "current") })
end

helpers.describe("Karabiner generator publication uses the proven filesystem writer", function()
	helpers.it("reads the exact source once, publishes exactly once and measures the write", function()
		with_fixture(function(fixture)
			local Generator = fixture.Generator
			fixture.file_data[OUT] = FOREIGN

			helpers.assert_nil(Generator.last_deploy(), "no publication yet in this session")
			local ok, detail, attempts = Generator.deploy_owned_config(incoming(), OUT)
			helpers.assert_true(ok, tostring(detail))
			helpers.assert_eq(attempts, 1)
			-- (lease-deploy-write) the field run's lease check names this publication.
			local deploy = Generator.last_deploy()
			helpers.assert_eq(deploy and deploy.bytes, #fixture.file_writes[1].content,
				"the last deploy names the bytes it wrote")
			helpers.assert_true(type(deploy.write_ms) == "number" and deploy.write_ms >= 0)
			-- (lease-deploy-fork-share) the forks counted inside that write.
			helpers.assert_true(type(deploy.fork_ms) == "number" and deploy.fork_ms >= 0)
			helpers.assert_true(type(deploy.forks) == "number" and deploy.forks >= 0)
			helpers.assert_eq(fixture.parent_prepare_calls, { OUT })
			helpers.assert_eq(fixture.file_reads, { OUT }, "publication must follow one exact post-preparation read")
			helpers.assert_eq(#fixture.file_writes, 1)
			helpers.assert_eq(fixture.file_writes[1].path, OUT)
			helpers.assert_eq(fixture.file_writes[1].method, "write_if_unchanged")
			local rules = _G.hs.json.decode(fixture.file_writes[1].content).profiles[1].complex_modifications.rules
			helpers.assert_eq(#rules, 1)
			helpers.assert_true(rules[1].description:find("[ErgoptiPlus managed:", 1, true) == 1)
		end)
	end)

	helpers.it("never writes bytes equal to the file on disk (deploy-identical-bytes)", function()
		with_fixture(function(fixture)
			local Generator = fixture.Generator
			local on_disk = _G.hs.json.encode(incoming(), true)
			fixture.file_data[OUT] = on_disk

			local ok, detail, attempts = Generator.deploy_owned_config(incoming(), OUT)

			helpers.assert_true(ok, tostring(detail))
			helpers.assert_eq(detail, "unchanged")
			helpers.assert_eq(attempts, 0, "an unchanged document must make no publication attempt")
			helpers.assert_eq(#fixture.file_writes, 0, "Karabiner must not reload an unchanged file")
			helpers.assert_eq(fixture.file_data[OUT], on_disk, "the deployed bytes must remain untouched")
			helpers.assert_nil(Generator.last_deploy(), "a skipped write is not a measured one")
		end)
	end)

	helpers.it("prepares a missing parent before the exact absent read and publishes once", function()
		with_fixture(function(fixture)
			local Generator = fixture.Generator
			fixture.missing_parent_paths[OUT] = true

			local ok, detail, attempts = Generator.deploy_owned_config(incoming(), OUT)

			helpers.assert_true(ok, tostring(detail))
			helpers.assert_eq(attempts, 1)
			helpers.assert_eq(fixture.parent_prepare_calls, { OUT },
				"the parent must be prepared exactly once before source classification")
			helpers.assert_eq(fixture.file_reads, { OUT }, "the prepared path must be classified exactly once")
			helpers.assert_eq(#fixture.file_writes, 1, "fresh publication must use one conditional write")
			helpers.assert_eq(fixture.file_writes[1].method, "write_if_unchanged")
			helpers.assert_eq(fixture.file_writes[1].expected_source.status, "absent")
		end)
	end)

	helpers.it("fails closed when safe parent preparation reports permission or symlink failure", function()
		for _, refusal in ipairs({
			"mkdir refused: Permission denied",
			"symlink target changed before preparation",
		}) do
			with_fixture(function(fixture)
				fixture.missing_parent_paths[OUT] = true
				fixture.parent_prepare_failures[OUT] = refusal

				local ok, detail = fixture.Generator.deploy_owned_config(incoming(), OUT)

				helpers.assert_eq(ok, false)
				helpers.assert_contains(detail, refusal, "the concrete parent-preparation failure must be surfaced")
				helpers.assert_eq(#fixture.parent_prepare_calls, 1)
				helpers.assert_eq(#fixture.file_reads, 0,
					"an unsafe parent must abort before absence can be inferred")
				helpers.assert_eq(#fixture.file_writes, 0, "an unsafe parent must never reach publication")
			end)
		end
	end)

	helpers.it("refuses a file that cannot be read instead of overwriting it", function()
		with_fixture(function(fixture)
			fixture.unreadable_paths[OUT] = true
			local ok, detail = fixture.Generator.deploy_owned_config(incoming(), OUT)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "injected read failure")
			helpers.assert_eq(#fixture.file_writes, 0)
		end)
	end)

	helpers.it("refuses an edit made after the read instead of overwriting its exact bytes", function()
		with_fixture(function(fixture)
			local raced = '{"profiles":[],"raced":true}'
			fixture.file_data[OUT] = FOREIGN
			fixture.before_publication = function(write_path)
				helpers.assert_eq(write_path, OUT)
				fixture.file_data[OUT] = raced
			end

			local ok, detail, attempts = fixture.Generator.deploy_owned_config(incoming(), OUT)

			helpers.assert_eq(ok, false, "a stale publication must never report success")
			helpers.assert_contains(detail, "source changed")
			helpers.assert_eq(attempts, 1, "a source conflict must never enter mkdir/retry")
			helpers.assert_eq(#fixture.parent_prepare_calls, 1,
				"a source conflict must never re-prepare the parent as a retry strategy")
			helpers.assert_eq(#fixture.file_writes, 1, "the stale candidate must be offered exactly once")
			helpers.assert_eq(fixture.file_writes[1].expected_source.status, "ok")
			helpers.assert_eq(fixture.file_writes[1].expected_source.content, FOREIGN)
			helpers.assert_eq(fixture.file_data[OUT], raced, "the other writer's exact bytes must survive")
		end)
	end)

	helpers.it("reports a failed atomic writer and never claims publication", function()
		with_fixture(function(fixture)
			fixture.file_data[OUT] = FOREIGN
			fixture.write_succeeds = false

			local ok, detail, attempts = fixture.Generator.deploy_owned_config(incoming(), OUT)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "write failed")
			helpers.assert_eq(attempts, 1)
			helpers.assert_true(#fixture.file_writes >= 1)
			helpers.assert_nil(fixture.Generator.last_deploy(), "a refused write is not a deploy")
		end)
	end)

	helpers.it("logs one INFO decision per deploy and repairs an external edit (deploy-decision-log)", function()
		with_fixture(function(fixture)
			local Generator = fixture.Generator
			local decisions = {}
			local logger = package.loaded["core.logger.engine.logger"]
			local previous_info = logger.info
			logger.info = function(_, format_string, ...)
				local line = string.format(format_string, ...)
				if line:find("Karabiner deploy decision", 1, true) then decisions[#decisions + 1] = line end
			end
			fixture.file_data[OUT] = FOREIGN

			local called, failure = pcall(function()
				helpers.assert_true(Generator.deploy_owned_config(incoming(), OUT))
				helpers.assert_true(Generator.deploy_owned_config(incoming(), OUT))
				-- Someone replaces the file by hand: the next regeneration reads it
				-- again and puts the generated document back.
				fixture.file_data[OUT] = FOREIGN
				helpers.assert_true(Generator.deploy_owned_config(incoming(), OUT))
			end)
			logger.info = previous_info
			if not called then error(failure, 0) end
			helpers.assert_eq(#fixture.file_writes, 2, "identical content is never written")
			helpers.assert_eq(#decisions, 3, "every decision is one INFO line")
			helpers.assert_contains(decisions[1], "deployed")
			helpers.assert_contains(decisions[1], "bytes; written in ",
				"the deploy line carries the synchronous write duration")
			helpers.assert_contains(decisions[2], "skipped-identical")
			helpers.assert_contains(decisions[3], "deployed")
		end)
	end)

	helpers.it("refuses a generated rules object that ipairs would silently skip", function()
		with_fixture(function(fixture)
			local malformed = generated_config({})
			malformed.profiles[1].complex_modifications.rules = {
				hidden_rule = managed_rule(TOKEN, "normal", "hidden"),
			}
			local ok, detail = fixture.Generator.deploy_owned_config(malformed, OUT)
			helpers.assert_eq(ok, false, "named generated rules must not turn into an accidental cleanup")
			helpers.assert_contains(detail, "dense array")
			helpers.assert_eq(#fixture.file_writes, 0)
		end)
	end)

	helpers.it("refuses a managed rule carrying a second generation lease", function()
		with_fixture(function(fixture)
			local conflicted = managed_rule(TOKEN, "normal", "conflicted")
			conflicted.manipulators[1].conditions[#conflicted.manipulators[1].conditions + 1] = {
				type = "variable_if",
				name = "ergopti_lease_" .. OLD_TOKEN_A,
				value = 1,
			}
			local ok, detail = fixture.Generator.deploy_owned_config(generated_config({ conflicted }), OUT)
			helpers.assert_eq(ok, false, "a foreign lease condition would make a managed rule permanently inert")
			helpers.assert_contains(detail, "foreign managed condition")
			helpers.assert_eq(#fixture.file_writes, 0)
		end)
	end)
end)
