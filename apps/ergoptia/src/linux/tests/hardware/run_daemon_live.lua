--- tests/hardware/run_daemon_live.lua

--- ==============================================================================
--- MODULE: The Whole Daemon, Live, Against A Real Kernel
--- DESCRIPTION:
--- Starts the REAL daemon (ergopti_hotstrings.lua, --tray) on a keyboard this
--- harness creates through uinput, types a trigger on that keyboard, and reads
--- back what the daemon's own virtual keyboard sends to the desktop.
---
--- WHY THIS EXISTS:
--- Every other check stops at a boundary: the engine against a scripted
--- keyboard, the tray against a probe menu, the injector against a recorder.
--- None started the program a user starts. This does, with everything it
--- touches real — the grab, uinput in both directions, the X keymap, the
--- accessibility bus (a fail-closed privacy gate: nothing expands unless the
--- focused field is known not to be a password), and the tray's D-Bus menu,
--- checked by tests/hardware/menu/sni_host.py in the calling script.
---
--- Then the tap-holds, which the daemon runs itself on the grabbed keyboard:
--- CapsLock held is Ctrl and tapped is Enter, left Alt held is the navigation
--- layer, Shift tapped copies — and no key the daemon pressed stays down.
---
--- Then the AI: with the API backend selected and an entry pointing at
--- tests/hardware/core/fake_llm_server.py (a Cerebras-style OpenAI-compatible API),
--- "//" asks for a prediction and a bare 1 accepts it. The check reads what the
--- server received (the key, the endpoint) and what the desktop received.
---
--- HOW TO RUN IT: through tests/hardware/run_daemon_live.sh, which provides the
--- X server, the buses, the window manager, a focused GTK field, the panel and
--- the fake API. Needs root (or the uinput/input groups) for /dev/uinput and
--- the grab. Exit 0 = both verified; 1 = a failure; 2 = no environment.
--- ==============================================================================

-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
local EvdevCodes = require("platform.input.evdev_codes")
local EvdevReader = require("platform.input.evdev_reader")

local TEST_KEYBOARD = "Ergopti E2E Keyboard"
local DAEMON_OUTPUT = require("platform.input.device_names").VIRTUAL_KEYBOARD

-- US evdev codes of the keys this harness types and decodes (Xvfb's default
-- keymap is US, so the decode below is exact rather than assumed).
local LETTERS = {
	[16] = "q", [17] = "w", [18] = "e", [19] = "r", [20] = "t", [21] = "y", [22] = "u", [23] = "i",
	[24] = "o", [25] = "p", [30] = "a", [31] = "s", [32] = "d", [33] = "f", [34] = "g", [35] = "h",
	[36] = "j", [37] = "k", [38] = "l", [44] = "z", [45] = "x", [46] = "c", [47] = "v", [48] = "b",
	[49] = "n", [50] = "m", [53] = "/",
}
local KEY_OF = { [" "] = 57, ["\n"] = 28 }
for code, char in pairs(LETTERS) do KEY_OF[char] = code end
local KEY_LEFTALT, KEY_1 = 56, 2
local KEY_CAPSLOCK, KEY_LEFTSHIFT, KEY_LEFTCTRL, KEY_ENTER, KEY_LEFT = 58, 42, 29, 28, 105

-- The fake API the AI phase talks to (run_daemon_live.sh starts it).
local LLM_PORT = os.getenv("ERGOPTI_LIVE_LLM_PORT")
local LLM_LOG = os.getenv("ERGOPTI_LIVE_LLM_LOG")
local LLM_REPLY = os.getenv("ERGOPTI_LIVE_LLM_REPLY")
local LLM_REWRITE_REPLY = os.getenv("ERGOPTI_LIVE_LLM_REWRITE_REPLY")
local KEY_LEFTMETA, KEY_SPACE = 125, 57
local LLM_KEY = "live-test-key"

local Monotonic = require("core.logger.engine.monotonic")

-- Once the daemon's output is open, every wait of this harness also reads it:
-- the kernel keeps about 32 keystrokes for a reader, and an expansion typed
-- while the harness slept overflowed it (SYN_DROPPED) and read as lost text.
local out_slot = "output"
local out_open = false
local pending = {}

--- Waits `seconds`, reading the daemon's output into `pending` meanwhile.
local function sleep(seconds)
	if not out_open then
		os.execute(string.format("sleep %.3f", seconds))
		return
	end
	local deadline = Monotonic.now_ms() + seconds * 1000
	repeat
		local left = math.max(0, math.floor(deadline - Monotonic.now_ms()))
		if EvdevReader.wait_readable(math.min(left, 50), out_slot) then
			local ev = EvdevReader.read_event(out_slot)
			while ev do
				pending[#pending + 1] = ev
				ev = EvdevReader.read_event(out_slot)
			end
		end
	until Monotonic.now_ms() >= deadline
end
local function abort(message)
	io.stderr:write("ENVIRONMENT: " .. message .. "\n")
	os.exit(2)
end

--- The /dev/input node of a device, by exact name.
local function node_for(name)
	local fh = io.open("/proc/bus/input/devices", "r")
	if not fh then return nil end
	local text = fh:read("*a")
	fh:close()
	for block in text:gmatch("I:.-\n\n") do
		if block:find('N: Name="' .. name .. '"', 1, true) then
			local event = (block:match("H: Handlers=([^\n]*)") or ""):match("(event%d+)")
			if event then return "/dev/input/" .. event end
		end
	end
	return nil
end

local function await(predicate, seconds)
	for _ = 1, math.floor(seconds * 10) do
		local value = predicate()
		if value then return value end
		sleep(0.1)
	end
	return nil
end




-- =========================================
-- =========================================
-- ======= 1/ A physical keyboard ==========
-- =========================================
-- =========================================

-- A second instance of the production writer under a test name: the daemon's
-- own virtual keyboard keeps the production name, and the two must not be
-- confused. The daemon is pinned to this one with --device, because the
-- finder rightly skips uinput devices as synthetic.
-- Keyboard-only: the production device also carries the navigation wheel's
-- relative axes, which the daemon's grab policy refuses on a source.
local Keyboard = require("tests.hardware.layouts.keyboard_source_writer").load(TEST_KEYBOARD)

if not Keyboard.is_available() then abort("/dev/uinput is not writable") end
Keyboard.use_ffi_backend()
EvdevReader.use_ffi_backend()
if not Keyboard.open() then abort("could not create the test keyboard") end
local keyboard_node = await(function() return node_for(TEST_KEYBOARD) end, 5)
if not keyboard_node then abort("the test keyboard got no /dev/input node") end
print("  test keyboard: " .. keyboard_node)




-- =========================================
-- =========================================
-- ======= 2/ The daemon ===================
-- =========================================
-- =========================================

local home = os.tmpname()
os.remove(home)
os.execute("mkdir -p '" .. home .. "'")
local log = home .. "/daemon.log"

-- Select the probe's input features through the real owners in its private HOME.
local interpreter = arg and arg[-1] or "luajit"
local Shell = require("core.process.adapters.shell_runner")
local prepare = string.format("HOME=%s XDG_CONFIG_HOME=%s XDG_DATA_HOME=%s %s -e %s",
	Shell.quote(home), Shell.quote(home .. "/.config"), Shell.quote(home .. "/.local/share"),
	Shell.quote(interpreter), Shell.quote('require("tests.support.live_preferences").daemon()'))
assert(Shell.run(prepare), "the live daemon configuration must be prepared before input starts")

-- The AI configured as a user would leave it after "Add an API": enabled, the
-- API backend selected, one entry in the private keys file.
if LLM_PORT then
	local config_dir = home .. "/.config/" .. require("core.fs._generated.app_dirs").linux.folder_name
	os.execute("mkdir -p '" .. config_dir .. "'")
	local keys = io.open(config_dir .. "/api_keys.json", "w")
	keys:write(string.format('{"version":1,"active_id":"live","entries":[{"id":"live","provider":"openai_compat",'
		.. '"label":"Live","token":"%s","model":"live-model","base_url":"http://127.0.0.1:%s/v1"}]}', LLM_KEY, LLM_PORT))
	keys:close()
	os.execute("chmod 600 '" .. config_dir .. "/api_keys.json'")
end
-- The daemon's own entry owns the resolver: only the stand-ins are named before it.
local stand_ins = os.getenv("ERGOPTI_FIXTURE_COMMANDS")
	and " -e 'require(\"tests.support.core.system_commands_shim\")'" or ""
os.execute(string.format(
	-- XDG roots pinned too: a runner's XDG_CONFIG_HOME survives sudo, and the
	-- daemon then read the runner's settings instead of the ones seeded here.
	"HOME='%s' XDG_CONFIG_HOME='%s/.config' XDG_DATA_HOME='%s/.local/share' %s%s ergopti_hotstrings.lua --tray --verbose"
		.. " --device '%s' --config tests/e2e/fixtures/daemon_keys.toml > '%s' 2>&1 & echo $! > '%s/pid'",
	home, home, home, interpreter, stand_ins, keyboard_node, log, home))
local pid_fh = io.open(home .. "/pid", "r")
local pid = pid_fh and pid_fh:read("*l") or nil
if pid_fh then pid_fh:close() end

local function stop_daemon()
	if pid then os.execute("kill " .. pid .. " 2>/dev/null") end
end
local function dump_log()
	local fh = io.open(log, "r")
	if not fh then return end
	local text = fh:read("*a")
	fh:close()
	-- The lines that decide whether text may expand, then the tail.
	print("  --- daemon log: privacy, focus and matching ---")
	local lines = {}
	for line in text:gmatch("[^\n]+") do
		lines[#lines + 1] = line
		local lower = line:lower()
		if lower:find("secure") or lower:find("focus") or lower:find("at%-spi") or lower:find("withheld")
			or lower:find("match") or lower:find("inject") or lower:find("capture") or lower:find("keystats")
			or lower:find("error") or lower:find("predict") or lower:find("llm") or lower:find("api") then
			print("  " .. line)
		end
	end
	print("  --- daemon log (last lines) ---")
	for i = math.max(1, #lines - 40), #lines do print("  " .. lines[i]) end
end

local output_node = await(function() return node_for(DAEMON_OUTPUT) end, 20)
if not output_node then
	dump_log()
	stop_daemon()
	print("  FAIL the daemon never opened its output keyboard")
	os.exit(1)
end
print("  daemon output: " .. output_node)

-- Ready once the daemon holds the grab: a grab of our own then fails.
local probe_slot = "probe"
local grabbed = await(function()
	if not EvdevReader.open(keyboard_node, probe_slot) then return nil end
	local ours = EvdevReader.grab(probe_slot)
	if ours then EvdevReader.ungrab(probe_slot) end
	EvdevReader.close(probe_slot)
	return not ours
end, 20)
if not grabbed then
	dump_log()
	stop_daemon()
	print("  FAIL the daemon never grabbed the keyboard")
	os.exit(1)
end
print("  ok   the daemon grabbed the keyboard")
-- Typed only once the daemon says it is ready: until then its loop is not
-- draining the grabbed keyboard, and a fixed delay turned a slow boot into a
-- failure that described the harness rather than the daemon.
local ready = await(function()
	local fh = io.open(log, "r")
	if not fh then return nil end
	local text = fh:read("*a")
	fh:close()
	return text:find("Daemon ready", 1, true) ~= nil or nil
end, 60)
if not ready then
	dump_log()
	stop_daemon()
	print("  FAIL the daemon never reported itself ready")
	os.exit(1)
end
print("  ok   the daemon reported itself ready")
-- The plaintext API key's move runs in the background against a secret-tool
-- that blocks (run_daemon_live.sh): readiness never waited on it.
local marker = os.getenv("ERGOPTI_LIVE_SECRET_TOOL_MARKER")
if marker then
	local moving = await(function()
		local fh = io.open(log, "r")
		if not fh then return nil end
		local text = fh:read("*a")
		fh:close()
		local blocked = io.open(marker, "r")
		if blocked then blocked:close() end
		return (text:find("plaintext API key(s) to the desktop secret service in the background", 1, true)
			and (blocked or text:find("the keyring is locked", 1, true))) and true or nil
	end, 20)
	if not moving then
		dump_log()
		stop_daemon()
		print("  FAIL the background API key move did not run beside a ready daemon")
		os.exit(1)
	end
	print("  ok   the daemon is ready while the API key move waits on a blocked secret service")
end
-- The secure-field probe settles after the first focus answer.
sleep(1.5)




-- =========================================
-- =========================================
-- ======= 3/ Typing a trigger =============
-- =========================================
-- =========================================

-- Re-resolved rather than reused: the daemon may recreate its virtual keyboard
-- after startup, and the node number moves with it.
-- Focus priming deliberately leaves the preceding text unknown. A word-only
-- first trigger needs a real separator, acknowledged on this same output Reader.
-- This is part of the original output admission window, not a second wait.
local boundary_rows = { { 1, 57, 1 }, { 0, 0, 0 }, { 1, 57, 0 }, { 0, 0, 0 } }
local boundary_output, boundary_error = nil, nil
local boundary_emitted, boundary_count = false, 0
local function refuse_boundary(reason)
	boundary_error = reason
	return "boundary-refused"
end
local function admit_output()
	if not boundary_output then
		local node = node_for(DAEMON_OUTPUT)
		if not node or EvdevReader.open(node, out_slot) ~= true then return nil end
		boundary_output = node
	end
	if EvdevReader.device_path(out_slot) ~= boundary_output
		or node_for(DAEMON_OUTPUT) ~= boundary_output then
		return refuse_boundary("the original output path changed")
	end
	if not boundary_emitted then
		local before, status = EvdevReader.read_event(out_slot)
		local held = EvdevReader.pressed_keys(out_slot, 767)
		if before ~= nil or status ~= "would_block" or type(held) ~= "table" or next(held) ~= nil then
			return refuse_boundary("the output was not clear before the separator")
		end
		boundary_emitted = true
		local down_called, down = pcall(Keyboard.emit, KEY_SPACE, 1)
		local up_called, up = pcall(Keyboard.emit, KEY_SPACE, 0)
		if not down_called or down ~= true or not up_called or up ~= true then
			return refuse_boundary("the separator writes were not acknowledged")
		end
	end
	-- Four expected rows and one terminal read: extra/repeat/drop rows refuse.
	for _ = 1, 5 do
		local event, status = EvdevReader.read_event(out_slot)
		if event == nil then
			if status ~= "would_block" then return refuse_boundary("the output read failed") end
			if boundary_count ~= #boundary_rows then return nil end
			local held = EvdevReader.pressed_keys(out_slot, 767)
			if type(held) ~= "table" or next(held) ~= nil then
				return refuse_boundary("the separator left an unavailable or held key")
			end
			return boundary_output
		end
		local expected = boundary_rows[boundary_count + 1]
		if status ~= "event" or type(event) ~= "table" or not expected
			or event.type ~= expected[1] or event.code ~= expected[2] or event.value ~= expected[3] then
			return refuse_boundary("the separator event census differed")
		end
		boundary_count = boundary_count + 1
	end
	return refuse_boundary("the separator drain did not terminate")
end
local opened_output = await(function()
	local called, result = pcall(admit_output)
	if not called then return refuse_boundary("the native admission operation raised") end
	return result
end, 10)
if not opened_output or boundary_error then
	local close_called, closed = pcall(EvdevReader.close, out_slot)
	if not close_called or closed ~= true then
		print("  FAIL the boundary output Reader close was not acknowledged")
	end
	print("  FAIL native word-boundary admission: " .. (boundary_error or "original 10-second admission exhausted"))
	dump_log()
	stop_daemon()
	os.execute("ls -l /dev/input; cat /proc/bus/input/devices | grep -A5 -i ergopti")
	print("  FAIL cannot read the daemon's output keyboard")
	os.exit(1)
end
print("  reading the daemon's output on " .. opened_output)
out_open = true

--- Types text on the test keyboard.
--- @param text string
local function type_text(text)
	for char in text:gmatch(".") do
		Keyboard.emit(KEY_OF[char], 1)
		Keyboard.emit(KEY_OF[char], 0)
		sleep(0.03)
	end
end

--- Decodes what the desktop receives for a while: US letters, Shift, Space,
--- Backspace, and whether any key went out while Alt was held.
--- @param seconds number
--- @return string text, string trail, table alt_chords
local function read_output(seconds)
	local text, shift, alt, trail, alt_chords = {}, false, false, {}, {}
	sleep(seconds)
	local events = pending
	pending = {}
	for _, ev in ipairs(events) do
		if ev.type == 0 and ev.code == 3 then
			-- SYN_DROPPED: this reader fell behind and the kernel dropped
			-- events. Said as what it is, never read as the daemon's text.
			trail[#trail + 1] = "DROPPED"
			text[#text + 1] = "<dropped>"
		end
		if ev.type == 1 then
			if ev.value ~= 2 then trail[#trail + 1] = ev.code .. (ev.value == 1 and "↓" or "↑") end
			if ev.code == EvdevCodes.KEY_LEFTSHIFT or ev.code == EvdevCodes.KEY_RIGHTSHIFT then
				shift = ev.value ~= 0
			elseif ev.code == KEY_LEFTALT then
				alt = ev.value ~= 0
			elseif ev.code == EvdevCodes.KEY_F24 then
				-- The injector's modifier mask: no text, and meant to sit inside Alt.
			elseif ev.value == 1 then
				if alt then alt_chords[#alt_chords + 1] = ev.code end
				if ev.code == EvdevCodes.KEY_BACKSPACE then table.remove(text)
				elseif ev.code == 57 then text[#text + 1] = " "
				elseif LETTERS[ev.code] then
					text[#text + 1] = shift and LETTERS[ev.code]:upper() or LETTERS[ev.code]
				else text[#text + 1] = "<" .. ev.code .. ">" end
			end
		end
	end
	return table.concat(text), table.concat(trail, " "), alt_chords
end

-- Startup focus admission deliberately forgets any unobserved suffix. Type a
-- real separator rather than treating the fixture's empty field as engine proof.
type_text(" adn ")
local got, trail = read_output(3)
print(string.format("  the desktop received %q", got))
print("  key events: " .. trail)
local failures = {}
if got == " ADN " then
	print("  ok   typing \" adn \" on the keyboard reached the desktop as \" ADN \"")
else
	failures[#failures + 1] = "expected \" ADN \""
end

-- Item 50, the cascade (common/tests/corpus/hotstrings/cascade.cases.json,
-- fb_space_three_arrows_keeps_the_space and fb_enter_keeps_the_end_character,
-- at the shipped three arrows with Space and Enter not consumed): fb gives
-- facebook, facebook gives Facebook, and the typed end character lands once
-- after the final text, as one erase-and-type.
type_text("fb ")
local cascade, cascade_trail = read_output(3)
print(string.format("  the desktop received %q for \"fb \"", cascade))
if cascade == "Facebook " then
	print("  ok   \"fb \" cascades to \"Facebook \" through the daemon (item 50)")
else
	failures[#failures + 1] = string.format("item 50: \"fb \" gave %q (%s)", cascade, cascade_trail)
end
type_text("fb\n")
cascade, cascade_trail = read_output(3)
print(string.format("  the desktop received %q for \"fb\" + Enter", cascade))
if cascade == "Facebook<28>" then
	print("  ok   \"fb\" + Enter cascades to \"Facebook\" then Enter (item 50)")
else
	failures[#failures + 1] = string.format("item 50: \"fb\" + Enter gave %q (%s)", cascade, cascade_trail)
end




-- =========================================
-- =========================================
-- ======= 4/ Tap-holds ====================
-- =========================================
-- =========================================

--- Presses one key for `hold_s` seconds, with `inner` run while it is down.
local function press(code, hold_s, inner)
	Keyboard.emit(code, 1)
	sleep(hold_s)
	if inner then inner() end
	Keyboard.emit(code, 0)
	sleep(0.05)
end

--- The keys still down on the daemon's output keyboard.
local function keys_left_down()
	local down = EvdevReader.pressed_keys(out_slot, 767) or {}
	local codes = {}
	for code in pairs(down) do codes[#codes + 1] = code end
	table.sort(codes)
	return codes
end

local function expect_trail(label, got_trail, expected)
	print(string.format("  %s: %s", label, got_trail))
	if got_trail:find(expected, 1, true) then
		print("  ok   " .. label)
	else
		failures[#failures + 1] = string.format("%s: expected %q in %q", label, expected, got_trail)
	end
end

-- CapsLock held with A: Ctrl+A, and the lock itself never reaches the desktop.
press(KEY_CAPSLOCK, 0.4, function() press(KEY_OF.a, 0.05) end)
local _, caps_hold = read_output(1)
expect_trail("CapsLock held + A is Ctrl+A", caps_hold, "29↓ 30↓ 30↑ 29↑")
if caps_hold:find("58", 1, true) then failures[#failures + 1] = "CapsLock reached the desktop" end

-- CapsLock tapped after a trigger: a real Enter, which ends the hotstring. A
-- space first: Ctrl+A above moved the caret, and a word-only trigger rightly
-- does not fire where the daemon cannot tell a word starts.
type_text(" adn")
press(KEY_CAPSLOCK, 0.1)
local caps_text, caps_tap = read_output(2)
expect_trail("CapsLock tapped is Enter", caps_tap, "28↓ 28↑")
if not caps_text:find("ADN", 1, true) then
	failures[#failures + 1] = string.format("the Enter from CapsLock did not end \"adn\" (%q)", caps_text)
end

-- Left Alt held with J: the navigation layer's Ctrl+Left, and no Alt at all.
press(KEY_LEFTALT, 0.4, function() press(KEY_OF.j, 0.05) end)
local _, layer = read_output(1)
expect_trail("left Alt held + J is Ctrl+Left", layer, "29↓ 105↓ 105↑ 29↑")
if layer:find("56", 1, true) then failures[#failures + 1] = "the layer key sent an Alt" end

-- Shift tapped: copy, as Ctrl+C on the daemon's keyboard.
press(KEY_LEFTSHIFT, 0.1)
local _, shift_tap = read_output(1)
expect_trail("Shift tapped is copy", shift_tap, "29↓ 46↓ 46↑ 29↑")

-- Nothing the daemon pressed may stay down.
local stuck = keys_left_down()
if #stuck == 0 then
	print("  ok   no key is left down on the daemon's keyboard")
else
	failures[#failures + 1] = "keys left down on the daemon's keyboard: " .. table.concat(stuck, ", ")
end




-- =========================================
-- =========================================
-- ======= 5/ An AI prediction =============
-- =========================================
-- =========================================

--- The requests the fake API received.
--- @return table
local function api_requests()
	local requests = {}
	local fh = LLM_LOG and io.open(LLM_LOG, "r")
	if not fh then return requests end
	for line in fh:lines() do requests[#requests + 1] = line end
	fh:close()
	return requests
end

-- Failures of the AI checks, which print the daemon's withheld-input counts.
local ai_failures_from = nil

if LLM_PORT then
	-- An inactivity prediction from the scenarios above may already have asked
	-- the API: only a request made after "//" proves the trigger.
	ai_failures_from = #failures + 1
	local before_trigger = #api_requests()
	type_text("bonjour //")
	local asked = await(function() return #api_requests() > before_trigger or nil end, 6)
	if not asked then
		failures[#failures + 1] = string.format("\"//\" sent no request to the API (%d request(s) before it, %d after)",
			before_trigger, #api_requests())
	else
		local request = api_requests()[before_trigger + 1]
		print("  the API received: " .. request:sub(1, 300))
		if not request:find('"authorization": "Bearer ' .. LLM_KEY .. '"', 1, true) then
			failures[#failures + 1] = "the request did not carry the entry's key"
		end
		if not request:find('"path": "/v1/chat/completions"', 1, true) then
			failures[#failures + 1] = "the request did not reach /v1/chat/completions"
		end
		-- The offer is drawn once the reply is parsed; then the bare 1 accepts
		-- it (the default: no modifier), and must never be typed itself.
		sleep(1.5)
		Keyboard.emit(KEY_1, 1)
		Keyboard.emit(KEY_1, 0)
		local ai_text, ai_trail, alt_chords = read_output(3)
		print(string.format("  after 1 the desktop received %q", ai_text))
		print("  key events: " .. ai_trail)
		local expected = (LLM_REPLY:gsub("^%s+", ""))
		if not ai_text:find("bonjour " .. expected, 1, true) then
			failures[#failures + 1] = string.format("the desktop does not read \"bonjour %s\" (one space)", expected)
		end
		-- Code 2 exactly: "20↓" is the t the prediction types.
		if (" " .. ai_trail .. " "):find(" 2↓ ", 1, true) then
			failures[#failures + 1] = "the accepting 1 reached the desktop"
		end
		if ai_text:find("/", 1, true) then
			failures[#failures + 1] = "the \"//\" trigger was not erased on acceptance"
		end
		if #alt_chords > 0 then
			failures[#failures + 1] = string.format(
				"%d key(s) of the prediction went out while Alt was held (Alt+letter shortcuts)", #alt_chords)
		end
	end
end

-- The rewrite prompt, bound to Super+Space by the live preferences: the
-- sentence being typed is sent as TAIL, and accepting the rewrite erases it
-- whole before typing the rewritten one. The AI keeps its own typing context
-- (e934ae45c8): the accepted prediction above belongs to the same unbroken
-- sentence, so the TAIL is "bonjour <prediction> ok pr jd", not only the last
-- words typed after it.
if LLM_PORT and LLM_REWRITE_REPLY then
	local Json = require("core.text.engine.json")
	--- The user turn of the first rewrite request after `from`, if one arrived.
	--- A typing trigger may have asked for a continuation meanwhile.
	local function rewrite_turn(from)
		for index = from + 1, #api_requests() do
			local body = Json.decode(Json.decode(api_requests()[index]).body)
			local system, user = "", ""
			for _, message in ipairs(body.messages or {}) do
				if message.role == "system" then system = message.content else user = message.content end
			end
			if system:find("REWRITE:", 1, true) then return user end
		end
		return nil
	end
	local sentence = "bonjour " .. (LLM_REPLY:gsub("^%s+", "")) .. " ok pr jd"
	local before = #api_requests()
	type_text(" ok pr jd")
	read_output(1)
	press(KEY_LEFTMETA, 0.2, function() press(KEY_SPACE, 0.05) end)
	local turn = await(function() return rewrite_turn(before) end, 6)
	if not turn then
		failures[#failures + 1] = "Super+Space sent no rewrite request to the API"
	else
		print("  the API received the user turn: " .. turn)
		if turn:sub(-#('TAIL: "' .. sentence .. '"')) ~= 'TAIL: "' .. sentence .. '"' then
			failures[#failures + 1] = "the rewrite request did not send the whole sentence as TAIL"
		end
		sleep(1.5)
		Keyboard.emit(KEY_1, 1)
		Keyboard.emit(KEY_1, 0)
		local rewritten, rewrite_trail = read_output(3)
		print(string.format("  after 1 the desktop received %q", rewritten))
		print("  key events: " .. rewrite_trail)
		local erased = 0
		for event in rewrite_trail:gmatch("%S+") do
			if event == EvdevCodes.KEY_BACKSPACE .. "↓" then erased = erased + 1 end
		end
		if erased ~= #sentence then
			failures[#failures + 1] = string.format("the rewrite erased %d character(s), not the sentence's %d",
				erased, #sentence)
		end
		local expected = LLM_REWRITE_REPLY:gsub("^REWRITE:%s*", "")
		if rewritten ~= expected then
			failures[#failures + 1] = string.format("the rewrite typed %q, not %q", rewritten, expected)
		end
	end
end

-- Left running a little longer so the panel stand-in can finish reading the
-- tray menu, then stopped.
sleep(3)
stop_daemon()
Keyboard.close()

-- The panel stand-in hosts the icon for the whole session, so the daemon's
-- tray host check (TRAY-03) must find it: a « no tray » window opened over
-- the editor takes the focus the "//" and Super+Space checks type into.
do
	local fh = io.open(log, "r")
	local text = fh and fh:read("*a") or ""
	if fh then fh:close() end
	if not text:find("[tray.host_check] Tray host present", 1, true) then
		failures[#failures + 1] = "the daemon did not find the tray host that showed its icon"
	end
end

if #failures == 0 then
	print("  ok   the prediction was requested with the entry's key and typed on a bare 1")
	os.exit(0)
end
-- A failed "//" or rewrite check names where the typed text went: the daemon
-- logs its withheld-input counts as it exits (metrics/engine/typed_input_withheld.lua).
if ai_failures_from and #failures >= ai_failures_from then
	local function withheld_summary()
		local fh = io.open(log, "r")
		if not fh then return nil end
		local text = fh:read("*a")
		fh:close()
		return text:match("[^\n]*Typed input withheld from the engines:[^\n]*")
	end
	local summary = await(withheld_summary, 10)
	print("  daemon withheld-input counts: " .. tostring(summary or "not logged before the daemon exited"))
end
dump_log()
for _, failure in ipairs(failures) do print("  FAIL " .. failure) end
os.exit(1)
