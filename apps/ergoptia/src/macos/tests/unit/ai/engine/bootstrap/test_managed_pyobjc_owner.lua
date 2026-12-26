--- tests/unit/ai/engine/bootstrap/test_managed_pyobjc_owner.lua

--- ==============================================================================
--- MODULE: Managed PyObjC Owner Refusals And Real Wiring
--- DESCRIPTION:
--- Two halves of the App Cloner PyObjC install: every refusal frees the receipt
--- it owns and lets the next caller try again, and the default owner reaches the
--- real adapters with the driver's own installer, budget and pinned task.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bootstrap_unit_fixture")

local MODULE = "ai.engine.bootstrap.managed_pyobjc"
local LINK = "/link/python3"
local READY = "PYOBJC_READY\t" .. LINK .. "\n"

--- Builds the ports over one scripted Mac; `calls` keeps the receipt operations in order.
--- @param mac table { handle, prepared, task, bind, mark, start, receipt, exists }.
--- @return table ports
local function ports_of(mac)
	mac.calls = {}
	local function note(name, ...) mac.calls[#mac.calls + 1] = table.concat({ name, ... }, " ") end
	local function answer(key) if mac[key] == nil then return true end return mac[key] end
	local handle = {
		executable = "/guardian", arguments = { "--managed-pty-worker" },
		rollback = function() note("rollback"); return true end,
		bind_input = function() note("bind"); return answer("bind") end,
		mark_start_attempted = function() note("mark"); return answer("mark") end,
		settle = function(code) note("settle", code); return answer("receipt") end,
	}
	return {
		expand = function() return LINK end,
		exists = function() return answer("exists") end,
		driver_root = function() return "/driver" end,
		timeout_ms = function() return 1000 end,
		prepare = function()
			note("prepare")
			if mac.no_handle then return nil, answer("prepared") end
			return handle, answer("prepared")
		end,
		task = function(_, _, on_exit)
			note("task")
			mac.on_exit = on_exit
			if mac.no_task then return nil end
			return {}
		end,
		start = function() note("start"); return answer("start") end,
	}
end

--- Runs one install and returns its settlements.
local function install(owner)
	local results = {}
	owner.install(function(...) results[#results + 1] = table.pack(...) end)
	return results
end

--- Loads the default owner over injected adapters.
local function with_default(mac, callback)
	local ports = ports_of(mac)
	mac.started, mac.constructed = {}, {}
	Fixture.with_module(MODULE, {
		["core.fs.adapters.file_system"] = {
			expand_path = function(path) mac.expanded = path; return LINK end,
			exists = function(path) return path == LINK end,
		},
		["core.timing.engine.timings"] = { ms = function(section, key)
			return section == "llm" and key == "dependency_bootstrap_timeout_ms" and 1800000 or nil
		end },
		["ai.adapters.native_bootstrap_pty"] = { prepare = function(...)
			mac.arguments = table.pack(...)
			return ports.prepare()
		end },
		["core.process.adapters.task_lifecycle"] = {
			native = function(label, executable, on_done, arguments)
				mac.constructed[#mac.constructed + 1] = { label, executable, arguments }
				if mac.no_task then return nil end
				mac.finish, mac.task = on_done, {}
				return mac.task
			end,
			start = function(task, label)
				mac.started[#mac.started + 1] = { task, label }
				return mac.start ~= false
			end,
		},
	}, callback)
end

helpers.describe("managed PyObjC ports", function()
	helpers.it("refuses to build without its ports and names the missing one", function()
		Fixture.with_module(MODULE, {}, function(Owner)
			for _, missing in ipairs({ "expand", "exists", "driver_root", "timeout_ms", "prepare", "task", "start" }) do
				local ports = ports_of({})
				ports[missing] = nil
				local ok, failure = pcall(Owner.new, ports)
				helpers.assert_eq(ok, false, missing)
				helpers.assert_contains(tostring(failure), "port: " .. missing)
			end
			local ok, failure = pcall(Owner.new, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "Missing managed PyObjC ports")
		end)
	end)

	helpers.it("refuses an install without a callback before preparing anything", function()
		Fixture.with_module(MODULE, {}, function(Owner)
			local mac = {}
			local owner = Owner.new(ports_of(mac))
			local ok, failure = pcall(owner.install)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "Missing managed PyObjC callback")
			helpers.assert_eq(mac.calls, {})
			install(owner)
			helpers.assert_eq(mac.calls[1], "prepare", "the refused call must not hold the install")
		end)
	end)

	helpers.it("is ready only on the port's literal true", function()
		Fixture.with_module(MODULE, {}, function(Owner)
			for _, case in ipairs({ { true, true }, { false, false }, { 1, false } }) do
				helpers.assert_eq(Owner.new(ports_of({ exists = case[1] })).ready(), case[2])
			end
		end)
	end)
end)

helpers.describe("managed PyObjC success line", function()
	helpers.it("needs one whole line that names the exact link", function()
		Fixture.with_module(MODULE, {}, function(Owner)
			for _, output in ipairs({ READY, "stage\r\n" .. READY .. "after", "PYOBJC_READY\t" .. LINK }) do
				helpers.assert_eq(Owner.ready_line(output, LINK), true)
			end
			for _, output in ipairs({ "", "x" .. READY, "PYOBJC_READY " .. LINK, "PYOBJC_READY\t" .. LINK .. "3" }) do
				helpers.assert_eq(Owner.ready_line(output, LINK), false)
			end
			helpers.assert_eq(Owner.ready_line(nil, LINK), false)
		end)
	end)
end)

helpers.describe("managed PyObjC refusals", function()
	--- Runs one refused start, then checks that the owner accepts a second install.
	local function assert_refused(mac, reason, calls)
		Fixture.with_module(MODULE, {}, function(Owner, records)
			local owner = Owner.new(ports_of(mac))
			helpers.assert_eq(install(owner), { { n = 2, false, reason } })
			helpers.assert_eq(mac.calls, calls)
			helpers.assert_contains(Fixture.texts(records, "error")[1], reason)
			helpers.assert_eq(#Fixture.texts(records, "success"), 0)
			install(owner)
			helpers.assert_eq(#mac.calls, 2 * #calls, "a refused install must free the owner")
		end)
	end

	helpers.it("rolls a refused preparation back and starts nothing", function()
		assert_refused({ prepared = false }, "pyobjc_prepare_refused", { "prepare", "rollback" })
		assert_refused({ prepared = 1 }, "pyobjc_prepare_refused", { "prepare", "rollback" })
		assert_refused({ no_handle = true, prepared = false }, "pyobjc_prepare_refused", { "prepare" })
		assert_refused({ no_handle = true }, "pyobjc_prepare_refused", { "prepare" })
	end)

	helpers.it("rolls the receipt back when no task owns its input", function()
		assert_refused({ no_task = true }, "pyobjc_start_refused", { "prepare", "task", "rollback" })
		assert_refused({ bind = false }, "pyobjc_start_refused", { "prepare", "task", "bind", "rollback" })
		assert_refused({ bind = 1 }, "pyobjc_start_refused", { "prepare", "task", "bind", "rollback" })
	end)

	helpers.it("settles the receipt of a start that was attempted and refused", function()
		assert_refused({ mark = false }, "pyobjc_start_refused", { "prepare", "task", "bind", "mark", "settle -1" })
		assert_refused({ start = false }, "pyobjc_start_refused", { "prepare", "task", "bind", "mark", "start", "settle -1" })
		assert_refused({ start = 1 }, "pyobjc_start_refused", { "prepare", "task", "bind", "mark", "start", "settle -1" })
	end)

	helpers.it("reports a receipt that the refused start still owns", function()
		for _, case in ipairs({ { true, 1 }, { false, 2 }, { 1, 2 } }) do
			Fixture.with_module(MODULE, {}, function(Owner, records)
				install(Owner.new(ports_of({ start = false, receipt = case[1] })))
				helpers.assert_eq(#Fixture.texts(records, "error"), case[2])
			end)
		end
	end)

	helpers.it("refuses a finished install without its receipt, exit 0, link or success line", function()
		local cases = {
			{ mac = { receipt = 1 }, code = 0, output = READY, reason = "pyobjc_receipt_refused" },
			{ mac = { receipt = false }, code = 1, output = READY, reason = "pyobjc_receipt_refused" },
			{ mac = {}, code = 1, output = READY, reason = "pyobjc_install_failed" },
			{ mac = { exists = false }, code = 0, output = READY, reason = "pyobjc_output_refused" },
			{ mac = {}, code = 0, output = "done\n", reason = "pyobjc_output_refused" },
		}
		for _, case in ipairs(cases) do
			Fixture.with_module(MODULE, {}, function(Owner)
				local results = install(Owner.new(ports_of(case.mac)))
				helpers.assert_eq(#results, 0)
				case.mac.on_exit(case.code, case.output)
				helpers.assert_eq(results, { { n = 2, false, case.reason } })
				helpers.assert_eq(case.mac.calls[#case.mac.calls], "settle " .. case.code)
			end)
		end
	end)
end)

helpers.describe("managed PyObjC waiters", function()
	helpers.it("settles the next waiter after one raised and reports the raise", function()
		Fixture.with_module(MODULE, {}, function(Owner, records)
			local mac = {}
			local owner = Owner.new(ports_of(mac))
			owner.install(function() error("broken window") end)
			local second = install(owner)
			mac.on_exit(0, READY)
			helpers.assert_eq(second, { { n = 2, true, LINK } })
			local errors = Fixture.texts(records, "error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "broken window")
			helpers.assert_eq(#Fixture.texts(records, "success"), 1)
		end)
	end)

	helpers.it("accepts a new install from inside the settlement of the last one", function()
		Fixture.with_module(MODULE, {}, function(Owner)
			local mac = {}
			local owner = Owner.new(ports_of(mac))
			local again
			owner.install(function() again = install(owner) end)
			mac.on_exit(1, "")
			mac.on_exit(0, READY)
			helpers.assert_eq(again, { { n = 2, true, LINK } })
		end)
	end)
end)

helpers.describe("managed PyObjC default owner", function()
	helpers.it("runs the driver's own installer with the shared bootstrap budget", function()
		local mac = {}
		with_default(mac, function(Owner)
			local owner = Owner.default()
			helpers.assert_eq(Owner.default(), owner, "one Mac has one owner")
			helpers.assert_eq(owner.link(), LINK)
			helpers.assert_eq(mac.expanded, Owner.LINK)
			local results = install(owner)
			local root = helpers.driver_root():gsub("/+$", "")
			helpers.assert_eq(mac.arguments, { n = 3, root .. "/ai/engine/ensure-managed-pyobjc.sh", {}, 1800000 })
			local file = io.open(mac.arguments[1], "r")
			helpers.assert_not_nil(file, "the installer path must exist in the driver")
			file:close()
			helpers.assert_eq(mac.constructed[1][2], "/guardian")
			helpers.assert_eq(mac.constructed[1][3], { "--managed-pty-worker" })
			helpers.assert_eq(mac.started[1][1], mac.task)
			helpers.assert_eq(Owner._active_tasks, { [mac.task] = true }, "a running task must stay pinned")
			mac.finish(0, READY, "")
			helpers.assert_eq(results, { { n = 2, true, LINK } })
			helpers.assert_eq(next(Owner._active_tasks), nil, "a finished task must be released")
		end)
	end)

	helpers.it("releases the pin of a task that refused to start", function()
		local mac = { start = false }
		with_default(mac, function(Owner)
			helpers.assert_eq(install(Owner.default()), { { n = 2, false, "pyobjc_start_refused" } })
			helpers.assert_eq(#mac.started, 1)
			helpers.assert_eq(next(Owner._active_tasks), nil)
		end)
	end)

	helpers.it("pins nothing when the task cannot be constructed", function()
		local mac = { no_task = true }
		with_default(mac, function(Owner)
			helpers.assert_eq(install(Owner.default()), { { n = 2, false, "pyobjc_start_refused" } })
			helpers.assert_eq(mac.started, {})
			helpers.assert_eq(next(Owner._active_tasks), nil)
		end)
	end)

	helpers.it("refuses to guess the driver folder from another load path", function()
		local path = package.searchpath(MODULE, package.path)
		local file = assert(io.open(path, "r"))
		local source = file:read("a")
		file:close()
		for _, name in ipairs({ "@/tmp/managed_pyobjc.lua", "@src/ai/engine/bootstrap/managed_pyobjc.lua", "=eval" }) do
			with_default({}, function()
				local ok, failure = pcall(assert(load(source, name))().default)
				helpers.assert_eq(ok, false, name)
				helpers.assert_contains(tostring(failure), "the driver folder of managed_pyobjc.lua is unknown")
			end)
		end
	end)
end)
