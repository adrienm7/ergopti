--- _shared/tests/lua/metrics/transfer_ports_contract.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Refusals Contract
--- DESCRIPTION:
--- Plays every way the shared export and import can fail over scripted ports: a
--- child process that reports failure, a disk that refuses a write, a transfer
--- that is not what it claims. Each one is answered once, with its reason, the
--- work folder removed and nothing installed. The real programs are run by
--- transfer_job_contract.lua.
--- ==============================================================================

local M = {}

local DIGEST = ("ab"):rep(32)
local PASSWORD = ("cd"):rep(32)
local DEVICE = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"
local DEVICE_JSON = "work/files/by_device/" .. DEVICE .. "/device.json"

-- Set by register().
local helpers, env, Job, File

--- Ports that record what a job does and answer each child from a list.
--- @param replies table Answers of the successive children: { ok, stdout }.
local function ports_of(replies)
	local seen = { written = {}, runs = {}, removed = {}, log = {}, adopted = 0 }
	local ring = {
		transfer_vault = function() return "vault-line\n" end,
		seal_text = function(text) seen.note = text return "envelope" end,
		open_transfer = function()
			return {
				open_text = function() return File.note(PASSWORD, DIGEST, 7) end,
				adopt = function() seen.adopted = seen.adopted + 1 return true end,
			}
		end,
	}
	local ports = {
		keyring = function() return ring end,
		tool = function(name)
			for _, known in ipairs(Job.TOOLS) do
				if known == name then return "/bin/" .. name end
			end
			error("a script names a program no driver was told to resolve: " .. name)
		end,
		run = function(script, args, on_done)
			seen.runs[#seen.runs + 1] = { script = script, args = args }
			local reply = table.remove(replies, 1)
			on_done(reply[1], reply[2])
		end,
		work_folder = function() return "work" end,
		remove_work = function(path) seen.removed[#seen.removed + 1] = path end,
		write = function(path, text) seen.written[path] = text return true end,
		read = function(path) return seen.written[path] end,
		random = function(count) return ("r"):rep(count) end,
		metrics_dir = function() return "home/metrics//" end,
		devices = function() return { { id = DEVICE, folder = "old/" .. DEVICE, bytes = 12 } } end,
		json = env.json,
		log = function(message) seen.log[#seen.log + 1] = message end,
	}
	return ports, seen, ring
end

--- What a job answers, which it does once.
local function outcome(start, ...)
	local called, result, reason = 0, nil, nil
	local args = { ... }
	args[#args + 1] = function(value, why) called, result, reason = called + 1, value, why end
	start((table.unpack or unpack)(args))
	helpers.assert_eq(called, 1, "a job answers once")
	return result, reason
end

local function packed() return { true, DIGEST .. " 7\n" } end

--- A refused job: its reason, told once, and the work folder gone.
local function refused(seen, result, reason, expected)
	helpers.assert_nil(result, expected)
	helpers.assert_eq(reason, expected)
	helpers.assert_eq(seen.removed, { "work" }, expected)
	helpers.assert_eq(seen.log, { "Statistics transfer refused: " .. expected .. "." })
end

--- Every failure of an export, as a change to the working ports.
local EXPORTS = {
	{ "no-work-folder", function(ports) ports.work_folder = function() return nil end end },
	{ "locked", function(_, ring) ring.transfer_vault = function() return nil, "locked" end end },
	{ "random-failed", function(ports) ports.random = function() return nil end end },
	{ "write-failed", function(ports) ports.write = function(path) return path ~= "work/password" end end },
	{ "write-failed", function(ports) ports.write = function(path) return path ~= "work/header" end end, { packed() } },
	{ "seal-refused", function(_, ring) ring.seal_text = function() return nil, "seal-refused" end end, { packed() } },
	{ "pack-failed", nil, { { false, DIGEST .. " 7\n" } } },
	{ "pack-failed", nil, { { true, "" } } },
	{ "pack-failed", nil, { { true } } },
	{ "pack-failed", nil, { { true, "abcd 7\n" } } },
	{ "publish-failed", nil, { packed(), { false, "" } } },
}

local function export_cases()
	helpers.it("(vault-transfer) names each way an export fails, once, leaving no work folder", function()
		for index, case in ipairs(EXPORTS) do
			local replies = {}
			for _, reply in ipairs(case[3] or {}) do replies[#replies + 1] = reply end
			local ports, seen, ring = ports_of(replies)
			if case[2] then case[2](ports, ring) end
			local result, reason = outcome(Job.new(ports).export, "out")
			if case[1] == "no-work-folder" then
				helpers.assert_nil(result)
				helpers.assert_eq(reason, case[1])
				helpers.assert_eq(#seen.runs, 0)
			else
				refused(seen, result, reason, case[1])
			end
			helpers.assert_eq(#replies, 0, index .. ": every expected child ran")
		end
	end)

	helpers.it("(vault-transfer) packs device folders alone and says how many, with nothing logged", function()
		local ports, seen = ports_of({ packed(), { true, "" } })
		ports.devices = function()
			return { { id = "../away", folder = "x", bytes = 1 }, { id = DEVICE, folder = "old/" .. DEVICE, bytes = 12 } }
		end
		helpers.assert_eq(outcome(Job.new(ports).export, "out"), 1)
		helpers.assert_eq(seen.runs[1].args, { "work", DEVICE, "old/" .. DEVICE, "12" })
		helpers.assert_eq(seen.runs[2].args, { "work", "out" })
		helpers.assert_eq(seen.log, {})
		helpers.assert_eq(seen.removed, { "work" })
		helpers.assert_eq(seen.note, File.note(("72"):rep(32), DIGEST, 7))
	end)

	helpers.it("(vault-transfer) answers once when a child reports twice", function()
		local ports, seen = ports_of({})
		ports.run = function(_, _, on_done) on_done(false, "") on_done(false, "") end
		local result, reason = outcome(Job.new(ports).export, "out")
		refused(seen, result, reason, "pack-failed")
	end)
end

--- The transfer an import works from, as open() returns it.
local function opened_of(ports, seen)
	local job = Job.new(ports)
	seen.written["in"] = File.build_header("vault-line\n", "envelope") .. "payload"
	return job, assert(job.open("in", "code"))
end

--- The children of an import that goes well, the device unpacked as it travelled.
local function imported(seen, device_text, names)
	seen.written[DEVICE_JSON] = device_text
	return { packed(), { true, names or (DEVICE .. "\n") }, { true, "added\n" } }
end

--- Runs an import and returns its answer and what it did.
local function import_with(device_text, change, names)
	local replies = {}
	local ports, seen, ring = ports_of(replies)
	for _, reply in ipairs(imported(seen, device_text, names)) do replies[#replies + 1] = reply end
	local job, opened = opened_of(ports, seen)
	if change then change(ports, ring, replies, opened) end
	local result, reason = outcome(job.import, opened)
	return result, reason, seen, replies
end

local DEVICE_TEXT = '{"host_signature":"old-host"}'

--- Every failure of an import: reason, whether the key was adopted, the change.
local IMPORTS = {
	{ "split-failed", 0, function(_, _, replies) replies[1] = { false, DIGEST .. " 7\n" } end },
	{ "split-failed", 0, function(_, _, replies) replies[1] = { true, "" } end },
	{ "damaged", 0, function(_, _, replies) replies[1] = { true, DIGEST .. " 8\n" } end },
	{ "damaged", 0, function(_, _, replies) replies[1] = { true, ("0"):rep(64) .. " 7\n" } end },
	{ "write-failed", 0, function(ports) ports.write = function() return false end end },
	{ "unpack-failed", 0, function(_, _, replies) replies[2] = { false, DEVICE .. "\n" } end },
	{ "nothing-to-transfer", 0, function(_, _, replies) replies[2] = { true, "" } end },
	{ "nothing-to-transfer", 0, function(_, _, replies) replies[2] = { true } end },
	{ "damaged", 0, function(_, _, replies) replies[2] = { true, "..\n" } end },
	{ "damaged", 0, function(ports) ports.read = function() return nil end end },
	{ "install-failed", 1, function(_, _, replies) replies[3] = { false, "added\n" } end },
	{ "keyring-refused", 0, function(_, _, _, opened) opened.transfer.adopt = function() return nil, "keyring-refused" end end },
}

local function import_cases()
	helpers.it("(vault-transfer) names each way an import fails and installs nothing before the key", function()
		for index, case in ipairs(IMPORTS) do
			local result, reason, seen, replies = import_with(DEVICE_TEXT, case[3])
			refused(seen, result, reason, case[1])
			helpers.assert_eq(seen.adopted, case[2], index .. " " .. case[1])
			if case[1] ~= "install-failed" then helpers.assert_true(#replies > 0, index .. ": the install never ran") end
		end
	end)

	helpers.it("(vault-transfer) installs into by_device and counts what was added and kept", function()
		local result, _, seen = import_with(DEVICE_TEXT, function(_, _, replies)
			replies[3] = { true, "added\nkept\nkept\n" }
		end)
		helpers.assert_eq(result, { added = 1, kept = 2 })
		helpers.assert_eq(seen.runs[1].args, { "work", "in", tostring(#seen.written["in"] - #"payload" + 1) })
		helpers.assert_eq(seen.written["work/password"]:sub(1, 64), PASSWORD)
		helpers.assert_eq(seen.runs[3].args, { "work", "home/metrics/by_device", DEVICE })
		helpers.assert_eq(seen.log, {})
	end)

	helpers.it("(vault-transfer) drops the host claim of an imported device, once", function()
		local cases = {
			[DEVICE_TEXT] = "transferred:old-host",
			['{"host_signature":"transferred:old-host"}'] = "transferred:old-host",
			['{"name":"x"}'] = "transferred:",
			['{"host_signature":5}'] = "transferred:",
		}
		for text, expected in pairs(cases) do
			local _, reason, seen = import_with(text)
			helpers.assert_eq(env.json.decode(seen.written[DEVICE_JSON]).host_signature, expected, text .. " " .. tostring(reason))
		end
	end)

	helpers.it("(vault-transfer) installs no folder under a name that leaves by_device, whatever it holds", function()
		for _, name in ipairs({ "..", "a/../b", ".hidden" }) do
			local result, reason, seen = import_with(DEVICE_TEXT, function(ports)
				local read = ports.read
				ports.read = function(path, count) return read(path, count) or DEVICE_TEXT end
			end, name .. "\n")
			refused(seen, result, reason, "damaged")
			helpers.assert_eq(#seen.runs, 2, name .. ": the install never ran")
		end
	end)

	helpers.it("(vault-transfer) calls a device.json that is no object damaged", function()
		for _, text in ipairs({ "5", "not json" }) do
			local result, reason, seen = import_with(text)
			refused(seen, result, reason, "damaged")
		end
	end)
end

local function open_cases()
	helpers.it("(vault-transfer) says why a file cannot be opened", function()
		local ports, seen, ring = ports_of({})
		local job = Job.new(ports)
		helpers.assert_eq({ job.open("missing", "code") }, { nil, "unreadable" })
		seen.written["in"] = "something else"
		helpers.assert_eq({ job.open("in", "code") }, { nil, "not-a-transfer" })
		seen.written["in"] = File.build_header("vault-line\n", "envelope")
		ring.open_transfer = function() return nil, "wrong-code" end
		helpers.assert_eq({ job.open("in", "code") }, { nil, "wrong-code" })
		ring.open_transfer = function() return { open_text = function() return "not a note" end } end
		helpers.assert_eq({ job.open("in", "code") }, { nil, "damaged" })
	end)

	helpers.it("(vault-transfer) refuses to be built without one of its ports", function()
		for _, name in ipairs({ "keyring", "tool", "run", "work_folder", "remove_work", "write", "read", "random",
			"metrics_dir", "devices", "log" }) do
			local ports = ports_of({})
			ports[name] = nil
			local ok, failure = pcall(Job.new, ports)
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(tostring(failure):find("a transfer job needs the port " .. name, 1, true) ~= nil, name)
		end
	end)
end

--- The format of the header and of the note sealed in it.
local function format_cases()
	helpers.it("(vault-transfer) seals and reads back one note of three exact fields", function()
		local note = File.note(PASSWORD, DIGEST:upper(), 123456789012345)
		helpers.assert_eq(note, PASSWORD .. ":" .. DIGEST .. ":123456789012345")
		helpers.assert_eq(File.parse_note(note), { password = PASSWORD, sha256 = DIGEST, bytes = 123456789012345 })
		for name, text in pairs({
			["short password"] = PASSWORD:sub(2) .. ":" .. DIGEST .. ":1",
			["short digest"] = PASSWORD .. ":" .. DIGEST:sub(2) .. ":1",
			["long size"] = PASSWORD .. ":" .. DIGEST .. ":1234567890123456",
			["no size"] = PASSWORD .. ":" .. DIGEST,
		}) do
			helpers.assert_nil(File.parse_note(text), name)
		end
		helpers.assert_nil(File.parse_note(nil))
	end)

	helpers.it("(vault-transfer) refuses to seal a malformed password or digest", function()
		local cases = {
			{ "password", { 5, DIGEST } }, { "password", { PASSWORD:sub(2), DIGEST } },
			{ "password", { PASSWORD:sub(2) .. "g", DIGEST } },
			{ "digest", { PASSWORD, 5 } }, { "digest", { PASSWORD, DIGEST:sub(2) } },
			{ "digest", { PASSWORD, DIGEST:sub(2) .. "g" } },
		}
		for index, case in ipairs(cases) do
			local ok, failure = pcall(File.note, case[2][1], case[2][2], 1)
			helpers.assert_eq(ok, false, tostring(index))
			helpers.assert_true(tostring(failure):find("a transfer " .. case[1] .. " is 64 hex characters", 1, true) ~= nil,
				index .. " " .. tostring(failure))
		end
	end)

	helpers.it("(vault-transfer) reads a header whole or calls it damaged", function()
		local head = File.build_header("vault-line\n", "envelope")
		local parts = File.parse_header(head .. "payload bytes")
		helpers.assert_eq(parts, { vault_text = "vault-line\n", envelope = "envelope", size = #head })
		for name, text in pairs({
			["last empty line lost"] = head:sub(1, -2),
			["no payload line"] = File.HEADER .. "\nvault-line\n\n",
		}) do
			helpers.assert_eq({ File.parse_header(text) }, { nil, "damaged" }, name)
		end
		helpers.assert_eq({ File.parse_header(nil) }, { nil, "not-a-transfer" })
	end)

	helpers.it("(vault-transfer) names the file and the folders it takes", function()
		helpers.assert_eq(File.EXTENSION, "metrics-transfer")
		helpers.assert_true(File.is_device_folder(("a"):rep(128)))
		helpers.assert_eq(File.is_device_folder(("a"):rep(129)), false)
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { json = { encode, decode } }
function M.register(test_helpers, test_env)
	helpers, env = test_helpers, test_env
	Job = require("metrics.engine.transfer.transfer_job")
	File = require("metrics.engine.transfer.transfer_file")
	helpers.describe("statistics transfer refusals (vault-transfer)", function()
		export_cases()
		import_cases()
		open_cases()
		format_cases()
	end)
end

return M
