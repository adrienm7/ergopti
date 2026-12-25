--- tests/unit/ai/engine/agent/test_learning_behaviour.lua

--- ==============================================================================
--- MODULE: AI Agent Learning Store Behaviour (Linux)
--- DESCRIPTION:
--- The learned thresholds on disk: which file and format they use, which source
--- shapes are kept aside, when a save is refused (changed source, stale staging
--- file, refused rename), how the debounce timer is owned, and how the recency
--- order survives its counter's limit.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")

local MODULE = "ai.engine.agent.learning"

--- @return string|nil bytes
local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a"); file:close(); return text
end

local function write(path, text)
	local file = assert(io.open(path, "wb")); assert(file:write(text)); assert(file:close())
end

local function config()
	return assert(Json.decode_lossless(assert(read(helpers.driver_root() .. "/../_shared/ai/data/agent.json"))))
end

--- The threshold the shipped rule gives after one decision from `before`.
local function learned(before, accepted)
	return require("ai.engine.agent.agent").learn(config(), before, accepted)
end

--- A scheduler which records what it was asked and fires nothing by itself.
local function scheduler(options)
	local owner = { delays = {}, timers = {}, cancelled = {} }
	function owner.after(delay, callback)
		owner.delays[#owner.delays + 1] = delay
		if options and options.refuse then return nil end
		local timer = { armed = not (options and options.unarmed), callback = callback }
		owner.timers[#owner.timers + 1] = timer
		return timer
	end
	function owner.cancel(timer) owner.cancelled[#owner.cancelled + 1] = timer; return true end
	return owner
end

--- A fresh store over its own folder.
--- @param source string|nil Initial file content; nil leaves it absent.
--- @param body function body(learning, path, timers, folder)
--- @param options table|nil { scheduler, path }
local function with_store(source, body, options)
	options = options or {}
	local uv = require("luv")
	local folder = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-learning-XXXXXX"))
	local path = folder .. "/" .. (options.path or "agent_learning.json")
	if source then write(path, source) end
	local previous = package.loaded[MODULE]
	package.loaded[MODULE] = nil
	local Learning = require(MODULE)
	local timers = options.scheduler or scheduler()
	Learning._reset_for_test({ path = path, scheduler = timers })
	local ok, why = xpcall(function() body(Learning, path, timers, folder) end, debug.traceback)
	package.loaded[MODULE] = previous
	os.execute("rm -rf -- " .. require("core.process.adapters.shell_runner").quote(folder))
	if not ok then error(why, 0) end
end

--- Replaces one field for the duration of body.
local function patched(owner, key, value, body)
	local saved = owner[key]
	owner[key] = value
	local ok, why = xpcall(body, debug.traceback)
	owner[key] = saved
	if not ok then error(why, 0) end
end

--- One application entry as the file holds it.
local function entry(used, thresholds)
	return '{"used":' .. used .. ',"thresholds":' .. (thresholds or "{}") .. "}"
end

local function document(apps) return '{"version":1,"apps":' .. apps .. "}" end

helpers.describe("agent learning: the file it owns", function()
	helpers.it("is agent_learning.json in the state folder, saved by the shared scheduler", function()
		local uv = require("luv")
		local folder = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-learning-XXXXXX"))
		local asked, timers = {}, scheduler()
		local previous = { learning = package.loaded[MODULE], paths = package.loaded["settings.engine.paths"],
			scheduler = package.loaded["core.events.timer_scheduler"] }
		package.loaded[MODULE] = nil
		package.loaded["settings.engine.paths"] = { state = function(leaf)
			asked[#asked + 1] = leaf; return folder .. "/nested/deeper/" .. leaf
		end }
		package.loaded["core.events.timer_scheduler"] = timers
		local ok, why = xpcall(function()
			local Learning = require(MODULE)
			Learning.record(config(), "Mail", "calendar", true)
			helpers.assert_eq(timers.delays, { 2 }, "saved after a two second debounce")
			timers.timers[1].callback()
			local saved = assert(Json.decode_lossless(assert(read(folder .. "/nested/deeper/agent_learning.json"),
				"the missing folder is created")))
			helpers.assert_eq(saved.version, 1)
			helpers.assert_eq(saved.apps.Mail.used, 1)
			helpers.assert_eq(saved.apps.Mail.thresholds.calendar, learned(config().system1.threshold, true))
			helpers.assert_eq(asked[1], "agent_learning.json")
			Learning.record(config(), "Mail", "calendar", true)
			Learning.flush()
			helpers.assert_eq(timers.cancelled, { timers.timers[2] },
				"a fired timer is not cancelled again; a flush cancels the pending one")
		end, debug.traceback)
		package.loaded[MODULE], package.loaded["settings.engine.paths"] = previous.learning, previous.paths
		package.loaded["core.events.timer_scheduler"] = previous.scheduler
		os.execute("rm -rf -- " .. require("core.process.adapters.shell_runner").quote(folder))
		if not ok then error(why, 0) end
	end)

	helpers.it("remembers as many applications as the shared store", function()
		with_store(nil, function(Learning)
			helpers.assert_eq(Learning.MAX_APPS, require("ai.engine.agent.learning_store").MAX_APPS)
		end)
	end)

	helpers.it("writes nothing when nothing was ever loaded", function()
		with_store(nil, function(Learning, path)
			helpers.assert_eq(Learning.flush(), true)
			helpers.assert_nil(read(path))
		end)
	end)

	helpers.it("is read once, then served from memory", function()
		with_store(document('{"Mail":' .. entry(1, '{"calendar":0.25}') .. "}"), function(Learning, path)
			helpers.assert_eq(Learning.threshold(config(), "Mail", "calendar"), 0.25)
			write(path, document('{"Mail":' .. entry(1, '{"calendar":0.75}') .. "}"))
			helpers.assert_eq(Learning.threshold(config(), "Mail", "calendar"), 0.25)
		end)
	end)

	helpers.it("files a decision without an application under one shared name", function()
		with_store(nil, function(Learning, path)
			Learning.record(config(), nil, "calendar", false)
			Learning.record(config(), "", "mail", false)
			Learning.record(config(), 7, "reminder", false)
			helpers.assert_true(Learning.flush())
			local apps = Json.decode_lossless(read(path)).apps
			helpers.assert_eq(apps["?"].used, 3)
			local expected = learned(config().system1.threshold, false)
			helpers.assert_eq(apps["?"].thresholds, { calendar = expected, mail = expected, reminder = expected })
		end)
	end)
end)

helpers.describe("agent learning: the file it owns: thresholds", function()
	for _, value in ipairs({ 0, 1 }) do
		helpers.it("accepts a saved threshold of " .. value, function()
			local source = document('{"Mail":' .. entry(1, '{"calendar":' .. value .. "}") .. "}")
			with_store(source, function(Learning, path)
				helpers.assert_eq(Learning.threshold(config(), "Mail", "calendar"), value)
				helpers.assert_nil(read(path .. ".corrupt"))
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "a bare number", source = "7" },
		{ name = "another version", source = '{"version":2,"apps":{}}' },
		{ name = "no application map", source = '{"version":1}' },
		{ name = "a textual application map", source = document('"x"') },
		{ name = "an empty array of applications", source = document("[]") },
		{ name = "a textual application", source = document('{"Mail":"x"}') },
		{ name = "a numeric application", source = document('{"Mail":5}') },
		{ name = "an application without recency", source = document('{"Mail":{"thresholds":{}}}') },
		{ name = "an application without thresholds", source = document('{"Mail":{"used":1}}') },
		{ name = "a textual threshold map", source = document('{"Mail":' .. entry(1, '"x"') .. "}") },
		{ name = "an empty array of thresholds", source = document('{"Mail":' .. entry(1, "[]") .. "}") },
		{ name = "a negative threshold", source = document('{"Mail":' .. entry(1, '{"a":-0.5}') .. "}") },
		{ name = "a threshold above one", source = document('{"Mail":' .. entry(1, '{"a":1.5}') .. "}") },
	}) do
		helpers.it("keeps " .. case.name .. " aside and starts again", function()
			with_store(case.source, function(Learning, path)
				helpers.assert_eq(Learning.threshold(config(), "Mail", "a"), config().system1.threshold)
				helpers.assert_eq(read(path .. ".corrupt"), case.source)
				Learning.record(config(), "Mail", "a", true)
				helpers.assert_true(Learning.flush(), "learning restarts over the freed path")
				helpers.assert_eq(Json.decode_lossless(read(path)).apps.Mail.used, 1)
			end)
		end)
	end
end)

helpers.describe("agent learning: recency across a restart", function()
	helpers.it("continues after the most recent saved application", function()
		local apps = {}
		for index = 1, 40 do apps[index] = string.format('"app%d":%s', index, entry(index * 3)) end
		with_store(document("{" .. table.concat(apps, ",") .. "}"), function(Learning, path)
			Learning.record(config(), "new", "a", true)
			helpers.assert_true(Learning.flush())
			helpers.assert_eq(Json.decode_lossless(read(path)).apps.new.used, 121)
		end)
	end)

	for _, case in ipairs({
		{ name = "below its limit the counter is kept", top = "9007199254740990",
			used = { a = 5, b = 5, z = 9007199254740990, new = 9007199254740991 } },
		-- Equal stamps are ranked by name, so the result does not depend on
		-- the order in which the map is traversed.
		{ name = "at its limit the applications are renumbered in order", top = "9007199254740991",
			used = { a = 1, b = 2, z = 3, new = 4 } },
	}) do
		helpers.it(case.name, function()
			local source = document('{"z":' .. entry(case.top) .. ',"b":' .. entry(5) .. ',"a":' .. entry(5) .. "}")
			with_store(source, function(Learning, path)
				Learning.record(config(), "new", "a", true)
				helpers.assert_true(Learning.flush())
				local used = {}
				for name, app in pairs(Json.decode_lossless(read(path)).apps) do used[name] = app.used end
				helpers.assert_eq(used, case.used)
			end)
		end)
	end

	helpers.it("renumbers many tied applications by name", function()
		local apps = {}
		for index = 1, 26 do apps[index] = '"' .. string.char(96 + index) .. '":' .. entry("9007199254740991") end
		with_store(document("{" .. table.concat(apps, ",") .. "}"), function(Learning, path)
			Learning.record(config(), "new", "a", true)
			helpers.assert_true(Learning.flush())
			local saved = Json.decode_lossless(read(path)).apps
			for index = 1, 26 do helpers.assert_eq(saved[string.char(96 + index)].used, index) end
			helpers.assert_eq(saved.new.used, 27)
		end)
	end)
end)

helpers.describe("agent learning: a save never overwrites what it did not read", function()
	helpers.it("refuses when the loaded file has since disappeared", function()
		with_store(document("{}"), function(Learning, path)
			Learning.record(config(), "Mail", "a", true)
			assert(os.remove(path))
			helpers.assert_eq(Learning.flush(), false)
			helpers.assert_nil(read(path))
		end)
	end)

	helpers.it("refuses when an absent source can no longer be inspected", function()
		with_store(nil, function(Learning, path)
			Learning.record(config(), "Mail", "a", true)
			local Reader = require("core.fs.engine.regular_file_reader")
			patched(Reader, "open_source", function() return nil, "denied", 13 end, function()
				helpers.assert_eq(Learning.flush(), false)
			end)
			helpers.assert_nil(read(path))
			helpers.assert_true(Learning.flush(), "and saves once the absence is confirmed again")
		end)
	end)

	for _, case in ipairs({ { "read", function() error("refused") end }, { "close", function() return false end } }) do
		helpers.it("refuses when rereading the source fails at " .. case[1], function()
			local source = document("{}")
			with_store(source, function(Learning, path)
				Learning.record(config(), "Mail", "a", true)
				local Reader = require("core.fs.engine.regular_file_reader")
				local open_source = Reader.open_source
				patched(Reader, "open_source", function(candidate)
					local file = assert(open_source(candidate))
					local stream = { read = function(_, ...) return file:read(...) end,
						close = function() file:close(); return true end }
					local close = stream.close
					stream[case[1]] = function(...)
						if case[1] == "close" then close(...) end
						return case[2]()
					end
					return stream
				end, function()
					helpers.assert_eq(Learning.flush(), false)
				end)
				helpers.assert_eq(read(path), source)
			end)
		end)
	end

	helpers.it("refuses when the state path moves, before or during staging", function()
		local previous_paths, previous = package.loaded["settings.engine.paths"], package.loaded[MODULE]
		with_store(nil, function(_, path, timers, folder)
			local current = path
			package.loaded[MODULE] = nil
			package.loaded["settings.engine.paths"] = { state = function() return current end }
			local Learning = require(MODULE)
			Learning._reset_for_test({ scheduler = timers })
			Learning.record(config(), "Mail", "a", true)
			current = folder .. "/moved.json"
			helpers.assert_eq(Learning.flush(), false)
			helpers.assert_nil(read(current))
			current = path
			local Writer = require("core.fs.engine.regular_file_writer")
			local open = Writer.open
			patched(Writer, "open", function(...)
				local results = { open(...) }
				current = folder .. "/moved.json"
				return unpack(results)
			end, function()
				helpers.assert_eq(Learning.flush(), false)
			end)
			helpers.assert_nil(read(path))
			helpers.assert_nil(read(path .. ".tmp"), "the staging file is removed")
		end)
		package.loaded["settings.engine.paths"], package.loaded[MODULE] = previous_paths, previous
	end)
end)

helpers.describe("agent learning: a save never overwrites what it did not read: foreign staging file", function()
	helpers.it("leaves a staging file it did not create untouched", function()
		with_store(nil, function(Learning, path)
			Learning.record(config(), "Mail", "a", true)
			write(path .. ".tmp", "another writer's")
			helpers.assert_eq(Learning.flush(), false)
			helpers.assert_eq(read(path .. ".tmp"), "another writer's")
			helpers.assert_nil(read(path))
		end)
	end)

	helpers.it("refuses when the staged bytes are not the ones it wrote", function()
		with_store(nil, function(Learning, path)
			Learning.record(config(), "Mail", "a", true)
			local Writer = require("core.fs.engine.regular_file_writer")
			local open = Writer.open
			patched(Writer, "open", function(...)
				local stream, detail, errno, remove = open(...)
				return stream, detail, errno, remove, function() return false end
			end, function()
				helpers.assert_eq(Learning.flush(), false)
			end)
			helpers.assert_nil(read(path))
			helpers.assert_nil(read(path .. ".tmp"))
		end)
	end)

	for _, case in ipairs({
		{ name = "refused", rename = function() return nil, "denied by test" end },
		{ name = "raising", rename = function() error("denied by test", 0) end },
	}) do
		helpers.it("reports a " .. case.name .. " rename, removes the staging file and can retry", function()
			with_store(nil, function(Learning, path)
				Learning.record(config(), "Mail", "a", true)
				local logged = {}
				patched(Logger, "error", function(_, format, ...) logged[#logged + 1] = string.format(format, ...) end, function()
					patched(os, "rename", case.rename, function()
						helpers.assert_eq(Learning.flush(), false)
					end)
				end)
				helpers.assert_eq(logged, { "The agent's learning could not be saved: denied by test" })
				helpers.assert_nil(read(path .. ".tmp"))
				helpers.assert_true(Learning.flush())
				helpers.assert_eq(Json.decode_lossless(read(path)).apps.Mail.used, 1)
			end)
		end)
	end

	for _, step in ipairs({ "write", "close" }) do
		helpers.it("publishes nothing when " .. step .. " is refused although every byte arrived", function()
			with_store(nil, function(Learning, path)
				Learning.record(config(), "Mail", "a", true)
				local Writer = require("core.fs.engine.regular_file_writer")
				local open = Writer.open
				patched(Writer, "open", function(...)
					local stream, detail, errno, remove, current = open(...)
					local refusing = {
						write = function(_, text) assert(stream:write(text)); return step ~= "write" or nil end,
						close = function() assert(stream:close()); return step ~= "close" or nil end,
					}
					return refusing, detail, errno, remove, current
				end, function()
					helpers.assert_eq(Learning.flush(), false)
				end)
				helpers.assert_nil(read(path))
				helpers.assert_nil(read(path .. ".tmp"))
			end)
		end)
	end
end)

helpers.describe("agent learning: a save never overwrites what it did not read: unusable folder", function()
	helpers.it("reports a folder it cannot create, and writes nothing", function()
		with_store(nil, function(_, path, timers, folder)
			write(folder .. "/blocker", "a file where a folder is needed")
			local Learning = require(MODULE)
			Learning._reset_for_test({ path = folder .. "/blocker/sub/state.json", scheduler = timers })
			local logged = {}
			patched(Logger, "error", function(_, message) logged[#logged + 1] = message end, function()
				local Reader = require("core.fs.engine.regular_file_reader")
				patched(Reader, "open_source", function() return nil, "absent", 2 end, function()
					Learning.record(config(), "Mail", "a", true)
					helpers.assert_eq(Learning.flush(), false)
				end)
			end)
			helpers.assert_eq(logged, { "The agent's learning folder could not be created." })
		end)
	end)
end)

helpers.describe("agent learning: the debounce timer", function()
	helpers.it("cancels a pending save once", function()
		with_store(nil, function(Learning, _, timers)
			Learning.record(config(), "Mail", "a", true)
			Learning.flush()
			Learning.flush()
			helpers.assert_eq(timers.cancelled, { timers.timers[1] })
		end)
	end)

	for _, case in ipairs({ { "an unarmed timer", { unarmed = true } }, { "no timer", { refuse = true } } }) do
		helpers.it("saves at once when the scheduler returns " .. case[1], function()
			with_store(nil, function(Learning, path, timers)
				Learning.record(config(), "Mail", "a", true)
				helpers.assert_eq(Json.decode_lossless(assert(read(path), "saved without waiting")).apps.Mail.used, 1)
				Learning.record(config(), "Mail", "a", true)
				helpers.assert_eq(timers.cancelled, {}, "a timer which never armed is not retained")
				helpers.assert_eq(Json.decode_lossless(read(path)).apps.Mail.used, 2)
			end, { scheduler = scheduler(case[2]) })
		end)
	end
end)
