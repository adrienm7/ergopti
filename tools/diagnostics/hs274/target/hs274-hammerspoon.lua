-- tools/diagnostics/hs274/target/hs274-hammerspoon.lua
-- Native fixture consumer with retained real app/privacy observations.

local root = assert(debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$"))
local config = assert(hs.json.read(root .. "/capture-config.json"))
local result = { runtime = "native Hammerspoon", coverage = "fixture_only", presses = {}, contexts = {}, errors = {} }
local owner = {}
_G.hs274_capture = owner

local function publish()
	result.error_count = #result.errors
	assert(hs.json.write(result, config.result, true, true), "Cannot publish native consumer result")
end

local function close_window()
	if not owner.window then return end
	local closed, detail = pcall(function() return owner.window:delete() end)
	if closed and detail ~= false then owner.window = nil
	else result.errors[#result.errors + 1] = "Native fixture window cleanup failed: " .. tostring(detail) end
end

local function prepare_modules()
	local path_ids = dofile(config.repo .. "/manifest/_generated/paths.lua").ids
	local driver = config.repo .. "/" .. path_ids["ergoptia.macos"]
	local shared = config.repo .. "/" .. path_ids["ergoptia.shared"]
	package.path = driver .. "/?.lua;" .. driver .. "/?/init.lua;"
		.. shared .. "/?.lua;" .. shared .. "/?/init.lua;" .. package.path
end

local function run()
	local ShellRunner = require("core.process.adapters.shell_runner")
	local JsonCodec = require("core.fs.adapters.json_codec")
	local Delivery = require("metrics.engine.capture.physical_delivery")
	local Transport = require("metrics.engine.capture.physical_transport")
	local convert_ticks = require("metrics.engine.capture.physical_clock").new(config.clock)
	result.clock, result.clock_samples = config.clock, {}
	result.capture_started_ns = tostring(hs.timer.absoluteTime())
	result.context_observations = {}
	result.context_source = "native app/window/AX"
	owner.context = dofile(root .. "/hs274-context.lua").new(config.context_limit, result.context_observations, function(reason)
		result.errors[#result.errors + 1] = reason
		if owner.transport then owner.transport.stop() end
	end)
	owner.context.start()
	local state = require("metrics.engine.aggregator.state")
	local core = require("metrics.engine.aggregator.core")
	local events = require("metrics.engine.aggregator.events")
	state.initialized, state.device_id = true, "hs274-native-fixture"
	core.reset_batch()
	core.reset_ngram_ctx()
	local receiver = Delivery.new({ batch_limit = config.batch_limit,
		admit = function(frame)
			assert(frame.coverage == "fixture_only", "Unexpected native coverage")
			result.opened = frame
			return frame.incarnation .. "/" .. frame.lease
		end,
		context = function(timestamp, device)
			result.contexts[#result.contexts + 1] = { timestamp = timestamp, device = device }
			local original_ns, observed_ns = convert_ticks(timestamp), hs.timer.absoluteTime()
			assert(original_ns <= observed_ns, "Physical timestamp is later than its delivery")
			result.clock_samples[#result.clock_samples + 1] = {
				original_ns = tostring(original_ns), observed_ns = tostring(observed_ns),
			}
			return owner.context.history.resolve(original_ns)
		end,
		keycode = function(page, usage)
			local keycode = page == 7 and config.keycodes[tostring(usage)] or nil
			if keycode then return keycode end
			return nil, "unmapped_usage"
		end,
		emit = function(press)
			assert(state.initialized, "Physical diagnostic aggregator is not initialized")
			local entry = { action = "physical_press", capture = press.capture, device = press.device,
				keycode = press.keycode, app = press.app, timestamp = press.timestamp }
			events.walk_system_event(entry)
			assert(state.initialized, "Physical diagnostic aggregation was revoked")
			result.presses[#result.presses + 1] = entry
			return true
		end,
	})
	assert(not hs.fs.attributes(config.stream) and not hs.fs.attributes(config.diagnostics), "Capture outputs already exist")
	local stream = assert(io.open(config.stream, "w"))
	local diagnostics = assert(io.open(config.diagnostics, "w"))
	local function retain_diagnostics(stderr)
		if stderr and stderr ~= "" then assert(diagnostics:write(stderr)); assert(diagnostics:flush()) end
	end
	owner.transport = Transport.new({ receiver = receiver, frame_limit = config.frame_limit,
		spawn = function(executable, arguments, done, chunk)
			return ShellRunner.spawn(executable, arguments, function(code, stdout, stderr)
				result.exit = code
				local retained, err = pcall(retain_diagnostics, stderr)
				if not retained then result.errors[#result.errors + 1] = tostring(err) end
				done(code, stdout, stderr)
			end, function(task, stdout, stderr)
				local retained, err = pcall(retain_diagnostics, stderr)
				if not retained then
					result.errors[#result.errors + 1] = tostring(err)
					owner.transport.stop()
					return true
				end
				return chunk(task, stdout, stderr)
			end)
		end,
		decode = function(line)
			assert(stream:write(line, "\n")); assert(stream:flush())
			return JsonCodec.decode(line)
		end,
		encode = JsonCodec.encode,
		on_error = function(reason) result.errors[#result.errors + 1] = reason end,
		on_settled = function()
			if owner.probe then owner.probe.stop() end
			local stopped, detail = pcall(owner.context.stop)
			if not stopped then result.errors[#result.errors + 1] = tostring(detail) end
			result.context_stopped = stopped
			close_window()
			result.settled = true
			result.counts = {}
			for _, row in pairs(state.agg_batch.kc_ngram) do
				result.counts[tostring(row.keycode)] = (result.counts[tostring(row.keycode)] or 0) + row.count
			end
			assert(stream:close()); assert(diagnostics:close())
			if owner.timer then owner.timer:stop() end
			-- Failure reporting can follow synchronous settlement in the same callback.
			owner.publication = hs.timer.doAfter(0, publish)
		end,
	})
	owner.timer = assert(hs.timer.doEvery(0.02, function()
		if hs.fs.attributes(config.stop, "mode") == "file" then
			result.stop_requested = true
			owner.transport.stop()
		end
	end))
	result.context_probe = {}
	owner.probe = dofile(root .. "/hs274-context-probe.lua").new(owner.window, result.context_observations,
		result.context_probe, function()
			assert(owner.transport.start(config.cli, { "--hs274-capture", "25" }), "Native capture did not start")
		end, function(reason)
			result.context_failure = owner.context.inspect(owner.window)
			result.errors[#result.errors + 1] = reason
			owner.transport.stop()
		end)
	owner.probe.start()
end

local function failed(err)
	result.errors[#result.errors + 1] = err
	owner.boot_pending = false
	owner.permission_pending = false
	if owner.permission then
		local stopped, detail = pcall(function() assert(owner.permission:stop() ~= false, "Native permission timer did not stop") end)
		if not stopped then result.errors[#result.errors + 1] = tostring(detail) end
	end
	if owner.boot then
		local stopped, detail = pcall(function() assert(owner.boot:stop() ~= false, "Native focus timer did not stop") end)
		if not stopped then result.errors[#result.errors + 1] = tostring(detail) end
	end
	if owner.transport then owner.transport.stop() end
	if owner.context then
		local stopped, detail = pcall(owner.context.stop)
		if not stopped then result.errors[#result.errors + 1] = tostring(detail) end
	end
	close_window()
	publish()
end

local function initialize()
	prepare_modules()
	owner.window = dofile(root .. "/hs274-target.lua").new(config, failed)
	owner.window:request("public", function()
		local prepared, detail = xpcall(function()
			result.field_focus = { source = "native AX", accessibility = hs.accessibilityState(), value = false }
			local focus_deadline = hs.timer.absoluteTime() + 2000000000
			owner.boot_pending = true
			owner.boot = assert(hs.timer.doEvery(0.02, function()
				if not owner.boot_pending then return end
				local ok, err = xpcall(function()
					local expected, focused_window = owner.window:hswindow(), hs.window.focusedWindow()
					if not expected then
						assert(hs.timer.absoluteTime() < focus_deadline, "Native fixture AX window did not appear")
						return
					end
					result.field_focus.fixture_id = expected:id()
					result.field_focus.focused_id = focused_window and focused_window:id()
					local app = hs.axuielement.applicationElementForPID(config.target_pid)
					local element, element_error = app:attributeValue("AXFocusedUIElement")
					result.field_focus.element_error = element_error
					result.field_focus.role = element and element:attributeValue("AXRole")
					if not focused_window or focused_window:id() ~= expected:id() or result.field_focus.role ~= "AXTextField" then
						local frontmost = hs.application.frontmostApplication()
						result.field_focus.expected_pid = config.target_pid
						result.field_focus.frontmost_pid = frontmost and frontmost:pid()
						assert(hs.timer.absoluteTime() < focus_deadline, "Native fixture AX focus did not settle before its deadline")
						return
					end
					result.field_focus.value = true
					owner.boot_pending = false
					assert(owner.boot:stop() ~= false, "Native focus timer did not stop")
					run()
				end, debug.traceback)
				if not ok then failed(err) end
			end), "Native fixture boot timer was refused")
		end, debug.traceback)
		if not prepared then failed(detail) end
	end)
end

local function initialize_checked()
	local initialized, error_detail = xpcall(initialize, debug.traceback)
	if not initialized then failed(error_detail) end
end

local requested, request_error = xpcall(function()
	if hs.accessibilityState() then initialize_checked(); return end
	assert(hs.json.write({ requested = true }, config.permission_request, true, true), "Cannot publish permission request")
	hs.accessibilityState(true)
	local deadline
	owner.permission_pending = true
	owner.permission = assert(hs.timer.doEvery(0.1, function()
		if not owner.permission_pending then return end
		local ok, err = xpcall(function()
			assert(not hs.fs.attributes(config.stop), "Stopped while awaiting native accessibility permission")
			-- The supervisor owns bounded UI approval and signals completion before capture.
			if not hs.fs.attributes(config.permission_ready) then return end
			deadline = deadline or hs.timer.absoluteTime() + 2000000000
			if hs.accessibilityState() then
				owner.permission_pending = false
				assert(owner.permission:stop() ~= false, "Native permission timer did not stop")
				initialize_checked()
				return
			end
			assert(hs.timer.absoluteTime() < deadline, "Native accessibility permission was not granted")
		end, debug.traceback)
		if not ok then failed(err) end
	end), "Native permission timer was refused")
end, debug.traceback)
if not requested then failed(request_error) end
