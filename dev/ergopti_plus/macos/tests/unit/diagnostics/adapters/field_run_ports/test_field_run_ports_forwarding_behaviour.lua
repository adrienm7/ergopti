--- tests/unit/diagnostics/adapters/field_run_ports/test_field_run_ports_forwarding_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Ports Forwarding
--- DESCRIPTION:
--- The file, timer, clock and reload ports of the field run, and what the
--- installed app resolves for itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_run_ports_world")

local with_ports = World.with_ports
local MODULE = "diagnostics.adapters.field_run_ports"





-- ===================================
-- ===================================
-- ======= 1/ Forwarding ports =======
-- ===================================
-- ===================================

--- The message of a refusal, without the source position Lua puts before it.
local function refusal(err) return (tostring(err):gsub("^.-:%d+: ", "")) end

helpers.describe("field run ports: files, timers and reload", function()
	helpers.it("needs an absolute clone root and reads the declaration under it", function()
		local asked
		with_ports({ modules = {
			["core.fs.adapters.file_system"] = { read = function(path) asked = path; return "declaration" end },
			["core.lifecycle.engine.dev_source"] = { DRIVER_SUBPATH = "/drv" },
		} }, function(ports, _, Module)
			helpers.assert_eq(ports.read_declaration(), "declaration")
			for _, root in ipairs({ false, 7, "repo", "" }) do
				local ok, err = pcall(Module.new, root or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(refusal(err), "field run ports need the clone root")
			end
		end)
		helpers.assert_eq(asked, "/repo/drv/diagnostics/data/field_run.json")
	end)

	helpers.it("forwards the file calls and answers strict booleans", function()
		local calls = {}
		local answer = true
		local delete = function() end
		with_ports({ modules = {
			["core.fs.adapters.file_system"] = {
				read_with_status = function(path) return "c:" .. path, "ok" end,
				write = function(path, text) calls[#calls + 1] = { path, text }; return answer end,
				delete = delete,
				exists = function() return answer end,
			},
			["core.fs.engine.dir"] = { try_entries_quiet = function(path) return { path }, "reason" end },
		} }, function(ports)
			helpers.assert_eq({ ports.read("/f") }, { "c:/f", "ok" })
			helpers.assert_eq(ports.write("/f", "text"), true)
			helpers.assert_eq(ports.exists("/f"), true)
			answer = "yes"
			helpers.assert_eq(ports.write("/g", "more"), false)
			helpers.assert_eq(ports.exists("/f"), false)
			helpers.assert_true(ports.remove == delete)
			helpers.assert_eq({ ports.list("/dir") }, { { "/dir" } })
		end)
		helpers.assert_eq(calls, { { "/f", "text" }, { "/g", "more" } })
	end)

	helpers.it("creates a folder with a quoted mkdir and checks it is one", function()
		local mode = "directory"
		local asked
		local run = with_ports({ hs = { fs = { attributes = function(path, what)
			asked = { path, what }
			if mode == "raise" then error("stat") end
			return mode
		end } } }, function(ports)
			helpers.assert_eq(ports.make_dir("/a b/c'd"), true)
			mode = "file"
			helpers.assert_eq(ports.make_dir("/x"), false)
			mode = "raise"
			helpers.assert_eq(ports.make_dir("/x"), false)
		end)
		helpers.assert_eq(run.shell[1], "/bin/mkdir -p '/a b/c'\\''d'")
		helpers.assert_eq(asked, { "/x", "mode" })
	end)
end)

helpers.describe("field run ports: watcher, clocks and reload", function()
	helpers.it("forwards the watcher, timers, clocks, log ring and reload", function()
		local run_after, cancel = function() end, function() end
		local ring = function() end
		local formats = {}
		local reasons = {}
		with_ports({
			hs = {
				pathwatcher = { new = function(path, callback) return { path, callback } end },
				timer = { absoluteTime = function() return 2500000 end },
			},
			modules = {
				["updater.ui.download_window"] = { progress_mark = function() return 12 end },
				["core.lifecycle.engine.shutdown.termination_coordinator"] = { request_reload = function(reason)
					reasons[#reasons + 1] = reason
					return "queued"
				end },
			},
			globals = { { os, "date", function(format) formats[#formats + 1] = format; return "now" end } },
		}, function(_, run, Module)
			package.loaded["core.events.timer_scheduler"].after = run_after
			package.loaded["core.events.timer_scheduler"].cancel = cancel
			run.logger.ring_buffer_snapshot = ring
			package.loaded[MODULE] = nil
			Module = require(MODULE)
			local ports = Module.new("/repo")
			local callback = function() end
			local watched = ports.watch("/w", callback)
			helpers.assert_eq(watched[1], "/w")
			helpers.assert_true(watched[2] == callback)
			helpers.assert_true(ports.after == run_after)
			helpers.assert_true(ports.cancel == cancel)
			helpers.assert_eq(ports.now_ms(), 2.5)
			helpers.assert_eq(ports.progress_mark(), 12)
			helpers.assert_eq(ports.iso_now(), "now")
			helpers.assert_true(ports.log_ring == ring)
			helpers.assert_eq(ports.reload_driver("why"), "queued")
		end)
		helpers.assert_eq(formats, { "!%Y-%m-%dT%H:%M:%SZ" })
		helpers.assert_eq(reasons, { "why" })
	end)
end)

helpers.describe("field run ports: installed app", function()
	--- Builds the installed ports over a scripted protocol.
	local function installed(script, body)
		local asked = {}
		with_ports({
			hs = { processInfo = { processID = script.pid } },
			modules = {
				["core.fs.adapters.file_system"] = { read = function(path) asked.declaration = path end },
				["core.fs.adapters.json_codec"] = { decode_file = function(path)
					asked.decoded = path
					return script.protocol
				end },
				["core.fs.engine.paths"] = { shared = function(relative) return "/shared/" .. relative end },
			},
			globals = { { os, "getenv", function(name) asked.env = name; return script.base end } },
		}, function(_, _, Module) body(Module.new_installed(), asked) end)
	end
	local protocol = { folder = { macos = { base = "HOME", segments = { "Library", "Field" } } } }

	helpers.it("reads this driver's own declaration and answers the process id", function()
		installed({ pid = "88" }, function(ports, asked)
			ports.read_declaration()
			helpers.assert_eq(asked.declaration,
				(helpers.driver_root():gsub("/+$", "")) .. "/diagnostics/data/field_run.json")
			helpers.assert_eq(ports.pid(), 88)
		end)
		installed({}, function(ports)
			local ok, err = pcall(ports.pid)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(refusal(err), "hs.processInfo.processID is unavailable")
		end)
	end)

	helpers.it("refuses to resolve a driver root from a module loaded elsewhere", function()
		installed({}, function()
			local path = package.searchpath("diagnostics.adapters.field_run_ports", package.path)
			local file = assert(io.open(path, "rb"))
			local elsewhere = assert(load(file:read("*a"), "@/tmp/elsewhere.lua"))()
			file:close()
			local ok, err = pcall(elsewhere.new_installed)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(refusal(err), "field run ports: the driver root is unresolved")
		end)
	end)

	helpers.it("joins the shared protocol's folder under an absolute base only", function()
		installed({ protocol = protocol, base = "/Users/u" }, function(ports, asked)
			helpers.assert_eq(ports.installed_folder(), "/Users/u/Library/Field")
			helpers.assert_eq(asked.decoded, "/shared/diagnostics/data/field_run_protocol.json")
			helpers.assert_eq(asked.env, "HOME")
		end)
		for _, base in ipairs({ false, "", "Users/u" }) do
			installed({ protocol = protocol, base = base or nil }, function(ports)
				helpers.assert_nil(ports.installed_folder())
			end)
		end
	end)

	helpers.it("refuses an unreadable or incomplete protocol", function()
		for _, case in ipairs({
			{ nil, "the shared protocol is unreadable" },
			{ {}, "the protocol has no folder.macos" },
			{ { folder = {} }, "the protocol has no folder.macos" },
		}) do
			installed({ protocol = case[1] }, function(ports)
				local ok, err = pcall(ports.installed_folder)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(refusal(err), "field run ports: " .. case[2])
			end)
		end
	end)
end)
