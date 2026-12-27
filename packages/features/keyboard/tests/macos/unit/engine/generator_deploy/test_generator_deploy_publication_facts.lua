--- tests/unit/keyboard/engine/generator_deploy/test_generator_deploy_publication_facts.lua

--- ==============================================================================
--- MODULE: Generator Deploy Publication Facts
--- DESCRIPTION:
--- What a publication records: its duration, its size, its metadata forks, the
--- phases it spent, the reload it warns the key health of, and its one decision
--- line.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.generator_deploy.world")
local PhaseStats = require("metrics.engine.perf.phase_stats")
local support = World.support
local PATH = World.PATH

--- Scripts the clock, the fork counter, the phases and the key health.
--- @return table seen { phases, transitions }
local function instrument(fixture)
	local seen = { phases = {}, transitions = {} }
	local clock, forks = { 10, 10.25 }, { { 3, 40 }, { 5, 47.5 } }
	fixture.replace(require("core.events.timer_scheduler"), "awake_time", function() return table.remove(clock, 1) end)
	fixture.replace(require("diagnostics.adapters.metadata_command_stats"), "snapshot", function()
		return table.unpack(table.remove(forks, 1))
	end)
	fixture.replace(PhaseStats, "now", function() return "started" end)
	fixture.replace(PhaseStats, "stop", function(name, started)
		seen.phases[#seen.phases + 1] = name .. " " .. tostring(started)
	end)
	fixture.replace(PhaseStats, "add_ms", function(name, ms) seen.phases[#seen.phases + 1] = name .. " " .. ms end)
	fixture.replace(require("core.logger.engine.key_event_health"), "note_transition", function(cause)
		seen.transitions[#seen.transitions + 1] = cause
	end)
	return seen
end

--- Publishes the current generation.
local function publish(fixture)
	return fixture.Generator.merge_and_deploy_config(World.incoming(), PATH)
end

helpers.describe("Publication facts", function()
	for _, case in ipairs({
		{ name = "over a file whose rules differ", existing = true, why = "the managed rules on disk differ" },
		{ name = "of the first file", existing = false, why = "no karabiner.json yet" },
	}) do
		helpers.it("records the publication " .. case.name, function()
			World.run(function(fixture)
				local seen = instrument(fixture)
				if case.existing then World.install(fixture, World.personal()) end
				local ok, detail, attempts, refusal = publish(fixture)
				helpers.assert_eq({ ok, detail, attempts }, { true, "ok", 1 })
				helpers.assert_nil(refusal)
				local bytes = #fixture.file_data[PATH]
				helpers.assert_eq(fixture.Generator.last_deploy(), { bytes = bytes, write_ms = 250, fork_ms = 7.5, forks = 2 })
				helpers.assert_eq(seen.phases, { "karabiner.merge started", "karabiner.encode started", "karabiner.write 250.0" })
				helpers.assert_eq(seen.transitions, { "a karabiner.json reload" })
				helpers.assert_eq(fixture.lines("error"), {})
				helpers.assert_eq(fixture.lines("info"), { string.format(
					"Karabiner deploy decision: deployed (%s; %d bytes; written in 250 ms, 8 ms of it in 2 metadata "
						.. "fork(s); Karabiner reloads every rule).", case.why, bytes) })
			end)
		end)
	end

	helpers.it("gives a copy of the last publication, and passes the writer's own detail on", function()
		World.run(function(fixture)
			World.install(fixture, World.personal())
			fixture.replace(fixture.Generator, "deploy_string", function() return true, "written elsewhere" end)
			helpers.assert_eq({ publish(fixture) }, { true, "written elsewhere", 1 })
			fixture.Generator.last_deploy().bytes = 0
			helpers.assert_true(fixture.Generator.last_deploy().bytes > 0)
			fixture.Generator.deploy_string = function() return true end
			helpers.assert_eq({ publish(fixture) }, { true, "ok", 1 })
		end)
	end)

end)

helpers.describe("Publication facts: nothing to write", function()
	helpers.it("publishes nothing when the rules or the bytes already match, and says which", function()
		World.run(function(fixture)
			local seen = instrument(fixture)
			World.install(fixture, World.personal({ support.managed_rule(support.TOKEN, "normal", "current") }))
			helpers.assert_eq({ publish(fixture) }, { true, "unchanged", 0 })
			helpers.assert_eq(seen.phases, { "karabiner.merge started" }, "an identical graph is not even encoded")

			local document = World.personal()
			local bytes = _G.hs.json.encode(document, true)
			fixture.file_data[PATH] = bytes
			fixture.replace(fixture.Generator, "merge_into_existing_config", function()
				return document, nil, { status = "ok", content = bytes }, true
			end)
			helpers.assert_eq({ publish(fixture) }, { true, "unchanged", 0 })
			helpers.assert_eq(fixture.lines("info"), {
				"Karabiner deploy decision: skipped-identical (the managed rules on disk already match; no reload).",
				"Karabiner deploy decision: skipped-identical (the encoded file equals the bytes on disk; no reload).",
			})
			helpers.assert_eq(fixture.file_writes, {})
			helpers.assert_eq(seen.transitions, {})
			helpers.assert_nil(fixture.Generator.last_deploy())
		end)
	end)

	helpers.it("confirms a file that is still absent when nothing has to be written", function()
		World.run(function(fixture)
			fixture.replace(fixture.Generator, "merge_into_existing_config", function()
				return World.personal(), nil, { status = "absent" }, false
			end)
			helpers.assert_eq({ publish(fixture) }, { true, "unchanged", 0 })
		end)
	end)

	helpers.it("asks for a readable document", function()
		World.run(function(fixture)
			local encode = _G.hs.json.encode
			local pretty = {}
			fixture.replace(_G.hs.json, "encode", function(value, prettyprint)
				pretty[#pretty + 1] = prettyprint == true
				return encode(value, prettyprint)
			end)
			publish(fixture)
			fixture.Generator.deploy_owned_config(World.incoming(), "/owned/karabiner.json")
			helpers.assert_eq(pretty, { true, true }, "the user can open and read the file")
		end)
	end)
end)
