--- tests/unit/core/lifecycle/test_driver_control_session.lua

--- ==============================================================================
--- MODULE: Local Driver Control Session Contract
--- DESCRIPTION:
--- Each refusal of a control session over in-memory files: what is published,
--- what is left on disk, whether the reload owner runs, and the level of the
--- report. The nominal protocol is covered by
--- tests/unit/diagnostics/engine/control/test_driver_control.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Policy = require("diagnostics.engine.control_driver_control")

local SHIM = "core.logger.engine.shim"
local FOLDER, PID, NOW = "/run/app/control", 4242, 1700000000
local SESSION, REQUEST, RESULT = FOLDER .. "/session.json", FOLDER .. "/reload.request", FOLDER .. "/reload.result"

--- Reads the shipped declaration.
--- @return table spec
local function declaration()
	local file = assert(io.open(require("core.fs.engine.paths").shared("diagnostics/data/control/driver_control.json"), "rb"))
	local text = file:read("*a")
	file:close()
	return Policy.validate(Json.decode(text))
end

local SPEC = declaration()
local TOKEN = string.rep("0a", SPEC.token_hex_length / 2)

--- Loads a private control module whose log levels are recorded.
--- @return table module
--- @return table levels
local function load_control()
	local levels, logger = {}, {}
	for level in pairs(helpers.make_logger_stub()) do
		logger[level] = function() levels[#levels + 1] = level end
	end
	local restore = helpers.keep_loaded({ SHIM })
	package.loaded[SHIM] = logger
	local ok, module = pcall(helpers.fresh_module, "core.lifecycle.engine.driver_control")
	restore()
	if not ok then error(module, 0) end
	return module, levels
end

--- Builds a session over in-memory files.
--- @param opts table|nil { reload = function, boot = function, files = table, folder = string }
--- @return table session
--- @return table world { files, results, reloads, levels, private }
local function build(opts)
	opts = opts or {}
	local Control, levels = load_control()
	local world = { files = opts.files or {}, results = {}, reloads = {}, levels = levels, private = {} }
	local files = world.files
	local session = Control.new({ spec = SPEC, folder = opts.folder or FOLDER, pid = PID, boot_outcome = opts.boot,
		reload = function(trigger)
			world.reloads[#world.reloads + 1] = trigger
			if opts.reload then return opts.reload() end
			return true
		end,
		ports = {
			now = function() return NOW end,
			read = function(path) return files[path] end,
			read_status = function(path) return files[path], files[path] and "ok" or "absent" end,
			exists = function(path) return files[path] ~= nil end,
			remove = function(path) files[path] = nil; return true end,
			rename = function(from, to)
				files[to], files[from] = files[from], nil
				if to == RESULT then world.results[#world.results + 1] = Json.decode(files[to]) end
				return true
			end,
			stage = function(path, text)
				files[path] = text
				return { current = function(expected) return files[path] == expected end,
					discard = function() files[path] = nil; return true end }
			end,
			private_dir = function(path) world.private[#world.private + 1] = path; return true end,
			random_hex = function(digits) return TOKEN:sub(1, digits) end,
		} })
	return session, world
end

--- A started session holding one authenticated request.
--- @param opts table|nil
--- @return table session
--- @return table world
local function ringing(opts)
	local session, world = build(opts)
	session:start()
	world.files[REQUEST] = '{"schema":1,"token":"' .. TOKEN .. '","request_id":"r1"}'
	for index in ipairs(world.levels) do world.levels[index] = nil end
	return session, world
end

--- The pending record a replaced daemon leaves.
--- @param deadline number
--- @return string
local function pending(deadline)
	return '{"schema":1,"request_id":"r1","state":"requested","driver_pid":41,"successor_pid":null,"deadline":'
		.. deadline .. "}\n"
end

helpers.describe("driver control session: construction", function()
	helpers.it("names what it lacks", function()
		local Control = load_control()
		--- Complete options with some replaced.
		local function with(changes)
			local opts = { spec = SPEC, folder = FOLDER, pid = 1, reload = function() end, ports = {} }
			for key, value in pairs(changes) do opts[key] = value end
			return opts
		end
		for _, case in ipairs({ { nil, "declaration" }, { with({ spec = 7 }), "declaration" },
			{ with({ folder = 7 }), "its folder" }, { with({ folder = "" }), "its folder" },
			{ with({ pid = "1" }), "process id" }, { with({ pid = 0 }), "process id" },
			{ with({ reload = 7 }), "reload owner" }, { with({ boot_outcome = 7 }), "boot_outcome" } }) do
			local ok, detail = pcall(Control.new, case[1])
			helpers.assert_eq(ok, false, case[2])
			helpers.assert_contains(detail, case[2])
		end
		helpers.assert_eq(Control.new(with({})).ports.now, os.time, "the system clock by default")
	end)
end)

helpers.describe("driver control session: start", function()
	helpers.it("makes the application folder private before its own", function()
		local session, world = build()
		session:start()
		helpers.assert_eq(world.private, { "/run/app", FOLDER })
		local ok, detail = pcall(session.start, session)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(detail, "twice")
	end)

	helpers.it("publishes nothing without private folders or a token", function()
		for label, case in pairs({
			parent = { function(ports) ports.private_dir = function(path) return path ~= "/run/app" end end, "private" },
			folder = { function(ports) ports.private_dir = function(path) return path ~= FOLDER end end, "private" },
			token = { function(ports) ports.random_hex = function() return nil end end, "random" },
		}) do
			local session, world = build()
			case[1](session.ports)
			local ok, detail = pcall(session.start, session)
			helpers.assert_eq(ok, false, label)
			helpers.assert_contains(detail, case[2], label)
			helpers.assert_eq(world.files, {}, label)
			helpers.assert_eq(session:handle(), false, label .. ": a session that did not start answers no ring")
		end
		local rootless = build({ folder = "control" })
		local ok, detail = pcall(rootless.start, rootless)
		helpers.assert_eq(ok, false, "a folder without a parent")
		helpers.assert_contains(detail, "private")
	end)

	helpers.it("claims a pending record, then answers for its own boot", function()
		for label, case in pairs({
			["no boot outcome"] = { nil, "completed", nil, "success" },
			ready = { function() return true end, "completed", nil, "success" },
			refused = { function() return false, "refused" end, "refused", "refused", "warn" },
			["unknown reason"] = { function() return false, "exploded" end, "refused", "failed", "warn" },
			["no reason"] = { function() return nil end, "refused", "failed", "warn" },
			raised = { function() error("busy", 0) end, "refused", "failed", "warn" },
		}) do
			local session, world = build({ boot = case[1], files = { [RESULT] = pending(NOW) } })
			session:start()
			helpers.assert_eq(#world.results, 2, label)
			helpers.assert_eq({ world.results[1].state, world.results[1].driver_pid, world.results[1].request_id },
				{ "claimed", PID, "r1" }, label)
			local last = world.results[2]
			helpers.assert_eq({ last.state, last.driver_pid, last.request_id, last.reason }, { case[2], PID, "r1", case[3] }, label)
			if case[2] == "completed" then helpers.assert_eq(last.successor_pid, PID, label) end
			helpers.assert_eq(world.levels, { "info", case[4] }, label)
		end
	end)

	helpers.it("answers a late or an already claimed record once, whatever its boot", function()
		local claimed = '{"schema":1,"request_id":"r1","state":"claimed","driver_pid":4242,"successor_pid":4242,"deadline":'
			.. NOW .. "}\n"
		for state, case in pairs({ timeout = { pending(NOW - 1), "warn" }, completed = { claimed, "success" } }) do
			local session, world = build({ boot = function() error("the boot is not asked") end, files = { [RESULT] = case[1] } })
			session:start()
			helpers.assert_eq({ #world.results, world.results[1].state }, { 1, state })
			helpers.assert_eq(world.levels, { case[2] }, state)
		end
	end)
end)

helpers.describe("driver control session: publication", function()
	local STAGE = SESSION .. ".tmp-" .. PID

	--- Starts a session whose staging port was changed.
	--- @param change function (ports, files)
	--- @return boolean started
	--- @return string detail
	--- @return table files
	local function start_with(change)
		local session, world = build()
		change(session.ports, world.files)
		local ok, detail = pcall(session.start, session)
		return ok, tostring(detail), world.files
	end

	helpers.it("needs a complete staging receipt", function()
		local function ignore() end
		for label, receipt in pairs({ refused = false, ["no check"] = { discard = ignore }, ["no cleanup"] = { current = ignore } }) do
			local ok, detail, files = start_with(function(ports)
				ports.stage = function() return receipt or nil, "disk full" end
			end)
			helpers.assert_eq({ ok, files }, { false, {} }, label)
			helpers.assert_contains(detail, "session file could not be staged: disk full", label)
		end
	end)

	helpers.it("never renames nor removes a stage whose bytes changed", function()
		for label, current in pairs({ changed = function() return false end, raised = function() error("lost") end }) do
			local ok, detail, files = start_with(function(ports, files)
				local stage = ports.stage
				ports.stage = function(path, text)
					local owned = stage(path, text)
					files[path], owned.current = "foreign", current
					return owned
				end
			end)
			helpers.assert_eq({ ok, files }, { false, { [STAGE] = "foreign" } }, label)
			helpers.assert_contains(detail, "session staging image changed", label)
		end
	end)

	helpers.it("withdraws its stage when the rename is refused, and says when it cannot", function()
		local function no() return false end
		local function raise() error("lost") end
		for label, case in pairs({ refused = { no, nil, false }, raised = { raise, nil, false },
			["kept stage"] = { no, no, true }, ["raising cleanup"] = { no, raise, true } }) do
			local ok, detail, files = start_with(function(ports)
				local stage = ports.stage
				ports.rename = case[1]
				ports.stage = function(path, text)
					local owned = stage(path, text)
					owned.discard = case[2] or owned.discard
					return owned
				end
			end)
			helpers.assert_eq(ok, false, label)
			helpers.assert_contains(detail, "session file could not be published", label)
			helpers.assert_eq(detail:find("cleanup remains pending", 1, true) ~= nil, case[3], label)
			helpers.assert_eq(files[STAGE] ~= nil, case[3], label)
		end
	end)
end)

helpers.describe("driver control session: stop", function()
	helpers.it("has nothing to withdraw before it started", function()
		local session, world = build()
		session.ports.read_status = function() error("nothing is inspected") end
		helpers.assert_eq({ session:stop(), world.levels }, { true, {} })
	end)

	helpers.it("withdraws its own session file and answers no further ring", function()
		local session, world = ringing()
		helpers.assert_eq(session:stop(), true)
		helpers.assert_nil(world.files[SESSION])
		helpers.assert_eq(session:handle(), false)
		helpers.assert_eq({ #world.reloads, world.files[REQUEST] ~= nil, world.levels }, { 0, true, { "warn" } })
		helpers.assert_eq(session:stop(), true, "an absent file is already withdrawn")
	end)

	helpers.it("keeps the withdrawal pending when the file cannot be inspected", function()
		local text = '"token":"' .. TOKEN .. '"'
		for label, answer in pairs({
			raised = function() error("lost") end, refused = function() return text, "error" end,
			["no bytes"] = function() return nil, "ok" end, ["bytes of an absent file"] = function() return text, "absent" end,
		}) do
			local session, world = ringing()
			session.ports.read_status = answer
			helpers.assert_eq(session:stop(), false, label)
			helpers.assert_eq({ world.files[SESSION] ~= nil, world.levels }, { true, { "error" } }, label)
		end
	end)

	helpers.it("reads through the plain port when no status is offered", function()
		local session, world = ringing()
		session.ports.read_status = nil
		helpers.assert_eq({ session:stop(), world.files[SESSION] == nil }, { true, true })
	end)

	helpers.it("reports a refused withdrawal, and removes no other session's file", function()
		local session, world = ringing()
		session.ports.remove = function() return false end
		helpers.assert_eq({ session:stop(), world.levels }, { false, { "error" } })
		world.files[SESSION] = '{"token":"another"}'
		helpers.assert_eq(session:stop(), true, "a successor's file is not this session's to remove")
	end)
end)

helpers.describe("driver control session: request", function()
	helpers.it("ignores a ring without a request", function()
		local session, world = ringing()
		world.files[REQUEST] = nil
		helpers.assert_eq({ session:handle(), #world.results, #world.reloads, world.levels }, { false, 0, 0, { "warn" } })
	end)

	helpers.it("refuses a request it cannot consume, so none can run twice", function()
		local session, world = ringing()
		session.ports.remove = function() return false end
		helpers.assert_eq(session:handle(), false)
		helpers.assert_eq({ #world.reloads, world.levels }, { 0, { "error" } })
		helpers.assert_eq({ world.results[1].state, world.results[1].reason }, { "refused", "failed" })
	end)

	helpers.it("answers a refused request with its reason and its own identifier", function()
		for label, case in pairs({
			stale = { '{"schema":1,"token":"' .. TOKEN:gsub("0", "1") .. '","request_id":"r9"}', "unauthenticated", '"r9"' },
			garbage = { "not json", "malformed", "null" }, unreadable = { false, "malformed", "null" },
		}) do
			local session, world = ringing()
			world.files[REQUEST] = case[1] or "present"
			if not case[1] then session.ports.read = function() return nil end end
			helpers.assert_eq({ session:handle(), #world.reloads, world.levels }, { false, 0, { "warn" } }, label)
			helpers.assert_eq(world.files[RESULT], '{"schema":1,"request_id":' .. case[3]
				.. ',"state":"refused","driver_pid":4242,"reason":"' .. case[2] .. '"}\n', label)
		end
	end)

	helpers.it("publishes the pending record before it hands the reload on", function()
		local seen, session, world
		session, world = ringing({ reload = function() seen = #world.results; return true end })
		helpers.assert_eq(session:handle(), true)
		helpers.assert_eq({ seen, #world.results }, { 1, 1 })
		helpers.assert_eq({ world.results[1].state, world.results[1].deadline }, { "requested", NOW + SPEC.pending_ttl_seconds })
		helpers.assert_eq(world.reloads, { "the local reload control" }, "the reload owner is told who asks")
		helpers.assert_eq(world.levels, { "info", "info" })
	end)

	helpers.it("starts no reload when the pending record cannot be written", function()
		local session, world = ringing()
		session.ports.rename = function() return false end
		helpers.assert_eq({ session:handle(), #world.reloads, world.levels }, { false, 0, { "info", "error" } })
	end)

	helpers.it("maps each answer of the reload owner to its declared reason", function()
		for label, case in pairs({
			postponed = { function() return false, "postponed" end, "busy" },
			failed = { function() return false, "failed" end, "failed" },
			declined = { function() return false, "refused" end, "refused" },
			unacknowledged = { function() return nil end, "refused" },
			raised = { function() error("postponed", 0) end, "failed" },
		}) do
			local session, world = ringing({ reload = case[1] })
			helpers.assert_eq(session:handle(), false, label)
			local last = world.results[2]
			helpers.assert_eq({ last.request_id, last.state, last.reason }, { "r1", "refused", case[2] }, label)
			helpers.assert_eq(world.levels, { "info", "warn" }, label)
		end
	end)
end)
