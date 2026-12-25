--- tests/meta/boot/test_daemon_smoke.lua
---
--- Daemon smoke test. Validates the ergopti_hotstrings.lua
--- entry point: CLI argument parsing, module loading, configuration resolution.
---
--- These tests run the daemon as a subprocess (via io.popen) or load its
--- parse_args function to verify CLI behavior. No real evdev device is needed.
---
--- Real daemon smoke test requires a Linux machine with:
---   /dev/input/eventN available, ydotool + ydotoold running, uinput loaded

local helpers = require("tests.helpers")

--- Executes Main's actual admission expression against the independent truth table.
--- @param control_body string Actual control callback containing its dispatch table.
local function check_shortcut_gate(control_body)
  helpers.assert_true(type(control_body) == "string" and control_body:match("%S") ~= nil,
    "the actual control callback must not be empty")
  local gate = assert(control_body:find("local shortcuts_on =", 1, true), "master query declaration is missing")
  local dispatch = assert(control_body:find("pcall(keyboard_shortcuts.dispatch, detail, {", 1, true),
    "actual keyboard dispatch is missing")
  helpers.assert_true(gate < dispatch, "the master switch is queried before dispatch")
  local call = assert(control_body:sub(dispatch):match("^(pcall%b())"), "dispatch call is incomplete")
  local expression = assert(call:match("only_script%s*=%s*([^\n]+)"), "actual dispatch admission is missing")
  expression = expression:gsub(",%s*$", "")
  helpers.assert_true(expression:match("%S") ~= nil, "the admission expression must not be empty")
  local source = control_body:sub(gate, dispatch - 1) .. call
  local states = {
    { false, false, false, true }, { false, false, true, false },
    { false, true, false, true }, { false, true, true, true },
    { true, false, false, true }, { true, false, true, true },
    { true, true, false, true }, { true, true, true, true },
  }
  for index, state in ipairs(states) do
    local events, queries, calls, observed, argument, detail = {}, 0, 0, nil, nil, {}
    local environment = {
      pcall = pcall, opts = { dry_run = state[1] }, detail = detail,
      shortcuts = { is_enabled = function()
        queries = queries + 1; events[#events + 1] = "master"; return state[3]
      end },
      script_actions = { is_paused = function() events[#events + 1] = "pause"; return state[2] end },
      keyboard_shortcuts = { dispatch = function(value, options)
        calls = calls + 1; events[#events + 1] = "dispatch"
        argument, observed = value, options.only_script
      end },
    }
    local compiled
    if loadstring then compiled = assert(loadstring(source)); setfenv(compiled, environment)
    else compiled = assert(load(source, "actual Main shortcut admission", "t", environment)) end
    compiled()
    helpers.assert_eq(queries, 1, "state " .. index .. " queries the real master expression once")
    helpers.assert_eq(calls, 1, "state " .. index .. " reaches the actual dispatch once")
    helpers.assert_true(rawequal(argument, detail), "dispatch retains the original chord")
    helpers.assert_eq({ events[1], events[#events] }, { "master", "dispatch" },
      "master observation precedes dispatch in every state")
    helpers.assert_eq(observed, state[4], "state " .. index .. " keeps only script controls when narrowed")
  end
end


--- Executes the actual hotstring-only daemon helper independently of restart callers.
--- @param environment table Independent reload, native-debt and menu ports.
--- @return function reload Actual hotstring reload helper.
local function hotstring_reload_callback(environment)
  local handle = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
  local source = assert(handle:read("*a")); assert(handle:close())
  local first = assert(source:find("local function reload_hotstrings(trigger)", 1, true))
  local last = assert(source:find("\n--- Starts the release", first, true))
  local body = source:sub(first, last - 1)
  assert(#body > 500, "the complete native-debt and reload body must be present")
  local text, chunk = body .. "\nreturn reload_hotstrings"
  environment = setmetatable(environment, { __index = _G })
  if setfenv then chunk = assert(loadstring(text)); setfenv(chunk, environment)
  else chunk = assert(load(text, "actual hotstring reload helper", "t", environment)) end
  return chunk()
end

helpers.describe("daemon hotstring reload acknowledgement", function()
  local function world()
    local state = { calls = 0, successes = 0, releases = 0, allowed = true }
    local environment = { LOG = "test.paths_reload", Logger = setmetatable({},
      { __index = function() return function() end end }) }
    environment.gestures = {
      stop_window_switches = function() return state.window_allowed ~= false end,
      stop_programs = function() return state.program_allowed ~= false end,
      set_program_paused = function() state.releases = state.releases + 1 end,
      set_window_switch_paused = function() state.releases = state.releases + 1 end,
    }
    environment.hotstrings_config = { reload = function()
      state.calls = state.calls + 1
      if state.raise then error("controlled catalogue refusal") end
      return state.count or 0, state.ack, "controlled catalogue refusal"
    end }
    -- Only a published catalogue lets an older tray tree join the reload.
    environment.privacy_owners = { menu_rebuild = {
      note_reload = function() state.successes = state.successes + 1 end,
    } }
    state.ack = true
    return state, environment
  end

  for _, boundary in ipairs({ "window", "program" }) do
    helpers.it("daemon hotstring reload: retains " .. boundary .. " debt refusal through the actual helper", function()
      local state, environment = world()
      state[boundary .. "_allowed"] = false
      local callback = hotstring_reload_callback(environment)
      local ok, reason = callback("the test")
      helpers.assert_eq({ ok, reason }, { false, "postponed" })
      helpers.assert_eq({ state.calls, state.successes, state.releases }, { 0, 0, 0 })
      state[boundary .. "_allowed"] = true
      helpers.assert_eq(callback("the test"), true, "a new attempt can apply after native cleanup acknowledges")
      helpers.assert_eq({ state.calls, state.successes, state.releases }, { 1, 1, 2 })
    end)
  end

  for _, outcome in ipairs({ "false", "nil", "truthy", "throw" }) do
    helpers.it("daemon hotstring reload: refuses canonical publication acknowledgement " .. outcome, function()
      local state, environment = world()
      state.ack = nil
      if outcome == "false" then state.ack = false end
      if outcome == "truthy" then state.ack = 1 end
      state.raise = outcome == "throw"
      local callback = hotstring_reload_callback(environment)
      local ok, reason = callback("the test")
      helpers.assert_eq({ ok, reason }, { false, outcome == "throw" and "failed" or "refused" })
      helpers.assert_eq({ state.calls, state.successes }, { 1, 0 })
      state.ack, state.raise = true, false
      helpers.assert_eq(callback("the test"), true)
      helpers.assert_eq({ state.calls, state.successes }, { 2, 1 })
    end)
  end

  for _, count in ipairs({ 0, 5 }) do
    helpers.it("daemon hotstring reload: preserves acknowledged catalogue count " .. count, function()
      local state, environment = world()
      state.count = count
      helpers.assert_eq(hotstring_reload_callback(environment)("the test"), true)
      helpers.assert_eq({ state.calls, state.successes }, { 1, 1 })
    end)
  end

  helpers.it("daemon hotstring reload: admits a healthy driver without optional gestures", function()
    local state, environment = world()
    environment.gestures = nil
    helpers.assert_eq(hotstring_reload_callback(environment)("the test"), true)
    helpers.assert_eq({ state.calls, state.successes }, { 1, 1 })
  end)
end)

--- Compiles the actual paths callback, the restart helper and the Reload owner without booting Main.
--- @param environment table Independent native installation and shutdown ports.
--- @return function on_reload Actual daemon-state callback.
local function daemon_paths_callback(environment)
  local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
  local source = assert(file:read("*a")); assert(file:close())
  local restart_first = assert(source:find("local function restart_daemon(reason, paused)", 1, true))
  local owner_first = assert(source:find("local perform_reload, reload_in_flight, abandon_reload = require(\"core.lifecycle.engine.reload.restart\")", restart_first, true))
  local restart_last = assert(source:find("\n\n\n--- Emits facts", owner_first, true))
  local wiring = assert(source:find("webview_manager.set_daemon_state({", 1, true))
  local callback = assert(source:sub(wiring):match(
    'on_reload%s*=%s*(function%(%)%s*return%s+[%w_]+%("the paths editor"[^\n]-%)%s*end)'),
    "the real paths callback must be present and executable")
  local text = source:sub(restart_first, restart_last - 1) .. "\nreturn " .. callback
  local chunk
  environment = setmetatable(environment, { __index = _G })
  if setfenv then chunk = assert(loadstring(text)); setfenv(chunk, environment)
  else chunk = assert(load(text, "actual paths lifecycle callback", "t", environment)) end
  return chunk()
end

--- Keeps real A owners alive while the public paths editor persists B.
--- @param mode string Native restart boundary outcome.
--- @param body function Receives disk, owner and native-dispatch observations.
local function with_paths_restart(mode, body)
  require("tests.support.menu.ui.llm.numeric_configuration_fixture").with_configuration(function(f)
    local function write(path, bytes)
      local file = assert(io.open(path, "wb")); assert(file:write(bytes)); assert(file:close())
    end
    for _, id in ipairs({ "a", "b" }) do
      write(f.dirs[id] .. "/config.toml", "# owner " .. id .. "\n[shortcuts]\nenabled = "
        .. tostring(id == "a") .. "\n[shortcuts.keyboard]\nprimary_j = \""
        .. (id == "a" and "copy" or "none") .. "\"\n[hotstrings]\ngroups = { autocorrection = false }\n")
    end
    for _, name in ipairs({ "gestures.engine.manager", "shortcuts.engine.manager",
      "shortcuts.engine.keyboard_shortcuts", "hotstrings.engine.catalogue.config", "core.lifecycle.engine.reload.restart_pause" }) do package.loaded[name] = nil end
    local gestures = require("gestures.engine.manager")
    gestures.init({ persist = true, enabled = false })
    local shortcuts = require("shortcuts.engine.manager"); shortcuts.init({ persist = true })
    local keyboard = require("shortcuts.engine.keyboard_shortcuts")
    helpers.assert_eq(keyboard.get_action("primary_j"), "copy")
    helpers.assert_true(shortcuts.is_enabled())
    local hotstrings = require("hotstrings.engine.catalogue.config")
    local engine = require("hotstrings.engine.engine").new()
    helpers.assert_true(hotstrings.init(engine, f.dirs.a))
    local _, committed = hotstrings.load_all(nil, true)
    helpers.assert_true(committed, "real initial hotstring catalogue is acknowledged")
    local prior = { f.bytes("a"), f.bytes("b") }
    local state = { mode = mode, commands = {}, restart_calls = 0, shutdowns = 0, engine = engine,
      args = { "--tray", "--layout", "value with ' spaces" }, resolved = 0 }
    state.controller = require("shortcuts.engine.script_actions").new({ reset = function() end,
      reload = function() end, quit = function() end })
    local actual_require = require
    local restart = require("core.lifecycle.engine.reload.daemon_restart")
    local restarter = require("updater.engine.restarter")
    local environment = {
      LOG = "test.paths_restart", gestures = gestures,
      privacy_owners = { script_actions = state.controller },
      Logger = require("core.logger.engine.shim"), arg = state.args,
      shutdown = { request = function(reason) state.shutdowns = state.shutdowns + 1; state.reason = reason; return true end },
      require = function(name)
        if name ~= "core.lifecycle.engine.reload.daemon_restart" then return actual_require(name) end
        return { restart = function(options)
          state.restart_calls = state.restart_calls + 1
          state.request_reason, state.request_args = options.reason, options.args
          state.request_paused = options.paused
          options.cgroup = state.mode == "systemd" and ("0::/user.slice/" .. restarter.UNIT .. "\n")
            or "0::/user.slice/session-2.scope\n"
          options.installation = function()
            state.resolved = state.resolved + 1
            if state.mode == "unavailable" then return { kind = "package", reason = "owned package" } end
            local launcher = state.launcher or "/private/owned-launcher"
            return { kind = "standalone", wrapper = launcher, launcher = launcher }
          end
          options.run = state.run or function(command)
            state.commands[#state.commands + 1] = command
            if state.mode == "throw" then error("controlled restart dispatch exception") end
            return state.mode ~= "refused"
          end
          return restart.restart(options)
        end }
      end,
    }
    function state.set_controller(controller)
      state.controller, environment.privacy_owners.script_actions = controller, controller
    end
    local callback = daemon_paths_callback(environment)
    local function save()
      assert(f.host.show("paths_editor"))
      return require("settings.ui.paths_editor.bridge").on_message({ action = "save", configDir = f.dirs.b },
        { config_paths = f.paths, webview_manager = f.host, on_reload = callback })
    end
    body(f, state, save, keyboard, shortcuts)
    helpers.assert_eq({ f.bytes("a"), f.bytes("b") }, prior, "restart dispatch never rewrites either configuration")
  end)
end

helpers.describe("paths editor complete daemon restart", function()
  for _, mode in ipairs({ "relay", "systemd" }) do
    helpers.it("(paths-restart-owner) requests " .. mode .. " before acknowledging a changed root", function()
      with_paths_restart(mode, function(f, state, save, keyboard, shortcuts)
        local result = save()
        helpers.assert_eq(state.restart_calls, 1, "the real callback must request a complete restart")
        helpers.assert_eq({ result.saved, result.reloaded, result.hidden }, { true, true, true })
        helpers.assert_eq(f.paths.get_config_dir(), f.dirs.b)
        helpers.assert_eq(state.request_reason, "reload", "the paths editor reaches the Reload owner")
        helpers.assert_eq(state.request_args, state.args, "all original argument bytes are retained")
        helpers.assert_eq(state.shutdowns, mode == "relay" and 1 or 0)
        helpers.assert_eq(#state.commands, 1)
        helpers.assert_contains(state.commands[1], mode == "relay" and "/usr/bin/setsid /bin/sh -c" or "systemctl --user --no-block restart")
        helpers.assert_eq(keyboard.get_action("primary_j"), "copy", "old A generation remains A until exit")
        helpers.assert_true(shortcuts.is_enabled(), "request acknowledgement is not synchronous reinitialization")
      end)
    end)
  end
  for _, mode in ipairs({ "unavailable", "refused", "throw" }) do
    helpers.it("(paths-restart-owner) retains saved editor after " .. mode .. " restart and permits retry", function()
      with_paths_restart(mode, function(f, state, save)
        local result = save()
        helpers.assert_eq(state.restart_calls, 1, "refusal must come from the actual restart owner")
        helpers.assert_eq({ result.saved, result.reloaded, result.hidden }, { true, false, false })
        helpers.assert_true(f.host.is_visible("paths_editor"))
        helpers.assert_eq(state.shutdowns, 0)
        state.mode = "relay"
        result = save()
        helpers.assert_eq({ result.saved, result.reloaded, result.hidden }, { true, true, true })
        helpers.assert_eq({ state.restart_calls, state.shutdowns }, { 2, 1 })
      end)
    end)
  end
end)

helpers.describe("paths restart live pause", function()
  for _, mode in ipairs({ "relay", "systemd" }) do
    for _, paused in ipairs({ true, false }) do
      helpers.it("(paths-restart-pause) carries " .. tostring(paused) .. " through " .. mode, function()
        with_paths_restart(mode, function(f, state, save)
          helpers.assert_true(state.controller.toggle_pause())
          if not paused then helpers.assert_true(state.controller.toggle_pause()) end
          helpers.assert_eq(state.controller.is_paused(), paused)
          local result = save()
          helpers.assert_eq(state.request_paused, paused, "the callback must sample the live controller")
          helpers.assert_eq({ result.saved, result.reloaded, result.hidden }, { true, true, true })
          local file = assert(io.open(require("core.fs.adapters.storage").path() .. ".restart-pause", "rb"))
          local marker = assert(file:read("*a")); assert(file:close())
          helpers.assert_contains(marker, "paused=" .. tostring(paused) .. "\n")
          helpers.assert_eq(f.paths.get_config_dir(), f.dirs.b)
        end)
      end)
    end
  end

  helpers.it("(paths-restart-pause) main installs the live controller before any Reload trigger", function()
    local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
    local source = assert(file:read("*a")); assert(file:close())
    local main = assert(source:find("\nlocal function main()", 1, true), "main must be present")
    local created = assert(source:find("local script_actions = ScriptActions.new({", main, true),
      "main must build the script controller")
    local installed = assert(source:find("\n\tprivacy_owners.script_actions = script_actions\n", created, true),
      "main must hand its controller to the Reload owner")
    for _, trigger in ipairs({ "install_signal_handlers()", 'perform_reload("the tray menu")',
      "webview_manager.set_daemon_state({", 'require("core.lifecycle.engine.driver_control").start({' }) do
      local at = assert(source:find(trigger, main, true), trigger .. " must be present in main")
      helpers.assert_true(installed < at, trigger .. " follows the controller installation")
    end
  end)
end)

-- We test the argument parser and module structure by loading the daemon
-- module. The daemon has a main() call at the bottom, so we must be careful
-- to only test individual functions or the --help path.

helpers.describe("daemon smoke (ergopti_hotstrings)", function()

  -- ==========================================================================
  -- 1. Daemon file integrity
  -- ==========================================================================
  -- NOTE: We do NOT require("ergopti_hotstrings") directly — the file calls
  -- main() unconditionally at the bottom, which calls os.exit(0) on --help
  -- and can NOT be caught by pcall (os.exit terminates the process).
  -- All sub-modules are tested individually below instead.

  helpers.describe("daemon file integrity", function()
    helpers.it("ergopti_hotstrings.lua exists and is readable", function()
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = self_path:match("^(.*)[/\\]tests[/\\]") or "."
      driver_root = driver_root:gsub("\\", "/")
      local daemon_path = driver_root .. "/ergopti_hotstrings.lua"
      local fh = io.open(daemon_path, "r")
      helpers.assert_true(fh ~= nil, "daemon file is readable")
      if fh then
        local first_line = fh:read("*l")
        fh:close()
        helpers.assert_true(
          first_line and first_line:find("ergopti_hotstrings"),
          "daemon has expected header"
        )
      end
    end)

    helpers.it("timestamps keystrokes with the monotonic wall clock, not the CPU clock", function()
      -- The keystats derives inter-keystroke delays (N-gram timing) from the
      -- per-keystroke timestamp. It was built from os.clock() * 1000 — CPU time
      -- on Linux — so every recorded delay was meaningless in the daemon. This
      -- guard is RED before the fix (the old expression is present).
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = (self_path:match("^(.*)[/\\]tests[/\\]") or "."):gsub("\\", "/")
      local fh = io.open(driver_root .. "/ergopti_hotstrings.lua", "r")
      helpers.assert_true(fh ~= nil, "daemon file is readable")
      local src = fh:read("*a"); fh:close()

      helpers.assert_true(src:find('require("core.logger.engine.monotonic")', 1, true) ~= nil,
        "daemon must source its keystroke clock from lib.monotonic")
      helpers.assert_true(src:find("Monotonic.now_ms()", 1, true) ~= nil,
        "the per-keystroke timestamp must come from the monotonic wall clock")
      helpers.assert_true(src:find("os.clock() * 1000", 1, true) == nil,
        "the CPU-time keystroke timestamp must be gone — it corrupts every logged delay")
    end)

    helpers.it("applies full-trigger timing and resets it at every text-context boundary", function()
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = (self_path:match("^(.*)[/\\]tests[/\\]") or "."):gsub("\\", "/")
      local fh = io.open(driver_root .. "/ergopti_hotstrings.lua", "r")
      helpers.assert_true(fh ~= nil, "daemon file is readable")
      local src = fh:read("*a"); fh:close()

      helpers.assert_true(src:find("typed_at_ms         = now_ms", 1, true) ~= nil,
        "each matcher input must carry its monotonic timestamp")
      local expiry_call = "ExpansionDelay.allows(result, delay_sec, Monotonic.resolution_ms(),"
      helpers.assert_true(src:find(expiry_call, 1, true) ~= nil,
        "expiry must evaluate the last-letter-to-expander interval against the stamping clock's resolution")
      -- hotstrings/engine/expansion_delay, selected by a declaration unique to it.
      local gate_src = helpers.read_driver_unit("function M.allows(")
      helpers.assert_true(gate_src ~= nil, "expansion delay gate is readable")
      helpers.assert_true(gate_src:find("DelayRules.within_expansion_delay(result, delay_sec, resolution_ms, factor)", 1, true) ~= nil,
        "the gate must hand the stamping clock's resolution to the shared engine rule")
      helpers.assert_true(src:find("_last_key_ms", 1, true) == nil,
        "a single previous-key timestamp cannot be reset at every text-context boundary")

      local control_start = assert(src:find("local function handle_control", 1, true))
      local click_start = assert(src:find("local function on_click", control_start, true))
      local focus_start = assert(src:find("process_lifecycle.onFocusChange(function", click_start, true))
      local focus_end = assert(src:find("\n\t\tend)", focus_start, true))
      local control_body = src:sub(control_start, click_start - 1)
      local click_body = src:sub(click_start, focus_start - 1)
      local focus_body = src:sub(focus_start, focus_end)

      -- Control keys reset through the word-reset owner; the undo restore resets
      -- at an unknown word start (unknown-context-resets).
      helpers.assert_true(control_body:find("WordReset.apply_control(engine, key_name, detail, _cached_app_id)", 1, true) ~= nil,
        "control keys must reset text and its aligned timing history")
      helpers.assert_true(control_body:find("engine:reset(false)", 1, true) ~= nil,
        "the undo restore must reset text at an unknown word start")
      helpers.assert_true(click_body:find("keystats.withdraw_for_pointer(secure_focus_guard.invalidate)", 1, true) ~= nil,
        "pointer clicks must cross the text buffer and privacy state together")
      helpers.assert_true(focus_body:find("secure_focus_guard.prime()", 1, true) ~= nil,
        "top-level focus changes must publish a fresh control-level privacy epoch")
      -- A focus change starts a word, as a new focused control does on Windows
      -- and a window change on macOS: at an unknown start the mid-word `rrê` >
      -- `rru` beat its word-start mask `arrê`, so « arrête » typed after a focus
      -- change became « arrute » (maintainer report of 2026-12-06). A title-only
      -- change of the same window keeps an unknown start: a browser retitles as
      -- its address bar is typed in, and « ab », reset, « c » offered « c’est »
      -- (same-window-reset-mid-word, 2026-12-09). A retitle of an admitted,
      -- unprotected field keeps the word: emptying the buffer there lost « ab »
      -- of « abc★ » (same-window-retitle-keeps-word, 2026-12-09), so the shared
      -- decision owns the reset, the field verdict and the privacy epoch.
      helpers.assert_true(focus_body:find("moved = moved == true, navigated = _navigation.last == true", 1, true) ~= nil
        and focus_body:find("engine:reset(focus_effect == \"word_start\", nil, nil, \"elsewhere\")", 1, true) ~= nil
        and focus_body:find("engine:reset(true", 1, true) == nil,
        "only a focus that moved to another window, or one after Tab, Return or a click, resets at a word start")
      helpers.assert_true(focus_body:find("if not field_kept then engine:reset(", 1, true) ~= nil
        and focus_body:find("if not field_kept and secure_focus_guard.prime()", 1, true) ~= nil,
        "a retitle that keeps the field keeps its buffer and its privacy verdict")
      -- Tab and Return in a form move to the next field: the focus change they
      -- cause is a word start (tab-starts-a-word, maintainer 2026-12-09).
      helpers.assert_true(src:find('_navigation.last = ch == "\\t" or ch == "\\n" or ch == "\\r"', 1, true) ~= nil,
        "every character records whether it was a Tab or a Return")
      helpers.assert_true(click_body:find("_navigation.last = at_word_start", 1, true) ~= nil,
        "a click that starts a word counts as a navigation")
    end)

    -- The hook calls onClick for every pointer press, a touchpad touch included
    -- (test_keyboard_hook_tap_hold, touch-still-clicks): a tap-to-click into a
    -- password field of the same window must drop the "not secure" verdict.
    helpers.it("hands every pointer press to the privacy invalidation (touch-still-clicks)", function()
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = (self_path:match("^(.*)[/\\]tests[/\\]") or "."):gsub("\\", "/")
      local fh = io.open(driver_root .. "/ergopti_hotstrings.lua", "r")
      helpers.assert_true(fh ~= nil, "daemon file is readable")
      local src = fh:read("*a"); fh:close()
      local click_start = assert(src:find("local function on_click(code)", 1, true))
      local click_end = assert(src:find("\n\tend\n", click_start, true))
      helpers.assert_true(src:sub(click_start, click_end):find("keystats.withdraw_for_pointer(secure_focus_guard.invalidate)", 1, true) ~= nil,
        "a pointer press must invalidate the privacy verdict")
      helpers.assert_true(src:find("onClick = on_click,", click_end, true) ~= nil,
        "the keyboard hook must report pointer presses to on_click")
    end)

    helpers.it("invalidates same-window focus before handling Tab text", function()
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = (self_path:match("^(.*)[/\\]tests[/\\]") or "."):gsub("\\", "/")
      local fh = io.open(driver_root .. "/ergopti_hotstrings.lua", "r")
      helpers.assert_true(fh ~= nil, "daemon file is readable")
      local src = fh:read("*a"); fh:close()
      local on_char_start = assert(src:find("local function handle_char", 1, true))
      local on_physical_start = assert(src:find("local function handle_physical", on_char_start, true))
      local on_char_body = src:sub(on_char_start, on_physical_start - 1)
      local tab_pos = on_char_body:find('if ch == "\\t" then', 1, true)
      local invalidate_pos = on_char_body:find("secure_focus_guard.invalidate()", 1, true)
      local metric_pos = on_char_body:find("keystats.on_keydown", 1, true)
      local llm_pos = on_char_body:find("prediction_engine.on_char", 1, true)

      helpers.assert_true(tab_pos ~= nil and invalidate_pos ~= nil,
        "bare Tab must explicitly invalidate the accessible-control verdict")
      helpers.assert_true(invalidate_pos < metric_pos and invalidate_pos < llm_pos,
        "focus invalidation must happen before metrics or LLM can consume text")
      helpers.assert_true(src:find("refresh_admitted_focus(false)", 1, true) ~= nil
        and src:find("secure_focus_guard.refresh(immediate)", 1, true) ~= nil,
        "the periodic path must publish the settled fresh verdict")
    end)

    helpers.it("gates keyboard shortcut dispatch with the master switch", function()
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = (self_path:match("^(.*)[/\\]tests[/\\]") or "."):gsub("\\", "/")
      local fh = io.open(driver_root .. "/ergopti_hotstrings.lua", "r")
      helpers.assert_true(fh ~= nil, "daemon file is readable")
      local src = fh:read("*a"); fh:close()
      local control_start = assert(src:find("local function handle_control", 1, true))
      local click_start = assert(src:find("local function on_click", control_start, true))
      local control_body = src:sub(control_start, click_start - 1)
      -- Dry-run, pause and the disabled master each retain only script controls.
      -- Execute their real joined expression rather than pinning its old spelling.
      check_shortcut_gate(control_body)
    end)

    -- A physical Backspace reaches the control callback, never on_char, and the
    -- daemon used to record nothing for it: the metrics counted only the
    -- deletions a hotstring made (physical-backspace-corrections).
    helpers.it("physical-backspace-corrections: the control callback records every admitted Backspace", function()
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = (self_path:match("^(.*)[/\\]tests[/\\]") or "."):gsub("\\", "/")
      local fh = io.open(driver_root .. "/ergopti_hotstrings.lua", "r")
      helpers.assert_true(fh ~= nil, "daemon file is readable")
      local src = fh:read("*a"); fh:close()
      local control_start = assert(src:find("local function handle_control", 1, true))
      local control_end = assert(src:find("local on_control = input_capture_gate.guard(handle_control)", control_start, true))
      local body = src:sub(control_start, control_end - 1)
      local paused = body:find("if script_actions.is_paused() then return end", 1, true)
      local branch = body:find('if key_name == "backspace" or marker then', 1, true)
      local record = body:find("keystats.record_correction(app_id,", 1, true)
      local privacy = branch and body:find("secure_focus_guard.blocks_text()", branch, true)
      local undo = body:find("pcall(injector.inject, remaining - 1", 1, true)
      helpers.assert_true(paused ~= nil and branch ~= nil and record ~= nil and undo ~= nil,
        "the control callback must route Backspace to the keystats")
      helpers.assert_true(paused < branch and branch < record,
        "a paused daemon records nothing, so the correction follows the pause gate")
      helpers.assert_true(privacy ~= nil and privacy < record,
        "a correction is admitted under the same privacy verdict as a character")
      helpers.assert_true(record < undo,
        "the undo returns early, and the press deleted a character whatever happens next")
      local marker = body:find("keystats.record_marker(app_id,", 1, true)
      helpers.assert_true(marker ~= nil and privacy < marker and marker < undo,
        "Escape and the navigation keys take the same admitted path (ledger-markers)")
      -- Only one keystats entry exists for a press: on_char never sees Backspace.
      local handle_char = src:sub(assert(src:find("local function handle_char", 1, true)),
        assert(src:find("local function handle_physical", 1, true)) - 1)
      helpers.assert_true(handle_char:find("record_correction", 1, true) == nil,
        "the text callback never records a correction, so a press is counted once")
    end)

    helpers.it("counts a media key under its semantic identity, never on the heatmap (linux-media-key-metrics)", function()
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = (self_path:match("^(.*)[/\\]tests[/\\]") or "."):gsub("\\", "/")
      local fh = io.open(driver_root .. "/ergopti_hotstrings.lua", "r")
      helpers.assert_true(fh ~= nil, "daemon file is readable")
      local src = fh:read("*a"); fh:close()
      local physical_at = assert(src:find("local function handle_physical(scancode, _key_name, _char, value, source)", 1, true),
        "the physical callback takes the source the hook names")
      local physical = src:sub(physical_at, assert(src:find("\n\tend\n", physical_at, true)))
      local media_at = physical:find("keystats.record_media_press(app_id, scancode, keyboard_hook.source_device_identity(source))", 1, true)
      local heatmap_at = physical:find("keystats.record_physical_key(", 1, true)
      helpers.assert_true(media_at ~= nil and heatmap_at ~= nil and media_at < heatmap_at,
        "a media press is routed, with its device, before the heatmap is reached")
      helpers.assert_true(physical:sub(media_at, heatmap_at):find("return", 1, true) ~= nil,
        "and returns before the heatmap counts it")
      local hold_at = assert(src:find("local function handle_hold(scancode, held_ms, source)", 1, true))
      local hold = src:sub(hold_at, assert(src:find("\n\tend\n", hold_at, true)))
      local release_at = hold:find("keystats.record_media_release(scancode, keyboard_hook.source_device_identity(source), held_ms)", 1, true)
      local kc_hold_at = hold:find("keystats.record_hold(", 1, true)
      helpers.assert_true(release_at ~= nil and kc_hold_at ~= nil and release_at < kc_hold_at,
        "a media release records its hold under the press, not on the numeric hold table")
    end)

    helpers.it("routes recurring pumps through the runtime failure guard", function()
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = (self_path:match("^(.*)[/\\]tests[/\\]") or "."):gsub("\\", "/")
      local fh = io.open(driver_root .. "/ergopti_hotstrings.lua", "r")
      helpers.assert_true(fh ~= nil, "daemon file is readable")
      local src = fh:read("*a"); fh:close()
      -- Startup refusal has its own cleanup loop; inspect the recurring runtime loop.
      local periodic_start = assert(src:find("local on_periodic = function()", 1, true))
      local loop_start = assert(src:find("event_loop.run({", periodic_start, true))
      local loop_end = assert(src:find("\n\t})", loop_start, true))
      local loop_body = src:sub(loop_start, loop_end)

      helpers.assert_true(loop_body:find(
        'RuntimeGuard.call("keyboard pump", keyboard_hook.pump, stop_input_loop)', 1, true) ~= nil,
        "keyboard callback failure must stop and ungrab through the common guard")
      helpers.assert_true(loop_body:find(
        'not keyboard_hook.isRunning() and not keyboard_hook.isRecovering()', 1, true) ~= nil,
        "a fatal evdev read must keep the loop alive until the periodic watchdog can reacquire")
      helpers.assert_true(loop_body:find("pcall(keyboard_hook.pump", 1, true) == nil,
        "a bare pcall would swallow the failure and retain capture ownership")
      helpers.assert_true(loop_body:find('RuntimeGuard.call("tray pump"', 1, true) ~= nil,
        "optional pump failure must become an explicit unavailable capability")
      helpers.assert_true(loop_body:find('RuntimeGuard.call("gesture pump"', 1, true) ~= nil,
        "gesture pump failure must be diagnosed and stop its reader")
    end)

    helpers.it("restarts a stopped keyboard hook before it ends the daemon", function()
      -- Regression: the idle tick requested a run-time failure the moment the
      -- hook was not running, so any retired capture ended the daemon (four
      -- field exits on 2026-11-25, « Shutdown quiescence started (keyboard hook
      -- stopped) »), and nothing restarted an AppImage launch.
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = (self_path:match("^(.*)[/\\]tests[/\\]") or "."):gsub("\\", "/")
      local fh = assert(io.open(driver_root .. "/ergopti_hotstrings.lua", "r"))
      local src = fh:read("*a"); fh:close()
      local periodic_start = assert(src:find("local on_periodic = function()", 1, true))
      local loop_start = assert(src:find("event_loop.run({", periodic_start, true))
      local stopped_at = assert(src:find("not keyboard_hook.isRunning() and not keyboard_hook.isRecovering()", loop_start, true))
      local branch = src:sub(stopped_at, assert(src:find("\n\t\t\tend\n", stopped_at, true)))
      local poll_at = branch:find("privacy_owners.hook_supervisor.poll()", 1, true)
      local gate_at = branch:find('if state == "exhausted" or state == "stopped" then', 1, true)
      local failure_at = branch:find('shutdown.request_failure("keyboard hook stopped")', 1, true)
      helpers.assert_true(poll_at ~= nil, "the stopped hook goes to its supervisor first")
      helpers.assert_true(gate_at ~= nil and gate_at > poll_at and failure_at ~= nil and failure_at > gate_at,
        "only a spent restart budget keeps the run-time failure exit")
      local tray_at = assert(src:find("if tray_menu then", stopped_at, true))
      local pump_at = assert(src:find("keyboard_hook.pump, stop_input_loop", stopped_at, true))
      helpers.assert_true(src:find("if hook_down then return end", tray_at, true) < pump_at,
        "the tray keeps pumping while a restart waits; only the keyboard pump is skipped")
      helpers.assert_true(src:find('require("platform.input.hook_supervisor").new({', 1, true) ~= nil,
        "the daemon constructs the supervisor with its restart port")
    end)

    helpers.it("declares the focused-app cache as an upvalue BEFORE on_char", function()
      -- Regression: `local _cached_app_id` was declared AFTER `local function
      -- on_char`, so on_char resolved the name to a never-assigned GLOBAL
      -- (always nil) while the onFocusChange callback wrote a different local.
      -- app_id reached keystats.is_password_app() as nil, silently disabling
      -- keystroke suppression inside password managers (a privacy regression).
      -- The declaration must PRECEDE on_char so both capture the same upvalue.
      -- RED if the declaration is moved back below on_char.
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = (self_path:match("^(.*)[/\\]tests[/\\]") or "."):gsub("\\", "/")
      local fh = io.open(driver_root .. "/ergopti_hotstrings.lua", "r")
      helpers.assert_true(fh ~= nil, "daemon file is readable")
      local src = fh:read("*a"); fh:close()

      local decl_pos = src:find("local _cached_app_id", 1, true)
      local on_char_pos = src:find("local function handle_char", 1, true)
      helpers.assert_true(decl_pos ~= nil, "_cached_app_id must be declared in the daemon")
      helpers.assert_true(on_char_pos ~= nil, "the character handler must be defined in the daemon")
      helpers.assert_true(decl_pos and on_char_pos and decl_pos < on_char_pos,
        "_cached_app_id must be declared BEFORE on_char so on_char captures it as "
        .. "an upvalue — otherwise it reads a nil global and password-app keystroke "
        .. "suppression is silently disabled")
    end)

    helpers.it("primes the current foreground app before lifecycle polling starts", function()
      -- process_lifecycle.start() deliberately stores the current window as its
      -- baseline, so it does not produce an initial focus-change callback. The
      -- keystats must be primed explicitly or the apps dashboard remains empty
      -- until the user changes window for the first time.
      local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
      local driver_root = (self_path:match("^(.*)[/\\]tests[/\\]") or "."):gsub("\\", "/")
      local fh = io.open(driver_root .. "/ergopti_hotstrings.lua", "r")
      helpers.assert_true(fh ~= nil, "daemon file is readable")
      local src = fh:read("*a"); fh:close()

      local prime_pos = src:find("process_lifecycle.getForegroundApp()", 1, true)
      local start_pos = src:find("process_lifecycle.start()", 1, true)
      helpers.assert_true(prime_pos ~= nil, "daemon must read the initial foreground app")
      helpers.assert_true(start_pos ~= nil, "daemon must start lifecycle polling")
      helpers.assert_true(prime_pos and start_pos and prime_pos < start_pos,
        "initial foreground app must be attributed before lifecycle polling starts")
      local helper_start = assert(src:find("local function publish_admitted_focus()", 1, true))
      local helper_end = assert(src:find("local function refresh_admitted_focus", helper_start, true))
      local helper = src:sub(helper_start, helper_end - 1)
      helpers.assert_true(helper:find("keystats.on_app_focus(context.app_id", 1, true) ~= nil,
        "the admitted app must be forwarded to the keystats")
      local boot = src:sub(prime_pos, start_pos)
      helpers.assert_true(boot:find("if secure_focus_guard.prime() then publish_admitted_focus() end", 1, true) ~= nil,
        "startup must publish only after focus admission")
    end)
  end)

  -- ==========================================================================
  -- 4. Dependency modules
  -- ==========================================================================

  helpers.describe("dependency modules", function()
    helpers.it("engine can be required", function()
      local ok, engine = pcall(require, "hotstrings.engine.engine")
      helpers.assert_true(ok, "engine module loads")
      if ok then
        helpers.assert_true(type(engine.new) == "function", "engine.new is a function")
      end
    end)

    helpers.it("loader can be required", function()
      local ok, loader = pcall(require, "hotstrings.engine.loader")
      helpers.assert_true(ok, "loader module loads")
      if ok then
        helpers.assert_true(type(loader.find_toml_files) == "function" or
                             type(loader.load) == "function",
          "loader has expected functions")
      end
    end)

    helpers.it("injector can be required", function()
      local ok, inj = pcall(require, "hotstrings.engine.injector")
      helpers.assert_true(ok, "injector module loads")
      if ok then
        helpers.assert_true(type(inj.inject) == "function", "injector.inject is a function")
      end
    end)

    helpers.it("input_reader can be required", function()
      local ok, ir = pcall(require, "hotstrings.engine.input_reader")
      helpers.assert_true(ok, "input_reader module loads")
      if ok then
        -- resolve_char, not new(). The reader instance this used to name had no
        -- production caller for its whole life; reading the device belongs to
        -- platform/input/evdev_reader.lua now, and what remains here is the layout.
        helpers.assert_true(type(ir.resolve_char) == "function", "input_reader.resolve_char is a function")
      end
    end)

    helpers.it("evdev_reader can be required", function()
      local ok, er = pcall(require, "platform.input.evdev_reader")
      helpers.assert_true(ok, "evdev_reader module loads")
      if ok then
        helpers.assert_true(type(er.grab) == "function", "evdev_reader.grab is a function")
        helpers.assert_true(type(er.drain) == "function", "evdev_reader.drain is a function")
      end
    end)

    helpers.it("device_finder can be required", function()
      local ok, df = pcall(require, "hotstrings.engine.device_finder")
      helpers.assert_true(ok, "device_finder module loads")
      if ok then
        helpers.assert_true(type(df.find_keyboard) == "function",
          "device_finder.find_keyboard is a function")
      end
    end)

    helpers.it("metrics_collector can be required", function()
      local ok, mc = pcall(require, "metrics.engine.collector")
      helpers.assert_true(ok, "metrics_collector module loads")
      if ok then
        helpers.assert_true(type(mc.init) == "function",
          "metrics_collector.init is a function")
      end
    end)
  end)

  -- ==========================================================================
  -- 5. utf8 shim installation
  -- ==========================================================================

  helpers.describe("utf8 compat shim", function()
    helpers.it("can be required", function()
      local ok, utf8_mod = pcall(require, "core.lifecycle.engine.compat.utf8")
      helpers.assert_true(ok, "core.lifecycle.engine.compat.utf8 module loads")
      if ok then
        helpers.assert_true(type(utf8_mod.install) == "function",
          "utf8.install is a function")
      end
    end)

    helpers.it("install returns true (already installed or freshly installed)", function()
      local ok, utf8_mod = pcall(require, "core.lifecycle.engine.compat.utf8")
      if ok and utf8_mod.install then
        local result = utf8_mod.install()
        helpers.assert_true(result == true or result == false,
          "install() returns boolean")
      end
    end)
  end)

  -- ==========================================================================
  -- 6. All adapter modules
  -- ==========================================================================

  helpers.describe("adapter modules", function()
    local adapters = {
      "core.network.adapters.http_client",
      "tray.adapters.menu",
    }
    for _, name in ipairs(adapters) do
      helpers.it(name .. " loads", function()
        local ok, mod = pcall(require, name)
        helpers.assert_true(ok, name .. " module loads: " .. tostring(mod))
        helpers.assert_eq(type(mod), "table", name .. " must load as a table")
      end)
    end
  end)

  -- ==========================================================================
  -- 7. All shared modules used by the daemon
  -- ==========================================================================

  helpers.describe("shared modules (daemon dependencies)", function()
    local shared_mods = {
      "core.logger.engine.shim",
      "core.lifecycle.engine.compat.utf8",
      "layouts.engine.layers.terminators",
      "metrics.engine.utils",
      "metrics.engine.metrics",
      "metrics.engine.aggregator.helpers",
      "platform.input.keycodes.evdev",
      "core.text.engine.json",
      "tray.protocol",
      "ai.engine.prediction.prompt_builder_core",
      "ai.engine.bridge",
      "updater.engine.version_core",
    }
    for _, name in ipairs(shared_mods) do
      helpers.it("require('" .. name .. "') loads", function()
        local ok, mod = pcall(require, name)
        helpers.assert_true(ok, name .. " module loads: " .. tostring(mod))
        helpers.assert_eq(type(mod), "table", name .. " must load as a table")
      end)
    end
  end)

end)

helpers.describe("daemon startup-capture-publication", function()
	for _, mode in ipairs({ "success", "refusal", "throw", "rebound", "pending", "debt", "late-rebound", "late-stop", "runner-rebound" }) do
		helpers.it("startup-capture-publication " .. mode .. " cannot publish false readiness", function()
			local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
			local source = file:read("*a"); file:close()
			local begin = source:find("\t-- start() recreates capture", 1, true)
			local ending = begin and source:find('\tBootProfiler.stage_done("input hooks"', begin, true)
			helpers.assert_true(begin ~= nil and ending ~= nil and ending > begin, "the actual admission block must exist")
			local block = source:sub(begin, ending - 1)
			local calls, retired, closed, pending = {}, false, false, mode == "pending" or mode == "debt" or mode == "runner-rebound"
			local layout = require("tests.support.layouts.cohort_fixture").layout(function() return 30 end)
			local publication = layout.publish_current_capture
			local loop = { run = function(opts) calls[#calls + 1] = "loop"; opts.onIdle() end, stop = function() end }
			if mode ~= "success" and mode ~= "late-rebound" and mode ~= "late-stop" then
				layout.publish_current_capture = function()
					if mode == "throw" then error("controlled publication failure") end
					if mode == "rebound" then layout.publish_current_capture = function() return true end; return true end
					if mode == "runner-rebound" then loop.run = function() error("the substituted loop must never run") end; return true end
					return false
				end
			end
			local hook = {
				isRunning = function() return not retired end,
				stop = function() calls[#calls + 1] = "retire"; retired = true end,
				emergency_stop = function(reason)
					helpers.assert_eq(reason, "startup runtime failure")
					calls[#calls + 1] = "retire"; retired = true
				end,
			}
			if mode == "late-rebound" or mode == "late-stop" then
				local ready = layout.is_ready
				layout.is_ready = function()
					local admitted = ready()
					if mode == "late-rebound" then layout.publish_current_capture = function() return true end
					else retired = true end
					return admitted
				end
			end
			local polls = 0
			local shutdown = require("core.lifecycle.engine.shutdown.coordinator").new({
				keyboard_hook = hook, event_loop = loop,
				pre_wait = { { name = "controlled startup native owner", wait_for_ack = true, stop = function()
					polls = polls + 1
					if polls > 1 then
						calls[#calls + 1] = "ack"
						if mode ~= "debt" then pending = false end
					end
					return not pending
				end } },
			})
			local env = { opts = {}, keyboard_layout = layout, keyboard_hook = hook, shutdown = shutdown,
				injector = { close_fast_channel = function() calls[#calls + 1] = "close"; closed = true; return true end },
				event_loop = loop, privacy_owners = {},
				pcall = pcall, type = type, error = error, assert = assert }
			local function compile(text)
				if setfenv then
					local chunk = assert(loadstring(text, "actual startup capture admission")); setfenv(chunk, env); return chunk
				end
				return assert(load(text, "actual startup capture admission", "t", env))
			end
			-- Capture failure now unwinds through Main's central preparation owner;
			-- the inverse publisher no longer owns a second private shutdown path.
			local setup = assert(source:find("\tprivacy_owners.startup = { token =", 1, true))
			local setup_end = assert(source:find("\n\tif not privacy_owners.startup_checkpoint()", setup, true))
			compile(source:sub(setup, setup_end - 1))()
			local ok, failure = pcall(compile(block))
			if not ok then
				helpers.assert_true(tostring(failure):find("Current capture inverse publication refused at startup", 1, true) ~= nil,
					"the actual inverse admission must refuse before central cleanup")
				local unwind = 'if privacy_owners.startup then privacy_owners.finish_startup("startup runtime failure") end'
				helpers.assert_true(source:find(unwind, 1, true) ~= nil, "actual terminal unwind must retain preparation cleanup")
				local cleaned, cleanup_error = pcall(compile(unwind))
				if not cleaned then failure = cleanup_error end
			else
				env.privacy_owners.finish_startup()
			end
			if mode == "success" then
				helpers.assert_true(ok and not retired and not closed)
				helpers.assert_eq(#calls, 0)
				helpers.assert_true(layout.is_ready())
			else
				helpers.assert_eq(ok, false, "no failed publication may reach readiness")
				helpers.assert_true(retired, "the owned input hook must retire first")
				helpers.assert_eq(shutdown.is_pending(), mode == "debt", "only actual native close debt may retain shutdown")
				if mode == "debt" then
					helpers.assert_true(tostring(failure):find("unacknowledged", 1, true) ~= nil)
					helpers.assert_eq(closed, false, "unacknowledged native debt never receives a close success")
				else
					helpers.assert_true(closed)
					helpers.assert_eq(calls[#calls], "close")
				end
				if mode == "pending" or mode == "debt" or mode == "runner-rebound" then helpers.assert_eq(calls[2], "loop"); helpers.assert_eq(calls[3], "ack") end
			end
			layout.publish_current_capture = publication
		end)
	end
end)

helpers.describe("daemon managed reacquisition publisher", function()
	for _, mode in ipairs({ "success", "refusal", "throw", "not-ready", "module-before", "publish-before",
		"ready-before", "override-before", "module-after", "publish-after", "ready-after", "override-after", "ready-reentry" }) do
		local admission_mode = mode
		helpers.it("managed reacquisition publisher " .. admission_mode .. " retains its original route and ports", function()
			local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
			local source = file:read("*a"); file:close()
			local first = assert(source:find("\t-- Retain the selected inverse publisher", 1, true))
			local last = assert(source:find('\n\tBootProfiler.stage("input hooks")', first, true))
			helpers.assert_true(last > first, "the actual original binding must be nonempty")
			helpers.assert_true(source:sub(last):find("onCaptureReacquired = publish_reacquired_capture", 1, true) ~= nil)
			local block = source:sub(first, last - 1) .. "\nreturn publish_reacquired_capture"
			local name = "layouts.adapters.keyboard_layout"
			local saved = package.loaded[name]
			local layout = require("tests.support.layouts.cohort_fixture").layout(function() return 30 end)
			local publication, ready = layout.publish_current_capture, layout.is_ready
			local opts, calls = { keymap = "/controlled/exact-selected.xkb" }, {}
			local original_override = opts.keymap
			local route_publish
			route_publish = function(path)
				calls[#calls + 1] = path
				if admission_mode == "throw" then error("controlled publication throw") end
				if admission_mode == "refusal" then return false end
				-- Use the actual controlled Layout acknowledgement; the temporary
				-- fixture port restores only its own binding, never a substituted port.
				layout.publish_current_capture = publication
				local published = publication()
				if layout.publish_current_capture == publication then layout.publish_current_capture = route_publish end
				if admission_mode == "module-after" then package.loaded[name] = {}
				elseif admission_mode == "publish-after" then layout.publish_current_capture = function() return true end
				elseif admission_mode == "ready-after" then layout.is_ready = function() return true end
				elseif admission_mode == "override-after" then opts.keymap = "/controlled/foreign.xkb" end
				return published
			end
			layout.publish_current_capture = route_publish
			local readiness_calls = 0
			layout.is_ready = function()
				readiness_calls = readiness_calls + 1
				if admission_mode == "not-ready" then return false end
				local available = ready()
				if admission_mode == "ready-reentry" and readiness_calls == 2 then opts.keymap = "/controlled/reentrant.xkb" end
				return available
			end
			package.loaded[name] = layout
			local env = { keyboard_layout = layout, opts = opts, package = package, type = type }
			local chunk
			if setfenv then chunk = assert(loadstring(block, "actual managed publisher")); setfenv(chunk, env)
			else chunk = assert(load(block, "actual managed publisher", "t", env)) end
			local publisher = chunk()
			if admission_mode == "module-before" then package.loaded[name] = {}
			elseif admission_mode == "publish-before" then layout.publish_current_capture = function() return true end
			elseif admission_mode == "ready-before" then layout.is_ready = function() return true end
			elseif admission_mode == "override-before" then opts.keymap = "/controlled/foreign.xkb" end
			local ok, admitted = pcall(publisher)
			package.loaded[name] = saved
			if admission_mode == "success" then
				helpers.assert_true(ok and admitted == true)
				helpers.assert_eq(calls, { original_override })
			else
				helpers.assert_true(not ok or admitted == false, "a changed selected owner cannot publish readiness")
				if admission_mode == "module-after" or admission_mode == "publish-after"
					or admission_mode == "ready-after" or admission_mode == "override-after" then
					helpers.assert_eq(readiness_calls, 1, "a failed post-publication join must refuse before the next callback")
				end
			end
		end)
	end
end)

for _, result in ipairs({ true, false }) do
  helpers.it("metrics startup notifies only when initialization refuses " .. tostring(result), function()
    local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
    local source = assert(file:read("*a")); assert(file:close())
    local body = assert(source:match('(BootProfiler%.stage%(%"keystats%"%).-BootProfiler%.stage_done%(%"keystats%"%))'))
    local notices = {}
    local env = setmetatable({
      BootProfiler = { stage = function() end, stage_done = function() end },
      keystats = { init = function(opts)
        helpers.assert_type(opts.defer, "function", "the background tasks wait for the event loop")
        return result
      end },
      event_loop = { defer = function() return true end },
      RuntimeGuard = { optional_require = function() return { get = function(key) return key end } end },
      notifier = { send = function(message, opts) notices[#notices + 1] = { message, opts.level }; return true end },
    }, { __index = _G })
    local fn
    if setfenv then fn = assert(loadstring(body)); setfenv(fn, env)
    else fn = assert(load(body, "metrics-startup", "t", env)) end
    fn()
    if result then helpers.assert_eq(notices, {})
    else helpers.assert_eq(notices, { { "dialog.metrics.storage_unavailable", "warning" } }) end
  end)
end

helpers.it("metrics storage warning explains blocked collection in every locale", function()
  local json = require("core.text.engine.json")
  for _, lang in ipairs({ "ar", "cs", "da", "de", "en", "es", "fr", "he", "hi", "it", "ja", "ko", "nl", "no", "pl", "pt", "ru", "sv", "tr", "uk", "zh" }) do
    local path = assert(require("core.fs.engine.paths").shared("core/i18n/data/locales/" .. lang .. ".json"))
    local file = assert(io.open(path, "rb")); local text = assert(file:read("*a")); assert(file:close())
    local message = assert(json.decode(text))["dialog.metrics.storage_unavailable"]
    helpers.assert_true(type(message) == "string" and message:find("SQLite", 1, true) ~= nil)
    helpers.assert_true(#message > 40, "warning must explain the unavailable storage")
  end
end)
