--- tests/unit/diagnostics/engine/field_run/test_field_run_owner_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Owner Behaviour (Linux)
--- DESCRIPTION:
--- The session's start and the daemon's native ports over a private folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")
local World = require("tests.support.diagnostics.field_run_world")

local FieldRun = require("diagnostics.engine.field_run.field_run")

local shipped = World.shipped
local world = World.world

helpers.describe("field run owner behaviour", function()
	helpers.it("answers nil and why when the session cannot start", function()
		local session, why = FieldRun.start({ pid = 1, spec = shipped(), folder = "relative", ports = world().ports })
		helpers.assert_nil(session)
		helpers.assert_contains(why, "field run needs an absolute folder")
	end)

	helpers.it("takes no interrupted run before any session started", function()
		local fresh = helpers.fresh_module("diagnostics.engine.field_run.field_run")
		helpers.assert_nil(fresh.take_interrupted_in_app())
		helpers.assert_nil(fresh.current())
	end)

	helpers.it("reads, writes, lists and watches through the daemon's native ports", function()
		local uv = require("luv")
		local root = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/field-run-XXXXXX"))
		local reloads = 0
		local session = assert(FieldRun.start({ pid = 1, spec = shipped(), folder = root .. "/run",
			reload = function() reloads = reloads + 1 end }))
		local ports = session.ports
		local ok, err = pcall(function()
			helpers.assert_eq(uv.fs_stat(root .. "/run").mode % 512, 448)
			helpers.assert_eq(uv.fs_stat(root .. "/run/results").type, "directory")
			local path = root .. "/run/a.json"
			helpers.assert_eq(ports.write(path, "text"), true)
			helpers.assert_eq(ports.read(path), "text")
			helpers.assert_eq(ports.exists(path), true)
			helpers.assert_eq(ports.exists(path .. ".tmp"), false)
			helpers.assert_eq(ports.write(root .. "/absent/dir/x", "t"), false)
			local names = ports.list(root .. "/run")
			table.sort(names)
			helpers.assert_eq(names, { "a.json", "ready.json", "results" })
			helpers.assert_eq(ports.list(root .. "/none"), {})
			helpers.assert_eq(ports.remove(path), true)
			helpers.assert_eq(ports.exists(path), false)
			helpers.assert_eq(ports.remove(path), true, "already gone")
			helpers.assert_eq(ports.remove(root .. "/run/results"), false, "a folder is not unlinked")
			helpers.assert_eq(ports.make_dir(root .. "/b/c"), true)
			ports.write(root .. "/file", "")
			helpers.assert_eq(ports.make_dir(root .. "/file"), false)
			local fired = 0
			local timer = ports.after(-5, function() fired = fired + 1 end)
			while fired == 0 do uv.run("once") end
			helpers.assert_eq(fired, 1)
			helpers.assert_true(timer:is_closing())
			ports.cancel(timer)
			local pending = ports.after(60000, function() fired = fired + 1 end)
			ports.cancel(pending)
			helpers.assert_true(pending:is_closing())
			local before = ports.now_ms()
			helpers.assert_true(before >= 0 and ports.now_ms() >= before)
			helpers.assert_true(ports.iso_now():match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ$") ~= nil)
			local changed = {}
			local watcher = assert(ports.watch(root .. "/b", function(name) changed[#changed + 1] = name end))
			ports.write(root .. "/b/seen", "x")
			for _ = 1, 20 do uv.run("nowait") end
			helpers.assert_true(#changed > 0)
			helpers.assert_eq(watcher.close(), true)
			local absent, why = ports.watch(root .. "/nothing", function() end)
			helpers.assert_nil(absent)
			helpers.assert_contains(why, "ENOENT")
			ports.reload()
			helpers.assert_eq(reloads, 1)
			Doubles.with({ ["diagnostics.ui.field_check.network_check"] = { run_headless = function(on_result)
				on_result("done")
				return "started"
			end } }, nil, function()
				local got
				helpers.assert_eq(ports.run_check("network", function(value) got = value end), "started")
				helpers.assert_eq(got, "done")
			end)
		end)
		session:stop()
		os.execute("rm -rf -- " .. require("core.text.engine.utils_core").shell_quote(root))
		if not ok then error(err, 0) end
	end)
end)
