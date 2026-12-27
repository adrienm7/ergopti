--- tests/unit/keyboard/engine/generator_deploy/test_generator_deploy_publication_failures.lua

--- ==============================================================================
--- MODULE: Generator Deploy Publication Failures
--- DESCRIPTION:
--- Each step of the publication into the user's karabiner.json that can fail: the
--- file keeps its bytes, and the answer and the log say which step and why.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.generator_deploy.world")
local support = World.support
local PATH = World.PATH

--- Publishes the current generation and asserts a complete refusal.
--- @param fixture table Running fixture.
--- @param expected string Complete reason.
--- @param attempts integer Publication attempts reported.
--- @return table|nil refusal
local function fails(fixture, expected, attempts)
	fixture.log, fixture.file_writes = {}, {}
	local before = fixture.file_data[PATH]
	local ok, detail, made, refusal = fixture.Generator.merge_and_deploy_config(World.incoming(), PATH)
	helpers.assert_eq(ok, false)
	helpers.assert_eq(detail, expected)
	helpers.assert_eq(made, attempts)
	local errors = fixture.lines("error")
	helpers.assert_eq(errors[#errors], "Karabiner deploy aborted — " .. expected .. ".")
	helpers.assert_eq(fixture.lines("info"), {}, "a failure is never logged as a decision")
	helpers.assert_eq(fixture.file_data[PATH], before)
	helpers.assert_nil(fixture.Generator.last_deploy())
	return refusal
end

--- Replaces the merge by one that gives the listed answers.
local function merge_gives(fixture, ...)
	local answers = table.pack(...)
	fixture.replace(fixture.Generator, "merge_into_existing_config", function()
		return table.unpack(answers, 1, answers.n)
	end)
end

helpers.describe("Publication failures: before the write", function()
	helpers.it("stops when the folder cannot be prepared", function()
		World.run(function(fixture)
			World.install(fixture, World.personal())
			local prefix = "parent preparation failed: "
			fixture.replace(fixture.files, "prepare_parent_for_create", function() return false, "read-only" end)
			fails(fixture, prefix .. "read-only", 1)
			fixture.files.prepare_parent_for_create = function() return "maybe" end
			fails(fixture, prefix .. "maybe", 1)
			fixture.files.prepare_parent_for_create = function() error("volume gone", 0) end
			fails(fixture, prefix .. "volume gone", 1)
			fixture.files.prepare_parent_for_create = nil
			fails(fixture, prefix .. "filesystem capability is unavailable", 1)
			helpers.assert_eq(fixture.file_reads, {}, "no file is read in a folder that is not ready")
		end)
	end)

	helpers.it("stops on a failed merge and hands over a refusal the user can resolve", function()
		World.run(function(fixture)
			World.install(fixture, World.personal())
			merge_gives(fixture, nil, "no profile")
			helpers.assert_nil(fails(fixture, "merge failed: no profile", 1))
			local refusal = { kind = fixture.Generator.REFUSAL_LEGACY_CONFLICTS, count = 1 }
			merge_gives(fixture, nil, "old rules", nil, nil, refusal)
			helpers.assert_true(fails(fixture, "merge failed: old rules", 1) == refusal)
			merge_gives(fixture, nil, "old rules", nil, nil, { kind = "other" })
			helpers.assert_nil(fails(fixture, "merge failed: old rules", 1))
			merge_gives(fixture, nil, "old rules", nil, nil, "text")
			helpers.assert_nil(fails(fixture, "merge failed: old rules", 1))
			fixture.Generator.merge_into_existing_config = function() error("merge broke", 0) end
			helpers.assert_nil(fails(fixture, "merge failed: merge broke", 1))
		end)
	end)

	helpers.it("stops when the merge does not say what it read or whether anything changed", function()
		World.run(function(fixture)
			local document = World.personal()
			local missing = "merge failed: exact source snapshot is missing"
			for _, snapshot in ipairs({ "text", { status = "error" }, {}, { status = "ok" }, { status = "ok", content = 5 } }) do
				merge_gives(fixture, document, nil, snapshot, true)
				fails(fixture, missing, 1)
			end
			merge_gives(fixture, document, nil, nil, true)
			fails(fixture, missing, 1)
			for _, status in ipairs({ { status = "absent" }, { status = "ok", content = "{}" } }) do
				merge_gives(fixture, document, nil, status, nil)
				fails(fixture, "merge failed: semantic change verdict is missing", 1)
				merge_gives(fixture, document, nil, status, "yes")
				fails(fixture, "merge failed: semantic change verdict is missing", 1)
			end
		end)
	end)

	helpers.it("stops when the document cannot be encoded", function()
		World.run(function(fixture)
			World.install(fixture, World.personal())
			fixture.replace(_G.hs.json, "encode", function() error("cycle", 0) end)
			fails(fixture, "JSON encode failed: cycle", 1)
			_G.hs.json.encode = function() return nil end
			fails(fixture, "JSON encode failed: nil", 1)
			helpers.assert_eq(fixture.file_writes, {})
		end)
	end)
end)

helpers.describe("Publication failures: the write and the confirmation", function()
	helpers.it("reports a write that was refused or raised", function()
		World.run(function(fixture)
			World.install(fixture, World.personal())
			fixture.write_succeeds = false
			fails(fixture, "write failed: stub write failure", 1)
			fixture.replace(fixture.Generator, "deploy_string", function() return "done", "unclear" end)
			fails(fixture, "write failed: unclear", 1)
			fixture.Generator.deploy_string = function() error("disk full", 0) end
			fails(fixture, "write failed: disk full", 1)
		end)
	end)

	helpers.it("never confirms as unchanged a file that moved since the merge read it", function()
		local prefix = "source changed before unchanged confirmation: "
		World.run(function(fixture)
			local existing = World.personal({ support.managed_rule(support.TOKEN, "normal", "current") })
			local bytes = World.install(fixture, existing)
			local read = fixture.files.read_with_status
			local second
			fixture.replace(fixture.files, "read_with_status", function(path)
				if #fixture.file_reads % 2 == 1 then
					fixture.file_reads[#fixture.file_reads + 1] = path
					return second()
				end
				return read(path)
			end)
			second = function() return nil, "error", "Permission denied" end
			fails(fixture, prefix .. "Permission denied", 0)
			second = function() return nil, "absent" end
			fails(fixture, prefix .. "absent", 0)
			second = function() return bytes .. "\n", "ok" end
			fails(fixture, prefix .. "exact bytes differ", 0)
			second = function() error("volume gone", 0) end
			fails(fixture, prefix .. "read raised: volume gone", 0)
		end)
	end)
end)
