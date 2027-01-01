--- tests/unit/core/network/bounds/test_managed_http_worker_outcomes.lua

--- ==============================================================================
--- MODULE: Managed HTTP Worker Transport Outcomes
--- DESCRIPTION:
--- Every way one worker request can be refused, fail to start or end, with the
--- exact answer, log level and cleanup of each, and the transport's own native
--- edges (launcher lookup, spawn, private output file), which
--- test_managed_http_worker.lua replaces.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.network.adapters.managed_http_worker"
local URL = "https://api.test/releases"
local OUTPUT = "/private/tmp/lua_output"
local ROUTE = "# native_http_route kind=direct attempt=1/2"

local function frame(tag, payload) return string.pack(">I4", #payload + 1) .. string.char(tag) .. payload end
local SUCCESS = frame(72, '{"version":1,"status":200,"headers":[["Etag","v1"]]}') .. frame(68, "body")
	.. frame(67, '{"version":1,"success":true,"reason":"complete"}')
local function failure(reason) return frame(67, '{"version":1,"success":false,"reason":"' .. reason .. '"}') end

--- Loads a fresh transport with recorded logs and doubled native owners.
--- @param scenario function fn(worker, logs, owners).
local function with_worker(scenario)
	helpers.with_fresh_modules({ MODULE, "core.logger.engine.logger", "keyboard.adapters.karabiner.lease_helper",
		"core.process.adapters.shell_runner" }, function()
		local logs, logger = {}, helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "info", "warn", "error" }) do
			logger[level] = function(tag, message, ...)
				helpers.assert_eq(tag, MODULE)
				logs[#logs + 1] = { level = level, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		local owners = { lease = {}, shell = {} }
		package.loaded["keyboard.adapters.karabiner.lease_helper"] = owners.lease
		package.loaded["core.process.adapters.shell_runner"] = owners.shell
		scenario(require(MODULE), logs, owners)
	end)
end

--- Runs one request against scripted seams.
--- @param world table Overrides: headers, tmpname, resolve, settled, input_refused, start_refused,
---   terminate_raises, remove, classify, read, callback.
--- @return table world With sent, results, removed, started, terminated and complete().
local function request(worker, world)
	world.results, world.removed, world.started, world.terminated = {}, {}, 0, 0
	worker._resolve = world.resolve or function() return "/launcher" end
	worker._tmpname = world.tmpname or function() return OUTPUT end
	worker._read = world.read or function() return world.output end
	worker._remove = function(path)
		world.removed[#world.removed + 1] = path
		if world.remove then return world.remove(path) end
		return true
	end
	worker._spawn = function(...)
		world.spawned = table.pack(...)
		world.complete = world.spawned[3]
		return {
			isSettled = function() return world.settled == true end,
			set_input = function(input) world.input = input; return world.input_refused ~= true end,
			start = function() world.started = world.started + 1; return world.start_refused ~= true end,
			terminate = function()
				world.terminated = world.terminated + 1
				if world.terminate_raises then error("no such process") end
			end,
		}
	end
	local client = worker.new({ timeout_sec = 7, classify = world.classify or function() return {} end })
	world.sent = table.pack(client.get(URL, world.headers, world.callback
		or function(...) world.results[#world.results + 1] = table.pack(...) end))
	return world
end

--- The levels of the recorded logs, in order.
local function levels(logs)
	local names = {}
	for index, entry in ipairs(logs) do names[index] = entry.level end
	return names
end

helpers.describe("managed_http_worker: construction", function()
	local SECONDS = "the managed HTTP worker transport needs a whole number of seconds"
	local CLASSIFIER = "the managed HTTP worker transport needs the managed-network receipt classifier"
	local function classify() return {} end
	for _, case in ipairs({
		{ "no options", nil, SECONDS },
		{ "text options", "15", SECONDS },
		{ "no budget", { classify = classify }, SECONDS },
		{ "a zero budget", { timeout_sec = 0, classify = classify }, SECONDS },
		{ "a negative budget", { timeout_sec = -1, classify = classify }, SECONDS },
		{ "a float budget", { timeout_sec = 15.0, classify = classify }, SECONDS },
		{ "a text budget", { timeout_sec = "15", classify = classify }, SECONDS },
		{ "a table for a classifier", { timeout_sec = 15, classify = {} }, CLASSIFIER },
	}) do
		helpers.it("refuses " .. case[1] .. " and blames the caller", function()
			with_worker(function(worker)
				local ok, err = pcall(function() local client = worker.new(case[2]); return client end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "test_managed_http_worker_outcomes.lua")
				helpers.assert_eq(err:match(":%d+: (.*)$"), case[3])
			end)
		end)
	end

	helpers.it("takes a one-second budget and refuses a request without a callback", function()
		with_worker(function(worker)
			worker._spawn = function() error("nothing may be spawned") end
			local client = worker.new({ timeout_sec = 1, classify = classify })
			local ok, err = pcall(function() local sent = client.get(URL, nil, nil); return sent end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "test_managed_http_worker_outcomes.lua")
			helpers.assert_eq(err:match(":%d+: (.*)$"), "the managed HTTP worker needs a callback")
		end)
	end)
end)

helpers.describe("managed_http_worker: a refused request", function()
	for _, case in ipairs({
		{ "its own content coding", { headers = { ["ACCEPT-Encoding"] = "br" } },
			": the worker owns the request's content coding" },
		{ "a positional header", { headers = { "text/plain" } }, "request headers must be strings" },
		{ "no launcher", { resolve = function() return nil, "launcher missing" end }, "launcher missing" },
		{ "no private file", { tmpname = function() return nil end }, "nil" },
		{ "an empty private file name", { tmpname = function() return "" end }, "no private output file" },
		{ "a raising file name owner", { tmpname = function() error("unable to generate") end }, "unable to generate" },
	}) do
		helpers.it("spawns nothing over " .. case[1], function()
			with_worker(function(worker, logs)
				local world = request(worker, case[2])
				helpers.assert_eq(world.sent, { false, n = 1 })
				helpers.assert_nil(world.spawned)
				helpers.assert_eq({ world.results, world.removed }, { {}, {} })
				helpers.assert_eq(levels(logs), { "error" })
				helpers.assert_contains(logs[1].text, case[3])
			end)
		end)
	end

	for _, case in ipairs({
		{ "is settled before it starts", { settled = true }, 0, false },
		{ "refuses its input", { input_refused = true }, 0, true },
		{ "refuses to start", { start_refused = true }, 1, true },
		{ "refuses to start and to stop", { start_refused = true, terminate_raises = true }, 1, true },
	}) do
		helpers.it("cleans up after a worker that " .. case[1], function()
			with_worker(function(worker, logs)
				local world = request(worker, case[2])
				helpers.assert_eq(world.sent, { false, n = 1 })
				helpers.assert_eq({ world.started, world.input ~= nil }, { case[3], case[4] })
				helpers.assert_eq({ world.terminated, world.removed }, { 1, { OUTPUT } })
				helpers.assert_eq(levels(logs), { "error" })
				world.output = SUCCESS
				world.complete(0, "", "")
				helpers.assert_eq({ world.results, world.removed }, { {}, { OUTPUT } }, "a late exit is inert")
			end)
		end)
	end
end)

helpers.describe("managed_http_worker: a finished request", function()
	helpers.it("hands the answer over once, and logs no failure", function()
		with_worker(function(worker, logs)
			local world = request(worker, { headers = { Accept = "a" }, output = SUCCESS })
			helpers.assert_eq(world.sent, { true, n = 1 })
			helpers.assert_eq({ world.spawned.n, world.spawned[4], world.spawned[5], world.spawned[6] }, { 6, nil, nil, true })
			helpers.assert_eq({ world.started, world.terminated, world.removed }, { 1, 0, {} })
			world.complete(0, "", ROUTE)
			world.complete(0, "", ROUTE)
			helpers.assert_eq(world.results, { { { ok = true, status = 200, body = "body", headers = { Etag = "v1" } }, n = 1 } })
			helpers.assert_eq(world.removed, { OUTPUT })
			helpers.assert_eq(levels(logs), { "debug" })
		end)
	end)

	helpers.it("answers an output it could not read with the reason, and still removes it", function()
		with_worker(function(worker, logs)
			local classified = 0
			local world = request(worker, { read = function(path) return nil, path .. " is gone" end,
				classify = function() classified = classified + 1; return { kind = "offline" } end })
			world.complete(75, "", nil)
			helpers.assert_eq(world.results, { { { ok = false, status = 0, headers = {},
				error = "the worker output could not be read: " .. OUTPUT .. " is gone" }, n = 1 } })
			helpers.assert_eq(world.removed, { OUTPUT })
			helpers.assert_eq(levels(logs), { "debug", "warn" })
			helpers.assert_contains(logs[2].text, "stages: none reported)")
			helpers.assert_eq(classified, 0, "no receipt, nothing to classify")
		end)
	end)

	for _, case in ipairs({
		-- reason, classifier answer, level of the failure
		{ "offline", { kind = "offline", cause = "disconnected" }, "info", "disconnected" },
		{ "offline", { kind = "error", cause = "disconnected" }, "warn" },
		{ "offline", "offline", "warn" },
		{ "offline", 5, "warn" },
		{ "forged", { kind = "offline" }, "warn" },
	}) do
		helpers.it(string.format("logs %s classified as %s at %s", case[1], helpers.inspect(case[2]), case[3]), function()
			with_worker(function(worker, logs)
				local seen = {}
				local world = request(worker, { output = failure(case[1]), classify = function(...)
					seen[#seen + 1] = table.pack(...)
					return case[2]
				end })
				world.complete(74, "", ROUTE .. "\n")
				local receipt = world.results[1][1].failure_receipt
				helpers.assert_eq(seen, next(receipt) and { { receipt, n = 1 } } or {})
				helpers.assert_eq(levels(logs), { "debug", case[3] })
				helpers.assert_contains(logs[2].text, "route=direct attempt=1/2")
				helpers.assert_contains(logs[2].text, "native " .. case[1])
				if case[4] then helpers.assert_contains(logs[2].text, "cause " .. case[4]) end
			end)
		end)
	end
end)

helpers.describe("managed_http_worker: a finished request whose owners fail", function()
	helpers.it("records a classifier and a callback that raise, and settles all the same", function()
		with_worker(function(worker, logs)
			local world = request(worker, { output = failure("offline"),
				classify = function() error("broken contract") end, callback = function() error("broken caller") end })
			world.complete(74, "", "")
			helpers.assert_eq(levels(logs), { "debug", "error", "warn", "error" })
			helpers.assert_contains(logs[2].text, "broken contract")
			helpers.assert_contains(logs[4].text, "broken caller")
			helpers.assert_eq(world.removed, { OUTPUT })
		end)
	end)

	for _, case in ipairs({
		{ "is refused", function() return nil, "Operation not permitted" end },
		{ "raises", function() error("Operation not permitted") end },
	}) do
		helpers.it("records an output whose removal " .. case[1] .. ", and still answers", function()
			with_worker(function(worker, logs)
				local world = request(worker, { output = SUCCESS, remove = case[2] })
				world.complete(0, "", "")
				helpers.assert_eq(#world.results, 1)
				helpers.assert_eq(levels(logs), { "debug", "error" })
				helpers.assert_contains(logs[2].text, OUTPUT)
				helpers.assert_contains(logs[2].text, "Operation not permitted")
			end)
		end)
	end
end)

helpers.describe("managed_http_worker: stage notes", function()
	for _, case in ipairs({
		{ "", nil }, { 5, nil },
		{ ROUTE, "route=direct attempt=1/2" },
		{ "# native_http_route kind=http attempt=10/12 \r\n", "route=http attempt=10/12" },
		{ "x" .. ROUTE, nil }, { ROUTE .. " https://x", nil },
		{ "# native_http_route kind=Direct attempt=1/2", nil },
		{ "# native_http_proxy_fallback route=direct reason=native_pac_fetch", "proxy_fallback=native_pac_fetch" },
		{ "# native_http_proxy_fallback route=proxy reason=native_pac_fetch", nil },
		{ "\n\n" .. ROUTE .. "\nnoise\n" .. ROUTE, "route=direct attempt=1/2, route=direct attempt=1/2" },
	}) do
		helpers.it("reads " .. helpers.inspect(case[1]), function()
			with_worker(function(worker) helpers.assert_eq(worker.stage_trail(case[1]), case[2]) end)
		end)
	end

	helpers.it("keeps the first eight notes", function()
		with_worker(function(worker)
			local lines, expected = {}, {}
			for index = 1, 9 do
				lines[index] = "# native_http_route kind=http attempt=" .. index .. "/9"
				if index <= 8 then expected[index] = "route=http attempt=" .. index .. "/9" end
			end
			helpers.assert_eq(worker.stage_trail(table.concat(lines, "\n")), table.concat(expected, ", "))
		end)
	end)
end)

helpers.describe("managed_http_worker: its native edges", function()
	helpers.it("asks the launcher owner and the process owner, unchanged", function()
		with_worker(function(worker, _, owners)
			owners.lease.resolve = function(...) return "/launcher", select("#", ...) end
			owners.shell.spawn = function(...) return table.pack(...) end
			helpers.assert_eq(table.pack(worker._resolve()), { "/launcher", 0, n = 2 })
			helpers.assert_eq(worker._spawn("/bin/sh", { "-c" }, nil, nil, nil, true),
				{ "/bin/sh", { "-c" }, nil, nil, nil, true, n = 6 })
			helpers.assert_eq(worker._tmpname, os.tmpname)
			helpers.assert_eq(worker._remove, os.remove)
			helpers.assert_eq(worker.MAXIMUM_OUTPUT_BYTES, 67108864)
			helpers.assert_eq({ worker.FLAG, worker.SCRIPT },
				{ "--managed-http-worker", 'exec "$1" "$2" "$3" "$4" > "$5"' })
		end)
	end)

	helpers.it("reads the output whole up to its bound", function()
		with_worker(function(worker)
			local path = os.tmpname()
			local ok, err = xpcall(function()
				local most_bytes = 6
				for _, case in ipairs({
					{ "", { "", n = 1 } },
					{ "a\r\n\0\255", { "a\r\n\0\255", n = 1 } },
					{ "123456", { "123456", n = 1 } },
					{ "1234567", { nil, "the worker output exceeds its bound", n = 2 } },
				}) do
					local file = assert(io.open(path, "wb"))
					file:write(case[1])
					file:close()
					helpers.assert_eq(table.pack(worker._read(path, most_bytes)), case[2])
				end
			end, debug.traceback)
			os.remove(path)
			if not ok then error(err, 0) end
			local bytes, reason = worker._read(path, 1)
			helpers.assert_nil(bytes)
			helpers.assert_contains(reason, path)
		end)
	end)

	helpers.it("closes the output it read, whatever it held", function()
		with_worker(function(worker)
			local native, closed, modes = io.open, 0, {}
			io.open = function(_, mode)
				modes[#modes + 1] = mode
				return { read = function() return nil end, close = function() closed = closed + 1; return true end }
			end
			local ok, bytes = pcall(worker._read, OUTPUT, 1)
			io.open = native
			helpers.assert_eq({ ok, bytes, closed, modes }, { true, "", 1, { "rb" } })
		end)
	end)
end)

return true
