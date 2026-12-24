--- tests/support/core/input_owner_fixture.lua

--- Actual input/output consumers through an explicitly controlled FFI constructor.
--- No syscall, native descriptor, physical classification or desktop is acquired.
local M = {}
local h = require("tests.helpers")

--- Runs one exact installed ordered-pair owner and always restores its caches.
--- @param options table|nil Controlled callback and failure hooks.
--- @param body function Receives the controlled consumer session.
function M.with_session(options, body)
	options = options or {}
	local names = { "ffi", "core.logger.engine.monotonic", "platform.input.evdev_reader", "platform.input.uinput_writer", "platform.input.keyboard_hook",
		"layouts.adapters.xkb_capture", "hotstrings.engine.device_finder", "tap_hold.engine.engine",
		"keyboard.engine.keys.combination_engine", "shortcuts.engine.key_combinations", "menu.engine.manifest_reader" }
	local saved = {}; for _, name in ipairs(names) do saved[name] = { package.loaded[name] } end
	if options.public_chords ~= true then require("tests.support.core.key_combination_declaration_fixture").install_unavailable() end
	local previous_preload = package.preload.ffi
	local Input = require("platform.input.event")
	local queues, paths, descriptors, serial, released_fds = {}, {}, {}, 100, {}
	-- Explicit controlled path names can share a prefix and contain a colon;
	-- native descriptor/open lifetime issuance remains the original Reader's.
	local suffixes, source_prefix = options.source_suffixes
	if suffixes then
		assert(type(suffixes) == "table" and type(suffixes.a) == "string" and type(suffixes.b) == "string"
			and suffixes.a ~= suffixes.b and not suffixes.a:find("/", 1, true) and not suffixes.b:find("/", 1, true))
		source_prefix = os.tmpname(); assert(os.remove(source_prefix))
	end
	for _, id in ipairs(options.source_ids or { "a", "b" }) do
		local path = source_prefix and source_prefix .. suffixes[id] or os.tmpname()
		local file = assert(io.open(path, "w"))
		file:write("controlled input-owner source\n"); file:close()
		paths[id], queues[path] = path, {}
	end
	local s = { rows = {}, captures = {}, paths = paths, acquisitions = 0, held = {}, clock_ms = 0 }
	-- Event stamps and idle ticks belong to this controlled transport, not real
	-- source-reader wall time spent parsing or writing the fixture config.
	package.loaded["core.logger.engine.monotonic"] = {
		now_ms = function() return s.clock_ms end,
		now_sec = function() return s.clock_ms / 1000 end,
		resolution_ms = function() return 0 end,
		has_hires = function() return true end,
		backend = function() return "controlled-input-owner-clock" end,
	}
	for _, path in pairs(paths) do s.held[path] = {} end
	function s.descriptor(id) for fd, path in pairs(descriptors) do if path == paths[id] then return fd end end end
	local symbols = {
		open = function(path)
			if options.fail_reader_open then return -1 end
			local fd
			if options.recycle_descriptor and #released_fds > 0 then fd = table.remove(released_fds)
			else serial = serial + 1; fd = serial end
			descriptors[fd] = path; return fd
		end,
		close = function(fd)
			s.source_closes = (s.source_closes or 0) + 1
			descriptors[fd] = nil; released_fds[#released_fds + 1] = fd
			local fail = type(options.fail_reader_close) == "function" and options.fail_reader_close(fd)
				or options.fail_reader_close == true
			return fail and -1 or 0
		end,
		ioctl = function(fd, request, argument)
			if request == 0x80044520 then
				argument.bytes = options.event_bits or require("tests.support.evdev_capabilities_fixture").key_bits(fd, request, argument.count)
				return options.event_result ~= nil and options.event_result or argument.count
			end
			if type(argument) == "table" then
				argument.bytes = string.rep("\0", argument.count or 1)
				if options.position_bits and request % 256 == 0x18 then
					if options.on_key_query then options.on_key_query(s) end
					local bytes = {}
					for index = 1, argument.count do
						local byte = 0
						for bit = 0, 7 do
							if (s.held[descriptors[fd]] or {})[(index - 1) * 8 + bit] then byte = byte + 2 ^ bit end
						end
						bytes[index] = string.char(byte)
					end
					argument.bytes = table.concat(bytes)
					return options.short_key_query and 0 or argument.count
				end
				-- LED_CAPSL is bit one; key-state queries keep their original zero bytes.
				if options.caps_led and request % 256 == 0x19 then
					argument.bytes = "\2" .. argument.bytes:sub(2)
				end
				if request % 256 == 0x19 then return argument.count end
			end
			return 0
		end,
		read = function(fd, buffer)
			if options.eof_path == descriptors[fd] then return 0 end
			local queue = queues[descriptors[fd]]; local bytes = queue and table.remove(queue, 1)
			if not bytes then return -1 end
			if options.position_bits then
				local row = Input.decode(bytes)
				if row.type == Input.EV_KEY then
					if row.value == 1 then s.held[descriptors[fd]][row.code] = true
					elseif row.value == 0 then s.held[descriptors[fd]][row.code] = nil end
				end
			end
			buffer.bytes = bytes; return #bytes
		end,
		poll = function(array)
			local queue = queues[descriptors[array[0].fd]]
			array[0].revents = queue and #queue > 0 and 1 or 0
			return array[0].revents ~= 0 and 1 or 0
		end,
	}
	package.loaded.ffi = nil
	package.preload.ffi = function() return {
		cdef = function() end, sizeof = function() return 24 end,
		new = function(kind, count) return kind == "struct pollfd[1]" and { [0] = {} }
			or { count = count, bytes = string.rep("\0", count or 1) } end,
		cast = function(_, value) return value end,
		string = function(buffer, count) return buffer.bytes:sub(1, count) end,
		errno = function() return 11 end, C = symbols,
	} end
	Input._reset_measurement()
	local down = {}
	local capture = {
		is_ready = function() return true end, reset_state = function()
			down = {}
			if options.on_capture_reset then options.on_capture_reset(s) end
			return true
		end,
		modifier_role = function(code) return require("platform.input.evdev_codes").MODIFIER_OF[code] end,
		caps_locked = function() return false end, restore_compose = function() return true end,
		peek_text = function(code)
			if options.on_text then options.on_text(s) end
			return code == 30 and "a" or nil
		end,
		process = function(code, value)
			s.captures[#s.captures + 1] = { code, value }
			if options.capture_error and options.capture_error(code, value) then return nil, nil, "capture refused" end
			if value == 1 then down[code] = true elseif value == 0 then down[code] = nil end
			return code == 30 and value ~= 0 and (down[42] and "A" or "a") or nil
		end,
	}
	package.loaded["layouts.adapters.xkb_capture"] = options.capture or capture
	package.loaded["hotstrings.engine.device_finder"] = {
		set_keyboards_apart = function(ids) package.loaded["hotstrings.engine.device_finder"].apart = ids end,
		find_devices = function()
			local found = {}; for _, id in ipairs(options.source_ids or { "a", "b" }) do found[#found + 1] = paths[id] end
			return found, {}
		end,
		is_key_device = function() return true end,
		-- Controlled keyboard sources have no REL/ABS axes.
		is_interceptable_key_device = function() return true end,
		is_interceptable_event_mask = require("tests.support.evdev_capabilities_fixture").policy,
		physical_sources = function(devices)
			local ids = {}; for id, path in pairs(paths) do ids[path] = id end
			local result = {}; for _, path in ipairs(devices) do result[#result + 1] = {
				path = path, keyboard = options.keyboards and options.keyboards[ids[path]] or nil, sysfs = "/controlled/source", name = "controlled", physical = s.virtual ~= true } end
			return result
		end,
	}
	local called, err = pcall(function()
		local Engine = h.load_module("tap_hold.engine.engine")
		-- Preserve the actual source issuer through Pair construction and Manager.
		local Owner = h.load_module("shortcuts.engine.key_combinations")
		local Native = h.load_module("keyboard.engine.keys.combination_engine")
		if options.late_reader then
			s.reader = h.load_module("platform.input.evdev_reader")
		else
			-- The actual daemon cold-loads Hook/Reader before backend callbacks.
			-- before_hook is the legacy option name for a callback before install/start.
			package.loaded["platform.input.evdev_reader"] = nil
			s.hook = h.load_module("platform.input.keyboard_hook")
			s.reader = require("platform.input.evdev_reader")
		end
		s.bootstrap = options.late_reader and "late-reader" or "cold-hook-before-backend"
		if options.custom_reader then
			s.reader._set_backend({ open = symbols.open, close = function(fd) symbols.close(fd); return true end,
				read_event_bits = require("tests.support.evdev_capabilities_fixture").key_bits,
				ioctl = function() return true end, read_bits = function(_, _, count) return string.rep("\0", count) end,
				read = function(fd) local queue = queues[descriptors[fd]]; return queue and table.remove(queue, 1) end,
				poll = function(fd) return #(queues[descriptors[fd]] or {}) > 0 end })
		else assert(s.reader.use_ffi_backend()) end
		s.writer = h.load_module("platform.input.uinput_writer")
		local last
		s.writer._set_backend({ open = function() return 7 end, close = function()
				s.output_closes = (s.output_closes or 0) + 1
				if options.output_close then return options.output_close(s) end
				return true
			end,
			ioctl = function(_, request)
				if request == 0x5502 then
					s.output_destroys = (s.output_destroys or 0) + 1
					if options.output_destroy then return options.output_destroy(s) end
				end
				return true
			end, write = function(_, bytes)
				local row = Input.decode(bytes)
				if row.type == Input.EV_KEY then last = row; s.rows[#s.rows + 1] = { row.code, row.value }
				elseif options.fail_sync and last and options.fail_sync(s, last.code, last.value) then return false
				elseif options.after_sync and last then options.after_sync(s, last.code, last.value) end
				return true
			end })
		if options.on_output_view then
			local view = s.writer.output_view
			s.writer.output_view = function(capability)
				local result = view(capability)
				local replacement = options.on_output_view(s, capability, result)
				return replacement ~= nil and replacement or result
			end
		end
		assert(s.writer.open()); s.output = assert(s.writer.capture_output())
		local acquire = s.writer.acquire_transaction
		s.writer.acquire_transaction = function(...)
			s.acquisitions = s.acquisitions + 1; return acquire(...)
		end
		if options.before_hook then options.before_hook(s) end
		if not s.hook then s.hook = h.load_module("platform.input.keyboard_hook") end
		s.base = Engine.new({ keys = options.keys or { caps_lock = { tap_action = "enter", hold_modifier = "ctrl", time_activation_seconds = .3 } },
			tap_min_ms = 0, lone_tap_max_ms = 0, one_shot_timeout_ms = 1000,
			key_text = function(code) return s.hook.key_text(code) end,
			plan_text = function(text)
				if options.on_plan then options.on_plan(s) end
				return text == "A" and { { keycode = 30, mods = { "shift" } } } or nil
			end,
			one_shot_result = function() return nil end })
		s.bytes = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "one_shot_shift"\n'
		s.owner = Owner.new({ keys = { { id = "caps_lock", key = "caps_lock" }, { id = "tab", key = "tab" } },
			hold_picker = { modifiers = { "ctrl", "shift" }, layers = { "nav" } },
			files = { read_with_status = function()
				if options.on_guard then options.on_guard(s) end; return s.bytes, "ok"
			end }, route = function() return "/controlled/config.toml" end,
			is_paused = function() return s.paused == true end, changed = function() return true end,
			-- Explicit test-only logical admission, not the production picker or catalogue.
			actions = { is_assignable = function(action) return action == "one_shot_shift" end } })
		s.engine = Native.new(s.base,
			s.owner.engine_options({ caps_lock = 300, tab = 300 }))
		assert(s.hook.set_remapper(s.engine, function(action, binding)
			s.action, s.binding = action, binding
			if options.on_action then options.on_action(s) end
			if s.hook.capture_input_owner then
				s.lease = s.hook.capture_input_owner()
				s.before_arm_acquisitions = s.acquisitions
				s.armed = s.lease and s.hook.arm_one_shot(s.lease) or false
				s.after_arm_acquisitions = s.acquisitions
			end
		end))
		s.start_options = { intercept = true, requireOutputBroker = true, onEmitRaw = s.writer.emit,
			onChar = options.on_char,
			onPhysical = options.on_physical and function(...) return options.on_physical(s, ...) end or nil,
			onConsume = options.on_consume and function(...) return options.on_consume(s, ...) end or nil,
			onCaptureReacquired = options.on_capture_reacquired }
		s.hook.start(s.start_options)
		assert(s.hook.isRunning())
		s.broker = require("platform.input.modifier_broker").for_channel(s.writer)
		function s.edge(id, code, value, at_ms)
			s.clock_ms = math.max(s.clock_ms, at_ms)
			queues[paths[id]][#queues[paths[id]] + 1] = Input.encode(Input.EV_KEY, code, value, nil, at_ms * 1000)
			s.hook.pump()
		end
		-- Encodes a fresh controlled event into the original Reader queue. This
		-- test-only port grants no native descriptor or physical qualification.
		function s.event(id,kind,code,value,at_ms)
			s.clock_ms = math.max(s.clock_ms, at_ms)
			queues[paths[id]][#queues[paths[id]]+1]=Input.encode(kind,code,value,nil,at_ms*1000)
			s.hook.pump()
		end
		--- Advances owned idle time without fabricating a physical input event.
		function s.pump_at(at_ms)
			s.clock_ms = math.max(s.clock_ms, at_ms)
			s.hook.pump()
		end
		function s.pair()
			s.edge("a", 58, 1, 0); s.edge("a", 15, 1, 10); s.edge("a", 15, 0, 100)
		end
		body(s)
	end)
	options.after_sync, options.fail_sync, options.on_guard, options.on_text, options.on_plan, options.on_output_view = nil, nil, nil, nil, nil, nil
	if s.hook then pcall(s.hook.stop); pcall(s.hook.set_remapper, nil) end
	if s.reader then pcall(s.reader._reset_backend) end
	if s.writer and s.successor then pcall(s.writer.close_owned, s.successor) end
	if s.writer and s.output then pcall(s.writer.close_owned, s.output) end
	for _, path in pairs(paths) do os.remove(path) end
	for _, name in ipairs(names) do package.loaded[name] = saved[name][1] end
	package.preload.ffi = previous_preload; Input._reset_measurement()
	if not called then error(err, 0) end
end
--- Runs the actual Manager's saved-source and installed logical-action callback.
--- The layout seam and constructor remain explicitly controlled software ports.
--- @param options table|nil Controlled source/callback failures.
--- @param body function Receives the real Manager consumer session.
function M.with_manager_session(options, body)
	options = options or {}
	M.with_session(options, function(s)
		local ConfigPaths = require("settings.engine.paths")
		local Files = require("core.fs.adapters.file_system")
		local original_route, original_read = ConfigPaths.config, Files.read_with_status
		local names = { "tap_hold.engine.manager", "layouts.adapters.keyboard_layout", "keyboard.engine.layers.nav_layer", "clipboard.adapters.clipboard" }
		local saved = {}; for _, name in ipairs(names) do saved[name] = { package.loaded[name] } end
		local folder = os.tmpname(); os.remove(folder)
		assert(os.execute("mkdir '" .. folder:gsub("'", "'\\''") .. "'"))
		local source_path, tap_path = folder .. "/config.toml", folder .. "/tap_hold.toml"
		s.tap_path = tap_path
		if options.nav_fixture then require("tests.support.nav_layer_fixture").write(folder, options.nav_bindings) end
		local function write(path, text)
			local file = assert(io.open(path, "w")); assert(file:write(text)); assert(file:close())
		end
		write(source_path, s.bytes)
		require("tests.support.keyboard.tap_hold_fixture").write(tap_path, options.tap_hold_text or "")
		ConfigPaths.config = function(name) return name == "config.toml" and source_path or original_route(name) end
		Files.read_with_status = function(path)
			if path == source_path then
				if options.on_guard then options.on_guard(s) end
				write(source_path, s.bytes)
			end
			return original_read(path)
		end
		local manager
		local called, failure = pcall(function()
			if options.clipboard then package.loaded["clipboard.adapters.clipboard"] = options.clipboard end
			if options.before_manager then options.before_manager(s) end
			local Layout = h.load_module("layouts.adapters.keyboard_layout")
			Layout._set_table_for_test({ a = { keycode = 30, level = 1, mods = {} }, A = { keycode = 30, level = 2, mods = { "shift" } } })
			manager = options.cached_manager or h.load_module("tap_hold.engine.manager")
			s.actions = {}
			assert(manager.init({ keyboard_hook = s.hook, capture_copy_owner = options.capture_copy_owner, copies_once = options.copies_once,
				execute_action = function(action, binding)
					s.actions[#s.actions + 1] = { action, binding }
					if options.on_generic_action then return options.on_generic_action(s, action, binding) end
					return true
				end, action_names = function() return options.action_names or { "copy" } end, on_text_injected = function() end,
				defaults_path = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml"), user_path = tap_path, config_path = require("tests.support.keyboard.tap_hold_fixture").config_path(tap_path) }) == true)
			s.manager, s.engine, s.owner = manager, manager.configuration_snapshot().engine, manager.configuration_snapshot().combinations
			s.arm_deadline = function() return s.engine.one_shot_until end
			body(s)
		end)
		if manager then pcall(manager._reset_for_test) end
		ConfigPaths.config, Files.read_with_status = original_route, original_read
		for _, name in ipairs(names) do package.loaded[name] = saved[name][1] end
		os.remove(source_path); os.remove(tap_path); os.remove(folder .. "/layers.toml")
		os.remove(require("tests.support.keyboard.tap_hold_fixture").config_path(tap_path))
		os.execute("rmdir '" .. folder:gsub("'", "'\\''") .. "'")
		if not called then error(failure, 0) end
	end)
end
return M
