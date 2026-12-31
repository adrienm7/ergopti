--- tests/unit/updater/engine/installer/test_install_commands.lua

--- ==============================================================================
--- MODULE: Installer Disk Commands And Receipt
--- DESCRIPTION:
--- The synchronous installer's receipt, staging folder, listing rules and
--- bytecode step against the real shell, with a scratch folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.install_world")

local function sh(command)
	local status = os.execute(command)
	assert(status == true or status == 0, command)
end

local function write(path, content)
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
end

local function read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Runs body with a fresh folder whose name needs quoting.
local function in_scratch(body)
	local dir = os.tmpname()
	os.remove(dir)
	dir = dir .. " it's"
	local quoted = "'" .. dir:gsub("'", "'\\''") .. "'"
	sh("mkdir -p " .. quoted)
	local ok, failure = pcall(body, dir)
	sh("rm -rf " .. quoted)
	assert(ok, failure)
end

--- The installer over a modeled receipt: ledger fields replace its answers.
local function with_receipt(ledger, body)
	local held = package.loaded["updater.engine.ownership_receipt"]
	package.loaded["updater.engine.ownership_receipt"] = {
		read_schema = function()
			if ledger.no_schema then return nil end
			return { MANIFEST = "receipt" }
		end,
		read_current = function(path)
			ledger.read = path
			return ledger.old, ledger.status or "ok"
		end,
		parse = function(old)
			ledger.parsed = old
			return ledger.record
		end,
		verify = function() end,
	}
	local ok, failure = pcall(body, helpers.load_module("updater.engine.installer"))
	package.loaded["updater.engine.ownership_receipt"] = held
	package.loaded["updater.engine.installer"] = nil
	assert(ok, failure)
end

--- A previous installation whose owner records its arguments, or fails.
local function previous(dir, status)
	local root = dir .. "/old"
	sh("mkdir -p \"" .. root .. "/linux/install\" \"" .. dir .. "/new\"")
	write(root .. "/linux/install/ownership.sh",
		"printf '%s\\n' \"$@\" > \"$3/arguments\"\nexit " .. (status or 0) .. "\n")
	return root
end

local function record(ledger, status)
	local result
	in_scratch(function(dir)
		with_receipt(ledger, function(installer)
			local old, new = previous(dir, status), dir .. "/new"
			result = { recorded = installer.DEFAULT_OPS.record_ownership(new, old), old = old, new = new,
				arguments = read(new .. "/arguments"), receipt = read(new .. "/receipt") }
		end)
	end)
	return result
end

helpers.describe("installer receipt", function()
	helpers.it("(install-receipt) records the new tree with the running installation's owner", function()
		local ledger = { status = "absent" }
		local r = record(ledger)
		helpers.assert_eq(r.recorded, true)
		helpers.assert_eq(r.arguments, r.new .. "/linux\n" .. r.new .. "/_shared\n" .. r.new .. "\n")
		helpers.assert_eq({ ledger.read, ledger.parsed, r.receipt }, { r.old .. "/receipt" })
	end)

	helpers.it("(install-receipt) keeps the files the previous receipt lists as external", function()
		local ledger = { old = "old receipt", record = { external = { "one\n", "two\n" } } }
		local r = record(ledger)
		helpers.assert_eq({ r.recorded, ledger.parsed, r.receipt }, { true, "old receipt", "one\ntwo\n" })
		local none = record({ old = "old receipt", record = { external = {} } })
		helpers.assert_eq({ none.recorded, none.receipt }, { true })
	end)

	helpers.it("(install-receipt) fails without a schema, an owner or a readable previous receipt", function()
		local unschooled = record({ no_schema = true })
		helpers.assert_eq({ unschooled.recorded, unschooled.arguments }, { false })
		helpers.assert_eq(record({ status = "absent" }, 1).recorded, false)
		local unread = record({ status = "error", record = { external = {} } })
		helpers.assert_eq(unread.recorded, false)
		helpers.assert_eq(record({ old = "damaged" }).recorded, false)
	end)
end)

--- The staging folder the installer accepts from a mktemp answering output.
local function staging(output)
	local held = package.loaded["core.process.adapters.shell_runner"]
	package.loaded["core.process.adapters.shell_runner"] = {
		exec_checked = function() return output ~= nil, output end,
	}
	local ok, path = pcall(function()
		return helpers.load_module("updater.engine.installer").DEFAULT_OPS.make_work_dir(World.PARENT)
	end)
	package.loaded["core.process.adapters.shell_runner"] = held
	package.loaded["updater.engine.installer"] = nil
	assert(ok, path)
	return path
end

--- Why the installer refuses a listing of one more entry, or true.
local function listed(entry)
	local names = "linux/\n_shared/\nbin/\ninstall.sh\n" .. entry .. "\n"
	local answers = { names, "drwxr-xr-x linux/\n" }
	local runner = package.loaded["core.process.adapters.shell_runner"]
	package.loaded["core.process.adapters.shell_runner"] = {
		exec_checked = function() return true, table.remove(answers, 1) end,
	}
	local ok, accepted, reason = pcall(function()
		return helpers.load_module("updater.engine.installer").DEFAULT_OPS.validate_archive("/fixture/a.tar.gz")
	end)
	package.loaded["core.process.adapters.shell_runner"] = runner
	package.loaded["updater.engine.installer"] = nil
	assert(ok, accepted)
	return accepted or reason
end

helpers.describe("installer staging and listing", function()
	helpers.it("(install-staging-answer) accepts only its own folder inside the parent", function()
		local own = World.PARENT .. "/.ergopti-update.abc123"
		helpers.assert_eq(staging(own .. "\n"), own)
		for _, output in ipairs({ "", "\n", "/elsewhere/.ergopti-update.abc123", World.PARENT .. "/documents",
			own .. "/nested", World.PARENT }) do
			helpers.assert_nil(staging(output), output)
		end
		helpers.assert_nil(staging(nil))
	end)

	helpers.it("(install-listing-escape) refuses a last or first component that climbs", function()
		for _, entry in ipairs({ "linux/..", "../linux", "linux/../bin", "linux\\..\\x", "\\linux" }) do
			helpers.assert_eq(listed(entry), "archive contains an unsafe path: " .. entry, entry)
		end
		for _, entry in ipairs({ "linux/ui/x", "linux/a..b", "linux/..." }) do
			helpers.assert_eq(listed(entry), true, entry)
		end
	end)
end)

helpers.describe("installer bytecode and origin", function()
	helpers.it("(install-compile) runs the shipped compiler on the activated root", function()
		in_scratch(function(dir)
			local compiler = require("core.text._generated.identifiers").bytecode_package.compiler
			local folder = (dir .. "/" .. compiler):match("^(.*)/")
			sh("mkdir -p \"" .. folder .. "\"")
			write(dir .. "/" .. compiler, "local f = io.open(arg[1] .. '/compiled', 'w') f:write(arg[1]) f:close()\n")
			local installer = helpers.load_module("updater.engine.installer")
			helpers.assert_eq(installer.DEFAULT_OPS.compile_bytecode(dir), true)
			helpers.assert_eq(read(dir .. "/compiled"), dir)
		end)
	end)

	helpers.it("(install-origin-probe) asks its probe only for files and folders", function()
		local installer = helpers.load_module("updater.engine.installer")
		local asked = {}
		local context = installer.resolve("/home/u/lib/app/linux/updater/engine/manager.lua", function(path, kind)
			helpers.assert_true(kind == "file" or kind == "dir", tostring(kind) .. " for " .. path)
			asked[path] = kind
			return true
		end, function() return nil end)
		helpers.assert_eq(context.kind, "standalone")
		helpers.assert_eq(asked[context.wrapper], "file")
	end)

	helpers.it("(install-origin-climb) resolves a source that climbs back up", function()
		local installer = helpers.load_module("updater.engine.installer")
		local climbing = "/home/u/old/../lib/app/linux/updater/engine/manager.lua"
		local context = installer.resolve(climbing, function() return true end, function() return nil end)
		helpers.assert_eq({ context.kind, context.install_root }, { "standalone", "/home/u/lib/app" })
	end)
end)
