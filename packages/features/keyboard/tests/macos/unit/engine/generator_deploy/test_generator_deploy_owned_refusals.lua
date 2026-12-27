--- tests/unit/keyboard/engine/generator_deploy/test_generator_deploy_owned_refusals.lua

--- ==============================================================================
--- MODULE: Generator Deploy Owned Refusals
--- DESCRIPTION:
--- Each failure of the owned runtime's publication leaves its file as it was and
--- says why; a success says what it wrote and warns the key health.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.generator_deploy.world")
local support = World.support
local OWNED = "/owned/karabiner/karabiner.json"
local PREVIOUS = '{"profiles":[{"name":"Previous","selected":true}]}'

--- Publishes to the owned path and asserts a complete refusal.
local function fails(fixture, expected, attempts, document, path)
	fixture.log = {}
	fixture.file_data[OWNED] = PREVIOUS
	local ok, detail, made = fixture.Generator.deploy_owned_config(document or World.incoming(), path or OWNED)
	helpers.assert_eq({ ok, detail, made }, { false, expected, attempts })
	local errors = fixture.lines("error")
	helpers.assert_eq(errors[#errors], "Owned deploy aborted: " .. expected .. ".")
	helpers.assert_eq(fixture.lines("info"), {})
	helpers.assert_eq(fixture.file_data[OWNED], PREVIOUS)
end

helpers.describe("Owned deploy refusals", function()
	helpers.it("refuses a path or a document it cannot publish", function()
		local no_rules = "generated selected profile must contain complex_modifications.rules"
		World.run(function(fixture)
			local missing = "owned karabiner output path must be a non-empty string"
			fails(fixture, missing, 0, nil, "")
			fails(fixture, missing, 0, nil, 5)
			fails(fixture, "generated config must contain profiles", 0, { profiles = {} })
			fails(fixture, no_rules, 0, { profiles = { { selected = true } } })
			fails(fixture, no_rules, 0, { profiles = { { selected = true, complex_modifications = {} } } })
			fails(fixture, "generated rule 1 lacks an exact managed tag", 0,
				support.generated_config({ support.personal_rule("mine") }))
			helpers.assert_eq(fixture.parent_prepare_calls, {}, "an invalid document touches no folder")
		end)
	end)

	helpers.it("stops when the folder cannot be prepared", function()
		local prefix = "parent preparation failed: "
		World.run(function(fixture)
			fixture.replace(fixture.files, "prepare_parent_for_create", function() return false, "read-only" end)
			fails(fixture, prefix .. "read-only", 0)
			fixture.files.prepare_parent_for_create = function() return "maybe" end
			fails(fixture, prefix .. "maybe", 0)
			fixture.files.prepare_parent_for_create = function() error("volume gone", 0) end
			fails(fixture, prefix .. "volume gone", 0)
			fixture.files.prepare_parent_for_create = nil
			fails(fixture, prefix .. "filesystem capability is unavailable", 0)
		end)
	end)

	helpers.it("stops when the document cannot be encoded", function()
		World.run(function(fixture)
			fixture.replace(_G.hs.json, "encode", function() error("cycle", 0) end)
			fails(fixture, "JSON encode failed: cycle", 0)
			_G.hs.json.encode = function() return nil end
			fails(fixture, "JSON encode failed: nil", 0)
		end)
	end)

	helpers.it("stops when the current file cannot be read", function()
		local prefix = "owned karabiner.json could not be read: "
		World.run(function(fixture)
			fixture.replace(fixture.files, "read_with_status", function() return nil, "error", "Permission denied" end)
			fails(fixture, prefix .. "Permission denied", 0)
			fixture.files.read_with_status = function() return nil, "error" end
			fails(fixture, prefix .. "error", 0)
			fixture.files.read_with_status = function() error("volume gone", 0) end
			fails(fixture, prefix .. "volume gone", 0)
		end)
	end)

	helpers.it("reports a write that was refused or raised", function()
		World.run(function(fixture)
			fixture.write_succeeds = false
			fails(fixture, "write failed: stub write failure", 1)
			fixture.replace(fixture.Generator, "deploy_string", function() return "done", "unclear" end)
			fails(fixture, "write failed: unclear", 1)
			fixture.Generator.deploy_string = function() error("disk full", 0) end
			fails(fixture, "write failed: disk full", 1)
		end)
	end)
end)

helpers.describe("Owned deploy success", function()
	helpers.it("publishes against the exact bytes it read, then leaves an identical file alone", function()
		World.run(function(fixture)
			local transitions = {}
			fixture.replace(require("core.logger.engine.key_event_health"), "note_transition",
				function(cause) transitions[#transitions + 1] = cause end)
			fixture.file_data[OWNED] = PREVIOUS
			local function publish() return { fixture.Generator.deploy_owned_config(World.incoming(), OWNED) } end
			helpers.assert_eq(publish(), { true, "ok", 1 })
			helpers.assert_eq(fixture.file_writes[1].expected_source, { status = "ok", content = PREVIOUS })
			helpers.assert_eq(publish(), { true, "unchanged", 0 })
			fixture.file_data[OWNED] = nil
			helpers.assert_eq(publish(), { true, "ok", 1 })
			helpers.assert_eq(fixture.file_writes[2].expected_source, { status = "absent" })
			local deployed = string.format("Owned Karabiner deploy decision: deployed (%d bytes).", #fixture.file_data[OWNED])
			helpers.assert_eq(fixture.lines("info"),
				{ deployed, "Owned Karabiner deploy decision: skipped-identical (no reload).", deployed })
			helpers.assert_eq(fixture.lines("error"), {})
			helpers.assert_eq(transitions, { "a karabiner.json reload", "a karabiner.json reload" },
				"only a publication reloads the rules")
		end)
	end)

	helpers.it("passes the writer's own detail on", function()
		World.run(function(fixture)
			fixture.replace(fixture.Generator, "deploy_string", function() return true, "written elsewhere" end)
			helpers.assert_eq({ fixture.Generator.deploy_owned_config(World.incoming(), OWNED) },
				{ true, "written elsewhere", 1 })
			fixture.Generator.deploy_string = function() return true end
			helpers.assert_eq({ fixture.Generator.deploy_owned_config(World.incoming(), OWNED) }, { true, "ok", 1 })
		end)
	end)
end)
