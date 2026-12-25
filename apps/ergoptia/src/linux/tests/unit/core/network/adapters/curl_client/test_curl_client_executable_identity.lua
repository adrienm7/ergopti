--- tests/unit/core/network/adapters/curl_client/test_curl_client_executable_identity.lua

--- ==============================================================================
--- MODULE: Curl Client Executable Identity
--- DESCRIPTION:
--- Curl may only be asked whether it used the proxy when the file about to run is
--- the very one that was probed. One differing fact must drop that question and
--- nothing else: the request itself still runs.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
package.loaded["tests.support.core.network.curl_client_ports"] = nil
local Fixture = require("tests.support.core.network.http_client_curl_fixture")
local Ports = require("tests.support.core.network.curl_client_ports")
local helpers = Fixture.helpers

local URL = "https://api.example/v1"
local SAFE = 9007199254740991

--- @return table The facts one probe recorded.
local function identity()
	return { device = 1, inode = 2, size = 3, mtime_sec = 4, mtime_nsec = 5, ctime_sec = 6, ctime_nsec = 7 }
end

--- @return table The same facts as the file system answers them.
local function file()
	return { dev = 1, ino = 2, size = 3, mtime = { sec = 4, nsec = 5 }, ctime = { sec = 6, nsec = 7 } }
end

--- Sends one request and tells whether curl was asked for its proxy use.
--- @param recorded table|nil
--- @param stat function|nil Native fs_stat, nil for a binding without it.
--- @param options table|nil
--- @return boolean asked
--- @return table state
local function asks(recorded, stat, options)
	local client, state = Ports.client({ hook = function(fake) fake.fs_stat = stat end })
	local request = { method = "GET", buffered = true, timeout_ms = 1000, proxy_selection = { mode = "direct" },
		curl_executable = "/opt/curl", curl_executable_identity = recorded, proxy_metrics_available = true }
	for key, value in pairs(options or {}) do if value == "<absent>" then request[key] = nil else request[key] = value end end
	helpers.assert_true(client.dispatch_owned(URL, {}, nil, request, nil, function() end).started, "the request itself runs")
	return table.concat(state.options.args, " "):find("%{proxy_used}", 1, true) ~= nil, state
end

helpers.describe("curl client: probed executable", function()
	helpers.it("curl-executable: the same file is asked", function()
		local asked, state = asks(identity(), function(path) helpers.assert_eq(path, "/opt/curl"); return file() end)
		helpers.assert_true(asked)
		helpers.assert_eq(Ports.count(state, "fs_stat"), 1)
	end)

	for _, field in ipairs({ "device", "inode", "size", "mtime_sec", "mtime_nsec", "ctime_sec", "ctime_nsec" }) do
		helpers.it("curl-executable: another " .. field .. " is another file", function()
			local recorded = identity()
			recorded[field] = recorded[field] + 1
			helpers.assert_eq(asks(recorded, file), false)
		end)
		helpers.it("curl-executable: a malformed " .. field .. " proves nothing", function()
			-- The same malformed fact on both sides must not count as a match.
			for _, value in ipairs({ -1, SAFE + 1, 1.5, "2" }) do
				local recorded, stat = identity(), file()
				recorded[field] = value
				local facts = { device = { stat, "dev" }, inode = { stat, "ino" }, size = { stat, "size" }, mtime_sec = { stat.mtime, "sec" },
					mtime_nsec = { stat.mtime, "nsec" }, ctime_sec = { stat.ctime, "sec" }, ctime_nsec = { stat.ctime, "nsec" } }
				facts[field][1][facts[field][2]] = value
				local asked, state = asks(recorded, function() return stat end)
				helpers.assert_eq({ asked, Ports.count(state, "fs_stat") }, { false, 0 }, tostring(value))
				helpers.assert_eq(asks(identity(), function() return stat end), false, "nor does a malformed answer")
			end
		end)
	end

	helpers.it("curl-executable: the bounds of each fact are accepted", function()
		for _, case in ipairs({ { 0, 0 }, { SAFE, 999999999 } }) do
			local whole, part = case[1], case[2]
			helpers.assert_true(asks({ device = whole, inode = whole, size = whole, mtime_sec = whole, mtime_nsec = part, ctime_sec = whole, ctime_nsec = part },
				function() return { dev = whole, ino = whole, size = whole, mtime = { sec = whole, nsec = part }, ctime = { sec = whole, nsec = part } } end))
		end
		for _, field in ipairs({ "mtime", "ctime" }) do
			local recorded, stat = identity(), file()
			recorded[field .. "_nsec"], stat[field].nsec = 1000000000, 1000000000
			helpers.assert_eq(asks(recorded, function() return stat end), false, "a full second is no nanosecond part")
		end
	end)
end)

helpers.describe("curl client: executable that cannot be compared", function()
	for _, case in ipairs({
		{ name = "no fs_stat" },
		{ name = "a raising fs_stat", stat = function() error("EIO") end },
		{ name = "no file", stat = function() return nil, "ENOENT" end },
		{ name = "facts with an error", stat = function() return file(), "EIO" end },
		{ name = "facts with a status", stat = function() return file(), nil, "EIO" end },
		{ name = "facts without mtime", stat = function() local stat = file(); stat.mtime = nil; return stat end },
		{ name = "facts without ctime", stat = function() local stat = file(); stat.ctime = nil; return stat end },
		{ name = "an answer that is no table", stat = function() return "file" end },
	}) do
		helpers.it("curl-executable: " .. case.name .. " drops the question", function()
			helpers.assert_eq(asks(identity(), case.stat), false)
		end)
	end

	for _, case in ipairs({
		{ name = "no recorded identity", options = { curl_executable_identity = "<absent>" } },
		{ name = "no recorded path", options = { curl_executable = "<absent>" } },
		{ name = "no request for it", options = { proxy_metrics_available = false } },
		{ name = "a truthy request for it", options = { proxy_metrics_available = "yes" } },
	}) do
		helpers.it("curl-executable: " .. case.name .. " looks at no file", function()
			local asked, state = asks(identity(), file, case.options)
			helpers.assert_eq({ asked, Ports.count(state, "fs_stat") }, { false, 0 })
		end)
	end

	helpers.it("curl-executable: a plain request is checked the same way", function()
		for _, case in ipairs({ { stat = file, asked = true }, { stat = function() error("EIO") end, asked = false } }) do
			local client, state = Ports.client({ hook = function(fake) fake.fs_stat = case.stat end })
			client.get(URL, {}, { proxy_selection = { mode = "direct" }, curl_executable = "/opt/curl",
				curl_executable_identity = identity(), proxy_metrics_available = true }, function() end)
			helpers.assert_eq(table.concat(state.options.args, " "):find("%{proxy_used}", 1, true) ~= nil, case.asked)
			helpers.assert_eq(state.command, "/opt/curl")
		end
	end)
end)

helpers.describe("curl client: exact executable", function()
	--- @param config table|nil
	--- @param change table|nil
	--- @return table h
	local function start(config, change)
		local h = { results = {}, notices = {} }
		h.client, h.state = Fixture.exact_core_client(config)
		local options = Fixture.exact_options("default")
		options.on_native_terminal = function(result) h.notices[#h.notices + 1] = result end
		for key, value in pairs(change or {}) do options[key] = value end
		h.operation = h.client.dispatch_owned(URL, {}, nil, options, nil, function(result) h.results[#h.results + 1] = result end)
		return h
	end

	helpers.it("curl-exact-executable: only the same inode is asked", function()
		for _, case in ipairs({ { asked = true }, { inode = "9223372036855093010", asked = false }, { metrics = false, asked = false } }) do
			local h = start(nil, { curl_executable_identity_exact = Fixture.ExactPorts.identity(case.inode), proxy_metrics_available = case.metrics })
			if case.metrics == nil then helpers.assert_true(h.operation.started) end
			helpers.assert_eq(Fixture.native_write_out(h.state):find("%{proxy_used}", 1, true) ~= nil, case.asked and case.metrics == nil)
			helpers.assert_eq(#h.state.fd_state.opens > 0, case.metrics == nil, "no question, no file opened")
			for _, descriptor in pairs(h.state.fd_state.descriptors) do helpers.assert_eq(descriptor.open, false) end
		end
	end)

	helpers.it("curl-exact-executable: it replaces a plain request, which is composed once more", function()
		local client, state = Fixture.exact_core_client()
		client.get(URL, {}, { owner = "default" }, function() end)
		local operation = client.dispatch_owned(URL, {}, nil, Fixture.exact_options("default"), nil, function() end)
		helpers.assert_true(operation.started)
		helpers.assert_eq(state.kills[1], { pid = -4321, signal = "sigterm" })
		helpers.assert_contains(Fixture.native_write_out(state), "%{proxy_used}")
	end)

	helpers.it("curl-exact-executable: a failed observer starts nothing and keeps nothing", function()
		local h = start({ constructor_throw = true })
		helpers.assert_eq({ h.operation.started, h.operation:is_settled(), #h.state.requests }, { false, true, 0 })
		helpers.assert_eq(h.results, { { ok = false, status = 0, body = "", error = "curl exact identity observation failed" } })
	end)

	helpers.it("curl-exact-executable: a file that may still be open keeps the owner", function()
		local h = start({ identity = { fail_method = "fs_close", fail_shape = "nil" } })
		helpers.assert_eq({ h.operation.started, h.operation:is_settled(), #h.state.requests, #h.results }, { false, false, 0, 0 })
		helpers.assert_eq(h.notices, { { ok = false, status = 0, body = "", error = "curl exact identity retirement unavailable" } })
		helpers.assert_true(h.client.isActive())
		helpers.assert_eq(h.state.timer.closing, false, "its cleanup is still polled")
		helpers.assert_eq(h.client.isActive("other"), false)
		helpers.assert_eq(h.client.cancel(), false)
		local answer
		helpers.assert_eq(h.client.get(URL, {}, { owner = "default" }, function(result) answer = result end), false)
		helpers.assert_eq(answer.error, "previous request cleanup pending")
	end)

	helpers.it("curl-exact-executable: cancelling while the file is read starts nothing", function()
		local h, client
		h = { results = {} }
		client, h.state = Fixture.exact_core_client({ identity = { hook = function(method)
			if method == "fs_read" and not h.cancelled then h.cancelled = true; h.answer = client.cancel("default") end
		end } })
		local operation = client.dispatch_owned(URL, {}, nil, Fixture.exact_options("default"), nil, function(result) h.results[#h.results + 1] = result end)
		helpers.assert_eq({ h.cancelled, h.answer }, { true, false })
		helpers.assert_eq({ operation.started, operation:is_settled(), #h.state.requests, #h.results }, { false, true, 0, 0 })
		helpers.assert_eq({ client.isActive("default"), client.cancel("default") }, { false, true })
	end)
end)
