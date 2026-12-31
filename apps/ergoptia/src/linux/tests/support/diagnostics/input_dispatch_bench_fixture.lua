--- tests/support/diagnostics/input_dispatch_bench_fixture.lua

--- ==============================================================================
--- MODULE: Input Dispatch Bench Fixture
--- DESCRIPTION:
--- A synthetic driver and shared tree for the input dispatch bench test. Its
--- entry stands for the daemon: it reads every double the bench installs, types
--- through the hook the bench drives, and reports what it saw.
---
--- FEATURES & RATIONALE:
--- 1. Key durations are scripted on a fake clock, dearest first after a slow
---    first key, so the printed percentiles are known.
--- ==============================================================================

local RepoPaths = require("core.text._generated.repo_paths")

local M = {}

local ENTRY = [==[
local function fact(...)
	local parts = {}
	for index = 1, select("#", ...) do parts[index] = tostring((select(index, ...))) end
	print("FACT " .. table.concat(parts, " "))
end
local function read(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end
fact("arg", table.concat(arg, " "))
local home = os.getenv("HOME")
fact("scratch", home)
fact("env", tostring(os.getenv("XDG_CONFIG_HOME")), tostring(os.getenv("XDG_STATE_HOME")), os.getenv("PATH") ~= nil,
	os.getenv(nil and "" or "SYNTHETIC_XDG_LIKE") or "unset")
local Paths = require("settings.engine.paths")
fact("config", Paths.config("config.toml") == home .. "/config.toml", read(Paths.config("config.toml")))
fact("other", Paths.config("other.toml"))

local layout = require("layouts.adapters.keyboard_layout")
fact("layout", layout("a"), layout("b"), layout("a"), layout("c"))
fact("uinput", require("platform.input.uinput_writer").on_emit())
local refused = {}
for _, name in ipairs({ "core.ui.ui.tooltip.preview", "core.ui.ui.tooltip.llm", "tray.adapters.menu",
	"menu.ui.builder.builder", "core.process.adapters.lifecycle", "core.ui.ui.webview_manager",
	"core.fs.engine.file_watchers", "metrics.ui.wpm.widget", "metrics.engine.system.metrics",
	"platform.system.notifier", "ai.engine.prediction.engine" }) do
	local ok, failure = pcall(require, name)
	if not ok and tostring(failure):find("disabled for the dispatch benchmark", 1, true) then
		refused[#refused + 1] = name
	end
end
fact("refused", #refused)
local secure = require("platform.focus.secure_field_detector")
fact("secure", secure.invalidateFocus(), secure.publishFocus(), secure.refresh(), select(2, secure.refresh()),
	secure.isSecureField(), secure.getVerdict(), secure.currentEpoch(), secure.isSecureApp(), secure.isUrlBar())
local window = require("platform.focus.window_info")
local function describe(info) return info.appId .. "/" .. info.windowTitle .. "/" .. info.bundleId .. info.executablePath end
fact("window", describe(window.getFocused()))
local snapshot, identity = window.focused_snapshot()
fact("snapshot", describe(snapshot), identity, window.focused_identity(), window.focused_text_identity(),
	next(window.metrics_sources()) == nil)
for _, authorized in ipairs({ true, false }) do
	local seen = "nothing"
	local context = window.start_privacy_context(nil, { authorized = function() return authorized end },
		function(found) seen = found.app_id .. "/" .. found.title .. "/" .. found.native_identity end)
	fact("privacy", seen, context and context.is_settled(), context and context.cancel())
end

local watch = require("platform.focus.atspi_focus_watch")
local barrier
if FOCUS_WATCH_IS_FIXTURE then
	local watcher = watch.new()
	barrier = function()
		local first, second = watcher.barrier("one", "two")
		assert(first == "one" and second == "two", "the barrier answers as the fixture does")
	end
else
	local Json = require("core.text.engine.json")
	local bare = watch.new()
	fact("bare", bare.create_transport ~= nil, bare.start_process ~= nil)
	local options = watch.new({ kept = "yes" })
	local transport, operation = options.create_transport(), options.start_process()
	local command, arguments = transport.command()
	fact("transport", options.kept, command, #arguments, transport.close(), transport.cleanup())
	fact("operation", operation.started, operation:is_running(), operation:is_settled(),
		operation:on_settled() == nil, operation:cancel())
	local function frame()
		local text, why = transport.read()
		if not text then return why end
		assert(text:sub(-1) == "\n", "one frame per line")
		local decoded = Json.decode(text)
		return decoded.kind .. ":" .. decoded.sequence .. ":" .. decoded.request .. ":" .. decoded.at_ms
	end
	local first = frame()
	NOW = NOW + 249
	local second = frame()
	NOW = NOW + 1
	fact("frames", first, second, frame(), frame())
	barrier = function() assert(transport.request() == true, "a request is accepted") end
end

local hook = require("platform.input.keyboard_hook")
local callbacks = {}
for _, name in ipairs({ "onChar", "onKey", "onPhysical", "onHold", "onConsume", "onHeldModifierKey" }) do
	callbacks[name] = function() return name end
end
CALLBACKS, BARRIER = callbacks, barrier
hook.start(callbacks)
fact("hook", hook.isRunning(), hook.get_mode(), hook.pump())
fact("stop", select(2, pcall(hook.emergency_stop, "too hot")))
barrier()
local loop = require("core.events.loop")
loop.run({ onPeriodic = function() fact("periodic") end })
barrier()
]==]

local HOOK = [==[
local M = {}
local driven, codes = 0, {}
function M._test_drive(events, drive, flush)
	driven = driven + 1
	assert(flush == true, "a drive is flushed")
	for name, callback in pairs(CALLBACKS) do assert(drive[name] == callback, name) end
	assert(drive.onEmitRaw() == true, "emissions succeed")
	local shown = {}
	for index, event in ipairs(events) do shown[index] = event.type .. "," .. event.code .. "," .. event.value end
	if driven == 1 then print("FACT first " .. table.concat(shown, " ")) end
	assert(#events == 6 and events[2].code == events[5].code and events[1].value == events[2].code, "one key")
	codes[#codes + 1] = events[2].code
	BARRIER()
	BARRIER()
	-- The first key is slow, the later ones get quicker.
	NOW = NOW + (driven == 1 and 1000 or KEYS_EXPECTED - driven + 2)
end
function REPORT_CODES()
	local first = {}
	for index = 1, math.min(#codes, 46) do first[index] = codes[index] end
	print("FACT codes " .. #codes .. " " .. table.concat(first, " "))
end
return M
]==]

local LOOP = [==[
local M = {}
function M._run_idle_tick() print("FACT idle tick") end
function M.run(loop)
	assert(loop.onPeriodic, "the daemon's loop")
	print("FACT native run")
end
return M
]==]

local SETUP = [==[
NOW = 1000
package.preload.luv = function()
	return {
		hrtime = function() return NOW * 1e6 end,
		os_getpid = function() return 4242 end,
		kill = function(pid, signal) print("FACT kill " .. pid .. " " .. signal) end,
	}
end
local getenv = os.getenv
local real_home = getenv("HOME")
os.getenv = function(name)
	if name == "XDG_CONFIG_HOME" or name == "XDG_STATE_HOME" then return "/the/account" end
	if name == "SYNTHETIC_XDG_LIKE" then return "kept" end
	return getenv(name)
end
local replaced = os.getenv
local scratch
local printer = print
print = function(line)
	scratch = scratch or line:match("^FACT scratch (.*)$")
	printer(line)
end
function REPORT()
	if REPORT_CODES then REPORT_CODES() end
	print("FACT restored " .. tostring(os.getenv == replaced))
	-- LuaJIT answers 0 for a success, or true when it is built for Lua 5.2
	local still = scratch and os.execute("test -e '" .. scratch .. "'")
	print("FACT removed " .. tostring(scratch and not (still == true or still == 0)))
end
]==]

--- The synthetic driver (`driver/`) beside its shared tree.
function M.files(real_shared)
	return {
		["driver/ergopti_hotstrings.lua"] = ENTRY,
		["driver/_generated/config_template.toml"] = "every category on",
		["driver/core/events/loop.lua"] = LOOP,
		["driver/platform/input/keyboard_hook/init.lua"] = HOOK,
		["driver/platform/focus/atspi_focus_watch.lua"] = "return { new = function(options) return options end }",
		["driver/hotstrings/engine/catalogue/config.lua"] =
			"return { enable_all = function() return not REFUSE_ENABLE end }",
		["driver/tests/fakes.lua"] = "return { uinput_writer = function(options) return options end }",
		["driver/tests/support/layouts/cohort_fixture.lua"] = "return { layout = function(code) return code end }",
		["driver/tests/support/platform/focus_watch_fixture.lua"] =
			"return { new = function() return { barrier = function(...) return ... end } end }",
		["common/settings/engine/paths.lua"] =
			"return { config = function(relative) return 'shipped/' .. relative end }",
		["common/core/lifecycle/engine/shutdown/signal_handlers/init.lua"] =
			"return { is_settled = function() return SETTLED == true end }",
		["common/core/text/engine/json.lua"] = string.format("package.path = package.path .. %q\nreturn dofile(%q)",
			";" .. real_shared .. "/?.lua", real_shared .. "/core/text/engine/json.lua"),
	}
end

--- The child set-up: the variant, the keys expected, then the doubles.
function M.setup(variant, keys, focus)
	return table.concat({ variant or "", "KEYS_EXPECTED = " .. keys,
		"FOCUS_WATCH_IS_FIXTURE = " .. tostring(focus == "admitted"), SETUP }, "\n")
end

return M
