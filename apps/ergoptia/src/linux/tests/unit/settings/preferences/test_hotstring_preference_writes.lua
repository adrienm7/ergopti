--- tests/unit/settings/preferences/test_hotstring_preference_writes.lua

--- ==============================================================================
--- MODULE: Hotstring Preference Write And Scope Guards
--- DESCRIPTION:
--- Every way a write or a scope candidate is refused, with the reason the
--- caller and the log receive, and the values an owner's rule accepts at the
--- edges of its range.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.preference_world")
local Keys = require("settings._generated.keys")
local Manifest = require("menu.engine.manifest_reader")
local Codec = require("core.text.engine.toml_codec")
local Writer = require("core.text.engine.toml_codec.writer")
local Shell = require("core.process.adapters.shell_runner")

local STAR = Keys.KEY.HOTSTRINGS_PREVIEW_STAR_ENABLED
local ACTIVATION = Keys.KEY.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS
local DELAY = Keys.KEY.HOTSTRINGS_EXPANSION_DELAY
local CHOICE = not Manifest.default_for(STAR)

--- Asserts that a write was refused for a reason, and that the log repeats it.
local function assert_unwritten(world, committed, reason, text)
	helpers.assert_eq(committed, false, text)
	helpers.assert_true(tostring(reason):find(text, 1, true) ~= nil, tostring(reason))
	helpers.assert_true(world.said():find("Hotstring preferences were not persisted: " .. reason, 1, true) ~= nil,
		world.said())
end

--- The document holding one leaf, as the codec would decode it.
local function holding(path, value)
	local document = {}
	local node = document
	local keys = {}
	for key in path:gmatch("[^.]+") do keys[#keys + 1] = key end
	for index = 1, #keys - 1 do
		node[keys[index]] = {}
		node = node[keys[index]]
	end
	node[keys[#keys]] = value
	return document
end

helpers.describe("hotstring preferences: values at the edges of their range", function()
	for _, path in ipairs({ ACTIVATION, DELAY }) do
		helpers.it("keeps zero and fractions of " .. path .. " and offers the rest for cleanup", function()
			World.run(nil, function(world)
				local function marked(value)
					local found = {}
					world.owner.mark_config_reads(holding(path, value), function(...)
						found[#found + 1] = table.concat({ ... }, ".")
					end)
					return found
				end
				for _, accepted in ipairs({ 0, 0.5, 3 }) do
					helpers.assert_eq(marked(accepted), { path }, tostring(accepted))
				end
				for _, refused in ipairs({ -1, math.huge, 0 / 0 }) do
					helpers.assert_eq(marked(refused), {}, tostring(refused))
				end
				helpers.assert_true(world.said():find("'" .. path .. "' ignored", 1, true) ~= nil, world.said())
			end)
		end)
	end

	helpers.it("writes only a usable activation interval", function()
		World.run(nil, function(world)
			for _, refused in ipairs({ -1, math.huge, 0 / 0 }) do
				local committed, reason = world.owner.set(ACTIVATION, refused)
				assert_unwritten(world, committed, reason, "programmable hotstring activation interval is invalid")
			end
			helpers.assert_nil(World.read_file(world.path))
			helpers.assert_true(world.owner.set(ACTIVATION, 0))
			helpers.assert_eq(world.owner.get(ACTIVATION), 0)
		end)
	end)
end)

helpers.describe("hotstring preferences: refused writes name their reason", function()
	helpers.it("refuses a batch that is not a table, a foreign path and a wrong type", function()
		World.run(nil, function(world)
			local committed, reason = world.owner.set_many("all")
			assert_unwritten(world, committed, reason, "hotstring preferences require a table of values")
			committed, reason = world.owner.set("hotstrings.groups.rolls", true)
			assert_unwritten(world, committed, reason, "not an owned hotstring preference: hotstrings.groups.rolls")
			committed, reason = world.owner.set(STAR, "true")
			assert_unwritten(world, committed, reason, "hotstring preference has the wrong type: " .. STAR)
			helpers.assert_nil(World.read_file(world.path))
		end)
	end)

	helpers.it("tells an ordinary writer that a scope is pending", function()
		World.run(nil, function(world)
			assert(world.owner.acquire({}))
			local committed, reason = world.owner.set(STAR, CHOICE)
			helpers.assert_eq({ committed, reason }, { false, "a hotstring configuration scope is pending" })
		end)
	end)

	helpers.it("passes on why the file writer refused", function()
		World.run("[other]\nvalue = 1\n", function(world)
			local original, why = Writer.batch_write, nil
			Writer.batch_write = function(...)
				World.write_file(world.path, "[other]\nvalue = 2\n")
				local written, refusal = original(...)
				why = refusal
				return written, refusal
			end
			local ok, committed, reason = pcall(world.owner.set, STAR, CHOICE)
			Writer.batch_write = original
			helpers.assert_true(ok, tostring(committed))
			helpers.assert_eq(type(why), "string", "the writer refused the raced bytes")
			assert_unwritten(world, committed, reason, why)
			helpers.assert_eq(reason, why)
		end)
	end)
end)

helpers.describe("hotstring preferences: the configuration folder", function()
	helpers.it("creates the missing folder for a first choice", function()
		World.run(nil, function(world)
			local nested = world.directory .. "/new/config.toml"
			assert(world.owner._set_file_for_test(nested))
			helpers.assert_true(world.owner.set(STAR, CHOICE))
			helpers.assert_eq(Codec.decode(World.read_file(nested)).hotstrings.preview_star_enabled, CHOICE)
		end)
	end)

	helpers.it("reports a folder it cannot create, with nothing on the daemon's error stream", function()
		World.run(nil, function(world)
			assert(world.owner._set_file_for_test(World.unreachable_path(world.directory)))
			local stream, original = world.directory .. "/stderr", Shell.run
			Shell.run = function(command) return original("{ " .. command .. "; } 2>" .. Shell.quote(stream)) end
			local ok, committed, reason = pcall(world.owner.set, STAR, CHOICE)
			Shell.run = original
			helpers.assert_true(ok, tostring(committed))
			assert_unwritten(world, committed, reason, "the configuration folder cannot be created")
			helpers.assert_eq(reason, "the configuration folder cannot be created")
			helpers.assert_eq(World.read_file(stream), "")
		end)
	end)

	helpers.it("accepts only an absolute configuration path", function()
		World.run(nil, function(world)
			for _, refused in ipairs({ "config.toml", 5 }) do
				helpers.assert_eq(world.owner._set_file_for_test(refused), false, tostring(refused))
			end
			helpers.assert_true(world.owner.set(STAR, CHOICE))
			helpers.assert_true(World.read_file(world.path) ~= nil, "a refused path keeps the previous one")
			helpers.assert_true(world.owner._set_file_for_test(nil))
		end)
	end)
end)

helpers.describe("hotstring preferences: scope candidates", function()
	--- Runs body with a scope that holds the owner.
	local function with_scope(body)
		World.run(nil, function(world)
			local scope = {}
			assert(world.owner.acquire(scope))
			body(world, scope)
		end)
	end

	--- Asserts that a candidate was refused for a reason.
	local function assert_candidate_refused(world, scope, document, touched, text)
		local before = #world.said()
		helpers.assert_eq(world.owner.adopt(scope, document, touched), false, text)
		-- Only this attempt's lines: an earlier refusal must not answer for it.
		local said = world.said():sub(before + 1)
		helpers.assert_true(said:find("Candidate hotstring preferences were refused: ", 1, true) ~= nil, said)
		helpers.assert_true(said:find(text, 1, true) ~= nil, said)
	end

	helpers.it("refuses a candidate that is not a document", function()
		with_scope(function(world, scope)
			assert_candidate_refused(world, scope, "text", nil, "hotstring preferences are malformed")
			assert_candidate_refused(world, scope, "text", {}, "hotstring preferences are malformed")
		end)
	end)

	helpers.it("refuses a selection that does not name its paths", function()
		with_scope(function(world, scope)
			assert_candidate_refused(world, scope, {}, "everything", "invalid hotstring preference selection")
			assert_candidate_refused(world, scope, {}, { [STAR] = false }, "invalid hotstring preference selection")
		end)
	end)

	helpers.it("refuses a wrongly typed leaf of a candidate", function()
		with_scope(function(world, scope)
			assert_candidate_refused(world, scope, holding(STAR, 1), nil,
				"hotstring preference has the wrong type: " .. STAR)
		end)
	end)

	helpers.it("refuses an unusable parent only on a path the narrow scope writes", function()
		with_scope(function(world, scope)
			local path = "hotstrings.dynamic.date.enabled"
			local document = { hotstrings = { dynamic = true } }
			assert_candidate_refused(world, scope, document, { [path] = true },
				"hotstring preference crosses an unusable parent: " .. path)
			helpers.assert_true(world.owner.adopt(scope, document), "a complete scope leaves it to the cleanup")
			helpers.assert_true(world.said():find("'hotstrings.dynamic' ignored", 1, true) ~= nil, world.said())
		end)
	end)

	helpers.it("restores only a snapshot that holds a document", function()
		with_scope(function(world, scope)
			helpers.assert_eq(world.owner.restore(scope, {}), false)
			helpers.assert_eq(world.owner.restore(scope, "snapshot"), false)
		end)
	end)
end)
