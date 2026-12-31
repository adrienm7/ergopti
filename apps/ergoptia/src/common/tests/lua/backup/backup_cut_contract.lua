--- common/tests/lua/backup/backup_cut_contract.lua

--- A restore that stops in the middle (power, disk) leaves either all the old settings or all
--- the new ones. Registered by backup_contract.lua with its in-memory folder tree.
local M = {}

local CONFIG = "/cfg/config.toml"
local MARKER = "/cfg/backups/restore-unfinished.json"

--- The settings, without the backups.
local function settings(fs, port)
	local kept = {}
	for path, content in pairs(fs.files) do
		if not path:find("^/cfg/backups/") and not path:find("^/work/") then kept[path] = content end
	end
	kept.port = port and port.value or nil
	return kept
end

--- The write calls of a folder tree and a native store, stopped at one of them.
--- @param at integer The call that stops the program.
--- @param after boolean Whether that call was done.
local function cut(fs, port, at, after)
	local calls = 0
	local function stopping(owner, name)
		local write = owner[name]
		owner[name] = function(...)
			calls = calls + 1
			if calls == at and not after then error("power cut", 0) end
			local done, detail = write(...)
			if calls == at then error("power cut", 0) end
			return done, detail
		end
		return function() owner[name] = write end
	end
	local undo = { stopping(fs.io, "create"), stopping(fs.io, "replace"), stopping(fs.io, "remove"),
		stopping(port, "replace") }
	return function() for _, restore in ipairs(undo) do restore() end end
end

local function store(value)
	local port = { value = value }
	function port.read() if port.value == nil then return nil, "absent" end return port.value end
	function port.replace(content) port.value = content return true end
	function port.remove() port.value = nil return true end
	return port
end

--- What stops a restore: a computer whose settings it replaces, two files changed and two new.
--- @param fixture function (opts) -> owner, fs, logger, json
--- @return table ways { bring_in, restore } -> owner, fs, port, run
--- @return function computer (value) -> owner, fs, port, logger, json
local function machines(fixture)
	local function computer(value)
		local port = store(value)
		local owner, fs, logger, json = fixture({ times = { "20260930-101500", "20260930-111500" }, roots = {
			{ id = "config", dir = "/cfg/" }, { id = "api_entries", name = "api_entries.json", port = port } } })
		return owner, fs, port, logger, json
	end
	return {
		bring_in = function()
			local owner, fs, port = computer("keys")
			for name, content in pairs({ ["config.toml"] = "new", ["layers.toml"] = "new", ["a/b.toml"] = "new",
				["z.toml"] = "new" }) do fs.add_file("/work/settings/" .. name, content) end
			return owner, fs, port, function() return owner.bring_in("/work/settings", true) end
		end,
		restore = function()
			local owner, fs, port = computer("old keys")
			fs.add_file("/cfg/gone.toml", "old")
			local record = assert(owner.create("pre_install", {}))
			fs.files["/cfg/gone.toml"], fs.files[CONFIG], port.value = nil, "changed", nil
			return owner, fs, port, function() return owner.restore(record.id) end
		end,
	}, computer
end

local function register_every_cut(helpers, WAYS)
	for name, prepare in pairs(WAYS) do
		helpers.it("leaves all the old settings or all the new ones: " .. name .. " (config-cut)", function()
			local owner, fs, port, run = prepare()
			helpers.assert_true(run())
			local new = settings(fs, port)
			helpers.assert_nil(fs.files[MARKER])
			local steps, olds, news = 0, 0, 0
			repeat
				steps = steps + 1
				local finished
				for _, after in ipairs({ false, true }) do
					owner, fs, port, run = prepare()
					local old = settings(fs, port)
					local mend = cut(fs, port, steps, after)
					finished = pcall(run)
					mend()
					local undone = owner.recover()
					helpers.assert_eq(undone and finished, false, "a whole restore is never undone")
					local found = settings(fs, port)
					local is_new = found[CONFIG] == new[CONFIG]
					helpers.assert_eq(found, is_new and new or old, "cut at " .. steps .. " " .. tostring(after))
					if is_new then news = news + 1 else olds = olds + 1 end
					helpers.assert_nil(fs.files[MARKER], "the next start has nothing to undo")
					helpers.assert_eq(owner.recover(), false)
				end
			until finished
			helpers.assert_true(olds > 10 and news >= 2, olds .. " " .. news)
		end)
	end
end

local function register_refusals(helpers, WAYS)
	helpers.it("undoes a restore a second cut stopped again (config-cut)", function()
		local owner, fs, port, run = WAYS.bring_in()
		local old = settings(fs, port)
		local at = 0
		local write = fs.io.replace
		fs.io.replace = function(path, content)
			at = at + 1
			if at == 4 or at == 6 then error("power cut", 0) end
			return write(path, content)
		end
		helpers.assert_eq(pcall(run), false)
		helpers.assert_eq(pcall(owner.recover), false)
		helpers.assert_true(owner.recover())
		helpers.assert_eq(settings(fs, port), old)
	end)

	helpers.it("keeps the marker, for a later start, while a replaced file cannot be read back (config-cut)", function()
		local owner, fs, port, run = WAYS.bring_in()
		local old = settings(fs, port)
		local read, replace, is_refused = fs.io.read, fs.io.replace, false
		fs.io.replace = function(path, content)
			if path == "/cfg/z.toml" then is_refused = true return nil, "disk full" end
			return replace(path, content)
		end
		fs.io.read = function(path)
			if is_refused and path:find("^/cfg/backups/.*/config/config%.toml$") then return nil, "input/output error" end
			return read(path)
		end
		local restored, reason = run()
		helpers.assert_eq({ restored, reason }, { false, "write" })
		helpers.assert_true(fs.files[MARKER] ~= nil, "the next start knows what to undo")
		fs.io.read, fs.io.replace = read, replace
		helpers.assert_true(owner.recover())
		helpers.assert_eq(settings(fs, port), old)
	end)

	helpers.it("undoes at once a restore the disk refuses (config-cut)", function()
		for path, refusal in pairs({ ["/cfg/z.toml"] = "write", ["/cfg/layers.toml"] = "write", [MARKER] = "write" }) do
			local owner, fs, port, run = WAYS.bring_in()
			local old = settings(fs, port)
			local write = fs.io.replace
			fs.io.replace = function(target, content)
				if target == path and content ~= old[path] then return nil, refusal end
				return write(target, content)
			end
			local restored, reason = run()
			helpers.assert_eq({ restored, reason }, { false, "write" }, path)
			helpers.assert_eq(settings(fs, port), old, path)
			helpers.assert_nil(fs.files[MARKER], path)
		end
	end)
end

local function register_markers(helpers, WAYS, computer)
	helpers.it("does not call done a restore the next start would undo (config-cut)", function()
		local owner, fs, port, run = WAYS.bring_in()
		local old = settings(fs, port)
		fs.refuse[MARKER] = "remove"
		helpers.assert_eq((run()), false)
		helpers.assert_eq(settings(fs, port), old)
		fs.refuse[MARKER] = nil
		helpers.assert_true(owner.recover())
		helpers.assert_eq(settings(fs, port), old)
	end)

	helpers.it("touches nothing for a marker it cannot trust (config-cut)", function()
		local good = { schema_version = 1, pre = "pre-restore-20260930-101500", added = {} }
		for index, change in ipairs({
			{ added = { { root = "config", path = "../x" } } }, { added = { "config.toml" } }, { added = false },
			{ pre = "../x" }, { pre = "pre-restore-20990101-000000" }, { schema_version = 2 }, "text",
		}) do
			local owner, fs, _, logger, json = computer("keys")
			assert(owner.create("pre_restore", {}))
			local marker = {}
			for key, value in pairs(good) do marker[key] = value end
			for key, value in pairs(type(change) == "table" and change or {}) do marker[key] = value end
			fs.files[CONFIG] = "changed"
			fs.files[MARKER] = change == "text" and "text" or json.encode(marker)
			helpers.assert_eq(owner.recover(), false, tostring(index))
			helpers.assert_eq(fs.files[CONFIG], "changed", tostring(index))
			helpers.assert_eq(#logger.errors, 1, tostring(index))
		end
	end)
end

--- @param helpers table Test helpers of the driver suite.
--- @param fixture function (opts) -> owner, fs, logger, json
function M.register(helpers, fixture)
	helpers.describe("shared configuration backup: a restore cut in the middle (config-cut)", function()
		local ways, computer = machines(fixture)
		register_every_cut(helpers, ways)
		register_refusals(helpers, ways)
		register_markers(helpers, ways, computer)
	end)
end

return M
