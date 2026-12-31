--- tests/unit/core/lifecycle/reload/test_restart_pause_contract.lua

--- ==============================================================================
--- MODULE: Restart Pause Handoff Contract
--- DESCRIPTION:
--- The handoff is written once, read once and never guessed: every refused file
--- operation stops the restart, and every record that cannot be used costs the
--- pause, never the startup. The record is consumed before the pause. Every file port is an
--- in-memory double.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.reload.restart_pause"
local MARKER = "/data/app/storage.json.restart-pause"
local CHORDS = MARKER .. "-chords"

--- Loads a private handoff over an in-memory disk.
--- @param world table { disk = string|nil, storage_raises, read = function|nil, mkdir = function|nil, write = function|nil, remove = function|nil }
--- @return table handoff
--- @return table calls { mkdir = {}, removed = {}, errors = {} }
local function load_handoff(world)
	local calls = { mkdir = {}, removed = {}, errors = {}, warnings = {} }
	local names = { "core.fs.adapters.file_system", "core.fs.adapters.storage", "core.process.adapters.shell_runner",
		"core.text.engine.toml_codec.writer", "luv", "core.logger.engine.shim" }
	--- Reads the in-memory files as the file adapter does; `world.chords` is the chords file.
	local function read_with_status(path)
		if path == CHORDS then
			if world.read_chords then return world.read_chords() end
			return world.chords, world.chords and "ok" or "absent"
		end
		if world.read then return world.read(path) end
		if path ~= MARKER or world.disk == nil then return nil, "absent" end
		return world.disk, "ok"
	end
	local restore = helpers.keep_loaded(names)
	package.loaded[names[1]] = {
		read_with_status = read_with_status, delete = function(path)
			if path == CHORDS then
				if world.keep_chords then return false end
				world.chords = nil
				return true
			end
			if world.delete then return world.delete(path) end
			world.disk = nil
			return true
		end,
		write_if_unchanged = function(path, content, expected)
			if path == CHORDS then
				if world.refuse_chords or world.chords ~= nil or expected.status ~= "absent" then return false end
				world.chords = content
				return true
			end
			if world.write then return world.write(path, content) end
			if path ~= MARKER or expected.status ~= "absent" or world.disk ~= nil then return false end
			world.disk = content
			return true
		end,
	}
	package.loaded[names[2]] = { path = function()
		if world.storage_raises then error("no data folder", 0) end
		return "/data/app/storage.json"
	end }
	package.loaded[names[3]] = {
		quote = function(text) return "'" .. text .. "'" end,
		run = function(command)
			calls.mkdir[#calls.mkdir + 1] = command
			if world.mkdir then return world.mkdir() end
			return true
		end,
	}
	package.loaded[names[4]] = { remove_if_unchanged = function(path, files, expected)
		calls.removed[#calls.removed + 1] = { path, expected }
		assert(files.read_with_status == read_with_status and type(files.delete) == "function", "the removal needs its file ports")
		if world.remove then return world.remove() end
		if world.disk ~= expected.content or expected.status ~= "ok" then return false, "changed" end
		world.disk = nil
		return true
	end }
	package.loaded[names[6]] = { error = function(_, message, ...)
		calls.errors[#calls.errors + 1] = string.format(message, ...)
	end, warn = function(_, message) calls.warnings[#calls.warnings + 1] = message end }
	package.loaded[names[5]] = { os_getpid = function() return 41 end, hrtime = function() return 9000 end }
	local ok, handoff = pcall(helpers.fresh_module, MODULE)
	restore()
	if not ok then error(handoff, 0) end
	return handoff, calls
end

--- A handoff record as a restart publishes it.
--- @param paused string
--- @param number number
--- @return string
local function record(paused, number)
	return "ERGOPTI_RESTART_PAUSE_V1\npaused=" .. paused .. "\nowner=41:9000:" .. number .. "\n"
end

--- A controller in one pause state.
--- @param paused boolean|nil
--- @param answer boolean|nil What toggle_pause answers; true by default.
--- @param stuck boolean|nil Whether the state ignores the toggle.
--- @return table controller
local function controller(paused, answer, stuck)
	local self = { paused = paused, toggles = 0 }
	function self.is_paused() return self.paused end
	function self.toggle_pause()
		self.toggles = self.toggles + 1
		if not stuck then self.paused = not self.paused end
		return answer ~= false
	end
	return self
end

helpers.describe("restart pause: publication", function()
	helpers.it("publishes the live state in its own folder, numbered per attempt", function()
		local world = {}
		local handoff, calls = load_handoff(world)
		local lease = handoff.prepare(true)
		helpers.assert_eq({ lease.path, lease.content, world.disk }, { MARKER, record("true", 1), record("true", 1) })
		helpers.assert_eq(#calls.mkdir, 1)
		helpers.assert_contains(calls.mkdir[1], "mkdir -p -- '/data/app' 2>/dev/null")
		helpers.assert_eq(handoff.rollback(lease), true)
		helpers.assert_nil(world.disk, "a refused restart leaves no record")
		handoff.prepare(false)
		helpers.assert_eq(world.disk, record("false", 2))
	end)

	helpers.it("retires only the image it published", function()
		local world = {}
		local handoff = load_handoff(world)
		local lease = handoff.prepare(true)
		world.disk = record("false", 9)
		helpers.assert_eq(handoff.rollback(lease), false)
		helpers.assert_eq(world.disk, record("false", 9))
		world.remove = function() error("refused") end
		helpers.assert_eq(handoff.rollback(lease), false, "a raising removal retired nothing")
		world.remove = function() return nil end
		helpers.assert_eq(handoff.rollback(lease), false, "an unacknowledged removal retired nothing")
	end)

	helpers.it("refuses the restart before it writes anything", function()
		for label, case in pairs({
			["state type"] = { {}, "true", "boolean" },
			["data folder"] = { { storage_raises = true }, true, "no data folder" },
			["pending record"] = { { disk = record("true", 1) }, true, "pending" },
			["raising read"] = { { read = function() error("absent") end }, true, "pending or unreadable" },
			["unreadable record"] = { { read = function() return nil, "error" end }, true, "pending or unreadable" },
			["raising mkdir"] = { { mkdir = function() error("refused") end }, true, "directory" },
			["refused mkdir"] = { { mkdir = function() return false end }, true, "directory" },
		}) do
			local before = case[1].disk
			local wrote = false
			case[1].write = function() wrote = true; return true end
			local lease, detail = load_handoff(case[1]).prepare(case[2])
			helpers.assert_nil(lease, label)
			helpers.assert_contains(detail, case[3], label)
			helpers.assert_eq({ wrote, case[1].disk }, { false, before }, label)
		end
	end)

	helpers.it("takes back a publication that was not acknowledged", function()
		local world = {}
		for label, answer in pairs({ refused = function() return false end, raised = function() error("lost") end }) do
			world.disk = nil
			world.write = function(_, content) world.disk = content; return answer() end
			local handoff, calls = load_handoff(world)
			local lease, detail = handoff.prepare(true)
			helpers.assert_nil(lease, label)
			helpers.assert_contains(detail, "not acknowledged", label)
			helpers.assert_eq(calls.removed, { { MARKER, { status = "ok", content = record("true", 1) } } }, label)
			helpers.assert_nil(world.disk, label .. ": the bytes that did land are withdrawn")
		end
	end)
end)

helpers.describe("restart pause: restoration", function()
	helpers.it("leaves an ordinary start alone", function()
		local running = controller(false)
		local handoff, calls = load_handoff({})
		helpers.assert_eq(handoff.restore(running), false)
		helpers.assert_eq({ running.toggles, #calls.removed, #calls.errors }, { 0, 0, 0 })
	end)

	helpers.it("consumes the record, then applies the recorded state once", function()
		for paused, toggles in pairs({ ["true"] = 1, ["false"] = 0 }) do
			local world, running = { disk = record(paused, 3) }, controller(false)
			local toggle = running.toggle_pause
			running.toggle_pause = function()
				helpers.assert_nil(world.disk, "the record is removed before the pause")
				return toggle()
			end
			helpers.assert_eq(load_handoff(world).restore(running), paused == "true", paused)
			helpers.assert_eq({ running.toggles, tostring(running.paused), world.disk == nil }, { toggles, paused, true })
		end
	end)

	helpers.it("starts awake, reports and drops a record it cannot locate, read or parse", function()
		for label, case in pairs({
			["data folder"] = { { storage_raises = true }, "no data folder" },
			["raising read"] = { { disk = record("true", 1), read = function() error("lost") end }, "unreadable" },
			-- The absent status of a call that raised proves nothing.
			["raised absent"] = { { read = function() error("absent", 0) end }, "unreadable" },
			["refused read"] = { { disk = record("true", 1), read = function() return record("true", 1), "error" end }, "unreadable" },
			["unknown state"] = { { disk = record("maybe", 1) }, "damaged" },
			["other version"] = { { disk = (record("true", 1):gsub("V1", "V2")) }, "damaged" },
			["trailing bytes"] = { { disk = record("true", 1) .. "x" }, "damaged" },
		}) do
			local running = controller(false)
			local handoff, calls = load_handoff(case[1])
			helpers.assert_eq(handoff.restore(running), false, label)
			helpers.assert_eq({ running.toggles, #calls.errors }, { 0, 1 }, label)
			helpers.assert_contains(calls.errors[1], case[2], label)
			helpers.assert_contains(calls.errors[1], "the driver starts awake", label)
			helpers.assert_nil(case[1].disk, label .. ": the next restart is not refused by this record")
		end
	end)

	helpers.it("starts awake when the record cannot be removed, or every later start would be paused", function()
		for label, world in pairs({
			usable = { disk = record("true", 1), remove = function() return false end },
			raising = { disk = record("true", 1), remove = function() error("denied") end },
			unreadable = { read = function() return nil, "error" end, delete = function() return false end },
			["raising delete"] = { read = function() return nil, "error" end, delete = function() error("denied") end },
		}) do
			local running = controller(false)
			local handoff, calls = load_handoff(world)
			helpers.assert_eq(handoff.restore(running), false, label)
			helpers.assert_eq({ running.toggles, #calls.errors }, { 0, 1 }, label)
			helpers.assert_contains(calls.errors[1], "could not be removed", label)
		end
	end)

	helpers.it("starts awake when the pause itself is refused", function()
		for label, case in pairs({
			["refused toggle"] = { controller(false, false), 2, 2 }, ["ineffective toggle"] = { controller(false, true, true), 1, 1 },
		}) do
			local world = { disk = record("true", 1) }
			local handoff, calls = load_handoff(world)
			helpers.assert_eq(handoff.restore(case[1]), false, label)
			helpers.assert_eq({ case[1].paused, case[1].toggles, #calls.errors }, { false, case[2], case[3] }, label)
			helpers.assert_contains(calls.errors[1], "the driver starts awake", label)
			helpers.assert_nil(world.disk, label)
		end
		local handoff, calls = load_handoff({ disk = record("true", 1) })
		helpers.assert_eq(handoff.restore({ toggle_pause = function() error("lost") end, is_paused = function() return false end }), false)
		helpers.assert_contains(calls.errors[1], "lost")
	end)
end)

helpers.describe("restart pause: the script chords of the pause", function()
	helpers.it("travel beside the record and are handed over once the pause is restored", function()
		local world, received = { chords = "left by an earlier attempt" }, {}
		assert(load_handoff(world).prepare(true, "chords\n"))
		helpers.assert_eq({ world.disk, world.chords }, { record("true", 1), "chords\n" }, "the record keeps the form an older build reads")
		local running = controller(false)
		helpers.assert_true(load_handoff(world).restore(running, function(text)
			helpers.assert_eq(running.paused, true, "the pause comes first")
			received[#received + 1] = text
		end))
		helpers.assert_eq({ received, world.chords == nil }, { { "chords\n" }, true })
	end)

	helpers.it("leave with a refused restart, and a pause without any forgets the old ones", function()
		local world = { chords = "old" }
		local handoff = load_handoff(world)
		local lease = assert(handoff.prepare(true, "chords"))
		helpers.assert_true(handoff.rollback(lease))
		helpers.assert_nil(world.chords)
		world.chords = "old"
		assert(handoff.prepare(true))
		helpers.assert_nil(world.chords, "no text, no file")
	end)

	helpers.it("refuse the restart when they cannot be written, and leave nothing", function()
		for label, world in pairs({ refused = { refuse_chords = true }, kept = { chords = "old", keep_chords = true } }) do
			local handoff, calls = load_handoff(world)
			local lease, detail = handoff.prepare(true, "chords")
			helpers.assert_eq({ lease == nil, detail }, { true, "chords unwritten" }, label)
			helpers.assert_contains(calls.errors[1], "could not be written", label)
			helpers.assert_nil(world.disk, label)
		end
	end)

	helpers.it("cost the pause nothing when they are absent or unreadable", function()
		for label, case in pairs({
			absent = { {}, 0 },
			unreadable = { { read_chords = function() return nil, "error" end }, 1 },
			raising = { { read_chords = function() error("lost") end }, 1 },
		}) do
			local world, running = case[1], controller(false)
			world.disk = record("true", 1)
			local handoff, calls = load_handoff(world)
			helpers.assert_eq(handoff.restore(running, function() error("nothing to carry") end), true, label)
			helpers.assert_eq({ running.paused, #calls.errors }, { true, case[2] }, label)
		end
	end)

	helpers.it("are used, and said to be left, when their file cannot be removed", function()
		local world, received = { disk = record("true", 1), chords = "chords", keep_chords = true }, nil
		local handoff, calls = load_handoff(world)
		helpers.assert_true(handoff.restore(controller(false), function(text) received = text end))
		helpers.assert_eq({ received, #calls.warnings, #calls.errors }, { "chords", 1, 0 })
	end)

	helpers.it("are not handed over when the pause is refused", function()
		local handoff = load_handoff({ disk = record("true", 1), chords = "chords" })
		helpers.assert_eq(handoff.restore(controller(false, false), function() error("awake") end), false)
	end)
end)

helpers.describe("restart pause: the cases the three systems share", function()
	local file = assert(io.open(helpers.driver_root() .. "/../common/tests/corpus/control/reload_pause_vectors.json", "r"))
	local cases = require("core.text.engine.json").decode(assert(file:read("*a"))).cases
	file:close()
	helpers.assert_true(#cases > 0, "the shared cases are listed")
	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			local world = {}
			for number, step in ipairs(case.steps) do
				local label = case.name .. ", step " .. number
				if step["end"] ~= "stop" then
					local handoff = load_handoff(world)
					local lease = assert(handoff.prepare(step.paused))
					if step["end"] == "refused_reload" then
						helpers.assert_eq(handoff.rollback(lease), true, label)
					end
				end
				if step["end"] ~= "refused_reload" then
					local successor = controller(false)
					world.remove = step.record == "kept" and function() return false end or nil
					helpers.assert_eq(load_handoff(world).restore(successor), step.next_paused, label)
					helpers.assert_eq(successor.paused, step.next_paused, label)
				end
			end
		end)
	end
end)
