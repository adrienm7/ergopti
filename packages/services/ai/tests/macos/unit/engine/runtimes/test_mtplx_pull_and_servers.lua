--- tests/unit/ai/engine/runtimes/test_mtplx_pull_and_servers.lua

--- ==============================================================================
--- MODULE: MTPLX Pulls and Servers (macOS)
--- DESCRIPTION:
--- runtimes/mtplx over a fake host: the shared pull job of a pack with its
--- progress and failure message, which listed model makes a server ready, the
--- ports it takes, and the bookkeeping of the servers it owns.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Fixture = require("tests.support.ai.agt_runtime_host_fixture")
local Json = require("core.text.engine.json")

local REPO = "org/pack"
local LISTING = '{"data":[{"id":"m1","owned_by":"mtplx"}]}'

--- Installs the runtime (and the pack's marker when asked).
local function installed(world, with_pack)
	world.host.files["/drv/.venv-mtplx/bin/mtplx"] = "file"
	world.host.files["/drv/.venv-mtplx/.last_sync_hash"] = "file"
	if with_pack then
		world.host.files[world.Mtplx.model_dir() .. "/org--pack/" .. world.Mtplx.config().installed_marker] = "file"
	end
end

--- Starts a pull and records progress and outcomes.
local function pull(world, options)
	local record = { progress = {}, outcomes = {} }
	record.started = world.Mtplx.pull(REPO,
		function(percent) record.progress[#record.progress + 1] = percent end,
		function(ok, err) record.outcomes[#record.outcomes + 1] = { ok = ok, err = err } end, options)
	return record
end

--- Starts a server and records every outcome.
local function start(world, options)
	local outcomes = {}
	local started = world.Mtplx.start(REPO, function(ok, reason, session)
		outcomes[#outcomes + 1] = { ok = ok, reason = reason, session = session }
	end, options)
	return outcomes, started
end

--- Lets the latest server become ready on `port`.
local function ready(world, port)
	world.host.answers["http://127.0.0.1:" .. port .. "/v1/models"] = { 200, LISTING }
	world.host.timers[#world.host.timers].fn()
end

helpers.describe("MTPLX pull progress lines", function()
	helpers.it("reads a whole percentage capped at 100, or the event alone", function()
		Fixture.with(function(world)
			local function parse(line)
				local percent, event = world.Mtplx.parse_progress(line)
				return tostring(percent) .. " " .. tostring(event)
			end
			local function progress(size, total)
				return Json.encode({ event = "progress", size_bytes = size, total_bytes = total })
			end
			helpers.assert_eq(parse(progress(1, 3)), "33 progress")
			helpers.assert_eq(parse(progress("50", "200")), "25 progress")
			helpers.assert_eq(parse(progress(300, 200)), "100 progress")
			helpers.assert_eq(parse(progress(1, 0)), "nil progress")
			helpers.assert_eq(parse('{"event":"progress","total_bytes":9}'), "nil progress")
			helpers.assert_eq(parse('{"event":"progress","size_bytes":9}'), "nil progress")
			helpers.assert_eq(parse('{"event":"start","size_bytes":1,"total_bytes":2}'), "nil start")
			helpers.assert_eq(parse('{"event":4}'), "nil nil")
			helpers.assert_eq(parse("{ broken"), "nil nil")
			helpers.assert_eq(parse(' {"event":"start"}'), "nil nil")
			helpers.assert_eq(parse(4), "nil nil")
		end)
	end)
end)

helpers.describe("MTPLX pack pull", function()
	helpers.it("refuses a bad id, a missing runtime or a missing model folder", function()
		Fixture.with(function(world)
			local record = pull(world)
			helpers.assert_eq(record.started, false)
			helpers.assert_eq(record.outcomes[1].ok, false)
			helpers.assert_eq(record.outcomes[1].err, "unavailable")
			installed(world)
			helpers.assert_eq(world.Mtplx.pull("bad id"), false)
			world.host.env.HOME = nil
			helpers.assert_eq(pull(world).started, false)
			helpers.assert_eq(#world.host.spawned, 0)
		end)
	end)

	helpers.it("pulls into its own folder without telemetry, sharing one job", function()
		Fixture.with(function(world)
			installed(world)
			local first = pull(world, { prelude = "export P=1" })
			helpers.assert_eq(first.started, true)
			local spec = world.host.spawned[1].spec
			helpers.assert_eq(spec.command, "/drv/.venv-mtplx/bin/mtplx")
			helpers.assert_eq(table.concat(spec.arguments, "|"),
				"pull|org/pack|--cache-dir|" .. world.Mtplx.model_dir() .. "|--progress-json")
			helpers.assert_eq(spec.environment.HF_HUB_DISABLE_TELEMETRY, "1")
			helpers.assert_eq(spec.prelude, "export P=1")
			helpers.assert_eq(spec.label, "MTPLX pull org/pack")
			helpers.assert_eq(world.Mtplx.is_pulling(REPO), true)
			helpers.assert_nil(world.Mtplx.pull_percent(REPO))
			local second = pull(world)
			helpers.assert_eq(second.started, true)
			helpers.assert_eq(#world.host.spawned, 1)

			local line = world.host.spawned[1].on_line
			line('{"event":"progress","size_bytes":1,"total_bytes":4}')
			line('{"event":"progress","size_bytes":1,"total_bytes":4}')
			line('{"event":"progress","size_bytes":2,"total_bytes":4}')
			helpers.assert_eq(table.concat(first.progress, ","), "25,50", "each new percentage once")
			helpers.assert_eq(world.Mtplx.pull_percent(REPO), 50)

			installed(world, true)
			world.host.spawned[1].on_exit(0)
			world.host.spawned[1].on_exit(1)
			helpers.assert_eq(#first.outcomes, 1)
			helpers.assert_eq(first.outcomes[1].ok, true)
			helpers.assert_eq(second.outcomes[1].ok, true)
			helpers.assert_eq(world.Mtplx.is_pulling(REPO), false)
			helpers.assert_true(LogFixture.find(world.logs, "success", "pack org/pack is pulled") ~= nil)
		end)
	end)
end)

helpers.describe("MTPLX pack pull failures", function()
	helpers.it("fails with the exit status when the pack is still incomplete", function()
		Fixture.with(function(world)
			installed(world)
			local record = pull(world)
			world.host.spawned[1].on_exit(0)
			helpers.assert_eq(record.outcomes[1].ok, false)
			helpers.assert_eq(record.outcomes[1].err, "exit 0")
		end)
	end)

	helpers.it("fails with the message the pull printed", function()
		for _, case in ipairs({
			{ line = '{"event":"failed","message":"gated repo"}', err = "gated repo" },
			{ line = '{"event":"failed"}', err = "failed" },
		}) do
			Fixture.with(function(world)
				installed(world, true)
				local record = pull(world)
				world.host.spawned[1].on_line(case.line)
				world.host.spawned[1].on_exit(2)
				helpers.assert_eq(record.outcomes[1].ok, false)
				helpers.assert_eq(record.outcomes[1].err, case.err)
				helpers.assert_true(LogFixture.find(world.logs, "error",
					"org/pack failed (exit 2): " .. case.err) ~= nil)
			end)
		end
	end)

	helpers.it("survives raising or absent callbacks", function()
		Fixture.with(function(world)
			installed(world)
			local Mtplx = world.Mtplx
			Mtplx.pull(REPO, function() error("progress bug") end, function() error("done bug") end)
			Mtplx.pull(REPO)
			local record = pull(world)
			world.host.spawned[1].on_line('{"event":"progress","size_bytes":1,"total_bytes":2}')
			helpers.assert_eq(Mtplx.pull_percent(REPO), 50)
			world.host.spawned[1].on_exit(1)
			helpers.assert_eq(#record.outcomes, 1)
		end)
	end)

	helpers.it("reports a pull that did not start and forgets it", function()
		Fixture.with(function(world)
			installed(world)
			world.host.spawn_error = "exec denied"
			local record = pull(world)
			helpers.assert_eq(record.started, false)
			helpers.assert_eq(record.outcomes[1].err, "exec denied")
			helpers.assert_eq(world.Mtplx.is_pulling(REPO), false)
			helpers.assert_true(LogFixture.find(world.logs, "error", "did not start: exec denied") ~= nil)
		end)
	end)

	helpers.it("refuses a configured argument it has no value for", function()
		Fixture.with(function(world)
			installed(world)
			local config = world.Mtplx.config()
			config.pull_arguments = { "pull", "{token}" }
			local ok, err = pcall(world.Mtplx.pull, REPO)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("no value for {token}", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("MTPLX listing and ports", function()
	helpers.it("names the first chat model MTPLX owns", function()
		Fixture.with(function(world)
			local function listed(data) return world.Mtplx.listed_model(Json.encode({ data = data })) end
			helpers.assert_eq(listed({ 4, { id = "other", owned_by = "mlx" }, { id = 7, owned_by = "mtplx" },
				{ id = "embed", owned_by = "mtplx", capability = "embedding" },
				{ id = "chat", owned_by = "mtplx", capability = "chat" } }), "chat")
			helpers.assert_eq(listed({ { id = "plain", owned_by = "mtplx" }, { id = "second", owned_by = "mtplx" } }),
				"plain")
			for _, body in ipairs({ "garbage", "4", '{"data":4}', '{}' }) do
				helpers.assert_nil(world.Mtplx.listed_model(body), body)
			end
			helpers.assert_nil(world.Mtplx.listed_model(nil))
		end)
	end)

	helpers.it("tries each port of the range once, the last included", function()
		Fixture.with(function(world)
			local config = world.Mtplx.config()
			for port = config.port_range.first, config.port_range.last - 1 do
				world.host.answers["http://127.0.0.1:" .. port .. "/v1/models"] = { 404, "" }
			end
			local found
			world.Mtplx.find_free_port(function(port) found = port end)
			helpers.assert_eq(found, config.port_range.last)
			world.host.answers["http://127.0.0.1:" .. config.port_range.last .. "/v1/models"] = { 200, "" }
			world.host.probed = {}
			world.Mtplx.find_free_port(function(port) found = port end)
			helpers.assert_nil(found)
			helpers.assert_eq(#world.host.probed, config.port_range.last - config.port_range.first + 1)
		end)
	end)
end)

helpers.describe("MTPLX servers", function()
	helpers.it("refuses an unsupported Mac, a missing runtime and a missing pack", function()
		for _, case in ipairs({
			{ setup = function(world) world.host.arch_value = "x86_64" end, reason = "unsupported" },
			{ setup = function() end, reason = "runtime_missing" },
			{ setup = function(world) installed(world) end, reason = "model_missing" },
		}) do
			Fixture.with(function(world)
				case.setup(world)
				local outcomes, started = start(world)
				helpers.assert_eq(started, false)
				helpers.assert_eq(outcomes[1].ok, false)
				helpers.assert_eq(outcomes[1].reason, case.reason)
				helpers.assert_eq(world.Mtplx.start(REPO), false)
				helpers.assert_true(LogFixture.find(world.logs, "error",
					"org/pack did not start: " .. case.reason) ~= nil)
			end)
		end
	end)

	helpers.it("reports a range with no free port", function()
		Fixture.with(function(world)
			installed(world, true)
			for port = 3470, 3479 do
				world.host.answers["http://127.0.0.1:" .. port .. "/v1/models"] = { 200, "" }
			end
			local outcomes = start(world)
			helpers.assert_eq(outcomes[1].reason, "no_free_port")
			helpers.assert_eq(#world.host.spawned, 0)
		end)
	end)
end)

helpers.describe("MTPLX servers owned", function()
	helpers.it("lists a server from its start until its process exits", function()
		Fixture.with(function(world)
			installed(world, true)
			local Mtplx = world.Mtplx
			local outcomes = start(world)
			local starting = Mtplx.servers()
			helpers.assert_eq(starting[1].port, 3470)
			helpers.assert_eq(starting[1].state, "starting")
			helpers.assert_eq(#outcomes, 0)
			ready(world, 3470)
			local session = outcomes[1].session
			helpers.assert_eq(session.model_id, "m1")
			helpers.assert_eq(session.model, REPO)
			helpers.assert_eq(session.runtime, "mtplx")
			helpers.assert_eq(session.port, 3470)
			helpers.assert_eq(session.base_url, "http://127.0.0.1:3470")
			helpers.assert_eq(session.openai_base_url, "http://127.0.0.1:3470/v1")
			helpers.assert_eq(Mtplx.servers()[1].model_id, "m1")
			helpers.assert_eq(Mtplx.servers()[1].repo, REPO)
			world.host.spawned[1].on_line("loading weights")
			helpers.assert_true(LogFixture.find(world.logs, "debug", "MTPLX server [3470]: loading weights") ~= nil)
			helpers.assert_true(LogFixture.find(world.logs, "success", "on port 3470 as 'm1'") ~= nil)

			local stopped = false
			session.stop(function() stopped = true end)
			helpers.assert_eq(world.host.spawned[1].signals[1], "TERM")
			helpers.assert_eq(#Mtplx.servers(), 1, "owned until the process exits")
			world.host.spawned[1].on_exit(0)
			helpers.assert_eq(stopped, true)
			helpers.assert_eq(#Mtplx.servers(), 0)
			helpers.assert_true(LogFixture.find(world.logs, "info", "org/pack stopped") ~= nil)
		end)
	end)

	helpers.it("lists concurrent servers by port, whichever registered first", function()
		Fixture.with(function(world)
			installed(world, true)
			local pending = {}
			world.host.probe = function(_, on_result) pending[#pending + 1] = on_result end
			-- Both starts probe before either owns a port; the first one finds 3470 busy
			start(world)
			start(world)
			pending[1](200, "")
			pending[3](0)
			pending[2](0)
			local list = world.Mtplx.servers()
			helpers.assert_eq(#list, 2)
			helpers.assert_eq(list[1].port, 3470)
			helpers.assert_eq(list[2].port, 3471)
		end)
	end)

	helpers.it("stops without a callback", function()
		Fixture.with(function(world)
			installed(world, true)
			local outcomes = start(world)
			ready(world, 3470)
			world.Mtplx.stop(outcomes[1].session)
			world.host.spawned[1].on_exit(0)
			helpers.assert_eq(#world.Mtplx.servers(), 0)
		end)
	end)
end)

helpers.describe("MTPLX servers lost, unheard or replaced", function()
	helpers.it("forgets a server that exits while loading", function()
		Fixture.with(function(world)
			installed(world, true)
			local outcomes = start(world)
			world.host.spawned[1].on_exit(1)
			helpers.assert_eq(outcomes[1].ok, false)
			helpers.assert_eq(outcomes[1].reason, "exited")
			helpers.assert_eq(#world.Mtplx.servers(), 0)
		end)
	end)

	helpers.it("survives a start nobody listens to, with the caller's prelude", function()
		Fixture.with(function(world)
			installed(world, true)
			helpers.assert_eq(world.Mtplx.start(REPO, nil, { prelude = "export P=1" }), true)
			helpers.assert_eq(world.host.spawned[1].spec.prelude, "export P=1")
			ready(world, 3470)
			helpers.assert_eq(world.Mtplx.servers()[1].state, "ready")
			helpers.assert_eq(world.Mtplx.stop_all(), true)
			helpers.assert_eq(world.host.spawned[1].signals[1], "TERM")
		end)
	end)

	helpers.it("answers a stop of a session it does not own at once", function()
		Fixture.with(function(world)
			local calls = 0
			local function done() calls = calls + 1 end
			world.Mtplx.stop(nil, done)
			world.Mtplx.stop({}, done)
			world.Mtplx.stop({ _entry = {} }, done)
			world.Mtplx.stop(nil)
			helpers.assert_eq(calls, 3)
		end)
	end)

	helpers.it("forgets servers, pulls and installs when the host is replaced", function()
		Fixture.with(function(world)
			installed(world, true)
			start(world)
			world.Mtplx.pull(REPO)
			world.Mtplx.install()
			world.Mtplx.set_host(world.host)
			helpers.assert_eq(#world.Mtplx.servers(), 0)
			helpers.assert_eq(world.Mtplx.is_pulling(REPO), false)
			helpers.assert_eq(world.Mtplx.is_installing(), false)
		end)
	end)
end)
