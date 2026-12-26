--- tests/unit/metrics/settings/test_connectivity_probes.lua

--- ==============================================================================
--- MODULE: Connectivity Probes Of The Daemon (Linux)
--- DESCRIPTION:
--- What the daemon asks the system to record connectivity: the name lookup, the
--- tunnel interfaces it reads, when it stops asking and what it logs once.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

local FRESH = { "metrics.engine.system.network_metrics" }

--- The daemon's ports over in-memory sysfs files and a recorded resolver.
local function daemon(spec, body)
	local asked, files, rows = {}, spec.files or {}, {}
	local uv = { getaddrinfo = function(host, service, hints, callback)
		asked[#asked + 1] = { host = host, service = service, hints = hints, callback = callback }
		if spec.refuse then return nil, "EAI_MEMORY" end
		return true
	end }
	local directory = { entries = function(path)
		asked.listed = path
		return spec.entries
	end }
	World.with({ luv = uv, ["core.fs.engine.native_directory"] = directory,
		["core.logger.engine.monotonic"] = { now_ms = function() return spec.now or 0 end } }, FRESH, function(lines)
		local open = io.open
		io.open = function(path, mode)
			if path:sub(1, 15) ~= "/sys/class/net/" then return open(path, mode) end
			-- The C library refuses a mode that opens nothing.
			if not mode or not mode:match("^r") then return nil, "invalid argument" end
			local content = files[path]
			if content == nil then return nil end
			return { read = function(_, format)
				H.assert_eq(format, "*l")
				return content
			end, close = function() files.closed = (files.closed or 0) + 1 end }
		end
		local ok, failure = pcall(body, require("metrics.engine.system.network_metrics"),
			{ asked = asked, rows = rows, files = files, lines = lines,
				record = function(kind, fields) rows[#rows + 1] = { kind = kind, adapter = fields.adapter } end })
		io.open = open
		if not ok then error(failure, 0) end
	end)
end

H.describe("connectivity probes of the daemon", function()
	H.it("asks the resolver for the probe host and reads the tunnels of the system (net-start)", function()
		daemon({ entries = { { name = "lo" }, { name = "tun0" } }, files = {
			["/sys/class/net/tun0/type"] = "65534", ["/sys/class/net/tun0/flags"] = "0x1091",
		} }, function(Network, W)
			local sampler = Network.start(W.record)
			H.assert_contains(World.said(W.lines, "info"), "Connectivity transitions are recorded")
			sampler.tick()
			H.assert_eq(W.asked.listed, "/sys/class/net")
			H.assert_eq(W.rows, { { kind = "vpn_connected", adapter = "vpn" } })
			H.assert_eq(W.files.closed, 2, "each file read is closed")
			H.assert_eq(W.asked[1].host, "dns.msftncsi.com")
			H.assert_nil(W.asked[1].service)
			H.assert_eq(W.asked[1].hints, { socktype = "stream" })
			W.asked[1].callback("EAI_NONAME: unknown", nil)
			H.assert_eq(W.rows[2], { kind = "internet_down" })
		end)
	end)

	H.it("a missing interface file is no tunnel (net-unreadable)", function()
		daemon({ entries = { { name = "gone" } } }, function(Network, W)
			Network.start(W.record).tick()
			H.assert_eq(W.rows, {})
		end)
	end)

	H.it("an empty answer of the resolver is an outage (net-empty)", function()
		daemon({ entries = {} }, function(Network, W)
			Network.start(W.record).tick()
			H.assert_eq(Network.classify_lookup(nil, {}), "down")
			H.assert_eq(Network.classify_lookup(nil, nil), "down")
			H.assert_eq(Network.classify_lookup("EAI_FAIL: x"), "down")
			H.assert_eq(Network.classify_lookup("EAI_NODATA: x"), "down")
			H.assert_eq(Network.classify_lookup("x EAI_FAIL"), "unknown")
			W.asked[1].callback(nil, {})
			H.assert_eq(W.rows, { { kind = "internet_down" } })
		end)
	end)

	H.it("an interface without readable flags or kind is skipped (net-partial)", function()
		daemon({}, function(Network)
			local function list() return { { name = "a" }, { name = "b" } } end
			local files = { ["/r/a/type"] = "65534", ["/r/b/flags"] = "0x1" }
			H.assert_eq(Network.vpn_status("/r", list, function(path) return files[path] end), "down")
			files["/r/a/flags"] = "0x1"
			H.assert_eq(Network.vpn_status("/r", list, function(path) return files[path] end), "up")
		end)
	end)

	H.it("a sampler needs both probes (net-ports)", function()
		daemon({}, function(Network)
			local probe = function() end
			for _, opts in ipairs({ false, { lookup = probe }, { vpn = probe } }) do
				local ok, why = pcall(Network.new, opts or nil)
				H.assert_eq(ok, false)
				H.assert_contains(tostring(why), "needs a lookup and a VPN probe")
			end
		end)
	end)

	H.it("a throwing recorder is logged, not raised (net-record-error)", function()
		daemon({ entries = {} }, function(Network, W)
			local sampler = Network.start(function() error("store gone") end)
			sampler.tick()
			W.asked[1].callback("EAI_FAIL: x")
			H.assert_contains(World.said(W.lines, "error"), "Connectivity: ")
			H.assert_contains(World.said(W.lines, "error"), "store gone")
		end)
	end)
end)

H.describe("connectivity probes of the daemon, continued", function()
	H.it("a broken start stops the recording with one line (net-disabled)", function()
		daemon({}, function(Network, W)
			local starts = 0
			Network.start = function() starts = starts + 1; error("no luv") end
			Network.daemon_tick(W.record, true)
			Network.daemon_tick(W.record, true)
			H.assert_eq(starts, 1)
			local _, count = World.said(W.lines, "error"):gsub("no longer recorded", "")
			H.assert_eq(count, 1)
			H.assert_contains(World.said(W.lines, "error"), "no luv")
			Network._reset()
			Network.daemon_tick(W.record, true)
			H.assert_eq(starts, 2)
		end)
	end)

	H.it("only a true answer collects (net-consent)", function()
		daemon({}, function(Network, W)
			local starts = 0
			Network.start = function() starts = starts + 1; return { tick = function() end } end
			Network.daemon_tick(W.record, "yes")
			H.assert_eq(starts, 0)
		end)
	end)

	H.it("a reset forgets the running sampler (net-reset)", function()
		daemon({}, function(Network, W)
			local starts = 0
			Network.start = function() starts = starts + 1; return { tick = function() end } end
			Network.daemon_tick(W.record, true)
			Network._reset()
			Network.daemon_tick(W.record, true)
			H.assert_eq(starts, 2)
		end)
	end)
end)
