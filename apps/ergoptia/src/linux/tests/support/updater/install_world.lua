--- tests/support/updater/install_world.lua

--- ==============================================================================
--- MODULE: Standalone Install World
--- DESCRIPTION:
--- The installer over a modelled namespace: which tree stands at which path, so
--- a test can ask what the user's disk holds after any step fails. The same
--- world drives the owned (event loop) install through a modelled archive
--- factory and child runner.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.PARENT = "/fixture/lib"
M.ROOT = M.PARENT .. "/ergopti"
M.BACKUP = M.ROOT .. ".old"
M.WORK = M.PARENT .. "/.ergopti-update.abc123"
M.ARCHIVE = "/fixture/download.tar.gz"
M.WRAPPER = "/fixture/bin/ergopti"

local STAMP = "commit=" .. string.rep("a", 40) .. "\nversion=4.0.0\n"

--- A context the transaction accepts.
function M.context()
	return { kind = "standalone", install_root = M.ROOT, parent = M.PARENT, wrapper = M.WRAPPER }
end

local function under(path, top) return path == top or path:sub(1, #top + 1) == top .. "/" end

--- The installer's ports over a world's namespace.
local function namespace(w)
	return {
		validate_archive = function() return true end,
		make_work_dir = function() w.dirs[M.WORK] = "work"; return M.WORK end,
		extract = function()
			for _, name in ipairs({ "linux", "_shared", "bin" }) do w.dirs[M.WORK .. "/" .. name] = "new-" .. name end
			return true
		end,
		is_file = function(path) return w.files[path] == true end,
		is_dir = function() return true end,
		read = function(path) return w.files[path] and STAMP or nil end,
		mkdir = function(path) w.dirs[path] = "new"; return true end,
		move = function(source, destination)
			if not w.dirs[source] or w.dirs[destination] then return false end
			local moved = {}
			for path, tree in pairs(w.dirs) do
				if under(path, source) then moved[path] = tree end
			end
			for path, tree in pairs(moved) do
				w.dirs[path] = nil
				w.dirs[destination .. path:sub(#source + 1)] = tree
			end
			return true
		end,
		record_ownership = function() return true end,
		backup_is_owned = function(path)
			local tree = w.dirs[path]
			if not tree or w.foreign[tree] then return false end
			return true, "id:" .. tree
		end,
		exists = function(path) return w.dirs[path] ~= nil end,
		remove_tree = function(path)
			for held in pairs(w.dirs) do
				if under(held, path) then w.dirs[held] = nil end
			end
			return true
		end,
		remove_file = function() return true end,
		smoke = function() return true end,
		compile_bytecode = function() return true end,
	}
end

--- An archive factory whose every reader answers at once.
local function modelled_factory(w)
	local function child(done, result)
		local operation = {}
		function operation:is_settled() return true end
		function operation:request_cancel() return true end
		function operation:on_settled(listener) listener(); return true end
		done(result)
		return operation
	end
	local listings = { names = "linux/\n_shared/\nbin/\ninstall.sh\n", verbose = "drwxr-xr-x linux/\n" }
	local factory = {}
	function factory.install_current() return not w.expired end
	function factory.install_feed(_, kind, dir, done)
		if kind == "extract" then
			return child(done, { ok = w.ops.extract(M.ARCHIVE, dir) })
		end
		return child(done, w.step(kind, function() return { ok = true, stdout = listings[kind] } end))
	end
	function factory.finish_install(_, keep, done)
		local name = keep and "retire" or "consume"
		return child(done, w.step(name, function() return { ok = true } end))
	end
	return factory
end

--- The child runner and receipt owner the owned install reaches.
local function modelled_modules(w)
	local function spawned(executable, _, on_exit, admit)
		local name = executable == M.WRAPPER and "smoke" or "owner"
		return {
			start = function()
				if admit() then on_exit(w.step(name, function() return 0 end)) end
				return false
			end,
			isSettled = function() return true end,
			terminate = function() end,
		}
	end
	return {
		["core.process.adapters.program_runner"] = { supported = function() return true end, spawn = spawned },
		["updater.engine.ownership_receipt"] = {
			read_schema = function() return { MANIFEST = "receipt" } end,
			read_current = function() return nil, "absent" end,
			parse = function() end,
			verify = function() end,
		},
	}
end

--- Adds the two ways to run an install over a world.
local function attach_runs(w)
	--- The synchronous install.
	function w.install(options)
		local installer = helpers.load_module("updater.engine.installer")
		local given = { archive_path = M.ARCHIVE, expected_version = "v4.0.0", context = M.context(), ops = w.ops }
		for key, value in pairs(options or {}) do given[key] = value end
		return installer.install(given)
	end

	--- Whether the previous installation stands where the launcher looks.
	function w.old_is_live() return w.dirs[M.ROOT] == "old" end
	function w.staging_left() return w.dirs[M.WORK] ~= nil end

	--- The owned install, synchronous because every port answers at once.
	--- @return table outcome { ok, detail, answers, operation }
	function w.owned()
		local factory = modelled_factory(w)
		local outcome = { answers = 0 }
		local modules = modelled_modules(w)
		local held = {}
		for name, stub in pairs(modules) do held[name] = package.loaded[name]; package.loaded[name] = stub end
		local ran, err = pcall(function()
			local installer = helpers.load_module("updater.engine.installer")
			local real = {}
			for name, port in pairs(w.ops) do
				real[name] = installer.DEFAULT_OPS[name]
				if real[name] then installer.DEFAULT_OPS[name] = port end
			end
			local ok, failure = pcall(function()
				outcome.operation = installer.install_owned({ factory = factory, reservation = M.ARCHIVE,
					context = M.context(), expected_version = "v4.0.0" }, function(installed, detail)
					outcome.ok, outcome.detail, outcome.answers = installed, detail, outcome.answers + 1
				end)
			end)
			for name, port in pairs(real) do installer.DEFAULT_OPS[name] = port end
			assert(ok, failure)
			require("luv").run("nowait")
		end)
		for name in pairs(modules) do package.loaded[name] = held[name] end
		package.loaded["updater.engine.installer"] = nil
		assert(ran, err)
		return outcome
	end
end

--- @param setup table|nil { backup = true, hooks = { [op] = function(real, ...) },
---   expire = "op:n", files = function(files) }
function M.new(setup)
	setup = setup or {}
	local w = { dirs = { [M.ROOT] = "old" }, foreign = {}, counts = {}, calls = {}, expired = false }
	if setup.backup then w.dirs[M.BACKUP] = "older" end
	w.files = {}
	for _, path in ipairs({ "linux/ergopti_hotstrings.lua", "linux/updater/engine/version.lua",
		"bin/ergopti-hotstrings", "install.sh", "_shared/build_stamp.txt" }) do
		w.files[M.WORK .. "/" .. path] = true
	end
	if setup.files then setup.files(w.files) end

	local ops = namespace(w)

	--- Counts one operation, lets a hook answer for it and expires the
	--- admission once the named call has returned.
	function w.step(name, real, ...)
		w.counts[name] = (w.counts[name] or 0) + 1
		w.calls[#w.calls + 1] = name
		local hook = setup.hooks and setup.hooks[name]
		local results
		if hook then results = { hook(w, real, ...) } else results = { real(...) } end
		if setup.expire == name .. ":" .. w.counts[name] then w.expired = true end
		return unpack(results, 1, 3)
	end
	w.ops = {}
	for name, real in pairs(ops) do
		w.ops[name] = function(...) return w.step(name, real, ...) end
	end

	attach_runs(w)
	return w
end

return M
