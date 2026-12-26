--- tests/unit/layouts/engine/test_input_source_reads.lua

--- ==============================================================================
--- MODULE: Input-source Read Tests
--- DESCRIPTION:
--- Pins the reads of the enabled layouts: the probe behind the menu list keeps
--- the last good list whatever happens to its child, every waiter is answered
--- once, and the fresh-process reads ask for what the caller wanted and stop at
--- their window.
---
--- FEATURES & RATIONALE:
--- 1. The menu list is read back through its public function: a list kept or
---    lost by mistake is what the user would see in the menu.
--- 2. The two Python programs that need no Carbon answer are run for real, with
---    `defaults` and ctypes replaced, from the arguments the child received.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.layouts.input_source_world")

local GERMAN = '({ InputSourceKind = "Keyboard Layout"; "KeyboardLayout Name" = German; })'

--- The ids of the menu list, which also starts a probe when none is due.
local function listed(IS)
	local ids = {}
	for _, record in ipairs(IS.list_active_keyboard_layouts()) do ids[#ids + 1] = record.id end
	return table.concat(ids, ",")
end

--- Ends every child still running, so a case leaves nothing behind.
local function settle(world)
	for _, task in ipairs(world.tasks) do if task.live then task.exit(1, "") end end
end

--- Starts one probe over a list the module already knows.
--- @return table count Its field n counts the waiter's calls.
local function start_probe(IS, expected)
	IS.set_active_layouts_cache({ { id = "Known", name = "Known" } })
	local count = { n = 0 }
	helpers.assert_eq(IS.refresh_active_layouts_async(function() count.n = count.n + 1 end), expected)
	return count
end

local function register_probe()
	helpers.it("publishes a complete answer and keeps the known list for any other", function()
		for _, case in ipairs({
			{ 0, GERMAN, "German", "debug" }, { 1, GERMAN, "Known", "warn" }, { 0, "garbage(", "Known", "warn" },
			{ 0, "()", "", "debug" }, { 0, nil, "Known", "warn" },
		}) do
			World.run(nil, function(IS, world)
				local count = start_probe(IS, true)
				helpers.assert_eq(world.told(), "", "an ordinary start reports nothing")
				world.tasks[1].exit(case[1], case[2])
				helpers.assert_eq(count.n, 1)
				helpers.assert_eq(world.told(), case[4])
				helpers.assert_eq(listed(IS), case[3], tostring(case[2]))
				settle(world)
			end)
		end
	end)

	helpers.it("answers its waiter and admits the next probe when the child is refused", function()
		for _, field in ipairs({ "no_task", "no_timer", "no_start" }) do
			World.run({ [field] = true }, function(IS, world)
				helpers.assert_eq(start_probe(IS, false).n, 1, field)
				helpers.assert_eq(#world.timers, field == "no_task" and 0 or 1, "no deadline for a child that does not exist")
				world[field] = false
				local count = start_probe(IS, true)
				world.tasks[#world.tasks].exit(0, GERMAN)
				helpers.assert_eq(count.n, 1, field)
				helpers.assert_eq(listed(IS), "German", field)
				settle(world)
			end)
		end
	end)

	helpers.it("answers only once a refused child and its deadline are really gone", function()
		World.run({ no_start = true, no_stop = true }, function(IS, world)
			local count = start_probe(IS, false)
			helpers.assert_eq(count.n, 0, "the deadline is still armed")
			world.no_stop = false
			world.timers[1].fire()
			helpers.assert_eq(count.n, 1)
		end)
		World.run({ starts_unseen = true }, function(IS, world)
			local count = start_probe(IS, false)
			helpers.assert_eq({ count.n, world.tasks[1].kills }, { 0, 1 }, "the refused child is still running")
			world.tasks[1].exit(15, "")
			helpers.assert_eq(count.n, 1)
		end)
		World.run({ no_stop = true }, function(IS, world)
			local count = start_probe(IS, true)
			world.timers[1].fire()
			helpers.assert_eq({ count.n, world.tasks[1].kills }, { 0, 1 }, "the fired deadline is still armed")
			world.no_stop = false
			world.timers[1].fire()
			helpers.assert_eq(count.n, 1)
			settle(world)
		end)
	end)

	helpers.it("reports a child or a deadline whose end it cannot observe", function()
		for _, side in ipairs({ "task", "deadline" }) do
			World.run({ unseen = side }, function(IS, world)
				start_probe(IS, true)
				helpers.assert_eq(world.told(), "error", side)
				settle(world)
			end)
		end
	end)
end

local function register_probe_waiters()
	helpers.it("answers every waiter in order, past one that raises", function()
		World.run(nil, function(IS, world)
			local order = {}
			IS.refresh_active_layouts_async(function() order[#order + 1] = "first"; error("menu gone") end)
			helpers.assert_eq(IS.refresh_active_layouts_async(function() order[#order + 1] = "second" end), false)
			helpers.assert_eq(IS.refresh_active_layouts_async("no function"), false)
			IS.refresh_active_layouts_async(function() order[#order + 1] = "third" end)
			world.tasks[1].exit(0, GERMAN)
			helpers.assert_eq(order, { "first", "second", "third" })
			helpers.assert_eq(#world.tasks, 1)
			helpers.assert_eq(IS.refresh_active_layouts_async("no function"), true)
			settle(world)
		end)
	end)

	helpers.it("takes nothing from a probe that timed out", function()
		World.run(nil, function(IS, world)
			local count = start_probe(IS, true)
			world.told()
			world.timers[1].fire()
			helpers.assert_eq(world.told(), "error")
			helpers.assert_eq({ count.n, world.tasks[1].kills }, { 1, 1 })
			world.tasks[1].exit(0, GERMAN)
			helpers.assert_eq(listed(IS), "Known")
			settle(world)
		end)
	end)
end

local function register_probe_ends()
	helpers.it("answers once when the child dies inside the kill", function()
		World.run({ dies_at_once = true }, function(IS, world)
			local count = start_probe(IS, true)
			world.timers[1].fire()
			helpers.assert_eq(count.n, 1)
			world.dies_at_once = false
			start_probe(IS, true)
			settle(world)
		end)
	end)

	helpers.it("reports a refused kill, kills again on the next request, and only then answers", function()
		World.run({ no_kill = true }, function(IS, world)
			local count = start_probe(IS, true)
			world.told()
			world.timers[1].fire()
			helpers.assert_eq(world.told(), "error,error")
			IS.refresh_active_layouts_async(nil)
			helpers.assert_eq({ count.n, world.tasks[1].kills, #world.tasks }, { 0, 2, 1 })
			world.no_kill = false
			IS.refresh_active_layouts_async(nil)
			helpers.assert_eq({ count.n, world.tasks[1].kills, #world.tasks }, { 1, 3, 1 })
			settle(world)
		end)
	end)

	helpers.it("takes nothing from a timed-out child that refused to die, then ended", function()
		World.run({ no_kill = true }, function(IS, world)
			local count = start_probe(IS, true)
			world.timers[1].fire()
			helpers.assert_eq(count.n, 0)
			world.tasks[1].exit(0, GERMAN)
			helpers.assert_eq(count.n, 1)
			helpers.assert_eq(listed(IS), "Known")
			settle(world)
		end)
	end)

	helpers.it("publishes an answer whose deadline was slow to stop", function()
		World.run({ no_stop = true }, function(IS, world)
			local count = start_probe(IS, true)
			world.tasks[1].exit(0, GERMAN)
			helpers.assert_eq(count.n, 0, "the deadline still runs")
			world.no_stop = false
			world.timers[1].fire()
			helpers.assert_eq({ count.n, world.told(), world.tasks[1].kills }, { 1, "debug", 0 }, "nothing timed out")
			helpers.assert_eq(listed(IS), "German")
			settle(world)
		end)
	end)

	helpers.it("does not kill a live probe that another request joins", function()
		World.run(nil, function(IS, world)
			start_probe(IS, true)
			IS.refresh_active_layouts_async(nil)
			helpers.assert_eq(world.tasks[1].kills, 0)
			settle(world)
		end)
	end)

	helpers.it("lists the layouts where the current one cannot be read", function()
		World.run(nil, function(IS, world)
			_G.hs.keycodes.currentLayout = nil
			start_probe(IS, true)
			world.tasks[1].exit(0, GERMAN)
			local records = IS.list_active_keyboard_layouts()
			helpers.assert_eq(records, { { id = "German", name = "German", selected = false } })
			settle(world)
			_G.hs.keycodes = nil
			helpers.assert_eq(listed(IS), "German")
			IS.refresh_active_layouts_async(nil)
			settle(world)
		end)
	end)
end

local function register_confirm()
	helpers.it("asks the fresh process for the registration and steps the caller wants", function()
		for _, case in ipairs({
			{ nil, "", "" }, { {}, "", "" }, { { register_path = 5, refresh = "yes", enable = 1 }, "", "" },
			{ { register_path = "/u/B.keylayout", refresh = true, enable = true }, "/u/B.keylayout", "refresh,enable" },
			{ { enable = true }, "", "enable" },
		}) do
			World.run({ seconds = { input_source_reselect_settle_ms = 0.25 } }, function(IS, world)
				local done, answers = World.answers()
				helpers.assert_eq(IS.confirm_source_async("Bepo", case[1], done), true)
				local args = world.tasks[1].args
				helpers.assert_eq({ args[1], args[3], args[4], args[5], args[6] }, { "-c", "Bepo", case[2], case[3], "0.25" })
				world.tasks[1].exit(0, '{"listed":false,"id":"x"}')
				helpers.assert_eq(answers, { { true, { listed = false, id = "x" } } })
			end)
		end
	end)

	helpers.it("believes only a complete state from a child that succeeded", function()
		for _, case in ipairs({
			{ 0, "{", "invalid_output" }, { 0, "5", "invalid_output" }, { 0, '{"listed":"yes"}', "invalid_output" },
			{ 0, nil, "invalid_output" }, { 1, '{"listed":true}', "process_failed" },
		}) do
			World.run(nil, function(IS, world)
				local done, answers = World.answers()
				IS.confirm_source_async("Bepo", nil, done)
				world.tasks[1].exit(case[1], case[2])
				helpers.assert_eq(answers, { { false, nil, case[3] } })
			end)
		end
	end)
end

local OFF, ON = '{"listed":true,"enabled":false}', '{"listed":true,"enabled":true}'

--- Answers each fresh read in turn and fires the pause before the next one.
--- @param world table
--- @param outputs table Child outputs, the last one repeated.
--- @param answers table Stops once it holds an answer.
--- @return table pauses Seconds waited before each later read.
local function read_until_answered(world, outputs, answers)
	local pauses, reads = {}, 0
	while #answers == 0 do
		reads = reads + 1
		helpers.assert_true(reads <= 10, "the window must end")
		helpers.assert_eq(#world.tasks, reads)
		world.tasks[reads].exit(0, outputs[math.min(reads, #outputs)])
		if #answers == 0 then
			local pause = world.timers[#world.timers]
			pauses[#pauses + 1] = pause.delay
			pause.fire()
		end
	end
	return pauses
end

local function register_window()
	helpers.it("reads again after doubling pauses, up to and including the end of the window", function()
		for _, case in ipairs({
			{ 1.5, { OFF }, { 0.5, 1 }, false, "warn" }, { 1.4, { OFF }, { 0.5 }, false, "warn" },
			{ 7.5, { OFF }, { 0.5, 1, 2, 4 }, false, "warn" }, { 8, { OFF, ON }, { 0.5 }, true, "info" },
			{ 8, { ON }, {}, true, "" }, { 8, { '{"listed":false}' }, {}, nil, "warn" },
		}) do
			World.run({ seconds = { input_source_confirm_window_ms = case[1], input_source_confirm_retry_base_ms = 0.5 } },
				function(IS, world)
					local done, answers = World.answers()
					helpers.assert_eq(IS.confirm_enabled_async("Bepo", nil, done), true)
					helpers.assert_eq(read_until_answered(world, case[2], answers), case[3])
					helpers.assert_eq({ answers[1][1], answers[1][2].enabled, answers[1][3] }, { true, case[4] })
					-- Each read is itself reported once; what follows is the conclusion.
					helpers.assert_eq(world.told(), ("info,"):rep(#case[3]) .. "info" .. (case[5] ~= "" and "," .. case[5] or ""))
					helpers.assert_eq(world.label, "confirm_enabled.done")
				end)
		end
	end)

	helpers.it("says how many reads it made and how long it waited", function()
		World.run({ seconds = { input_source_confirm_window_ms = 1.5, input_source_confirm_retry_base_ms = 0.5 } },
			function(IS, world)
				local done, answers = World.answers()
				IS.confirm_enabled_async("Bepo", nil, done)
				read_until_answered(world, { OFF }, answers)
				helpers.assert_contains(world.lines[#world.lines].text, "3 fresh read(s) over 1.5 s")
			end)
	end)

	helpers.it("concludes nothing from a later read that failed", function()
		World.run(nil, function(IS, world)
			local done, answers = World.answers()
			IS.confirm_enabled_async("Bepo", nil, done)
			world.tasks[1].exit(0, OFF)
			world.timers[#world.timers].fire()
			world.told()
			world.tasks[2].exit(1, "")
			helpers.assert_eq(answers, { { false, nil, "process_failed" } })
			helpers.assert_eq(world.told(), "warn")
		end)
	end)

	helpers.it("registers, refreshes and enables in the first child only", function()
		World.run(nil, function(IS, world)
			local done, answers = World.answers()
			IS.confirm_enabled_async("Bepo", { register_path = "/u/B.keylayout", refresh = true }, done)
			read_until_answered(world, { OFF, ON }, answers)
			helpers.assert_eq({ world.tasks[1].args[4], world.tasks[1].args[5] }, { "/u/B.keylayout", "refresh,enable" })
			helpers.assert_eq({ world.tasks[2].args[3], world.tasks[2].args[4], world.tasks[2].args[5] }, { "Bepo", "", "" })
		end)
	end)

	helpers.it("answers a failed read at once, and a pause it could not schedule", function()
		World.run(nil, function(IS, world)
			local done, answers = World.answers()
			IS.confirm_enabled_async("Bepo", nil, done)
			world.tasks[1].exit(1, "")
			helpers.assert_eq(answers, { { false, nil, "process_failed" } })
			IS.confirm_enabled_async("Bepo", nil, done)
			world.no_timer = true
			world.told()
			world.tasks[2].exit(0, OFF)
			helpers.assert_eq(answers[2], { false, nil, "deadline_unavailable" })
			helpers.assert_eq(#answers, 2)
			helpers.assert_eq(world.told(), "info,error")
			helpers.assert_eq(world.label, "confirm_enabled.done")
			helpers.assert_eq(IS.confirm_enabled_async("", nil, done), false)
		end)
	end)
end

local function register_state()
	helpers.it("answers the selected source and the list, with the text an exact restore compares", function()
		World.run(nil, function(IS, world)
			local done, answers = World.answers()
			IS.read_sources_state_async(done)
			world.tasks[1].exit(0, '{"selected":"x","enabled":[{"KeyboardLayout Name":"French"}]}')
			helpers.assert_eq(answers[1][2].selected, "x")
			helpers.assert_eq(answers[1][2].enabled, { { ["KeyboardLayout Name"] = "French" } })
			helpers.assert_eq(answers[1][2].enabled_json, '[{"KeyboardLayout Name":"French"}]')
			helpers.assert_contains(world.lines[#world.lines].text, "1 enabled")
			IS.read_sources_state_async(done)
			world.tasks[2].exit(0, '{"selected":null,"enabled":null}')
			helpers.assert_eq(answers[2], { true, {} }, "an unreadable list has no text to compare")
		end)
	end)

	helpers.it("believes no answer that is not a state", function()
		for _, output in ipairs({ "{", "5" }) do
			World.run(nil, function(IS, world)
				local done, answers = World.answers()
				IS.read_sources_state_async(done)
				world.tasks[1].exit(0, output)
				helpers.assert_eq(answers, { { false, nil, "invalid_output" } })
			end)
		end
	end)
end

helpers.describe("input-source reads: menu probe", register_probe)
helpers.describe("input-source reads: menu probe waiters", register_probe_waiters)
helpers.describe("input-source reads: menu probe that will not end", register_probe_ends)
helpers.describe("input-source reads: one fresh process", register_confirm)
helpers.describe("input-source reads: confirmation window", register_window)
helpers.describe("input-source reads: sources state", register_state)

--- Runs a child's Python program over a fake `defaults` and a fake ctypes.
--- @param args table The arguments the native task received.
--- @param names string Comma-separated KeyboardLayout Names listed before.
--- @return string output, string after Names listed afterwards.
local function run_program(args, names)
	local root = os.tmpname()
	assert(os.remove(root))
	assert(os.execute("/bin/mkdir -p '" .. root .. "'"))
	local function write(name, text)
		local file = assert(io.open(root .. "/" .. name, "w"))
		file:write(text)
		file:close()
	end
	write("defaults", "#!/bin/sh\nif [ \"$1\" = export ]; then /bin/cat '" .. root .. "/store'; else /bin/cp \"$3\" '" .. root .. "/store'; fi\n")
	assert(os.execute("/bin/chmod +x '" .. root .. "/defaults'"))
	write("ctypes.py", [[
c_void_p = type("P", (), {"in_dll": classmethod(lambda cls, lib, name: type("V", (), {"value": name}))})
c_char_p = c_long = c_bool = c_uint32 = c_int32 = None
class Call:
    def __init__(self, run): self.run = run
    def __call__(self, *args): return self.run(*args)
class Lib:
    CFStringGetCString = Call(lambda ref, buffer, size, encoding: setattr(buffer, "value", ref) or True)
    CFRelease = Call(lambda ref: None)
    TISCopyCurrentKeyboardInputSource = Call(lambda: "source")
    TISGetInputSourceProperty = Call(lambda source, name: b"com.apple.keylayout.French" if name == "kTISPropertyInputSourceID" else None)
def CDLL(path): return Lib()
def create_string_buffer(size): return type("Buffer", (), {})()
]])
	write("store.py", [[
import plistlib, sys
path, names = sys.argv[1], sys.argv[2:]
if names:
    plistlib.dump({"AppleEnabledInputSources": [{"KeyboardLayout Name": n} for n in names[0].split(",") if n]}, open(path, "wb"))
else:
    print(",".join(s["KeyboardLayout Name"] for s in plistlib.load(open(path, "rb"))["AppleEnabledInputSources"]))
]])
	write("Bepo.keylayout", '<?xml version="1.0"?>\n<keyboard group="126" id="-123" name="Bepo Fixture" maxout="1">\n')
	local at, last = args[2]:find("/usr/bin/defaults", 1, true)
	write("program.py", at and args[2]:sub(1, at - 1) .. root .. "/defaults" .. args[2]:sub(last + 1) or args[2])
	local function python(command)
		local pipe = assert(io.popen("cd '" .. root .. "' && PYTHONPATH='" .. root .. "' python3 " .. command .. " 2>&1"))
		local text = pipe:read("a"):gsub("%s+$", "")
		pipe:close()
		return text
	end
	python("store.py store '" .. names .. "'")
	local quoted = {}
	for index = 3, #args do quoted[#quoted + 1] = "'" .. args[index] .. "'" end
	local output = python("program.py " .. table.concat(quoted, " "))
	local after = python("store.py store")
	assert(os.execute("/bin/rm -rf '" .. root .. "'"))
	return output, after
end

local function register_programs()
	if not os.execute("command -v python3 >/dev/null 2>&1") then return end

	helpers.it("reads the selected source and the enabled list as one state the caller decodes", function()
		World.run(nil, function(IS, world)
			local done, answers = World.answers()
			IS.read_sources_state_async(done)
			world.tasks[1].exit(0, (run_program(world.tasks[1].args, "French,Bepo")))
			helpers.assert_eq(answers[1][1], true)
			helpers.assert_eq(answers[1][2].selected, "com.apple.keylayout.French")
			helpers.assert_eq(answers[1][2].enabled, { { ["KeyboardLayout Name"] = "French" }, { ["KeyboardLayout Name"] = "Bepo" } })
		end)
	end)

	helpers.it("edits the enabled list with the arguments each operation passes", function()
		for _, case in ipairs({
			{ "enable_keylayout_source_async", "Bepo.keylayout", "OK", "French,Bepo Fixture" },
			{ "disable_keylayout_source_async", "French", "OK", "" },
			{ "disable_keylayout_source_async", "Fren", "ABSENT", "French" },
			{ "disable_keylayout_prefix_async", "Fren", "OK", "" },
		}) do
			World.run(nil, function(IS, world)
				IS[case[1]](case[2], nil, nil)
				local output, after = run_program(world.tasks[1].args, "French")
				world.tasks[1].exit(0, output)
				helpers.assert_eq({ output, after }, { case[3], case[4] }, case[1] .. " of " .. case[2])
			end)
		end
	end)
end

helpers.describe("input-source reads: the programs themselves", register_programs)
