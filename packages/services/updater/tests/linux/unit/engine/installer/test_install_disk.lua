--- tests/unit/updater/engine/installer/test_install_disk.lua

--- ==============================================================================
--- MODULE: Installer Disk Ports (Linux)
--- DESCRIPTION:
--- The real operations of an install on a real scratch folder, with names that
--- a shell would split or expand: nothing outside the named path is touched.
--- ==============================================================================

local helpers = require("tests.helpers")
local Installer = require("updater.engine.installer")
local Shell = require("core.process.adapters.shell_runner")
local uv = require("luv")

local OPS = Installer.DEFAULT_OPS

--- A folder whose name needs quoting, removed afterwards.
local function with_scratch(body)
	local top = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-install-disk-XXXXXX"))
	local dir = top .. "/a b;$(x)'"
	assert(uv.fs_mkdir(dir, 448))
	local ok, err = pcall(body, dir, top)
	os.execute("chmod -R u+rwx " .. Shell.quote(top) .. " && rm -rf " .. Shell.quote(top))
	if not ok then error(err, 0) end
end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
end

local function make(path) assert(Shell.run("mkdir -p -- " .. Shell.quote(path))) end
local function kind(path) local stat = uv.fs_lstat(path); return stat and stat.type or nil end

--- Packs a folder's content, as a release archive holds it.
local function pack(source, archive, names)
	helpers.assert_true(Shell.run("command -v tar >/dev/null 2>&1"), "the tar CLI is not on PATH")
	assert(Shell.run("tar -czf " .. Shell.quote(archive) .. " -C " .. Shell.quote(source) .. " " .. names))
end

helpers.describe("installer disk operations", function()
	helpers.it("(install-disk-status) reads a process status strictly", function()
		for _, case in ipairs({ { true }, { true, "exit", 0 }, { true, nil, 0 }, { true, "exit" }, { 0 } }) do
			helpers.assert_eq(Installer._status_ok(case[1], case[2], case[3]), true)
		end
		for _, case in ipairs({ { true, "signal", 0 }, { true, "exit", 1 }, { true, nil, 2 }, { 256 }, { 1 }, { false },
			{ "0" }, {} }) do
			helpers.assert_eq(Installer._status_ok(case[1], case[2], case[3]), false)
		end
	end)

	helpers.it("(install-disk-archive) lists and extracts only a whole canonical archive", function()
		with_scratch(function(dir)
			make(dir .. "/src/linux"); make(dir .. "/src/_shared"); make(dir .. "/src/bin"); make(dir .. "/work")
			write(dir .. "/src/install.sh", "#!/bin/sh\n")
			write(dir .. "/src/linux/a", "one")
			local archive = dir .. "/r.tar.gz"
			pack(dir .. "/src", archive, "linux _shared bin install.sh")
			helpers.assert_eq(OPS.validate_archive(archive), true)
			helpers.assert_eq(OPS.extract(archive, dir .. "/work"), true)
			helpers.assert_eq(kind(dir .. "/work/linux/a"), "file")
			assert(uv.fs_symlink("/etc", dir .. "/src/linux/link"))
			pack(dir .. "/src", archive, "linux _shared bin install.sh")
			helpers.assert_eq({ OPS.validate_archive(archive) }, { false, "archive links and special files are not accepted" })
			local bytes = assert(io.open(archive, "rb")):read("*a")
			write(archive, bytes:sub(1, math.floor(#bytes / 2)))
			helpers.assert_eq({ OPS.validate_archive(archive) }, { false, "archive listing failed" })
			helpers.assert_eq(OPS.extract(archive, dir .. "/work"), false)
			helpers.assert_eq({ OPS.validate_archive(dir .. "/absent") }, { false, "archive listing failed" })
		end)
	end)

	helpers.it("(install-disk-staging) makes its staging inside the installation parent", function()
		with_scratch(function(dir)
			local work = assert(OPS.make_work_dir(dir))
			helpers.assert_eq(work:sub(1, #dir + 17), dir .. "/.ergopti-update.")
			helpers.assert_eq(kind(work), "directory")
			helpers.assert_nil(OPS.make_work_dir(dir .. "/absent"))
		end)
	end)

	helpers.it("(install-disk-namespace) acts on exactly the named path", function()
		with_scratch(function(dir, top)
			write(top .. "/a", "bystander")
			helpers.assert_eq({ OPS.mkdir(dir .. "/new"), OPS.mkdir(dir .. "/new") }, { true, false })
			write(dir .. "/new/f", "bytes")
			helpers.assert_eq({ OPS.is_file(dir .. "/new/f"), OPS.is_file(dir .. "/new"), OPS.is_dir(dir .. "/new"),
				OPS.is_dir(dir .. "/new/f") }, { true, false, true, false })
			helpers.assert_eq({ OPS.exists(dir .. "/new"), OPS.exists(dir .. "/new/f"), OPS.exists(dir .. "/none") },
				{ true, true, false })
			helpers.assert_eq(OPS.read(dir .. "/new/f"), "bytes")
			helpers.assert_eq(OPS.move(dir .. "/new", dir .. "/moved"), true)
			make(dir .. "/other")
			helpers.assert_eq(OPS.move(dir .. "/moved", dir .. "/other"), false, "never nests into a folder")
			helpers.assert_eq(OPS.remove_file(dir .. "/moved/f"), true)
			helpers.assert_eq(OPS.remove_file(dir .. "/moved"), false, "a folder is not a file")
			helpers.assert_eq(OPS.remove_tree(dir .. "/moved"), true)
			helpers.assert_nil(kind(dir .. "/moved"))
			helpers.assert_eq(kind(top .. "/a"), "file")
		end)
	end)

end)

helpers.describe("installer disk commands", function()
	helpers.it("(install-disk-ownership) refuses a tree it has no receipt for", function()
		with_scratch(function(dir)
			make(dir .. "/tree"); make(dir .. "/current")
			local owned, identity, detail = OPS.backup_is_owned(dir .. "/tree", dir .. "/current")
			helpers.assert_eq({ owned, identity }, { false })
			helpers.assert_true(type(detail) == "string", tostring(detail))
			helpers.assert_eq(OPS.record_ownership(dir .. "/tree", dir .. "/current"), false)
		end)
	end)

	helpers.it("(install-disk-smoke) passes only a wrapper that answers", function()
		with_scratch(function(dir)
			local wrapper = dir .. "/w"
			write(wrapper, "#!/bin/sh\n[ \"$1\" = --help ]\n")
			assert(uv.fs_chmod(wrapper, 493))
			helpers.assert_eq(OPS.smoke(wrapper), true)
			write(wrapper, "#!/bin/sh\nexit 1\n")
			helpers.assert_eq(OPS.smoke(wrapper), false)
		end)
	end)

	helpers.it("(install-disk-bytecode) runs the installed compiler over the installed root", function()
		with_scratch(function(dir)
			local compiler = require("core.text._generated.identifiers").bytecode_package.compiler
			make(dir .. "/" .. compiler:match("^(.*)/"))
			write(dir .. "/" .. compiler, "local root = ... io.open(root .. '/compiled', 'w'):close()\n")
			helpers.assert_eq(OPS.compile_bytecode(dir), true)
			helpers.assert_eq(kind(dir .. "/compiled"), "file")
			write(dir .. "/" .. compiler, "os.exit(2)\n")
			helpers.assert_eq(OPS.compile_bytecode(dir), false)
		end)
	end)
end)
