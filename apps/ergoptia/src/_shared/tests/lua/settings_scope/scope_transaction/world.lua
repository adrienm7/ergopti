--- _shared/tests/lua/settings_scope/scope_transaction/world.lua

--- ==============================================================================
--- MODULE: Scoped Configuration Transaction World
--- DESCRIPTION:
--- The in-memory disk, logged ports and assertions the scope transaction vectors
--- share: one world per request, and the trace every plain request starts with.
--- ==============================================================================

local Transaction = require("settings.engine.scope.transaction")

local SOURCE = "[a]\nkey = 1\n"
local CANDIDATE = "[a]\nkey = 2\n"
local PENDING = "a configuration transaction is still pending"
local ROW = { section = "a", key = "key", value = 2 }

--- Gives a world its in-memory disk and scripted conditional writes.
local function install_disk(world, log, answer)
	local function write(path, bytes, expected)
		log("write", path, expected.status)
		local step = world.script[path]
		world.script[path] = nil
		if step == nil then
			local held = expected.status == "ok" and expected.content or nil
			if world.disk[path] ~= held then return false, "source changed" end
			world.disk[path] = bytes
			return true
		end
		if step[2] then world.disk[path] = step[5] or bytes end
		return step[1], step[3], step[4]
	end
	world.files = {
		read_with_status = function(path)
			if world.unreadable[path] then return nil, "error", "device lost" end
			return world.disk[path], world.disk[path] and "ok" or "absent"
		end,
		write = function() error("a scope is only published conditionally") end,
		write_if_unchanged = write, write_if_unchanged_admitted = write,
		delete = function(path)
			log("delete", path)
			if answer("delete") ~= true then return false end
			world.disk[path] = nil
			return true
		end,
	}
	function world.source(path)
		return { status = world.disk[path] and "ok" or "absent", content = world.disk[path] }
	end
end

--- Gives a world the logged ports of its transaction.
local function install_ports(world, log, answer)
	install_disk(world, log, answer)
	world.options = {
		path = "config", backup_path = "config.bak", files = world.files,
		manifest = { scope_plan = function(...)
			local arguments = { ... }
			log("plan", arguments[1], arguments[2], select("#", ...))
			world.planned = arguments
			return { operations = world.plan.operations, presets = world.plan.presets }
		end },
		prepare_batch = function(path, updates, files)
			log("prepare", path, #updates, files == world.files)
			world.updates = updates
			if world.prepared then return (table.unpack or unpack)(world.prepared, 1, 4) end
			return true, nil, world.candidate or CANDIDATE, world.source(path)
		end,
		capture = function(source, candidate, updates, rendered)
			log("capture")
			world.seen.capture = { source, candidate, updates, rendered }
			if world.answers.capture == nil then return world.snapshot end
			return answer("capture")
		end,
		apply = function(decoded, updates, source, candidate, rendered)
			world.runtime = "applied"
			log("apply")
			world.seen.apply = { decoded, updates, source, candidate, rendered }
			return answer("apply")
		end,
		restore = function(snapshot)
			log("restore", snapshot.marker)
			world.runtime = snapshot.marker
			return answer("restore")
		end,
	}
end

--- Builds one world: a disk, scripted writes, logged ports and their options.
--- world.script[path] answers the next conditional write of a path as
--- { committed, lands, detail, cleanup, bytes }.
--- @return table world
local function build()
	local world = { disk = { config = SOURCE }, calls = {}, script = {}, answers = {}, seen = {}, plan = { operations = { ROW }, presets = {} },
		runtime = "original", snapshot = { marker = "original" }, unreadable = {} }
	local function log(...)
		local parts = { ... }
		for index = 1, select("#", ...) do parts[index] = tostring(parts[index]) end
		world.calls[#world.calls + 1] = table.concat(parts, " ")
		if world.at and world.at[parts[1]] then
			local change = world.at[parts[1]]
			world.at[parts[1]] = nil
			change()
		end
	end
	world.log = log
	local function answer(name)
		local scripted = world.answers[name]
		if scripted == "raise" then error("native fault", 0) end
		if scripted ~= nil then return scripted end
		return true
	end
	install_ports(world, log, answer)
	--- Adds the optional delivery and restoration ports.
	function world.with_hooks()
		for _, name in ipairs({ "before_restore", "after_restore", "after_publish" }) do
			world.options[name] = function(snapshot) log(name, snapshot.marker); return answer(name) end
		end
	end
	--- Adds a preset owner whose file mirrors its rows.
	function world.with_preset(id, prefixes, candidate)
		world.options.presets = world.options.presets or {}
		world.options.presets[id] = { path = id, backup_path = id .. ".bak", prefixes = prefixes,
			render = function(mode, document, rows, shapes)
				log("render", id, mode, #rows)
				world.seen[id] = { document, rows, shapes }
				return candidate
			end }
		world.plan.presets[#world.plan.presets + 1] = { preset = id }
	end
	--- Adds a companion owner; world.companion[id] replaces its whole answer.
	world.companion = {}
	function world.with_companion(id, prefixes, candidate)
		world.options.companions = world.options.companions or {}
		world.options.companions[id] = { path = id, backup_path = id .. ".bak", prefixes = prefixes,
			prepare = function(rows, files)
				log("companion", id, #rows, files == world.files)
				world.seen[id] = rows
				if world.companion[id] then return (table.unpack or unpack)(world.companion[id], 1, 4) end
				return true, nil, candidate, world.source(id)
			end }
	end
	function world.open() world.owner = (world.module or Transaction).new(world.options); return world.owner end
	function world.take() local calls = world.calls; world.calls = {}; return calls end
	--- Builds a native cleanup receipt, refused until world.released.
	function world.receipt(name, published)
		return function()
			log("settle", name)
			if not world.released then return false, "lease held" end
			return true, nil, published
		end
	end
	return world
end

local PREPARED = { "plan whole clear 2", "plan whole clear 4", "prepare config 1 true", "capture" }

--- Appends calls to the trace every plain request starts with.
local function trace(...)
	local calls = {}
	for _, list in ipairs({ PREPARED, { ... } }) do for _, call in ipairs(list) do calls[#calls + 1] = call end end
	return calls
end

--- The assertions of a suite over one world.
--- @param helpers table Driver test API.
--- @return function refuses
--- @return function refused
local function asserters(helpers)
	local eq = helpers.assert_eq
	--- The refusal text without the source position the runtime puts before it.
	local function reason(failure) return (tostring(failure):gsub("^.-%.lua:%d+: ", "", 1)) end
	local function refuses(message, call, label)
		eq(reason(helpers.assert_throws(call, label)), message, label)
	end
	--- Asserts one refused request: its text, whole trace and remaining state.
	local function refused(world, message, calls, label)
		local committed, detail, content = world.owner.apply("whole", "clear")
		eq({ committed, reason(detail), content }, { false, message }, label)
		eq(world.take(), calls, label)
		eq({ world.owner.pending(), world.owner.committed() }, { false, false }, label)
	end
	return refuses, refused
end

return {
	SOURCE = SOURCE, CANDIDATE = CANDIDATE, PENDING = PENDING, ROW = ROW,
	build = build, trace = trace, asserters = asserters,
}
