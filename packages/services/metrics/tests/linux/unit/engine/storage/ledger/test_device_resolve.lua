--- tests/unit/metrics/engine/storage/ledger/test_device_resolve.lua

--- ==============================================================================
--- MODULE: Device Ledger Identity Source Tests (Linux)
--- DESCRIPTION:
--- Answers for what this computer's identity is made from: the machine id and
--- its fallback, the kernel release, random bytes, and whether the store already
--- recorded the hostname before the ledger existed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")

local MACHINE, DBUS = "/etc/machine-id", "/var/lib/dbus/machine-id"
local RELEASE, RANDOM = "/proc/sys/kernel/osrelease", "/dev/urandom"

--- A system file of the fixture: what one read of it answers.
local function handle_over(content, closed, path)
	return {
		read = function(_, format)
			if type(format) == "number" then return content:sub(1, format) end
			assert(format == "*l", "one line is read")
			if content == "" then return nil end
			return content:match("^([^\n]*)")
		end,
		close = function() closed[#closed + 1] = path end,
	}
end

--- Resolves over scripted system files and answers what resolve_identity was given.
local function resolved(files, body, answer)
	local given, closed = nil, {}
	local ledger = {
		native_ports = function() return { list = "list port", read = "read port" } end,
		resolve_identity = function(options)
			given = options
			if answer then return answer[1], answer[2] end
			return { device_id = "d" }, true
		end,
	}
	local open = io.open
	io.open = function(path, mode)
		assert(mode == "rb", "system files are read as bytes")
		if files[path] == nil then return nil, "absent" end
		return handle_over(files[path], closed, path)
	end
	local ok, failure = pcall(function()
		Isolated.with("metrics.engine.journal.device_ledger", {
			["metrics.engine.ledger"] = ledger,
			["settings.engine.paths"] = { config = function(name) return "/config/" .. name end },
		}, function(DeviceLedger)
			local result = DeviceLedger.resolve("box", files.metrics_dir)
			body(given, result, closed, DeviceLedger)
		end)
	end)
	io.open = open
	if not ok then error(failure, 0) end
end

helpers.describe("device ledger: what an identity is made from", function()
	helpers.it("takes the machine id without its blanks, the kernel release and the kernel name", function()
		resolved({ [MACHINE] = " abc 123 \nsecond", [RELEASE] = "6.8.0\n" }, function(given, identity, closed)
			helpers.assert_eq(given.host_signature, "abc123")
			helpers.assert_eq(given.os_version, "6.8.0")
			helpers.assert_eq(given.hostname, "box")
			helpers.assert_eq(given.metrics_dir, "/config/metrics")
			helpers.assert_eq(given.list, "list port")
			helpers.assert_eq(given.read, "read port")
			helpers.assert_true(given.now_ts:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d%.000$") ~= nil, given.now_ts)
			helpers.assert_eq(identity, { device_id = "d" })
			helpers.assert_eq(closed, { MACHINE, RELEASE })
		end)
	end)

	helpers.it("falls back to the D-Bus machine id, and has none when both are blank or absent", function()
		resolved({ [MACHINE] = "  \n", [DBUS] = "def\n", metrics_dir = "/given" }, function(given)
			helpers.assert_eq(given.host_signature, "def")
			helpers.assert_eq(given.metrics_dir, "/given")
			helpers.assert_eq(given.os_version, "")
		end)
		resolved({ [MACHINE] = "" }, function(given)
			helpers.assert_eq(given.host_signature, nil)
		end)
	end)

	helpers.it("gives the refusal back as text", function()
		resolved({}, function(_, result) helpers.assert_eq(result, "no identity here") end, { nil, "no identity here" })
	end)

	helpers.it("draws random bytes from the system, or answers none", function()
		local files = { [RANDOM] = string.rep("r", 40) }
		resolved(files, function(given, _, closed)
			helpers.assert_eq(given.random_bytes(16), string.rep("r", 16))
			helpers.assert_eq(closed, { RANDOM })
			files[RANDOM] = nil
			helpers.assert_eq(given.random_bytes(16), nil)
		end)
	end)

	for _, case in ipairs({ { "rows of that device", { "1" }, true }, { "no row", { "0" }, false },
		{ "an empty answer", {}, false }, { "a refused query", nil, false } }) do
		helpers.it("knows the hostname was recorded before the ledger: " .. case[1], function()
			resolved({}, function(given, _, _, DeviceLedger)
				local asked
				DeviceLedger.reset({ query_rows = function(sql) asked = sql return case[2] end })
				helpers.assert_eq(given.legacy_registered("linux-o'box"), case[3])
				helpers.assert_eq(asked, "SELECT count(*) FROM devices WHERE device_id='linux-o''box';")
			end)
		end)
	end

	helpers.it("asks the store which id it holds this machine's rows under", function()
		resolved({}, function(given, _, _, DeviceLedger)
			local asked, answer = nil, { "id-a" }
			DeviceLedger.reset({ query_rows = function(sql) asked = sql return answer end })
			helpers.assert_eq(given.recorded_id("a'b"), "id-a")
			helpers.assert_eq(asked, "SELECT device_id FROM devices WHERE os='linux' AND host_signature='a''b' "
				.. "ORDER BY created_at, device_id LIMIT 1;")
			answer = {}
			helpers.assert_nil(given.recorded_id("a"))
			answer = nil
			helpers.assert_nil(given.recorded_id("a"))
		end)
	end)
end)
