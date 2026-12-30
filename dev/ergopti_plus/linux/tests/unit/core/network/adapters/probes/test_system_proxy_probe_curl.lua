--- tests/unit/core/network/adapters/probes/test_system_proxy_probe_curl.lua

--- ==============================================================================
--- MODULE: Native Proxy Lookup Child, Its Two Curl Children
--- DESCRIPTION:
--- core/network/adapters/system_proxy_probe.lua starts curl twice: to download a
--- configured PAC and to learn what the driver's curl can do. Both run here over
--- a scripted libuv that also refuses to close a handle twice:
--- 1. the exact command, stdin and bounds of the PAC download;
--- 2. what each download failure answers, with every handle released;
--- 3. the capabilities admitted from curl's version text and observed image.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local run = require("tests.support.core.network.probe_script").run

local SCRIPT = "function FindProxyForURL(){}"
-- The scripted policy admits a PAC of forty bytes.
local LONGEST = SCRIPT .. string.rep(" ", 40 - #SCRIPT)
local IMAGE = "/runtime/bin/curl"
local VERSION = "curl 8.7.0 (x86_64) libcurl/8.7.0\n"

--- One stat of the observed curl image.
--- @param overrides table|nil
--- @return table
local function image_stat(overrides)
	local value = { dev = 11, ino = 73, size = 71, mtime = { sec = 5, nsec = 6 }, ctime = { sec = 7, nsec = 8 } }
	for key, field in pairs(overrides or {}) do value[key] = field end
	return value
end

--- A libuv double running one scripted child at uv.run().
--- @param child table { stdout, stderr (chunk lists), code, signal, spawn, pipes, read_error, start, exit_first, readlink, stats }
--- @return table uv, table world
local function scripted(child)
	local world = { events = {}, kills = {}, starts = {} }
	local uv, pipes = {}, 0
	local function note(name) world.events[#world.events + 1] = name end
	function uv.new_pipe(ipc)
		helpers.assert_eq(ipc, false)
		pipes = pipes + 1
		if child.pipes and not child.pipes[pipes] then return nil end
		return { name = "pipe" .. pipes }
	end
	function uv.is_closing(handle) return handle.closed == true end
	function uv.close(handle)
		helpers.assert_true(not handle.closed, "a handle closes once: " .. handle.name)
		handle.closed = true
		note("close " .. handle.name)
	end
	function uv.spawn(program, options, on_exit)
		if child.spawn == false then return nil, "ENOENT" end
		world.program, world.options, world.on_exit = program, options, on_exit
		world.process = { name = "process" }
		return world.process, child.pid == nil and 73 or child.pid or nil
	end
	function uv.kill(pid, signal) world.kills[#world.kills + 1] = { pid, signal }; world.killed = true end
	function uv.write(pipe, text, done) world.written, world.write_done = { pipe, text }, done end
	function uv.read_start(pipe, on_read)
		world.starts[#world.starts + 1] = { pipe = pipe, on_read = on_read }
		if child.start then return unpack(child.start[#world.starts] or { 0 }, 1, 2) end
		return 0
	end
	if child.readlink then uv.fs_readlink = function(path) world.readlink = path; return unpack(child.readlink, 1, 3) end end
	if child.stats then
		uv.fs_stat = function(path)
			world.stat_paths = world.stat_paths or {}
			world.stat_paths[#world.stat_paths + 1] = path
			return unpack(child.stats[#world.stat_paths], 1, 3)
		end
	end
	local function exited()
		if world.killed then world.on_exit(0, 9) else world.on_exit(child.code or 0, child.signal or 0) end
	end
	function uv.run()
		note("run")
		if not world.on_exit or world.ran then return end
		world.ran = true
		if world.write_done then world.write_done() end
		if child.exit_first then exited() end
		local chunks = { child.stdout or {}, child.stderr or {} }
		for index, start in ipairs(world.starts) do
			for _, chunk in ipairs(chunks[index]) do if not start.pipe.closed then start.on_read(nil, chunk) end end
			if not start.pipe.closed then
				if child.read_error == index then start.on_read("EIO") else start.on_read(nil, nil) end
			end
		end
		if not child.exit_first then exited() end
	end
	return uv, world
end

--- Runs the lookup child over one scripted curl.
--- @param child table See scripted().
--- @param options table { request, pac_url, limits, exact }
--- @return table receipt, table world
local function probe(child, options)
	local uv, world = scripted(child)
	local NULL = { "NULL" }
	local policy = { max_selections = 3, max_proxy_bytes = 64, redirects = { max_hops = 5 },
		native_pac = { max_script_bytes = 40, max_heap_bytes = 900, max_native_queries = 6 } }
	local native = { ffi = { new = function() return { [0] = NULL } end, string = function(value) return value end },
		gio = { g_proxy_resolver_lookup = function() return { [0] = "direct://", NULL } end },
		glib = { g_strfreev = function() end } }
	local request = { url = "https://destination.example/" }
	for key, value in pairs(options.request) do request[key] = value end
	local identity = false
	if options.exact then
		identity = { new = function(native_uv) helpers.assert_true(native_uv == uv); return options.exact end }
	end
	local outcome = run("system_proxy_probe", { arguments = { "/shared" }, stdin = Json.encode(request), modules = {
		luv = uv,
		["core.fs.engine.regular_file_reader"] = { open_source = function(path)
			local text = path:match("%.json$") and Json.encode(policy) or "helpers"
			return { read = function() return text end, close = function() return true end }
		end },
		["settings.engine.preferences.owned_programs"] = { resolve = function(name) return "/private/" .. name end },
		["core.network.adapters.native_proxy_runtime"] = {
			load = function() return native end, is_null = function(_, pointer) return pointer == nil or pointer == NULL end,
			default_resolver = function() return "resolver", "GProxyResolverGnome" end,
			configured_pac_url = function() return options.pac_url end,
		},
		["core.network.adapters.pac_runtime"] = { evaluate = function(script) world.script = script; return { "http://relay:1" } end },
		["core.network.engine.curl_identity"] = identity,
	} })
	helpers.assert_nil(outcome.error)
	return Json.decode(outcome.output), world
end

helpers.describe("proxy lookup child: the PAC download", function()
	--- Downloads a PAC and returns the script handed to the engine, if any.
	local function download(child, url, timeout)
		local receipt, world = probe(child, { request = { pac_check_timeout_ms = timeout or 1500 }, pac_url = url or "http://pac.example/p" })
		helpers.assert_eq(receipt.pac_unavailable, not world.script and "native_pac_download" or nil)
		return world.script, world
	end

	helpers.it("(proxy-probe-curl) asks curl for the PAC directly, bounded, with the address on stdin", function()
		local script, world = download({ stdout = { "function FindProxy", "ForURL(){}2", "00" } })
		helpers.assert_eq(script, SCRIPT)
		helpers.assert_eq(world.program, "/private/curl")
		helpers.assert_eq(world.options.args, { "--disable", "--silent", "--noproxy", "*", "--location", "--max-redirs", "5",
			"--proto", "=http,https", "--proto-redir", "=http,https", "--max-filesize", "40", "--max-time", "1.500",
			"--write-out", "%{http_code}", "--config", "-" })
		helpers.assert_eq({ world.options.stdio[1].name, world.options.stdio[2].name, world.options.stdio[3] }, { "pipe1", "pipe2" })
		helpers.assert_true(world.written[1] == world.options.stdio[1])
		helpers.assert_eq(world.written[2], 'url = "http://pac.example/p"\n')
		helpers.assert_eq(world.events, { "run", "close pipe1", "close pipe2", "close process", "run" })
		helpers.assert_eq(world.kills, {})
	end)

	helpers.it("(proxy-probe-curl) never follows an https PAC down to http and quotes its address", function()
		for url, redirects in pairs({ ["HTTPS://pac.example/p"] = "=https", ["http://pac.example/?https://x"] = "=http,https" }) do
			local _, world = download({ stdout = { SCRIPT, "200" } }, url, 1)
			helpers.assert_eq(world.options.args[11], redirects, url)
			helpers.assert_eq(world.options.args[15], "0.001")
		end
		local _, world = download({ stdout = { SCRIPT, "200" } }, 'http://pac.example/"\\p')
		helpers.assert_eq(world.written[2], 'url = "http://pac.example/\\"\\\\p"\n')
	end)

	helpers.it("(proxy-probe-curl) uses only the complete body of a 200", function()
		local cases = {
			{ { stdout = { SCRIPT .. "404" } } }, { { stdout = { SCRIPT .. "000" } } }, { { stdout = { "20" } } }, { {} },
			{ { stdout = { SCRIPT .. "200" }, code = 28 } }, { { stdout = { SCRIPT .. "200" }, signal = 15 } },
			{ { stdout = { SCRIPT .. "200" }, exit_first = true }, SCRIPT }, { { stdout = { LONGEST .. "200" } }, LONGEST },
			{ { stdout = { SCRIPT }, read_error = 1 } },
		}
		for index, case in ipairs(cases) do
			local script, world = download(case[1])
			helpers.assert_eq(script, case[2], "case " .. index)
			helpers.assert_true(world.process.closed and world.options.stdio[1].closed and world.options.stdio[2].closed, "case " .. index)
			helpers.assert_eq(world.kills, {}, "case " .. index)
		end
	end)

	helpers.it("(proxy-probe-curl) stops a download that passes its bound", function()
		local script, world = download({ stdout = { LONGEST, " 20", "0", "200" } })
		helpers.assert_nil(script)
		helpers.assert_eq(world.kills, { { 73, "sigkill" } })
		helpers.assert_eq(world.events, { "run", "close pipe1", "close pipe2", "close process", "run" })
		local finished = { stdout = { LONGEST .. "200", " " }, exit_first = true }
		helpers.assert_nil((download(finished)), "what it sent before is no script, even after a clean exit")
	end)

	helpers.it("(proxy-probe-curl) releases what it opened when a pipe or the child is refused", function()
		for index, case in ipairs({
			{ { pipes = {} }, { "run" } }, { { pipes = { true } }, { "close pipe1", "run" } },
			{ { pipes = { false, true } }, { "close pipe2", "run" } }, { { spawn = false }, { "close pipe1", "close pipe2", "run" } },
		}) do
			local script, world = download(case[1])
			helpers.assert_nil(script, "case " .. index)
			helpers.assert_eq(world.events, case[2], "case " .. index)
		end
	end)
end)

local IDENTITY = { device = 11, inode = 73, size = 71, mtime_sec = 5, mtime_nsec = 6, ctime_sec = 7, ctime_nsec = 8 }

--- Observes one curl; the image is readable unless the child says otherwise.
local function observe(child, exact)
	child.readlink = child.readlink == nil and { IMAGE } or child.readlink or nil
	child.stats = child.stats == nil and { { image_stat() }, { image_stat() } } or child.stats or nil
	child.stdout = child.stdout or { VERSION }
	local receipt, world = probe(child, { request = { probe_curl = true }, exact = exact })
	return receipt.curl_capabilities, world
end

helpers.describe("proxy lookup child: the curl capabilities", function()
	helpers.it("(proxy-probe-curl) reports the version, image and features of the driver's curl", function()
		local capabilities, world = observe({ stdout = { "curl 8.7.0 ", "(x86_64)\nRelease-Date: x\nFeatures: IPv6 SPNEGO SSL\n" } })
		helpers.assert_eq(capabilities, { version = "8.7.0", proxy_used = true, proxy_negotiate = true, executable = IMAGE,
			executable_observation = "owned-child", executable_identity = IDENTITY })
		helpers.assert_eq(world.program, "/private/curl")
		helpers.assert_eq(world.options.args, { "--disable", "--version" })
		helpers.assert_eq({ world.options.stdio[1], world.options.stdio[2].name, world.options.stdio[3].name }, { nil, "pipe1", "pipe2" })
		helpers.assert_eq(world.readlink, "/proc/73/exe")
		helpers.assert_eq(world.stat_paths, { "/proc/73/exe", IMAGE })
		helpers.assert_eq(world.events, { "run", "close pipe1", "close pipe2", "close process" })
		helpers.assert_eq(world.kills, {})
	end)

	helpers.it("(proxy-probe-curl) admits proxy_used from curl 8.7 and Negotiate from a named feature", function()
		local cases = {
			{ "curl 8.7.0 (x)\n", true, false }, { "curl 8.6.9 (x)\n", false, false }, { "curl 9.0.0 (x)\n", true, false },
			{ "curl 7.99.0 (x)\n", false, false }, { "curl 8.07.01 (x)\nFeatures: GSS-API\n", true, true, "8.7.1" },
			{ "curl 8.8.0 (x)\nFeatures: IPv6 Kerberos\n", true, true }, { "curl 8.8.0 (x)\nFeatures: SPNEGOX XKerberos GSS-APIs\n", true, false },
			{ "curl 8.8.0 (x)\nProtocols: SPNEGO\nFeatures: IPv6\nKerberos GSS-API\n", true, false },
		}
		for index, case in ipairs(cases) do
			local capabilities = observe({ stdout = { case[1] } })
			helpers.assert_eq({ capabilities.proxy_used, capabilities.proxy_negotiate }, { case[2], case[3] }, "case " .. index)
			helpers.assert_eq(capabilities.version, case[4] or case[1]:match("^curl (%S+)"), "case " .. index)
		end
	end)

	helpers.it("(proxy-probe-curl) claims nothing from a failed, oversized or unreadable version child", function()
		local NOTHING, KILLED = { proxy_used = false }, { { 73, "sigkill" } }
		local filler = string.rep(" ", 8192 - #VERSION)
		helpers.assert_eq(observe({ stdout = { VERSION, filler } }).version, "8.7.0", "the bound itself is admitted")
		local cases = {
			{ { stdout = { VERSION, filler, " " } }, KILLED }, { { stdout = { VERSION, filler }, stderr = { " " } }, KILLED },
			{ { read_error = 1 }, KILLED }, { { read_error = 2 }, KILLED }, { { code = 2 }, {} }, { { signal = 15 }, {} },
			{ { stdout = { "not " .. VERSION } }, {} }, { { stdout = {}, stderr = { VERSION } }, {} },
			{ { start = { {} } }, KILLED }, { { start = { { false } } }, KILLED }, { { start = { { 0, "EINVAL" } } }, KILLED },
			{ { start = { { 0 }, { nil, "EINVAL" } } }, KILLED, true },
		}
		for index, case in ipairs(cases) do
			local capabilities, world = observe(case[1])
			helpers.assert_eq(capabilities, NOTHING, "case " .. index)
			helpers.assert_eq(world.kills, case[2], "case " .. index)
			helpers.assert_true(world.process.closed and world.options.stdio[2].closed and world.options.stdio[3].closed, "case " .. index)
		end
	end)
end)

helpers.describe("proxy lookup child: the observed curl image", function()
	helpers.it("(proxy-probe-curl) never signals a version child that already exited", function()
		local capabilities, world = observe({ exit_first = true, read_error = 2 })
		helpers.assert_eq(world.kills, {}, "its number may belong to another process")
		helpers.assert_eq(capabilities.version, "8.7.0")
	end)

	helpers.it("(proxy-probe-curl) releases what it opened when a pipe or the version child is refused", function()
		for index, case in ipairs({
			{ { pipes = {} }, { "run" } }, { { pipes = { true } }, { "close pipe1", "run" } },
			{ { pipes = { false, true } }, { "close pipe2", "run" } }, { { spawn = false }, { "close pipe1", "close pipe2", "run" } },
			{ { pid = false }, { "close pipe1", "close pipe2", "run", "close process" } },
		}) do
			local capabilities, world = observe(case[1])
			helpers.assert_eq(capabilities, { proxy_used = false }, "case " .. index)
			helpers.assert_eq(world.events, case[2], "case " .. index)
		end
	end)

	helpers.it("(proxy-probe-curl) binds the version only to a curl image that did not change", function()
		local long = "/" .. string.rep("d", 4090) .. "/curl"
		local capabilities = observe({ readlink = { long } })
		helpers.assert_eq(#capabilities.executable, 4096)
		local largest = image_stat({ dev = 9007199254740991, ino = 0, mtime = { sec = 0, nsec = 999999999 }, ctime = { sec = 0, nsec = 999999999 } })
		helpers.assert_eq(observe({ stats = { { largest }, { largest } } }).executable_identity.device, 9007199254740991)
		local links = {
			false, {}, { nil, "EPERM" }, { IMAGE, "EPERM" }, { IMAGE, nil, "EPERM" }, { 7 }, { "/" .. string.rep("d", 4091) .. "/curl" },
			{ "bin/curl" }, { "/usr/bin/curl (deleted)" }, { "/a\r/curl" }, { "/a\n/curl" }, { "/a\0/curl" },
		}
		for index, link in ipairs(links) do
			local seen = observe({ readlink = link })
			helpers.assert_eq({ seen.version, seen.proxy_used, seen.executable, seen.executable_observation, seen.executable_identity },
				{ "8.7.0", false }, "link " .. index)
		end
		local stats = { false }
		for _, bad in ipairs({ image_stat({ mtime = 5 }), image_stat({ ctime = 5 }), image_stat({ dev = -1 }), image_stat({ size = 1.5 }),
			image_stat({ ino = "73" }), image_stat({ dev = 9007199254740992 }), image_stat({ mtime = { sec = 5, nsec = 1000000000 } }),
			image_stat({ ctime = { sec = 5, nsec = 1000000000 } }), "stat" }) do
			-- The same unusable answer twice: only its own bounds can refuse it.
			stats[#stats + 1] = { { bad }, { bad } }
		end
		for _, pair in ipairs({
			{ { image_stat(), "EIO" }, { image_stat() } }, { { image_stat(), nil, "EIO" }, { image_stat() } }, { {}, { image_stat() } },
			{ { image_stat() }, { image_stat(), "EIO" } }, { { image_stat() }, { image_stat(), nil, "EIO" } }, { { image_stat() }, {} },
			{ { image_stat() }, { image_stat({ ino = 74 }) } }, { { image_stat() }, { image_stat({ ctime = { sec = 7, nsec = 9 } }) } },
		}) do stats[#stats + 1] = pair end
		for index, pair in ipairs(stats) do
			local seen = observe({ stats = pair })
			helpers.assert_eq({ seen.version, seen.proxy_used, seen.executable }, { "8.7.0", false }, "stats " .. index)
		end
	end)

	helpers.it("(proxy-probe-curl) falls back to the exact descriptor identity once it settled", function()
		--- An identity owner answering `exact` for the child.
		local function owner(exact, settled)
			local value = {}
			function value:observe_owned_child(pid) value.pid = pid; return exact, exact and IMAGE or nil end
			function value:is_settled() return settled end
			return value
		end
		local EXACT = { format = "linux-fdinfo-v1", inode_decimal = "18446744073709551615" }
		local settled = owner(EXACT, true)
		local capabilities = observe({ stats = false }, settled)
		helpers.assert_eq(settled.pid, 73)
		helpers.assert_eq(capabilities, { version = "8.7.0", proxy_used = true, proxy_negotiate = false, executable = IMAGE,
			executable_observation = "owned-child", executable_identity_exact = EXACT })
		for index, refused in ipairs({ owner(EXACT, false), owner(nil, true) }) do
			local seen = observe({ stats = false }, refused)
			helpers.assert_eq({ seen.proxy_used, seen.executable, seen.executable_identity_exact }, { false }, "owner " .. index)
		end
		local unused = owner(EXACT, true)
		helpers.assert_nil(observe({}, unused).executable_identity_exact)
		helpers.assert_nil(unused.pid, "a readable image needs no descriptor walk")
	end)
end)

return helpers
