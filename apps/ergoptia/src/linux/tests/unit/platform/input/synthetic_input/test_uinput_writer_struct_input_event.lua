--- tests/unit/platform/input/synthetic_input/test_uinput_writer_struct_input_event.lua

--- ==============================================================================
--- MODULE: uinput Writer Contract
--- DESCRIPTION:
--- Pins the non-forking emit channel: the exact bytes it puts on /dev/uinput,
--- the order it configures the device in, and the fact that emitting does not
--- spawn anything.
---
--- WHY BYTE-LEVEL:
--- This adapter's entire job is to hand the kernel a correctly-shaped
--- `struct input_event`. A wrong field offset does not raise — write() returns
--- the byte count either way — it just produces a key nobody pressed, or
--- nothing at all. There is no return value to assert and no exception to catch,
--- so the bytes ARE the contract. Checking "open() returned true" would pass on
--- an adapter that writes 24 zero bytes.
---
--- WHY IT NEEDS NO HARDWARE:
--- All syscalls go through a swappable backend. These tests bind a recorder, so
--- the encoding and the ioctl sequence are verified on any interpreter, with no
--- /dev/uinput and no LuaJIT. What still needs real hardware is only the last
--- link — that the kernel accepts the device — and that is precisely the part
--- these assertions make safe to attempt.
--- ==============================================================================

package.loaded["tests.support.platform.input.synthetic_input.uinput_writer_fixture"] = nil
local Fixture = require("tests.support.platform.input.synthetic_input.uinput_writer_fixture")
local helpers, recorder, le, owned_channel =
	Fixture.helpers, Fixture.recorder, Fixture.le, Fixture.owned_channel




-- ====================================================
-- ====================================================
-- ======= 1/ The wire format the kernel reads ========
-- ====================================================
-- ====================================================

helpers.describe("uinput_writer: every byte of an event frame", function()
	helpers.it("packs every field little-endian, whatever its bytes (uinput-frame-bytes)", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		--- One field built byte by byte, the way the kernel reads it.
		local function field(value, width)
			if value < 0 then value = value + 2 ^ (8 * width) end
			local bytes = {}
			for index = 1, width do
				bytes[index] = string.char(value % 256)
				value = math.floor(value / 256)
			end
			return table.concat(bytes)
		end
		local time_width = (require("platform.input.event").native_size() - 8) / 2
		local compared = 0
		for _, ev_type in ipairs({ 0, 1, 2, 4, 0x1f }) do
			for _, code in ipairs({ 0, 1, 30, 255, 256, 0x130, 0x2ff }) do
				for _, value in ipairs({ 0, 1, 2, -1, -120, 255, 256, 65536, 0x7fffffff, -0x80000000 }) do
					local payload = field(ev_type, 2) .. field(code, 2) .. field(value, 4)
					helpers.assert_eq(U.encode_event(ev_type, code, value), field(0, time_width):rep(2) .. payload)
					helpers.assert_eq(U.encode_event(ev_type, code, value, 5, 700001),
						field(5, time_width) .. field(700001, time_width) .. payload)
					compared = compared + 1
				end
			end
		end
		helpers.assert_eq(compared, 350)
	end)
end)

helpers.describe("uinput_writer: struct input_event encoding", function()
	helpers.it("uses the measured 32-bit input_event ABI for output (uinput-32-bit-event)", function()
		local Input = require("platform.input.event")
		local native_size, writer_before = Input.native_size, package.loaded["platform.input.uinput_writer"]
		Input.native_size = function() return 16 end
		local ok, writer = pcall(helpers.load_module, "platform.input.uinput_writer")
		Input.native_size = native_size
		package.loaded["platform.input.uinput_writer"] = writer_before
		helpers.assert_true(ok)
		local event = writer.encode_event(1, 30, 1, 2, 3)
		helpers.assert_eq(#event, 16, "32-bit uinput accepts a 16-byte input_event")
		helpers.assert_eq(le(event, 1, 4), 2)
		helpers.assert_eq(le(event, 5, 4), 3)
		helpers.assert_eq(le(event, 9, 2), 1)
		helpers.assert_eq(le(event, 11, 2), 30)
		helpers.assert_eq(le(event, 13, 4), 1)
	end)

	helpers.it("is exactly 24 bytes with the fields at the 64-bit offsets", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local ev = U.encode_event(U.EV_KEY, 30, 1)

		helpers.assert_eq(#ev, U.INPUT_EVENT_SIZE,
			"struct input_event is 24 bytes on 64-bit (timeval 16 + type 2 + code 2 + value 4); "
			.. "a short struct makes the kernel read the next event's bytes as this one's fields")

		-- timeval occupies bytes 1..16 and is left zero: the kernel stamps events
		-- arriving from uinput itself.
		helpers.assert_eq(le(ev, 1, 8), 0, "tv_sec must default to 0")
		helpers.assert_eq(le(ev, 9, 8), 0, "tv_usec must default to 0")

		helpers.assert_eq(le(ev, 17, 2), U.EV_KEY, "type must sit at offset 16 (1-based 17)")
		helpers.assert_eq(le(ev, 19, 2), 30, "code must sit at offset 18 (1-based 19)")
		helpers.assert_eq(le(ev, 21, 4), 1, "value must sit at offset 20 (1-based 21)")
	end)

	helpers.it("packs little-endian, so a multi-byte code is not byte-swapped", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		-- 0x0130 = KEY_MAX-ish territory; the two bytes must be 0x30, 0x01.
		local ev = U.encode_event(U.EV_KEY, 0x0130, 1)
		helpers.assert_eq(ev:byte(19), 0x30, "low byte of code first")
		helpers.assert_eq(ev:byte(20), 0x01, "high byte of code second")
	end)

	helpers.it("encodes a negative value as two's complement", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local ev = U.encode_event(U.EV_KEY, 30, -1)
		helpers.assert_eq(le(ev, 21, 4), 0xFFFFFFFF,
			"value is __s32; -1 must be 0xFFFFFFFF, not a truncated 0")
	end)

	helpers.it("encodes uinput_setup as 92 bytes with a NUL-padded name", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local setup = U.encode_setup()
		helpers.assert_eq(#setup, 92,
			"struct uinput_setup is input_id (8) + name[80] + ff_effects_max (4); the ioctl "
			.. "request number itself encodes that size, so a different length is rejected")
		helpers.assert_eq(setup:sub(9, 16), "Ergopti ",
			"the device name starts at offset 8, right after struct input_id")
		helpers.assert_eq(setup:byte(88), 0, "name[] must be NUL-padded to its full 80 bytes")
	end)

end)




-- ====================================================
-- ====================================================
-- ======= 2/ Device creation order ===================
-- ====================================================
-- ====================================================

helpers.describe("uinput_writer: device creation", function()

	helpers.it("registers every capability BEFORE UI_DEV_CREATE", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)

		helpers.assert_true(U.open(), "open() must succeed against a working backend")

		local create_at = nil
		local last_capability_at = 0
		for i, call in ipairs(rec.ioctls) do
			if call.request == U.UI_DEV_CREATE then create_at = i end
			if call.request == U.UI_SET_EVBIT or call.request == U.UI_SET_KEYBIT then
				last_capability_at = i
			end
		end

		helpers.assert_true(create_at ~= nil, "UI_DEV_CREATE must be issued")
		helpers.assert_true(last_capability_at < create_at,
			"every UI_SET_EVBIT/UI_SET_KEYBIT must precede UI_DEV_CREATE: the kernel freezes the "
			.. "capability bits at creation, and a key registered afterwards succeeds while doing "
			.. "nothing — which surfaces only as one key silently not working")

		U._reset_backend()
	end)

	helpers.it("registers EV_KEY and the full keycode range it claims", function()		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)
		U.open()

		local keybits, saw_ev_key, saw_ev_syn = {}, false, false
		for _, call in ipairs(rec.ioctls) do
			if call.request == U.UI_SET_KEYBIT then keybits[call.arg] = true end
			if call.request == U.UI_SET_EVBIT and call.arg == U.EV_KEY then saw_ev_key = true end
			if call.request == U.UI_SET_EVBIT and call.arg == U.EV_SYN then saw_ev_syn = true end
		end

		helpers.assert_true(saw_ev_key, "EV_KEY must be enabled or the device reports no keys at all")
		helpers.assert_true(saw_ev_syn, "EV_SYN must be enabled or no SYN_REPORT is ever delivered")
		-- The BTN_* blocks belong to the separate pointer device: a keyboard
		-- advertising them was classified as a mouse and a joystick by udev.
		local function button(code) return (code >= 0x100 and code <= 0x15f) or code >= 0x2c0 end
		for code = 1, U.KEY_CODE_MAX do
			if button(code) then
				helpers.assert_true(keybits[code] == nil, "button " .. code .. " must not make the keyboard a mouse")
			else
				helpers.assert_true(keybits[code] == true,
					"keycode " .. code .. " was never registered — an unregistered code is dropped "
					.. "silently by the kernel, so that one key would simply stop working under a grab")
			end
		end

		U._reset_backend()
	end)

	helpers.it("key-range: covers the whole EV_KEY space up to KEY_MAX", function()
		-- Regression: the device registered only 1..255, so any physical key
		-- with a code above 255 (KEY_OK at 352 and the other extended keys a
		-- keyboard reports) was swallowed by the grab and then "re-emitted"
		-- to a device that cannot emit it — the write succeeds while the
		-- application never sees the key. Looping to U.KEY_CODE_MAX cannot
		-- catch a truncation, so the bound itself is pinned to the kernel's
		-- KEY_MAX from linux/input-event-codes.h, the same 0x2FF the
		-- keyboard hook forwards.
		local U = helpers.load_module("platform.input.uinput_writer")
		helpers.assert_eq(U.KEY_CODE_MAX, 0x2FF,
			"the virtual keyboard must span every evdev keycode the hook can forward, "
			.. "not just the low 255: 512 ioctls saved once at startup cost every high key")
		local rec = recorder()
		U._set_backend(rec.backend)
		U.open()

		local keybits = {}
		for _, call in ipairs(rec.ioctls) do
			if call.request == U.UI_SET_KEYBIT then keybits[call.arg] = true end
		end
		helpers.assert_true(keybits[352] == true,
			"KEY_OK (352) must be registered: a grabbed extended key re-emitted to an "
			.. "unregistered code is dropped silently after UI_DEV_CREATE freezes the bits")
		helpers.assert_true(keybits[0x2BF] == true,
			"the last keyboard key below the trigger-happy buttons must be registered — the top of the range is the point of the range")

		U._reset_backend()
	end)

	-- KDE Plasma 6 (2026-11-25): one device advertising keys, BTN_LEFT and
	-- REL_X/REL_Y was a mouse to udev, and the desktop disabled the touchpad
	-- for as long as the daemon ran. Pointer output has its own device, made
	-- only when a mouse report is forwarded and destroyed once released.
	helpers.it("keeps the keyboard free of pointer capabilities and creates the pointer device on demand (layer-wheel-linux)", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local next_fd, ioctls, writes, closed = 40, {}, {}, {}
		U._set_backend({
			open = function() next_fd = next_fd + 1; return next_fd end,
			ioctl = function(fd, request, arg) ioctls[#ioctls + 1] = { fd = fd, request = request, arg = arg }; return true end,
			write = function(fd, bytes) writes[#writes + 1] = { fd = fd, bytes = bytes }; return true end,
			close = function(fd) closed[#closed + 1] = fd; return true end,
		})
		helpers.assert_true(U.open())
		local keyboard = next_fd
		local function bits(fd)
			local result = { ev = {}, key = {}, rel = {}, name = nil }
			for _, call in ipairs(ioctls) do
				if call.fd == fd then
					if call.request == U.UI_SET_EVBIT then result.ev[call.arg] = true end
					if call.request == U.UI_SET_KEYBIT then result.key[call.arg] = true end
					if call.request == U.UI_SET_RELBIT then result.rel[call.arg] = true end
					if type(call.arg) == "string" and #call.arg == 92 then result.name = call.arg:sub(9, 88):gsub("%z+$", "") end
				end
			end
			return result
		end
		local kb = bits(keyboard)
		helpers.assert_nil(kb.ev[U.EV_REL], "the keyboard has no EV_REL")
		helpers.assert_eq(next(kb.rel), nil, "the keyboard has no relative axis")
		helpers.assert_nil(kb.key[0x110], "the keyboard has no BTN_LEFT")
		helpers.assert_eq(kb.name, "Ergopti Virtual Keyboard")
		helpers.assert_eq(U.has_pointer(), false, "no pointer device before any pointer report")

		helpers.assert_true(U.emit_relative(0x00, 3))
		helpers.assert_true(U.emit(0x110, 1), "a forwarded button goes to the pointer device")
		local pointer = next_fd
		helpers.assert_true(pointer ~= keyboard)
		local pt = bits(pointer)
		helpers.assert_eq(pt.name, "Ergopti Virtual Pointer")
		helpers.assert_true(pt.ev[U.EV_REL] and pt.key[0x110] and pt.key[0x111] and pt.key[0x112], "a mouse's axes and buttons")
		for _, axis in ipairs({ 0x00, 0x01, 0x06, 0x08, 0x0b, 0x0c }) do
			helpers.assert_true(pt.rel[axis] == true, "relative axis " .. axis .. " is registered")
		end
		helpers.assert_nil(pt.key[30], "the pointer has no keyboard key")
		for _, write in ipairs(writes) do helpers.assert_eq(write.fd, pointer, "pointer reports never reach the keyboard") end
		helpers.assert_true(U.emit(30, 1) and U.emit(30, 0))
		helpers.assert_eq(writes[#writes].fd, keyboard, "keys stay on the keyboard")

		helpers.assert_true(U.emit(0x110, 0))
		helpers.assert_true(U.release_pointer(), "a released mouse retires the pointer device")
		helpers.assert_eq(U.has_pointer(), false)
		helpers.assert_eq(closed, { pointer })
		helpers.assert_true(U.emit_relative(0x08, -1), "a later report recreates it")
		helpers.assert_true(U.has_pointer())
		helpers.assert_true(U.close())
		helpers.assert_eq(U.has_pointer(), false, "closing the keyboard retires the pointer device too")
		helpers.assert_eq(#closed, 3)
		U._reset_backend()
	end)

	helpers.it("keeps the owned pointer device while a forwarded button is down and retires it with the output", function()
		local U, rec, capability = owned_channel()
		helpers.assert_true(capability ~= nil)
		helpers.assert_true(U.emit_owned(capability, 0x110, 1))
		helpers.assert_true(U.has_pointer())
		helpers.assert_eq(U.release_pointer(), false, "a held button keeps its device")
		helpers.assert_true(U.emit_owned(capability, 0x110, 0))
		helpers.assert_true(U.release_pointer())
		helpers.assert_true(U.output_current(capability), "retiring the pointer leaves the keyboard output current")
		helpers.assert_true(U.emit_owned(capability, 0x111, 1) and U.emit_owned(capability, 0x111, 0))
		local closed = rec.closed
		helpers.assert_true(U.close_owned(capability))
		helpers.assert_eq(rec.closed, closed + 2, "the owned retirement destroys both devices")
		helpers.assert_eq(U.has_pointer(), false)
		U._reset_backend()
	end)

	helpers.it("writes a relative report then a SYN_REPORT, and refuses what the device cannot send (layer-wheel-linux)", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)
		U.open()
		local before = #rec.writes
		helpers.assert_eq(U.emit_relative(0x08, -1), true)
		helpers.assert_eq(#rec.writes, before + 2, "one REL then one SYN")
		local rel, syn = rec.writes[before + 1], rec.writes[before + 2]
		helpers.assert_eq(le(rel, 17, 2), 0x02, "EV_REL")
		helpers.assert_eq(le(rel, 19, 2), 0x08, "REL_WHEEL")
		helpers.assert_eq(le(rel, 21, 4), 0xFFFFFFFF, "-1 as two's complement")
		helpers.assert_eq(le(syn, 17, 2), 0x00, "then EV_SYN")
		helpers.assert_eq(U.emit_relative(0x0a, 1), false, "REL_RESERVED is not an axis the device has")
		helpers.assert_eq(U.emit_relative(0x00, 1.5), false, "a fractional delta is refused")
		helpers.assert_eq(#rec.writes, before + 2, "a refused report writes nothing")
		U._reset_backend()
	end)

	helpers.it("passes the 92-byte setup struct to UI_DEV_SETUP, not an integer", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)
		U.open()

		local setup_arg = nil
		for _, call in ipairs(rec.ioctls) do
			if call.request == U.UI_DEV_SETUP then setup_arg = call.arg end
		end
		helpers.assert_eq(type(setup_arg), "string", "UI_DEV_SETUP takes a struct, not a scalar")
		helpers.assert_eq(#setup_arg, 92, "the struct must be the size the ioctl number encodes")

		U._reset_backend()
	end)

	helpers.it("opens /dev/uinput write-only, non-blocking and close-on-exec (cloexec-grab-outlives-daemon)", function()
		-- The virtual keyboard lives exactly as long as its descriptor. A child the
		-- daemon starts (`xdg-open … &`, the update relay) inherits a descriptor
		-- opened without O_CLOEXEC and keeps the device alive after the daemon
		-- dies, with any key the daemon had forwarded still held down on it: the
		-- kernel releases held keys only when the device is destroyed. Literals
		-- from fcntl.h, so a constant compared with itself cannot pass for 0.
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)

		helpers.assert_true(U.open(), "open() must succeed against a working backend")
		helpers.assert_eq(#rec.opened, 1, "the device node is opened exactly once")
		helpers.assert_eq(rec.opened[1], "/dev/uinput", "and it is the uinput node")
		helpers.assert_eq(rec.open_flags[1], 0x80801,
			"the flag word must be O_WRONLY (1) | O_NONBLOCK (0x800) | O_CLOEXEC (0x80000): "
			.. "without O_CLOEXEC a child the daemon starts keeps the virtual keyboard alive "
			.. "after the daemon dies")

		U._reset_backend()
	end)

	helpers.it("closes the descriptor and reports failure when an ioctl fails", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder({ fail_on = "ioctl", fail_req = 0x5501 }) -- UI_DEV_CREATE
		U._set_backend(rec.backend)

		helpers.assert_eq(U.open(), false, "a failed UI_DEV_CREATE must not report success")
		helpers.assert_eq(U.is_open(), false, "a failed open must leave the channel closed")
		helpers.assert_true(rec.closed >= 1,
			"the descriptor must be closed on the failure path — leaking it holds /dev/uinput open "
			.. "for the life of the daemon")

		U._reset_backend()
	end)

end)




-- ====================================================
-- ====================================================
-- ======= 3/ Emission ================================
-- ====================================================
-- ====================================================

helpers.describe("uinput_writer: emission", function()
	for _, mode in ipairs({ "direct", "owned" }) do
		helpers.it("forwards the signed 32-bit minimum relative delta on " .. mode .. " output (relative-int32-min)", function()
			local U, rec
			if mode == "owned" then U, rec = owned_channel()
			else U = helpers.load_module("platform.input.uinput_writer"); rec = recorder(); U._set_backend(rec.backend); assert(U.open()) end
			local before = #rec.writes
			local accepted = U.emit_relative(0, -2147483648)
			local event = rec.writes[before + 1]
			U._reset_backend()
			helpers.assert_true(accepted, "the minimum signed 32-bit event is valid")
			helpers.assert_eq(le(event, U.INPUT_EVENT_SIZE - 3, 4), 0x80000000)
		end)
	end
	helpers.it("forwards relative dial reports from a grabbed composite mouse (uinput-relative-dial)", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)
		assert(U.open())
		local before = #rec.writes
		local accepted = U.emit_relative(0x07, 1) -- REL_DIAL
		local writes = #rec.writes - before
		local registered = false
		for _, call in ipairs(rec.ioctls) do
			if call.request == 0x40045566 and call.arg == 0x07 then registered = true end
		end
		U._reset_backend()
		helpers.assert_true(registered, "REL_DIAL must be registered before device creation")
		helpers.assert_true(accepted)
		helpers.assert_eq(writes, 2, "dial motion and SYN are both forwarded")
	end)

	helpers.it("refuses out-of-range keycodes before their wire encoding wraps (uinput-keycode-boundary)", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)
		assert(U.open())
		local before = #rec.writes
		local accepted = {}
		for _, row in ipairs({ { 65566, 1 }, { 0, 1 }, { 30.5, 1 }, { 30, -1 }, { 30, 3 } }) do
			accepted[#accepted + 1] = U.emit(row[1], row[2])
		end -- 65566's low 16 bits encode KEY_A (30).
		local writes = #rec.writes - before
		U._reset_backend()
		helpers.assert_eq(accepted, { false, false, false, false, false })
		helpers.assert_eq(writes, 0, "an invalid key cannot inject another valid key")
	end)

	helpers.it("writes the key event and then a SYN_REPORT", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)
		U.open()

		local before = #rec.writes
		helpers.assert_true(U.emit(30, 1), "emit must report success against a working backend")
		helpers.assert_eq(#rec.writes - before, 2,
			"one key event plus one SYN_REPORT: without the SYN the kernel buffers the key and the "
			.. "application sees nothing, while every write still returns success")

		local key_ev = rec.writes[#rec.writes - 1]
		local syn_ev = rec.writes[#rec.writes]
		helpers.assert_eq(le(key_ev, 17, 2), U.EV_KEY, "the first write must be the EV_KEY event")
		helpers.assert_eq(le(key_ev, 19, 2), 30, "…carrying the requested keycode")
		helpers.assert_eq(le(syn_ev, 17, 2), U.EV_SYN, "the second write must be EV_SYN")
		helpers.assert_eq(le(syn_ev, 19, 2), U.SYN_REPORT, "…with code SYN_REPORT")
		helpers.assert_eq(le(syn_ev, 21, 4), 0, "…and value 0")

		U._reset_backend()
	end)

	helpers.it("passes the autorepeat value through unchanged", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)
		U.open()

		U.emit(30, 2)
		local key_ev = rec.writes[#rec.writes - 1]
		helpers.assert_eq(le(key_ev, 21, 4), 2,
			"an autorepeat (value 2) must be re-emitted as 2. The ydotool wire format has no "
			.. "representation for it and collapses it into a fresh press; this channel does not "
			.. "have to, and a pass-through that rewrites what it passes is not a pass-through")

		U._reset_backend()
	end)

	helpers.it("refuses to emit when the device was never opened", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)

		helpers.assert_eq(U.emit(30, 1), false, "emit must fail loudly before open()")
		helpers.assert_eq(#rec.writes, 0, "…and must not write anything")

		U._reset_backend()
	end)

	helpers.it("reports failure when the SYN write fails", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local ok_rec = recorder()
		U._set_backend(ok_rec.backend)
		U.open()

		-- Fail only the SYN by swapping the backend after the device is created.
		local calls = 0
		ok_rec.backend.write = function(_, bytes)
			calls = calls + 1
			return calls == 1 -- the key succeeds, the SYN does not
		end
		helpers.assert_eq(U.emit(30, 1), false,
			"a key written without its SYN_REPORT is invisible to the application, so reporting "
			.. "success there would hide a dead keystroke")

		U._reset_backend()
	end)

	helpers.it("does not flush an earlier unacknowledged key with a later report (legacy-syn-failure)", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		rec.backend.close = function() return true end
		U._set_backend(rec.backend)
		assert(U.open())
		local calls = 0
		rec.backend.write = function(_, bytes)
			calls = calls + 1
			rec.writes[#rec.writes + 1] = bytes
			return calls ~= 2 -- first KEY accepted; its SYN unacknowledged
		end
		local failed = U.emit(30, 1)
		local after_failure = #rec.writes
		local false_reopen = U.open()
		local successor = U.emit(31, 1)
		local after_successor = #rec.writes
		local retired, reopened = U.close(), nil
		if retired then reopened = U.open() end
		local after_reopen = reopened and U.emit(31, 1)
		U._reset_backend()
		helpers.assert_eq(failed, false)
		helpers.assert_eq(false_reopen, false, "an existing failed channel is not reopened")
		helpers.assert_eq(successor, false)
		helpers.assert_eq(after_successor, after_failure, "later SYN must not publish a possibly buffered key")
		helpers.assert_true(retired and reopened and after_reopen, "a recreated device can emit normally")
	end)

	helpers.it("reports failure when the EV_KEY write fails", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)
		U.open()

		local calls = 0
		rec.backend.write = function()
			calls = calls + 1
			return false
		end
		helpers.assert_eq(U.emit(30, 1), false,
			"an unwritten EV_KEY transition must reject the transaction")
		helpers.assert_eq(calls, 1,
			"SYN_REPORT must not be attempted after its key transition failed")

		U._reset_backend()
	end)

end)




-- ====================================================
-- ====================================================
-- ======= 4/ Availability fails closed ===============
-- ====================================================
-- ====================================================

helpers.describe("uinput_writer: availability", function()

	helpers.it("is unavailable, rather than raising, without FFI or /dev/uinput", function()
		-- This is the state of the machine running these tests: plain Lua, no
		-- /dev/uinput. The module must still LOAD and answer honestly, because
		-- the caller uses that answer to keep its existing channel.
		local U = helpers.load_module("platform.input.uinput_writer")
		U._reset_backend()
		-- Never the real node: a root test run probing it used to create it.
		U._set_path_for_test(os.tmpname() .. ".absent-uinput")
		local available = U.is_available()
		U._set_path_for_test(nil)
		helpers.assert_eq(type(available), "boolean",
			"is_available() must answer with a boolean rather than raising — the daemon calls it "
			.. "during startup to choose a channel")
	end)

	helpers.it("does not create a device merely by being asked whether it could", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)

		U.is_available()
		helpers.assert_eq(#rec.ioctls, 0,
			"a probe must have no side effects: is_available() is called on every startup path, "
			.. "and opening a device to answer it would leave a virtual keyboard behind each time")
		helpers.assert_eq(U.is_open(), false, "the probe must not leave the channel open")

		U._reset_backend()
	end)

	helpers.it("never creates the node it probes for", function()
		-- The failing shape: root, no uinput module loaded, so /dev/uinput is
		-- absent and /dev is writable. A write-mode probe created a regular
		-- file there, which then answered "available" to every later probe and
		-- shadowed the character device the module creates when it loads.
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)
		local absent = os.tmpname()
		os.remove(absent)
		U._set_path_for_test(absent)

		local available = U.is_available()
		local leftover = io.open(absent, "r")
		if leftover then leftover:close(); os.remove(absent) end
		U._set_path_for_test(nil)
		U._reset_backend()

		helpers.assert_eq(leftover, nil,
			"is_available() created " .. absent .. " — a probe must never create the node")
		helpers.assert_eq(available, false, "an absent node is not an available channel")
	end)

	helpers.it("reports a present node as available", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)
		local present = os.tmpname()
		U._set_path_for_test(present)

		local available = U.is_available()
		U._set_path_for_test(nil)
		U._reset_backend()
		os.remove(present)

		helpers.assert_eq(available, true, "a node this user can open is available")
	end)

	helpers.it("opens the probed node, not a hardcoded one", function()
		local U = helpers.load_module("platform.input.uinput_writer")
		local rec = recorder()
		U._set_backend(rec.backend)
		U._set_path_for_test("/tmp/ergopti-test-uinput")

		U.open()
		U.close()
		U._set_path_for_test(nil)
		U._reset_backend()

		helpers.assert_eq(rec.opened[1], "/tmp/ergopti-test-uinput",
			"open() must target the same node is_available() answered for")
	end)

end)




helpers.describe("uinput_writer: exact output custody", function()

	helpers.it("mints one opaque capability before the first native wire attempt", function()
		local writer, recorded, capability = owned_channel()
		helpers.assert_true(type(capability) == "table")
		helpers.assert_eq(next(capability), nil, "the capability must not expose a borrowed descriptor")
		helpers.assert_true(rawequal(writer.capture_output(), capability))
		helpers.assert_eq(writer.output_current(capability), true)
		local view = writer.output_view(capability)
		helpers.assert_eq(view.write_epoch, 0)
		helpers.assert_eq(view.fd, nil)
		helpers.assert_eq(view.backend, nil)
		view.write_epoch = 99
		helpers.assert_eq(writer.output_view(capability).write_epoch, 0)
		helpers.assert_eq(writer.close_owned(capability), true)
		helpers.assert_eq(recorded.closed, 1)
	end)

	helpers.it("refuses a forged capability even when __eq claims exact identity", function()
		local writer, recorded, capability = owned_channel()
		local equal = { __eq = function() return true end }
		setmetatable(capability, equal)
		local forged = setmetatable({}, equal)
		helpers.assert_eq(writer.output_current(forged), false)
		helpers.assert_eq(writer.output_view(forged), nil)
		helpers.assert_eq(writer.emit_owned(forged, 30, 1), false)
		helpers.assert_eq(writer.close_owned(forged), false)
		helpers.assert_eq(#recorded.writes, 0)
		helpers.assert_eq(writer.output_current(capability), true)
		helpers.assert_eq(writer.close_owned(capability), true)
	end)

	helpers.it("acknowledges actual KEY then SYN bytes and advances one complete-attempt epoch", function()
		local writer, recorded, capability = owned_channel()
		local emit = writer.emit
		helpers.assert_eq(writer.emit_owned(capability, 30, 1), true)
		helpers.assert_eq(writer.output_view(capability).write_epoch, 1)
		helpers.assert_eq(#recorded.writes, 2)
		helpers.assert_eq(le(recorded.writes[1], 17, 2), 1)
		helpers.assert_eq(le(recorded.writes[1], 19, 2), 30)
		helpers.assert_eq(le(recorded.writes[1], 21, 4), 1)
		helpers.assert_eq(le(recorded.writes[2], 17, 2), 0)
		helpers.assert_eq(le(recorded.writes[2], 19, 2), 0)
		helpers.assert_eq(emit(30, 0), true, "already captured ordinary emitters use the same transport")
		helpers.assert_eq(writer.output_view(capability).write_epoch, 2)
		helpers.assert_eq(writer.close_owned(capability), true)
	end)

	helpers.it("never mints ownership after an untracked legacy wire attempt", function()
		local writer = helpers.load_module("platform.input.uinput_writer")
		local recorded = recorder()
		recorded.backend.close = function() recorded.closed = recorded.closed + 1; return true end
		writer._set_backend(recorded.backend)
		helpers.assert_eq(writer.open(), true)
		helpers.assert_eq(writer.emit(42, 1), true)
		helpers.assert_eq(writer.capture_output(), nil,
			"a held Shift may already be on this wire; no fresh neutral ledger can be inferred")
		writer.close()
		helpers.assert_eq(writer.open(), true)
		local fresh = writer.capture_output()
		helpers.assert_true(type(fresh) == "table")
		helpers.assert_eq(writer.close_owned(fresh), true)
	end)

	for _, unknown in ipairs({ 1, "yes" }) do
		helpers.it("does not mint a capability from truthy constructor acknowledgements " .. tostring(unknown), function()
			local writer = helpers.load_module("platform.input.uinput_writer")
			local recorded = recorder()
			recorded.backend.ioctl = function() return unknown end
			writer._set_backend(recorded.backend)
			helpers.assert_eq(writer.open(), true, "ordinary truthy constructor behavior is preserved")
			helpers.assert_eq(writer.capture_output(), nil)
			writer.close()
		end)
	end

	helpers.it("refuses a constructor reservation reentry before a native handle can be lost", function()
		local writer = helpers.load_module("platform.input.uinput_writer")
		local recorded = recorder()
		local open = recorded.backend.open
		local inside = false
		recorded.backend.open = function(path, flags)
			if inside then return open(path, flags) end
			inside = true
			helpers.assert_eq(writer.open(), false)
			helpers.assert_eq(writer.capture_output(), nil)
			helpers.assert_eq(writer._set_backend(recorder().backend), false)
			helpers.assert_eq(writer._reset_backend(), false)
			return open(path, flags)
		end
		recorded.backend.close = function() recorded.closed = recorded.closed + 1; return true end
		writer._set_backend(recorded.backend)
		helpers.assert_eq(writer.open(), true)
		helpers.assert_eq(#recorded.opened, 1)
		helpers.assert_eq(writer.close_owned(writer.capture_output()), true)
		helpers.assert_eq(recorded.closed, 1)
	end)

	helpers.it("refuses constructor port substitution and retires the actual acquired descriptor", function()
		local writer = helpers.load_module("platform.input.uinput_writer")
		local recorded = recorder()
		recorded.backend.close = function() recorded.closed = recorded.closed + 1; return true end
		local ioctl = recorded.backend.ioctl
		recorded.backend.ioctl = function(fd, request, argument)
			recorded.backend.write = function() return true end
			return ioctl(fd, request, argument)
		end
		writer._set_backend(recorded.backend)
		helpers.assert_eq(writer.open(), false)
		helpers.assert_eq(writer.capture_output(), nil)
		helpers.assert_eq(recorded.closed, 1)
		helpers.assert_eq(writer.has_output_debt(), false)
	end)

	helpers.it("keeps opaque output observations pure even if the public current export is replaced", function()
		local writer, _, capability = owned_channel()
		writer.output_current = function() error("foreign exported callback must not run") end
		helpers.assert_eq(writer.output_view(capability).write_epoch, 0)
		helpers.assert_eq(writer.close_owned(capability), true)
		helpers.assert_eq(writer.output_view(capability), nil)
	end)

	helpers.it("blocks nested native writes, close and backend swaps inside a reserved KEY/SYN attempt", function()
		local writer = helpers.load_module("platform.input.uinput_writer")
		local recorded = recorder()
		local capability
		local write = recorded.backend.write
		recorded.backend.write = function(fd, bytes)
			helpers.assert_eq(writer.output_current(capability), false)
			helpers.assert_eq(writer.output_view(capability), nil)
			helpers.assert_eq(writer.emit_owned(capability, 31, 1), false)
			helpers.assert_eq(writer.emit(31, 1), false)
			helpers.assert_eq(writer.close_owned(capability), false)
			helpers.assert_eq(writer._set_backend(recorder().backend), false)
			helpers.assert_eq(writer.use_ffi_backend(), false)
			return write(fd, bytes)
		end
		recorded.backend.close = function() recorded.closed = recorded.closed + 1; return true end
		writer._set_backend(recorded.backend)
		helpers.assert_eq(writer.open(), true)
		capability = writer.capture_output()
		helpers.assert_eq(writer.emit_owned(capability, 30, 1), true)
		helpers.assert_eq(#recorded.writes, 2)
		helpers.assert_eq(writer.output_view(capability).write_epoch, 1)
		helpers.assert_eq(writer.close_owned(capability), true)
	end)

	for _, response in ipairs({ false, 1, "yes" }) do
		helpers.it("retains actual wire debt when a native write does not acknowledge " .. tostring(response), function()
			local writer = helpers.load_module("platform.input.uinput_writer")
			local recorded = recorder()
			local calls = 0
			recorded.backend.write = function() calls = calls + 1; return response end
			recorded.backend.close = function() recorded.closed = recorded.closed + 1; return true end
			writer._set_backend(recorded.backend)
			helpers.assert_eq(writer.open(), true)
			local capability = writer.capture_output()
			helpers.assert_eq(writer.emit_owned(capability, 30, 1), false)
			helpers.assert_eq(calls, 1, "no SYN after an unacknowledged KEY")
			helpers.assert_eq(writer.has_output_debt(), true)
			helpers.assert_eq(writer.output_current(capability), false)
			helpers.assert_eq(writer.capture_output(), nil)
			helpers.assert_eq(writer.emit_owned(capability, 30, 0), false)
			helpers.assert_eq(writer.close_owned(capability), true, "known exact open fd can be retired once")
			helpers.assert_eq(writer.has_output_debt(), false)
		end)
	end

	helpers.it("blocks keys after a relative report loses its SYN", function()
		local writer = helpers.load_module("platform.input.uinput_writer")
		local recorded = recorder()
		local calls = 0
		recorded.backend.write = function() calls = calls + 1; return calls == 1 end
		recorded.backend.close = function() recorded.closed = recorded.closed + 1; return true end
		writer._set_backend(recorded.backend)
		helpers.assert_eq(writer.open(), true)
		local capability = writer.capture_output()
		helpers.assert_eq(writer.emit_relative(0, 4), false)
		helpers.assert_eq(calls, 2, "the relative event was written before the refused SYN")
		helpers.assert_eq(writer.has_output_debt(), true)
		helpers.assert_eq(writer.emit_owned(capability, 30, 1), false)
		helpers.assert_eq(calls, 2, "a later key must not publish the uncertain relative event")
		helpers.assert_eq(writer.close_owned(capability), true)
		helpers.assert_eq(writer.has_output_debt(), false)
	end)

	helpers.it("retains SYN debt and does not pretend that KEY alone reached the application", function()
		local writer = helpers.load_module("platform.input.uinput_writer")
		local recorded = recorder()
		local calls = 0
		recorded.backend.write = function() calls = calls + 1; return calls == 1 end
		recorded.backend.close = function() recorded.closed = recorded.closed + 1; return true end
		writer._set_backend(recorded.backend)
		helpers.assert_eq(writer.open(), true)
		local capability = writer.capture_output()
		helpers.assert_eq(writer.emit_owned(capability, 30, 1), false)
		helpers.assert_eq(calls, 2)
		helpers.assert_eq(writer.has_output_debt(), true)
		helpers.assert_eq(writer.close_owned(capability), true)
	end)

	for _, response in ipairs({ false, 1, "yes" }) do
		helpers.it("never retries a possibly recycled native fd after close refused " .. tostring(response), function()
			local writer = helpers.load_module("platform.input.uinput_writer")
			local recorded = recorder()
			recorded.backend.close = function() recorded.closed = recorded.closed + 1; return response end
			writer._set_backend(recorded.backend)
			helpers.assert_eq(writer.open(), true)
			local capability = writer.capture_output()
			helpers.assert_eq(writer.close_owned(capability), false)
			helpers.assert_eq(writer.has_output_debt(), true)
			helpers.assert_eq(writer.close_owned(capability), false)
			helpers.assert_eq(writer._reset_backend(), false)
			helpers.assert_eq(writer.open(), false)
			helpers.assert_eq(writer.emit_owned(capability, 30, 1), false)
			helpers.assert_eq(recorded.closed, 1, "no retry on a descriptor the kernel may already have reused")
		end)
	end

	helpers.it("invalidates retired capabilities even when the next native open reuses the same fd", function()
		local writer, recorded, capability = owned_channel()
		local old = writer.output_view(capability)
		helpers.assert_eq(writer.close_owned(capability), true)
		helpers.assert_eq(writer.open(), true)
		local fresh = writer.capture_output()
		helpers.assert_true(not rawequal(fresh, capability))
		helpers.assert_true(writer.output_view(fresh).generation > old.generation)
		helpers.assert_eq(writer.emit_owned(capability, 30, 1), false)
		helpers.assert_eq(writer.close_owned(capability), false)
		helpers.assert_eq(writer.close_owned(fresh), true)
		helpers.assert_eq(recorded.closed, 2)
	end)

end)

