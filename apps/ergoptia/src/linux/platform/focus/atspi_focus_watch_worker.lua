--- platform/focus/atspi_focus_watch_worker.lua
-- The application-owned child is invoked directly, without a global Lua init.
local literal_driver = os.getenv("ERGOPTI_LITERAL_DRIVER_ROOT")
if literal_driver and literal_driver ~= "" then
	local literal_shared = assert(os.getenv("ERGOPTI_LITERAL_SHARED_ROOT"), "literal shared root unavailable")
	assert(loadfile(literal_driver .. "/core/lifecycle/engine/literal_module_loader.lua"))().install(literal_driver, literal_shared, os.getenv("ERGOPTI_RUNTIME_PREFIX"), os.getenv("ERGOPTI_LITERAL_DIRECT") == "1" and "child-direct" or (os.getenv("ERGOPTI_LITERAL_DAEMON") == "1" and "daemon" or nil))
end


--- ==============================================================================
--- MODULE: Resident Accessibility Focus Worker (Linux)
--- DESCRIPTION:
--- Runs libatspi outside the input process. Focus notifications publish unknown
--- before any potentially blocking traversal. The private pipe contains only
--- role, native identity, monotonic lifecycle receipts and the active window's
--- new title, never a field's text or name.
--- A new title of that window keeps the focused field: an editor marks its
--- document modified at the first key and a page counts its messages while one
--- types. The title is sent with the field it belongs to, for the daemon to
--- judge its private-window rule again.
--- A selection request ("S<n>", sent only when a replacement fires in a browser)
--- adds the focused field's selected length, a count read from offsets.
--- Besides focus, activation and the active frame's name, the focused control's
--- role change is an event: a field turned into a password field on the same
--- object sends no focus event (a GTK entry hidden with set_visibility), and a
--- physical key reads this worker's last receipt without asking again.
--- A caret move in the focused field ("object:text-caret-moved") sends its caret
--- rectangle, geometry read from character extents: the tooltip follows the
--- caret from these events instead of asking AT-SPI on each render.
--- Chromium sends no role event when a page turns the focused field into a
--- password field: the worker asks the field its role again on each caret move
--- it reads, so from the first character typed there, and at the latest one
--- receipt lease after its last answer.
--- The same moves say when the field took a paste ("P<n>:<length>", announced
--- where no clipboard owner can tell): offsets alone (atspi/paste_watch.lua).
--- The session's lock and sleep signals (session_signals.lua) come by the same pipe.
--- ==============================================================================

local M = {}

--- The AT-SPI events the worker listens to. The role event is what tells an
--- ordinary field that becomes a password field without losing the focus.
M.EVENT_TYPES = { "object:state-changed:focused", "window:activate", "window:deactivate",
	"object:property-change:accessible-name", "object:property-change:accessible-role",
	"object:text-caret-moved" }

--- Owns one native AT-SPI listener until its parent or accessibility bus leaves.
--- @param pipe_path string Private daemon-owned FIFO.
--- @param parent_pid number Exact native daemon process.
--- @param heartbeat_ms number Shared privacy scheduling interval.
--- @param control_path string Private refresh request FIFO.
--- @return boolean completed
function M.run(pipe_path, parent_pid, heartbeat_ms, control_path)
	-- libatspi may synchronously deliver Lua listeners from a GetState/GetRole
	-- FFI call. Compiled FFI reentry panics, so only this dedicated child uses
	-- the interpreter; merely importing the module leaves the daemon JIT alone.
	require("jit").off()
	local ffi = require("ffi")
	ffi.cdef([[
		int open(const char *path, int flags, ...);
		long write(int fd, const void *buffer, unsigned long count);
		long read(int fd, void *buffer, unsigned long count);
		int close(int fd);
		int getppid(void);
		int prctl(int option, ...);
		int atspi_init(void);
		int atspi_exit(void);
		typedef struct _AtspiAccessible AtspiAccessible;
		typedef struct { char *type; AtspiAccessible *source; int detail1; } ErgoptiAtspiEventPrefix;
		AtspiAccessible *atspi_get_desktop(int index);
		void atspi_accessible_clear_cache(AtspiAccessible *object);
		void atspi_set_timeout(int timeout, int startup_timeout);
		void *atspi_get_a11y_bus(void);
		void *atspi_event_listener_new(void (*callback)(void *, void *), void *data, void *destroy);
		int atspi_event_listener_register(void *listener, const char *type, void **error);
		int atspi_event_listener_deregister(void *listener, const char *type, void **error);
		unsigned long atspi_event_get_type(void);
		void g_boxed_free(unsigned long type, void *boxed);
		void g_object_unref(void *object);
		void *g_object_ref(void *object);
		void g_error_free(void *error);
		int dbus_connection_get_is_connected(void *connection);
		void *g_main_loop_new(void *context, int running);
		void g_main_loop_run(void *loop);
		void g_main_loop_quit(void *loop);
		void g_main_loop_unref(void *loop);
		unsigned int g_timeout_add(unsigned int interval, int (*callback)(void *), void *data);
		int g_source_remove(unsigned int id);
		unsigned int g_idle_add(int (*callback)(void *), void *data);
		unsigned int g_unix_fd_add(int fd, int conditions, int (*callback)(int, int, void *), void *data);
	]])
	local atspi = ffi.load("libatspi.so.0")
	local glib = ffi.load("libglib-2.0.so.0")
	local gobject = ffi.load("libgobject-2.0.so.0")
	local dbus = ffi.load("libdbus-1.so.3")
	local Focus = require("platform.focus.atspi_focus")
	local AtspiCaret = require("platform.focus.atspi_caret")
	local FieldState = require("platform.focus.atspi.field_state")
	local ObjectName = require("platform.focus.atspi.object_name")
	local MAX_TITLE_BYTES = require("platform.focus.compositor_focus").MAX_TITLE_BYTES
	local Json = require("core.text.engine.json")
	local Monotonic = require("core.logger.engine.monotonic")
	local timeout_ms = require("core.timing.engine.timings").ms("privacy", "atspi_probe_timeout_ms")

	-- PR_SET_PDEATHSIG closes the detached helper even after an unclean SIGKILL.
	-- Checking the original parent after prctl closes the startup parent-death race.
	assert(ffi.C.prctl(1, ffi.cast("unsigned long", 9), 0, 0, 0) == 0, "parent lifetime binding failed")
	assert(tonumber(ffi.C.getppid()) == parent_pid, "focus worker parent already exited")
	local descriptor = ffi.C.open(pipe_path, 1 + 524288) -- O_WRONLY | O_CLOEXEC.
	assert(descriptor >= 0, "private focus pipe could not be opened")
	local sequence, request, dirty, failed = 0, 0, true, false
	local control = ffi.C.open(control_path, 2048 + 524288)
	assert(control >= 0, "private focus request pipe could not be opened")
	local control_source, idle_source, caret_source = nil, nil, nil
	local control_callback, idle_callback, caret_callback = nil, nil, nil
	local loop, listener, timer = nil, nil, nil
	local event_callback, timer_callback = nil, nil
	local registered = {}

	local accessibility, session_signals = nil, false
	local function emit(kind, snapshot, caret, title, paste)
		sequence = sequence + 1
		local message = { kind = kind, sequence = sequence, request = request, at_ms = Monotonic.now_ms(), paste = paste }
		if kind == "ready" then message.accessibility, message.session_signals = accessibility, session_signals end
		if caret then
			message.x, message.y, message.w, message.h = caret.x, caret.y, caret.w, caret.h
		end
		if snapshot then
			message.role = snapshot.role
			message.active_scope = snapshot.active_scope == true
			message.bus = snapshot.native_bus_name
			message.path = snapshot.native_object_path
			message.selected = snapshot.selected
			message.title = title
		end
		local encoded = Json.encode(message) .. "\n"
		assert(ffi.C.write(descriptor, encoded, #encoded) == #encoded, "private focus pipe write failed")
	end
	local handles = nil
	local paste_watch = require("platform.focus.atspi.paste_watch").new(
		function() return Focus._native_watch_caret_offset(handles) end,
		function(number) emit("pasted", nil, nil, nil, number) end)
	local needs_scan = true
	local focus_generation, publishing = 0, false
	-- Another object said it took the focus: the held field is not asked whether it still
	-- has it. Chrome moves the focus from a page to its own window in two steps, and the
	-- page's field answers yes until the second, while a password is already typed.
	-- For the same reason an answer that found two fields is asked once more, later.
	local focus_moved, settling = false, false
	-- The object of the last focus event, kept until the next one.
	local named = nil
	local function name_focus(source)
		if named ~= nil then gobject.g_object_unref(named) end
		named = source ~= nil and gobject.g_object_ref(source) or nil
	end
	--- Sends the active window's new title with the field it holds. An oversized
	--- one is not cut, which could lose the words that tell a private window: the
	--- receipt is withdrawn instead.
	--- @param generation number The focus generation the name event came in.
	--- @return boolean sent
	local function emit_title(generation)
		local title = handles and ObjectName.read(handles.window)
		if generation ~= focus_generation or not handles or not title or #title > MAX_TITLE_BYTES then return false end
		emit("title", handles.snapshot, nil, title)
		return true
	end
	-- The request that asked the selected length too ("S<n>"), nil for none.
	local selection_request = nil
	-- When the held field last answered its role.
	local role_read_at = 0
	--- Adds the selected length to the answer of a selection request only.
	--- Read before the caller's generation check: the text interface may
	--- deliver callbacks synchronously, as GetState does.
	local function with_selection(snapshot, conclusive, owned, captured_request)
		if conclusive == true and snapshot and selection_request == captured_request then
			snapshot.selected = Focus._native_watch_selection_length(owned)
		end
	end
	local function sample(generation, captured_request)
		if focus_moved then
			focus_moved, settling = false, true
			Focus._release_native_watch_focus(handles)
			handles = nil
		end
		if handles then
			local snapshot, conclusive = Focus._check_native_watch_focus(handles)
			with_selection(snapshot, conclusive, handles, captured_request)
			-- GetState/GetRole may synchronously deliver focus or request
			-- callbacks. Their new authority cannot label this older query.
			if generation ~= focus_generation or captured_request ~= request then
				Focus._release_native_watch_focus(handles)
				handles, needs_scan, dirty = nil, true, true
				return
			end
			if conclusive == true then
				-- The title message and the next role check read the held field.
				handles.snapshot.role, role_read_at = snapshot.role, Monotonic.now_ms()
				emit("snapshot", snapshot)
				return
			end
			Focus._release_native_watch_focus(handles)
			handles = nil
			needs_scan = true
			emit("unknown")
			return
		end
		local snapshot, conclusive, retained, absent = Focus._get_native_watch_snapshot(named)
		with_selection(snapshot, conclusive, retained, captured_request)
		if generation ~= focus_generation or captured_request ~= request then
			Focus._release_native_watch_focus(retained)
			needs_scan, dirty = true, true
			return
		end
		handles = retained
		role_read_at = Monotonic.now_ms()
		needs_scan = false
		-- "absent": the focused window is on no application of the bus, a fact
		-- the daemon reports, unlike a walk that failed or found two fields.
		settling = settling and conclusive ~= true and absent ~= true
		if conclusive == true then emit("snapshot", snapshot) elseif absent == true then emit("absent") else emit("unknown") end
	end
	local function publish()
		if publishing then dirty = true; return end
		publishing = true
		local accepted, reason = pcall(sample, focus_generation, request)
		publishing = false
		if not accepted then error(reason, 0) end
	end
	local function abort()
		failed = true
		if loop ~= nil then glib.g_main_loop_quit(loop) end
	end
	local function schedule()
		dirty = true
		if idle_source == nil then
			idle_source = glib.g_idle_add(idle_callback, nil)
			assert(idle_source ~= 0, "native focus refresh scheduling failed")
		end
	end
	--- Asks the held field its role again and withdraws its receipt when it
	--- changed without an event. An application too busy to answer within one
	--- heartbeat keeps its receipt: silence is no news of the field.
	--- @return boolean unchanged
	local function confirm_role()
		role_read_at = Monotonic.now_ms()
		local role = FieldState.role_of(handles.focus, heartbeat_ms)
		if role == nil or role == handles.snapshot.role then return true end
		focus_generation = focus_generation + 1
		emit("unknown"); schedule()
		return false
	end
	-- A caret move is read from an idle callback, off the event callback: the
	-- extents calls may deliver further callbacks synchronously, as GetState does.
	-- A read costs three bus calls, so a program that moves its caret in a loop
	-- is read at most once per [tooltip] caret_follow_min_interval_ms; the last
	-- move of a burst is always read.
	local caret_interval_ms = require("core.timing.engine.timings").ms("tooltip", "caret_follow_min_interval_ms")
	local caret_read_at = nil
	local function schedule_caret()
		if caret_source == nil then
			local now = Monotonic.now_ms()
			local wait_ms = caret_read_at and math.ceil(caret_interval_ms - (now - caret_read_at)) or 0
			if wait_ms > 0 then
				caret_read_at = now + wait_ms
				caret_source = glib.g_timeout_add(wait_ms, caret_callback, nil)
			else
				caret_read_at = now
				caret_source = glib.g_idle_add(caret_callback, nil)
			end
			assert(caret_source ~= 0, "native caret refresh scheduling failed")
		end
	end
	-- The field whose caret was last located. The daemon drops the caret with
	-- each focus change, and a field that just took the focus sends no caret
	-- move until the user types: its caret is read once with its receipt.
	local located_handles, located_generation = nil, nil
	local function publish_and_locate()
		publish()
		if handles and (handles ~= located_handles or focus_generation ~= located_generation) then
			located_handles, located_generation = handles, focus_generation
			paste_watch.focused()
			schedule_caret()
		end
	end
	--- Whether an event leaves what is known of the focus as it was, once its own part is done.
	local function is_settled(kind, native)
		-- A caret move changes no focus: only the focused field's own is read.
		if kind == "object:text-caret-moved" then
			if handles and handles.focus == native.source then
				paste_watch.moved(tonumber(native.detail1))
				schedule_caret()
			end
			return true
		end
		-- Names of child controls or background windows do not change the
		-- active frame policy. Compare native objects, never label text.
		if kind == "object:property-change:accessible-name" then
			if not handles or handles.window ~= native.source then return true end
			if emit_title(focus_generation) then schedule(); return true end
		end
		-- The receipt carries the focused control's role: only that
		-- control's role change can make it stale. Without a retained
		-- control a scan is already pending.
		return kind == "object:property-change:accessible-role" and (not handles or handles.focus ~= native.source)
	end
	--- Hears one event of the desktop.
	local function hear(native)
		local kind = native.type ~= nil and ffi.string(native.type) or ""
		if is_settled(kind, native) then return end
		if kind == "object:state-changed:focused" and tonumber(native.detail1) == 1 then
			name_focus(native.source)
			if not handles or handles.focus ~= native.source then focus_moved = true end
		end
		focus_generation = focus_generation + 1
		paste_watch.forget()
		emit("unknown"); schedule()
	end
	local ok, error_message = pcall(function()
		emit("unknown")
		-- Before the listener starts: an application that registers on the
		-- switch then appears in the first scan. A refused switch is reported,
		-- never fatal: GTK windows are on the bus either way.
		local switched, status = pcall(require("platform.focus.atspi_switch").turn_on, ffi, glib, gobject, timeout_ms)
		accessibility = switched and status or "unavailable"
		local watched, subscribed = pcall(require("platform.system.session_signals").watch, ffi, glib,
			function() emit("session_left") end)
		session_signals = watched and subscribed == true
		atspi.atspi_set_timeout(timeout_ms, timeout_ms)
		assert(atspi.atspi_init() == 0, "AT-SPI listener initialization failed")
		loop = glib.g_main_loop_new(nil, 0)
		-- LuaJIT takes a NULL pointer for a true value: it is compared, never tested.
		assert(loop ~= nil, "main loop unavailable")
		idle_callback = ffi.cast("int (*)(void *)", function()
			idle_source = nil
			local accepted = pcall(function()
				dirty = false
				publish_and_locate()
				if needs_scan then schedule() end
			end)
			if not accepted then abort() end
			return 0
		end)
		caret_callback = ffi.cast("int (*)(void *)", function()
			caret_source = nil
			local accepted = pcall(function()
				if publishing or not handles or not confirm_role() then return end
				local caret = AtspiCaret.native_rect(handles)
				if caret then emit("caret", nil, caret) end
			end)
			if not accepted then abort() end
			return 0
		end)
		event_callback = ffi.cast("void (*)(void *, void *)", function(event)
			local accepted = pcall(function()
				hear(ffi.cast("ErgoptiAtspiEventPrefix *", event))
			end)
			gobject.g_boxed_free(atspi.atspi_event_get_type(), event)
			if not accepted then abort() end
		end)
		listener = atspi.atspi_event_listener_new(event_callback, nil, nil)
		assert(listener ~= nil, "AT-SPI listener allocation failed")
		for _, event_type in ipairs(M.EVENT_TYPES) do
			local error_slot = ffi.new("void *[1]")
			local admitted = atspi.atspi_event_listener_register(listener, event_type, error_slot) ~= 0
			if error_slot[0] ~= nil then glib.g_error_free(error_slot[0]); admitted = false end
			assert(admitted, "AT-SPI focus subscription failed")
			registered[#registered + 1] = event_type
		end

		local control_buffer, control_pending = ffi.new("char[4096]"), ""
		--- Runs one line of the daemon: a focus request, or a paste to look for.
		local function obey(line)
			local paste, length = line:match("^P(%d+):(%d+)$")
			if paste then paste_watch.announce(tonumber(paste), tonumber(length)); return end
			local kind, number = line:match("^([RS])(%d+)$")
			local next_request = tonumber(number)
			assert(next_request and next_request > request, "native focus request sequence invalid")
			request = next_request
			selection_request = kind == "S" and next_request or nil
			schedule()
		end
		control_callback = ffi.cast("int (*)(int, int, void *)", function()
			local accepted = pcall(function()
				local count = tonumber(ffi.C.read(control, control_buffer, 4096))
				assert(count >= 0 or ffi.errno() == 11, "native focus request read failed")
				if count <= 0 then return end
				control_pending = control_pending .. ffi.string(control_buffer, count)
				assert(#control_pending <= 4096, "native focus request exceeded bound")
				while true do
					local newline = control_pending:find("\n", 1, true)
					if not newline then break end
					obey(control_pending:sub(1, newline - 1))
					control_pending = control_pending:sub(newline + 1)
				end
			end)
			if not accepted then abort(); control_source = nil; return 0 end
			return 1
		end)
		control_source = glib.g_unix_fd_add(control, 1, control_callback, nil)
		assert(control_source ~= 0, "native focus request watch refused")
		emit("ready")
		timer_callback = ffi.cast("int (*)(void *)", function()
			local accepted = pcall(function()
				local bus = atspi.atspi_get_a11y_bus()
				assert(tonumber(ffi.C.getppid()) == parent_pid and bus ~= nil
					and dbus.dbus_connection_get_is_connected(bus) ~= 0, "focus listener authority ended")
				if dirty or settling then
					dirty, settling = false, false
					publish_and_locate()
				else
					emit("heartbeat")
					if handles and Monotonic.now_ms() - role_read_at >= timeout_ms then confirm_role() end
				end
				if needs_scan then schedule() end
			end)
			if not accepted then abort(); timer = nil; return 0 end
			return 1
		end)
		timer = glib.g_timeout_add(heartbeat_ms, timer_callback, nil)
		assert(timer ~= 0, "AT-SPI listener timer refused")
		dirty = false
		publish_and_locate()
		glib.g_main_loop_run(loop)
	end)
	if timer then glib.g_source_remove(timer) end
	if control_source then glib.g_source_remove(control_source) end
	if idle_source then glib.g_source_remove(idle_source) end
	if caret_source then glib.g_source_remove(caret_source) end
	if listener ~= nil then
		for _, event_type in ipairs(registered) do
			local error_slot = ffi.new("void *[1]")
			atspi.atspi_event_listener_deregister(listener, event_type, error_slot)
			if error_slot[0] ~= nil then glib.g_error_free(error_slot[0]) end
		end
		gobject.g_object_unref(listener)
	end
	if loop ~= nil then glib.g_main_loop_unref(loop) end
	if event_callback then event_callback:free() end
	if timer_callback then timer_callback:free() end
	if control_callback then control_callback:free() end
	if idle_callback then idle_callback:free() end
	if caret_callback then caret_callback:free() end
	Focus._release_native_watch_focus(handles)
	name_focus(nil)
	atspi.atspi_exit()
	assert(ffi.C.close(control) == 0, "private focus request pipe did not close")
	assert(ffi.C.close(descriptor) == 0, "private focus pipe did not close")
	if not ok then error(error_message, 0) end
	return not failed
end

if type(arg) == "table" and type(arg[0]) == "string"
	and arg[0]:match("/atspi_focus_watch_worker%.lua$") then
	local shared_lua = arg[5]
	assert(type(shared_lua) == "string" and shared_lua ~= "", "canonical shared Lua directory unavailable")
	if literal_driver then
		local resolver = assert(package.loaded["core.lifecycle.engine.literal_module_loader"])
		resolver.prepend({ { ".", ".lua" }, { ".", "/init.lua" },
			{ shared_lua, ".lua" }, { shared_lua, "/init.lua" } })
	else
		package.path = "./?.lua;./?/init.lua;" .. shared_lua .. "/?.lua;" .. shared_lua .. "/?/init.lua;" .. package.path
	end
	local ok, completed = pcall(M.run, arg[1], tonumber(arg[2]), tonumber(arg[3]), arg[4])
	if not ok or completed ~= true then
		io.stderr:write("Native accessibility focus worker stopped without authority.\n")
		os.exit(1)
	end
end

return M
