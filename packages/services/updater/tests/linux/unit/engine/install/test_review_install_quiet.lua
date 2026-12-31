--- tests/unit/updater/engine/install/test_review_install_quiet.lua

--- ==============================================================================
--- MODULE: Quiet Install Tools
--- DESCRIPTION:
--- The programs the installer runs report a refusal by their status alone: none
--- of their diagnostics, and none of the updated wrapper's help, reaches the
--- daemon's own output, which is the user's journal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Installer = helpers.load_module("updater.engine.installer")
local OPS = Installer.DEFAULT_OPS

--- Runs fn while the process's stdout and stderr go to one file.
--- @return string written What reached either stream.
--- @return any result The first result of fn.
local function captured(fn)
	-- Loaded here: a runner under plain Lua loads every module, and has no ffi.
	local ffi = require("ffi")
	pcall(ffi.cdef, "int dup(int); int dup2(int, int); int close(int); int fileno(void *);")
	local path = os.tmpname()
	local sink = assert(io.open(path, "w"))
	io.stdout:flush()
	local out, err = ffi.C.dup(1), ffi.C.dup(2)
	ffi.C.dup2(ffi.C.fileno(sink), 1)
	ffi.C.dup2(ffi.C.fileno(sink), 2)
	local ran, result = pcall(fn)
	io.stdout:flush()
	ffi.C.dup2(out, 1)
	ffi.C.dup2(err, 2)
	ffi.C.close(out)
	ffi.C.close(err)
	sink:close()
	local reader = assert(io.open(path, "r"))
	local written = reader:read("*a")
	reader:close()
	os.remove(path)
	assert(ran, result)
	return written, result
end

local function quiet(fn, expected)
	local written, result = captured(fn)
	helpers.assert_eq({ written, result and true or false }, { "", expected })
end

helpers.describe("installer tool output", function()
	helpers.it("(review-quiet-control) sees what a child writes to either stream", function()
		helpers.assert_eq(captured(function() os.execute("echo out; echo err >&2") end), "out\nerr\n")
	end)

	helpers.it("(review-quiet-listing) refuses a corrupt archive without tar's complaints", function()
		local archive = os.tmpname()
		local file = assert(io.open(archive, "w"))
		file:write("not an archive")
		file:close()
		quiet(function() return OPS.validate_archive(archive) end, false)
		os.remove(archive)
	end)

	helpers.it("(review-quiet-staging) refuses staging and folders silently", function()
		quiet(function() return OPS.make_work_dir("/proc/absent-parent") end, false)
		quiet(function() return OPS.mkdir("/proc") end, false)
	end)

	helpers.it("(review-quiet-removal) reports a refused removal by status alone", function()
		quiet(function() return OPS.remove_tree("/proc/version") end, false)
		quiet(function() return OPS.remove_file("/proc/version") end, false)
	end)

	helpers.it("(review-quiet-smoke) keeps the updated wrapper's help to itself", function()
		local wrapper = os.tmpname()
		local file = assert(io.open(wrapper, "w"))
		file:write("#!/bin/sh\necho usage\necho warning >&2\n")
		file:close()
		assert(os.execute("chmod +x '" .. wrapper .. "'"))
		quiet(function() return OPS.smoke(wrapper) end, true)
		os.remove(wrapper)
	end)

	helpers.it("(review-quiet-bytecode) keeps the bytecode compiler's messages to itself", function()
		local root = os.tmpname()
		os.remove(root)
		local compiler = root .. "/" .. require("core.text._generated.identifiers").bytecode_package.compiler
		assert(os.execute("mkdir -p '" .. compiler:match("^(.*)/") .. "'"))
		local file = assert(io.open(compiler, "w"))
		file:write("io.write('compiling\\n'); io.stderr:write('warning\\n')\n")
		file:close()
		quiet(function() return OPS.compile_bytecode(root) end, true)
		assert(os.execute("rm -rf -- '" .. root .. "'"))
	end)
end)
