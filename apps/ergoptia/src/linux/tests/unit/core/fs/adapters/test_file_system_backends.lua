--- tests/unit/core/fs/adapters/test_file_system_backends.lua

--- ==============================================================================
--- MODULE: File System Metadata Backends Tests (Linux)
--- DESCRIPTION:
--- Loads core/fs/adapters/file_system.lua against each combination of metadata
--- binding a Linux host can have (LuaFileSystem, luv, LuaJIT's FFI, none) and
--- proves that existence, kind and presence come from the first usable one, that
--- a broken binding is passed over, and that a refusal is never read as absence.
---
--- FEATURES & RATIONALE:
--- 1. The bindings are replaced in package.loaded for the whole case, because
---    path_status asks for luv at each call and the others at load.
--- 2. The kinds are also read from real files, links and a FIFO in a private
---    folder.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.fs.adapters.file_system"
local WRITER = "core.text.engine.toml_codec.writer"

--- Runs a case with an adapter loaded on chosen native bindings.
--- @param bindings table lfs, luv and ffi; one left out cannot be required.
--- @param body function Receives the adapter and the shell commands it ran.
local function with_bindings(bindings, body)
	local names = { "lfs", "luv", "ffi" }
	local restore = helpers.keep_loaded(names)
	local preload = {}
	-- Loaded before the bindings go, so only the adapter meets them.
	local Shell = require("core.process.adapters.shell_runner")
	local commands = {}
	for _, name in ipairs(names) do
		preload[name] = package.preload[name]
		package.loaded[name] = bindings[name]
		if bindings[name] == nil then
			package.preload[name] = function() error("module '" .. name .. "' not found") end
		end
	end
	Shell._set_runner(function(command) commands[#commands + 1] = command; return bindings.shell == true end)
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE), commands) end)
	Shell._reset_runner()
	for _, name in ipairs(names) do package.preload[name] = preload[name] end
	restore()
	if not ok then error(err, 0) end
end

--- A native call that records its paths and gives one scripted answer.
--- @param paths table Receives each path.
--- @param ... any The native answer; the text "raise" raises instead.
--- @return function
local function native(paths, ...)
	local answer = { n = select("#", ...), ... }
	return function(path)
		paths[#paths + 1] = path
		if answer[1] == "raise" then error("native refusal") end
		return unpack(answer, 1, answer.n)
	end
end

helpers.describe("file system: which binding answers", function()
	helpers.it("asks the first usable binding whether a path exists", function()
		local function ffi_answering(status)
			return function(paths)
				local declared = ""
				return { cdef = function(text) declared = text end, C = setmetatable({}, { __index = function(_, name)
					assert(declared:find("%f[%w]" .. name .. "%("), "undeclared symbol " .. name)
					return function(_, path) paths[#paths + 1] = path; return status end
				end }) }
			end
		end
		local cases = {
			{ "lfs before luv", function(paths)
				return { lfs = { attributes = native(paths, { mode = "file" }) }, luv = { fs_stat = native({}, nil) } }
			end, true, 0 },
			{ "lfs without attributes", function(paths)
				return { lfs = {}, luv = { fs_stat = native(paths, { type = "file" }) } }
			end, true, 0 },
			{ "luv without fs_stat", function(paths) return { luv = {}, ffi = ffi_answering(0)(paths) } end, true, 0 },
			{ "luv that is no table", function(paths) return { luv = true, ffi = ffi_answering(-1)(paths) } end, false, 0 },
			{ "no binding but ffi", function(paths) return { ffi = ffi_answering(0)(paths) } end, true, 0 },
			{ "ffi that is no table", function() return { ffi = true, shell = true } end, true, 1 },
			{ "ffi that refuses the declaration", function(paths)
				local ffi = ffi_answering(-1)(paths)
				ffi.cdef = function() error("declaration refused") end
				return { ffi = ffi, shell = true }
			end, true, 1 },
			{ "ffi without the symbol", function()
				local missing = setmetatable({}, { __index = function() error("undefined symbol") end })
				return { ffi = { cdef = function() end, C = missing }, shell = true }
			end, true, 1 },
			{ "nothing native, absent", function() return { shell = false } end, false, 1 },
		}
		for _, case in ipairs(cases) do
			local paths = {}
			with_bindings(case[2](paths), function(Files, commands)
				helpers.assert_eq(Files.exists("/a/b"), case[3], case[1])
				helpers.assert_eq(#commands, case[4], case[1])
				helpers.assert_eq(paths, case[4] == 0 and { "/a/b" } or {}, case[1])
			end)
		end
	end)

	helpers.it("answers false to a path no C call could take, without asking", function()
		local paths = {}
		with_bindings({ luv = { fs_stat = native(paths, { type = "file" }), fs_lstat = native(paths, { type = "file" }) } },
			function(Files)
				for _, path in ipairs({ "", "/a\0b", 7, false }) do
					helpers.assert_eq(Files.exists(path), false)
					helpers.assert_eq(Files.path_status(path), "error")
					helpers.assert_nil(Files.path_kind(path))
				end
			end)
		helpers.assert_eq(paths, {})
	end)

	helpers.it("proves absence by the native ENOENT alone", function()
		local function luv(paths, ...) return { luv = { fs_lstat = native(paths, ...) },
			lfs = { symlinkattributes = native({}, { mode = "wrong binding" }) } } end
		local function lfs(paths, ...) return { luv = {}, lfs = { symlinkattributes = native(paths, ...) } } end
		local cases = {
			{ luv, "present", { type = "link" } }, { luv, "absent", nil, "ENOENT: no such file", "ENOENT" },
			{ luv, "error", nil, "EACCES: permission denied", "EACCES" }, { luv, "error", nil }, { luv, "error", "raise" },
			{ lfs, "present", { mode = "link" } }, { lfs, "absent", nil, "No such file or directory", 2 },
			{ lfs, "error", nil, "Operation not permitted", 1 }, { lfs, "error", nil, "No such process", 3 },
			{ lfs, "error", "raise" },
		}
		for index, case in ipairs(cases) do
			local paths = {}
			with_bindings(case[1](paths, case[3], case[4], case[5]), function(Files)
				helpers.assert_eq(Files.path_status("/a/b"), case[2], "case " .. index)
			end)
			helpers.assert_eq(paths, { "/a/b" }, "case " .. index)
		end
		for _, bindings in ipairs({ {}, { luv = true }, { lfs = {} } }) do
			with_bindings(bindings, function(Files) helpers.assert_eq(Files.path_status("/a/b"), "error") end)
		end
	end)
end)

helpers.describe("file system: the kind of an entry", function()
	helpers.it("names a kind from either binding's field, and refuses to guess without one", function()
		for _, case in ipairs({
			{ { type = "file" }, "file" }, { { type = "directory" }, "dir" }, { { type = "fifo" }, "other" },
			{ { mode = "file" }, "file" }, { { mode = "directory" }, "dir" }, { {}, "other" }, { "raise", false }, { 7, false },
		}) do
			with_bindings({ luv = { fs_stat = native({}, case[1]) } }, function(Files)
				helpers.assert_eq(Files.path_kind("/a") or false, case[2])
			end)
		end
		with_bindings({}, function(Files)
			local ok, err = pcall(function() local kind = Files.path_kind("/a"); return kind end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(err:match("test_file_system_backends%.lua:%d+: .*neither lfs nor luv") ~= nil, err)
			-- The error names the caller's line, not the adapter's.
			helpers.assert_nil(err:find("file_system.lua", 1, true))
		end)
	end)

	helpers.it("reads the kind of real entries and of what a link points at", function()
		local luv = require("luv")
		local Files = helpers.fresh_module(MODULE)
		local Shell = require("core.process.adapters.shell_runner")
		local root = assert(luv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-kind-XXXXXX"))
		local kinds = {}
		local ok, err = pcall(function()
			assert(assert(io.open(root .. "/file", "w")):close())
			assert(luv.fs_symlink("file", root .. "/to_file"))
			assert(luv.fs_symlink(".", root .. "/to_dir"))
			assert(luv.fs_symlink("gone", root .. "/dangling"))
			assert(Shell.run(helpers.program("mkfifo") .. " " .. Shell.quote(root .. "/fifo")))
			for _, name in ipairs({ "", "/file", "/to_file", "/to_dir", "/fifo", "/dangling", "/absent" }) do
				kinds[#kinds + 1] = Files.path_kind(root .. name) or false
			end
		end)
		for _, name in ipairs({ "/file", "/to_file", "/to_dir", "/dangling", "/fifo" }) do os.remove(root .. name) end
		luv.fs_rmdir(root)
		if not ok then error(err, 0) end
		helpers.assert_eq(kinds, { "dir", "file", "file", "dir", "other", false, false })
	end)
end)

helpers.describe("file system: ownership of the shared publication", function()
	helpers.it("hands each publication argument to the shared writer and returns its receipt", function()
		local restore = helpers.keep_loaded({ WRITER })
		local Files = helpers.fresh_module(MODULE)
		local received, results = {}, {}
		package.loaded[WRITER] = {
			read_classified = function(...) received[#received + 1] = { n = select("#", ...), ... }; return "bytes", "present", "detail" end,
			publish_if_unchanged = function(...) received[#received + 1] = { n = select("#", ...), ... }; return true, "published" end,
		}
		local expected, on_error, admission = { status = "present" }, function() end, function() return true end
		local ok, err = pcall(function()
			results[1] = { Files.read_with_status("/a") }
			results[2] = { Files.write_if_unchanged("/a", "new", expected) }
			results[3] = { Files.write_if_unchanged_admitted("/a", "new", expected, on_error, admission) }
			results[4] = { Files.write_if_unchanged_admitted("/a", "new", expected, on_error, nil) }
		end)
		restore()
		if not ok then error(err, 0) end
		helpers.assert_eq(results, { { "bytes", "present", "detail" }, { true, "published" }, { true, "published" },
			{ false, "publication admission required" } })
		helpers.assert_eq(received, { { n = 1, "/a" }, { n = 4, "/a", "new", nil, expected },
			{ n = 6, "/a", "new", nil, expected, on_error, admission } })
	end)

	helpers.it("checks itself against the shared port contract as it loads", function()
		local Ports = require("core.fs.engine.ports")
		local check, checked = Ports.check_owner, nil
		Ports.check_owner = function(owner) checked = owner; return check(owner) end
		local loaded, Files = pcall(helpers.fresh_module, MODULE)
		Ports.check_owner = function() error("a method is missing") end
		local accepted = pcall(helpers.fresh_module, MODULE)
		Ports.check_owner = check
		helpers.assert_true(loaded and rawequal(checked, Files), "the owner is what the contract checks")
		helpers.assert_eq(accepted, false, "an owner the contract refuses does not load")
	end)
end)
