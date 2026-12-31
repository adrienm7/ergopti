--- tests/unit/core/lifecycle/startup/test_stage_owner_contract.lua

--- ==============================================================================
--- MODULE: Atomic-Write Stage Ownership Contract
--- DESCRIPTION:
--- The bounds and refusals of the stage owner: which kernel records identify a
--- process, which owners count as gone, the exact age a stage may be reaped at,
--- what a refused removal or an unreadable folder reports, and which folders
--- hold the settings. The nominal naming and reaping are covered by
--- tests/unit/settings/test_stage_owner.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.stage_owner"
local SHIM = "core.logger.engine.shim"
local OWN = "4242 (luajit) S 1 4242 4242 0 -1 4194304 0 0 0 0 0 0 0 0 20 0 1 0 987654 0 0\n"

--- Builds a stat line for a pid, state and start field.
--- @param pid number
--- @param state string
--- @param start string|number
--- @return string
local function stat_of(pid, state, start)
	return string.format("%d (a (b) c) %s 1 1 1 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 %s 0 0\n", pid, state, tostring(start))
end

--- Loads a private owner whose log levels are recorded, over replaced modules.
--- @param replaced table|nil Module name -> value, only while the owner loads.
--- @return table owner
--- @return table levels Level names in call order.
local function load_owner(replaced)
	local levels, logger = {}, {}
	for level in pairs(helpers.make_logger_stub()) do
		-- A line under another tag is not this module's report.
		logger[level] = function(tag) levels[#levels + 1] = tag == MODULE and level or "untagged" end
	end
	replaced = replaced or {}
	replaced[SHIM] = logger
	local names = {}
	for name in pairs(replaced) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	for name, value in pairs(replaced) do package.loaded[name] = value end
	local ok, owner = pcall(helpers.fresh_module, MODULE)
	restore()
	if not ok then error(owner, 0) end
	return owner, levels
end

--- Runs a callback while io.open answers one /proc record; any other path is native.
--- @param path string
--- @param opened table|nil Stream double, nil for a refused open.
--- @param callback function
--- @return any ... The callback's own results.
local function with_record(path, opened, callback)
	local native = io.open
	io.open = function(candidate, mode)
		if candidate ~= path then return native(candidate, mode) end
		if opened == nil then return nil, "absent", 2 end
		return opened
	end
	local ok, first, second = pcall(callback)
	io.open = native
	if not ok then error(first, 0) end
	return first, second
end

--- A directory double over names, all of one age.
--- @param names string[]
--- @param stat table|nil
--- @return table directory
local function directory_of(names, stat)
	local entries = {}
	for index, name in ipairs(names) do entries[index] = { name = name, type = "file" } end
	return {
		entries = function() return entries end,
		join = function(parent, name) return parent .. "/" .. name end,
		stat = function() return stat end,
	}
end

--- Reaps through a recorded os.remove.
--- @param owner table
--- @param opts table reap() options.
--- @param answer boolean|nil Whether the removal is granted; true by default.
--- @return table outcome { removed, kept, paths }
local function reap(owner, opts, answer)
	local native, paths = os.remove, {}
	os.remove = function(path)
		paths[#paths + 1] = path
		if answer == false then return nil, "refused" end
		return true
	end
	local ok, removed, kept = pcall(owner.reap, "/cfg", opts)
	os.remove = native
	if not ok then error(removed, 0) end
	return { removed = removed, kept = kept, paths = paths }
end

helpers.describe("stage owner: process identity", function()
	helpers.it("refuses a kernel record without a pid or a decimal start tick", function()
		for label, record in pairs({
			["no record"] = false,
			["no pid"] = (OWN:gsub("^4242", "self")),
			["no process name"] = "4242 S 1",
			["too few fields"] = "4242 (luajit) S 1 2 3\n",
			["a start that is no number"] = (OWN:gsub("987654", "98x")),
		}) do
			local owner = load_owner()
			owner._set_reader_for_test(function() return record or nil end)
			local ok, detail = pcall(owner.identity)
			helpers.assert_eq(ok, false, label .. " names no process")
			helpers.assert_contains(detail, "/proc/self/stat", label)
		end
	end)

	helpers.it("reads its identity once", function()
		local owner, reads = load_owner(), 0
		owner._set_reader_for_test(function() reads = reads + 1; return OWN end)
		helpers.assert_eq({ owner.identity() }, { "4242", "987654" })
		helpers.assert_eq({ owner.identity() }, { "4242", "987654" })
		helpers.assert_eq(reads, 1)
	end)

	helpers.it("knows its identity before anything can replace io.open", function()
		local expected = { load_owner().identity() }
		local owner = load_owner()
		local reloaded = load_owner()
		reloaded._set_reader_for_test(function() return OWN end)
		reloaded._set_reader_for_test(nil)
		helpers.assert_eq({ with_record("/proc/self/stat", nil, owner.identity) }, expected, "read at load")
		helpers.assert_eq({ with_record("/proc/self/stat", nil, reloaded.identity) }, expected, "read when the seam is removed")
	end)

	helpers.it("takes no identity from a record it could not read to the end", function()
		for label, stream in pairs({
			["raising read"] = { read = function() error(OWN, 0) end, close = function() return true end },
			["empty read"] = { read = function() return nil end, close = function() return true end },
			["unacknowledged close"] = { read = function() return OWN end, close = function() return nil end },
		}) do
			local owner = load_owner()
			owner._set_reader_for_test(function() return nil end)
			local ok = with_record("/proc/self/stat", stream, function()
				return (pcall(owner._set_reader_for_test, nil))
			end)
			helpers.assert_eq(ok, false, label)
		end
	end)
end)

helpers.describe("stage owner: liveness", function()
	helpers.it("needs both the pid and the start tick to recognise a process", function()
		local owner = load_owner()
		owner._set_reader_for_test(function(path)
			return ({ ["/proc/self/stat"] = OWN, ["/proc/4242/stat"] = OWN,
				["/proc/7/stat"] = "7 truncated", ["/proc/8/stat"] = "8 (x) S 1 2\n" })[path]
		end)
		helpers.assert_eq(owner.owner_gone("4242", "5"), true, "an older process had this pid")
		helpers.assert_eq(owner.owner_gone("100", "987654"), true, "another process had this start tick")
		helpers.assert_eq(owner.owner_gone("7", "1"), false, "an unreadable record proves no exit")
		helpers.assert_eq(owner.owner_gone("8", "1"), false, "a short record proves no exit")
	end)

	helpers.it("tells a running process, a finished one not yet collected, and itself", function()
		local owner = load_owner()
		owner._set_reader_for_test(function(path)
			return ({ ["/proc/self/stat"] = OWN, ["/proc/9/stat"] = stat_of(9, "S", 5), ["/proc/10/stat"] = stat_of(10, "Z", 5) })[path]
		end)
		helpers.assert_eq({ owner.owner_gone("9", "5"), owner.owner_gone("9", "6"), owner.owner_gone("10", "5") }, { false, true, true })
		helpers.assert_eq(owner.owner_gone("4242", "987654"), false, "this process runs, whatever /proc shows of it")
	end)

	helpers.it("calls a process gone when the kernel holds no record of it", function()
		local owner = load_owner()
		helpers.assert_eq(with_record("/proc/100/stat", nil, function() return owner.owner_gone("100", "1") end), true)
	end)
end)

local NAME = "config.toml.ergopti-200-9.tmp"

--- An owner for which every process but this one is gone.
--- @param replaced table|nil
--- @return table owner
--- @return table levels
local function lonely(replaced)
	local owner, levels = load_owner(replaced)
	owner._set_reader_for_test(function(path) return path == "/proc/self/stat" and OWN or nil end)
	return owner, levels
end

helpers.describe("stage owner: reaping", function()
	helpers.it("reaps from the exact age limit on, in milliseconds", function()
		local shared = require("core.timing.engine.timings").ms("adapters", "stale_temp_age_ms")
		for _, case in ipairs({
			{ max = 10000000, age = 9999, removed = 0, kept = 1 },
			{ max = 10000000, age = 10000, removed = 1, kept = 0 },
			{ max = nil, age = shared / 1000 - 1, removed = 0, kept = 1 },
			{ max = nil, age = shared / 1000, removed = 1, kept = 0 },
		}) do
			local outcome = reap((lonely()), { now = 50000, max_age_ms = case.max,
				directory = directory_of({ NAME }, { kind = "file", modified = 50000 - case.age }) })
			helpers.assert_eq({ outcome.removed, outcome.kept }, { case.removed, case.kept },
				"age " .. case.age .. " s, limit " .. tostring(case.max))
		end
	end)

	helpers.it("measures the age against the present by default", function()
		local outcome = reap((lonely()), { max_age_ms = 60000,
			directory = directory_of({ NAME }, { kind = "file", modified = os.time() - 3600 }) })
		helpers.assert_eq(outcome.removed, 1)
		outcome = reap((lonely()), { max_age_ms = 60000,
			directory = directory_of({ NAME }, { kind = "file", modified = os.time() }) })
		helpers.assert_eq(outcome.removed, 0)
	end)

	helpers.it("leaves alone a file that only looks like a stage", function()
		local names = { "a.ergopti-notes.txt", "a.ergopti", "a.ergopti-200-9.tmp.bak", "a.ergopti-200.tmp", "a.ergopti-200-x.tmp" }
		local outcome = reap((lonely()), { now = 50000, max_age_ms = 1, directory = directory_of(names, { kind = "file", modified = 0 }) })
		helpers.assert_eq(outcome, { removed = 0, kept = 0, paths = {} })
	end)

	helpers.it("needs no option to look at a real folder", function()
		local uv = require("luv")
		local folder = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/linux-stages-XXXXXX"))
		local ok, removed, kept = pcall(load_owner().reap, folder)
		assert(uv.fs_rmdir(folder))
		helpers.assert_eq({ ok, removed, kept }, { true, 0, 0 })
	end)

	helpers.it("keeps a stage it cannot date, and one that is no file", function()
		for label, stat in pairs({ ["no stat"] = false, folder = { kind = "directory", modified = 0 },
			["no date"] = { kind = "file" } }) do
			local outcome = reap((lonely()), { now = 50000, max_age_ms = 1, directory = directory_of({ NAME }, stat or nil) })
			helpers.assert_eq(outcome, { removed = 0, kept = 1, paths = {} }, label)
		end
	end)
end)

helpers.describe("stage owner: what reaping reports", function()
	helpers.it("counts a refused removal as kept and warns", function()
		local owner, levels = lonely()
		local outcome = reap(owner, { now = 50000, max_age_ms = 1,
			directory = directory_of({ NAME, "b.ergopti-201-9.tmp" }, { kind = "file", modified = 0 }) }, false)
		helpers.assert_eq({ outcome.removed, outcome.kept, #outcome.paths }, { 0, 2, 2 })
		helpers.assert_eq(levels, { "warn", "warn" })
	end)

	helpers.it("records every stage it removes", function()
		local owner, levels = lonely()
		reap(owner, { now = 50000, max_age_ms = 1, directory = directory_of({ NAME }, { kind = "file", modified = 0 }) })
		helpers.assert_eq(levels, { "info" })
	end)

	helpers.it("reads the infix literally and only after a dot", function()
		-- A shared infix may hold punctuation, which a Lua pattern would interpret.
		local owner = lonely({ ["core.text._generated.identifiers"] = { linux_stage = { infix = "er-go" } } })
		local ours = owner.stage_path("a"):gsub("4242", "200")
		local outcome = reap(owner, { now = 50000, max_age_ms = 1,
			directory = directory_of({ ours, "aer-go-200-9.tmp", "a.ergo-200-9.tmp" }, { kind = "file", modified = 0 }) })
		helpers.assert_eq(outcome, { removed = 1, kept = 0, paths = { "/cfg/" .. ours } })
	end)

	helpers.it("warns about an unreadable folder but not about an absent one", function()
		for code, expected in pairs({ ENOENT = {}, EACCES = { "warn" } }) do
			local owner, levels = lonely()
			local outcome = reap(owner, { directory = { entries = function() return nil, "refused", code end } })
			helpers.assert_eq(outcome, { removed = 0, kept = 0, paths = {} }, code)
			helpers.assert_eq(levels, expected, code)
		end
	end)
end)

helpers.describe("stage owner: settings folders", function()
	--- Runs reap_settings over given settings files with a recorded reap.
	--- @param config any Path of config.toml.
	--- @param storage any Path of storage.json.
	--- @return table folders Folders reaped, in order.
	--- @return number removed
	local function settings(config, storage)
		local owner, folders = load_owner(), {}
		owner.reap = function(folder) folders[#folders + 1] = folder; return #folders * 10, 1 end
		local restore = helpers.keep_loaded({ "settings.engine.paths", "core.fs.adapters.storage" })
		package.loaded["settings.engine.paths"] = {
			config = function(name) if name == "config.toml" then return config end return nil end,
		}
		package.loaded["core.fs.adapters.storage"] = { path = function() return storage end }
		local ok, removed = pcall(owner.reap_settings)
		restore()
		if not ok then error(removed, 0) end
		return folders, removed
	end

	helpers.it("reaps the folder of config.toml and that of storage.json, each once", function()
		for _, case in ipairs({
			{ "/a/config.toml", "/b/storage.json", { "/a", "/b" }, 30 },
			{ "/a/config.toml", "/a/storage.json", { "/a" }, 10 },
			{ "config.toml", "/b/storage.json", { "/b" }, 10 },
			{ "/config.toml", "/b/storage.json", { "/b" }, 10 },
			{ false, "/b/storage.json", { "/b" }, 10 },
			{ false, "storage.json", {}, 0 },
		}) do
			local folders, removed = settings(case[1], case[2])
			helpers.assert_eq({ folders, removed }, { case[3], case[4] }, tostring(case[1]) .. " and " .. tostring(case[2]))
		end
	end)
end)
