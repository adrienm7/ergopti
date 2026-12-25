--- tests/unit/diagnostics/ui/healthcheck/test_probes_sources_behaviour.lua

--- ==============================================================================
--- MODULE: Diagnostics Probe Sources Behaviour (macOS)
--- DESCRIPTION:
--- Each network and system probe over controlled answers: the request or command
--- it issues, the grammar of its answer and every failure detail.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.diagnostics_healthcheck.probes_world")

local case, start, timer_of, request_of = World.case, World.start, World.timer_of, World.request_of

helpers.describe("diagnostics network probes (macOS)", function()
	case("asks GitHub with its headers and timeout", function(Probes, world)
		start(Probes, world)
		local request = request_of(world, "https://api.invalid")
		helpers.assert_eq(request.url, "https://api.invalid/limit")
		helpers.assert_eq(request.timeout_ms, 3000)
		helpers.assert_true(request.headers["User-Agent"]:match("^%a+%-Diagnostics$") ~= nil)
		helpers.assert_eq(request.headers["Accept"], "application/vnd.github+json")
	end)

	for _, row in ipairs({
		{ "a text status", { status = "200", body = '{"resources":{"core":{"remaining":0,"limit":60}}}' },
			"ok", "HTTP 200, 0/60" },
		{ "no body", { status = 200 }, "ok", "HTTP 200" },
		{ "a body that is no object", { status = 200, body = "7" }, "ok", "HTTP 200" },
		{ "no limit", { status = 200, body = '{"resources":{"core":{"remaining":5}}}' }, "ok", "HTTP 200" },
		{ "no remaining", { status = 200, body = '{"resources":{"core":{"limit":5}}}' }, "ok", "HTTP 200" },
		{ "a transport failure", { error = "offline" }, "error", "offline" },
		{ "another success status", { status = 201 }, "error", "HTTP 201" },
		{ "the lowest status", { status = 1 }, "error", "HTTP 1" },
	}) do
		case("reads GitHub's answer with " .. row[1], function(Probes, world)
			start(Probes, world)
			request_of(world, "https://api.invalid").callback(row[2])
			local answer = world.published.github_api
			helpers.assert_eq(answer.result.state, row[3])
			if row[3] == "ok" then
				helpers.assert_eq(answer.sections, { network = { github_api = row[4] } })
			else
				helpers.assert_eq(answer.result.detail, row[4])
			end
		end)
	end

end)

helpers.describe("diagnostics AI backend probe (macOS)", function()
	for _, row in ipairs({
		{ "ollama", "http://ollama/api/version" }, { "mlx", "http://mlx/v1/models" },
	}) do
		case("asks the " .. row[1] .. " backend for its version", function(Probes, world)
			world.backend = row[1]
			start(Probes, world)
			local request = request_of(world, "http://")
			helpers.assert_eq(request.url, row[2])
			helpers.assert_eq(request.timeout_ms, 5000)
			request.callback({ status = 200, body = '{"version":"0.5.1"}' })
			helpers.assert_eq(world.published.ai_health.sections, { ai = { ai_health = row[1] .. " 0.5.1" } })
			helpers.assert_eq(world.published.ai_health.result.state, "ok")
		end)
	end

	for _, row in ipairs({
		{ { status = 299, body = '{"version":3}' }, "ok", "HTTP 299" },
		{ { status = 200, body = "" }, "ok", "HTTP 200" },
		{ { status = 199 }, "error", "HTTP 199" },
		{ { status = 1 }, "error", "HTTP 1" },
		{ { status = 300 }, "error", "HTTP 300" },
		{ { status = 0, error = "refused" }, "error", "refused" },
		{ { error = "no route" }, "error", "no route" },
	}) do
		case("judges the AI backend's answer " .. row[3], function(Probes, world)
			start(Probes, world)
			request_of(world, "http://ollama").callback(row[1])
			local answer = world.published.ai_health
			helpers.assert_eq(answer.result.state, row[2])
			if row[2] == "ok" then
				helpers.assert_eq(answer.sections.ai.ai_health, row[3])
			else
				helpers.assert_eq(answer.result.detail, row[3])
			end
		end)
	end

	case("asks no backend when the AI is off or unknown", function(Probes, world)
		world.backend = "cloud"
		start(Probes, world)
		helpers.assert_eq(world.published.ai_health.result.state, "unsupported")
		world.llm, world.backend = "yes", "ollama"
		start(Probes, world)
		helpers.assert_eq(world.published.ai_health.result.state, "disabled")
		helpers.assert_nil(request_of(world, "http://"))
	end)

end)

helpers.describe("diagnostics proxy PAC probe (macOS)", function()
	case("says when no PAC is configured", function(Probes, world)
		start(Probes, world)
		local task = world.tasks["/usr/sbin/scutil"]
		helpers.assert_eq(task.args, { "--proxy" })
		task.on_done(0, "settings")
		helpers.assert_eq(world.scutil, "settings")
		helpers.assert_eq(world.published.proxy_pac.result.state, "ok")
		helpers.assert_eq(world.published.proxy_pac.sections, { network = { proxy_pac = "No PAC configured" } })
		helpers.assert_eq(#world.requests, 2, "only GitHub and the AI are asked")
	end)

	for _, state in ipairs({ "ok", "error" }) do
		case("downloads the configured PAC and reports " .. state, function(Probes, world)
			world.pac_url, world.pac_state = "http://proxy.invalid/pac", state
			start(Probes, world)
			world.tasks["/usr/sbin/scutil"].on_done(0, "settings")
			local request = request_of(world, "http://proxy.invalid")
			helpers.assert_eq(request.url, "http://proxy.invalid/pac")
			helpers.assert_eq(request.timeout_ms, 6000)
			helpers.assert_eq(request.headers,
				{ ["User-Agent"] = request_of(world, "https://api.invalid").headers["User-Agent"] },
				"the PAC download identifies itself as the GitHub request does")
			request.callback({ status = 201, body = "script", error = "why" })
			helpers.assert_eq(world.judged, { 201, "script", "why" })
			local answer = world.published.proxy_pac
			helpers.assert_eq(answer.result.state, state)
			if state == "ok" then
				helpers.assert_eq(answer.sections, { network = { proxy_pac = "verdict" } })
			else
				helpers.assert_eq(answer.result.detail, "verdict → direct")
			end
		end)
	end

	case("reports a scutil that fails or cannot start", function(Probes, world)
		start(Probes, world)
		world.tasks["/usr/sbin/scutil"].on_done(2, "")
		helpers.assert_eq(world.published.proxy_pac.result.detail, "/usr/sbin/scutil exited with 2")
		helpers.assert_eq(world.published.proxy_pac.result.state, "error")
		world.unstartable = true
		start(Probes, world)
		helpers.assert_eq(world.published.proxy_pac.result.detail, "/usr/sbin/scutil could not start")
	end)
end)

local SYSCTL, DF, PS, PROFILER = "/usr/sbin/sysctl", "/bin/df", "/bin/ps", "/usr/sbin/system_profiler"
local REPORT = '{"SPBluetoothDataType":[{"device_connected":[{"Keys":{"device_minorType":"Keyboard"}}]}]}'

--- Cores keyed 1..n beside the overall load.
local function cpu_answer(active, cores)
	local result = { overall = { active = active } }
	for index = 1, cores do result[index] = {} end
	return result
end

helpers.describe("diagnostics system probes (macOS)", function()
	case("asks sysctl only when the logs folder is unknown", function(Probes, world)
		start(Probes, world)
		helpers.assert_nil(world.tasks[DF])
		helpers.assert_eq(world.tasks[SYSCTL].args,
			{ "-n", "hw.model", "machdep.cpu.brand_string", "hw.logicalcpu" })
		world.tasks[SYSCTL].on_done(0, "\n\nmany")
		local answer = world.published.system_details
		helpers.assert_eq(answer.result.state, "ok")
		helpers.assert_eq(answer.sections, { hardware = {}, system = {} })
	end)

	case("reads a sysctl answer without its last newline", function(Probes, world)
		start(Probes, world)
		world.tasks[SYSCTL].on_done(0, "Mac\nM4\n12")
		helpers.assert_eq(world.published.system_details.sections.hardware,
			{ model = "Mac", cpu = "M4", cpu_cores = 12 })
	end)

	case("keeps the processor when the model line is empty", function(Probes, world)
		world.logs_dir = "/logs"
		start(Probes, world)
		world.tasks[SYSCTL].on_done(0, "\nM4\n8\n")
		world.tasks[DF].on_done(0, "Filesystem 1024-blocks Used Available\n/dev/disk3 100 60 40 60% /\n")
		local sections = world.published.system_details.sections
		helpers.assert_eq(sections.hardware, { cpu = "M4", cpu_cores = 8 })
		helpers.assert_eq(sections.system, { disk_free = 40960 })
	end)

	case("is an error on a single failed command", function(Probes, world)
		world.logs_dir = "/logs"
		start(Probes, world)
		world.tasks[SYSCTL].on_done(0, "a\nb\n1\n")
		world.tasks[DF].on_done(4)
		helpers.assert_eq(world.published.system_details.result.state, "error")
		helpers.assert_eq(world.published.system_details.result.detail, "/bin/df exited with 4")
		world.sampler.callback({ overall = { active = 2 }, {} })
		world.tasks[PS].on_done(3)
		helpers.assert_eq(world.published.cpu_load.result.state, "error")
		helpers.assert_eq(world.published.cpu_load.result.detail, "/bin/ps exited with 3")
	end)

	case("reads a decimal comma on a single core", function(Probes, world)
		start(Probes, world)
		world.sampler.callback({ overall = { active = 2 }, {} })
		world.tasks[PS].on_done(0, " 20,4 1")
		helpers.assert_eq(world.published.cpu_load.sections.system.process_cpu, 20.4)
	end)

	case("joins the failures of sysctl and df", function(Probes, world)
		world.logs_dir = "/logs"
		start(Probes, world)
		helpers.assert_eq(world.tasks[DF].args, { "-k", "/logs" })
		world.tasks[SYSCTL].on_done(1)
		helpers.assert_nil(world.published.system_details)
		world.tasks[DF].on_done(4)
		local answer = world.published.system_details
		helpers.assert_eq(answer.result.state, "error")
		helpers.assert_eq(answer.result.detail, "/usr/sbin/sysctl exited with 1; /bin/df exited with 4")
	end)

	case("leaves the free space out of an unreadable df", function(Probes, world)
		world.logs_dir = "/logs"
		start(Probes, world)
		world.tasks[DF].on_done(0, nil)
		world.tasks[SYSCTL].on_done(0, "a\nb\n1\n")
		local answer = world.published.system_details
		helpers.assert_eq(answer.result.state, "ok")
		helpers.assert_eq(answer.sections.system, {})
	end)

end)

helpers.describe("diagnostics processor load probe (macOS)", function()
	case("shares the process load over every core, to a tenth", function(Probes, world)
		start(Probes, world)
		helpers.assert_eq(world.sampler.period, 0.25)
		helpers.assert_eq(world.tasks[PS].args, { "-o", "%cpu=,rss=", "-p", "77" })
		world.sampler.callback(cpu_answer(40.25, 4))
		helpers.assert_nil(world.published.cpu_load)
		world.tasks[PS].on_done(0, " 25.0 3\n")
		local answer = world.published.cpu_load
		helpers.assert_eq(answer.result.state, "ok")
		helpers.assert_eq(answer.sections, { system = { cpu_usage = 40.3, process_cpu = 6.3, process_memory = 3072 } })
	end)

	case("leaves the process share out without cores or a ps line", function(Probes, world)
		start(Probes, world)
		world.sampler.callback(cpu_answer(40.24, 0))
		world.tasks[PS].on_done(0, "25 3")
		helpers.assert_eq(world.published.cpu_load.sections, { system = { cpu_usage = 40.2, process_memory = 3072 } })
		start(Probes, world)
		world.sampler.callback(cpu_answer(1, 2))
		world.tasks[PS].on_done(0, "garbage")
		helpers.assert_eq(world.published.cpu_load.sections, { system = { cpu_usage = 1 } })
	end)

	for _, result in ipairs({ "none", "no overall", "no number" }) do
		case("fails a sample with " .. result, function(Probes, world)
			start(Probes, world)
			world.sampler.callback(({ ["no overall"] = {}, ["no number"] = { overall = { active = "1" } } })[result])
			world.tasks[PS].on_done(3)
			local answer = world.published.cpu_load
			helpers.assert_eq(answer.result.state, "error")
			helpers.assert_eq(answer.result.detail, "hs.host.cpuUsage answered no overall load; /bin/ps exited with 3")
		end)
	end

	for _, row in ipairs({
		{ "a running sampler", "full", false, 1 }, { "a finished sampler", "full", true, 0 },
		{ "a sampler without finished", "no_finished", true, 1 }, { "no sampler", "none", false, 0 },
	}) do
		case("stops " .. row[1] .. " accordingly", function(Probes, world)
			world.sampler_shape = row[2]
			start(Probes, world)
			world.sampler.done = row[3]
			timer_of(world, 7).callback()
			helpers.assert_eq(world.sampler.stopped, row[4])
			helpers.assert_eq(world.tasks[PS].terminated, 1)
			helpers.assert_eq(world.errors, {})
		end)
	end

end)

helpers.describe("diagnostics Bluetooth probe (macOS)", function()
	case("reads only the input devices of a Bluetooth report", function(Probes)
		local items = Probes.bluetooth_devices([[{"SPBluetoothDataType":[ 5, {"device_connected":"none"}, {},
			{"device_connected":[ 3, {"Odd":"text"},
				{"Pad":{"device_minorType":"Trackpad","device_vendorID":"0X4c","device_productID":"4C"}},
				{"Keys":{"device_minorType":"Keyboard","device_vendorID":76,"device_productID":"0xZZ"}},
				{"Speaker":{"device_minorType":"Speaker"}}
			]}
		]}]], false)
		helpers.assert_eq(items, {
			{ bus = "bluetooth", kind = "touchpad", vendor_id = "004c" },
			{ bus = "bluetooth", kind = "keyboard" },
		})
	end)

	for _, text in ipairs({ "", "not json", "{}", '{"SPBluetoothDataType":"x"}' }) do
		case("refuses the Bluetooth report " .. text, function(Probes)
			local items, err = Probes.bluetooth_devices(text, true)
			helpers.assert_nil(items)
			helpers.assert_eq(err, "system_profiler printed no Bluetooth report")
		end)
	end

	case("replaces the listed Bluetooth devices and keeps the others", function(Probes, world)
		world.peripherals = { items = { { bus = "bluetooth", kind = "old" }, { bus = "usb", kind = "mouse" } } }
		start(Probes, world)
		helpers.assert_eq(world.tasks[PROFILER].args, { "SPBluetoothDataType", "-json" })
		world.tasks[PROFILER].on_done(0, REPORT)
		helpers.assert_eq(world.published.bluetooth.result.state, "ok")
		helpers.assert_eq(world.published.bluetooth.sections.peripherals.items,
			{ { bus = "usb", kind = "mouse" }, { bus = "bluetooth", kind = "keyboard" } })
	end)

	case("names devices only when detailed is exactly true", function(Probes, world)
		world.detailed = "yes"
		start(Probes, world)
		world.tasks[PROFILER].on_done(0, REPORT)
		helpers.assert_eq(world.published.bluetooth.sections.peripherals.items,
			{ { bus = "bluetooth", kind = "keyboard" } })
	end)

	case("reports an unreadable or failed profiler", function(Probes, world)
		start(Probes, world)
		world.tasks[PROFILER].on_done(0, "{}")
		helpers.assert_eq(world.published.bluetooth.result.state, "error")
		helpers.assert_eq(world.published.bluetooth.result.detail, "system_profiler printed no Bluetooth report")
		start(Probes, world)
		world.tasks[PROFILER].on_done(9)
		helpers.assert_eq(world.published.bluetooth.result.detail, "/usr/sbin/system_profiler exited with 9")
		helpers.assert_eq(world.published.bluetooth.result.state, "error")
	end)
end)
