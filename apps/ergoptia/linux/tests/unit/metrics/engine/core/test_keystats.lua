--- tests/unit/metrics/engine/core/test_keystats.lua
---
--- Tier 1.4 — Integration tests for full keystats module.
--- Tests: init, on_keydown, per-app tracking, password detection,
--- JSON export, file flush, session lifecycle, edge cases.

local helpers   = require("tests.helpers")
local Home = require("tests.support.metrics.home_fixture")
local Fakes     = helpers.load_module("tests.fakes")
local keystats

local NativeFixture = require("tests.support.metrics.native_fixture")

-- A business session reset preserves daily history. Each functional scenario
-- therefore owns fresh collectors rather than using reset as destructive cleanup.
local function it(name, body)
  Home.it(name, function()
    NativeFixture.with(function(collector)
      keystats = collector
      body()
    end)
  end)
end

-- Every case runs in a home of its own (tests.support.metrics.home_fixture), and each init
-- names its database and its log directory inside it. Once flushes started
-- succeeding, rows written by one case were read back by the next: a dashboard
-- projection counted a keystroke that an earlier case had typed. Each init now
-- starts from an empty database.
local fresh_db = Home.fresh_db

helpers.describe("keystats", function()

  -- ==========================================================================
  -- 1. Module structure
  -- ==========================================================================

  helpers.describe("module structure", function()
    it("exports init", function()
      helpers.assert_true(type(keystats.init) == "function")
    end)
    it("exports on_keydown", function()
      helpers.assert_true(type(keystats.on_keydown) == "function")
    end)
    it("exports get_wpm", function()
      helpers.assert_true(type(keystats.get_wpm) == "function")
    end)
    it("exports export_session", function()
      helpers.assert_true(type(keystats.export_session) == "function")
    end)
    it("exports export_json", function()
      helpers.assert_true(type(keystats.export_json) == "function")
    end)
    it("exports flush", function()
      helpers.assert_true(type(keystats.flush) == "function")
    end)
    it("exports suppress/unsuppress", function()
      helpers.assert_true(type(keystats.suppress) == "function")
      helpers.assert_true(type(keystats.unsuppress) == "function")
    end)
    it("exports is_password_app", function()
      helpers.assert_true(type(keystats.is_password_app) == "function")
    end)
    it("exports the app metrics helpers and no user pause or session reset", function()
      helpers.assert_eq(keystats.reset_session, nil, "the Metrics menu's session reset was removed")
      helpers.assert_eq(keystats.request_session_reset, nil, "the Metrics menu's session reset was removed")
      helpers.assert_eq(keystats.suspend_collection, nil, "the Metrics menu's collection pause was removed")
      helpers.assert_eq(keystats.is_collection_suspended, nil, "the Metrics menu's collection pause was removed")
      helpers.assert_true(type(keystats.get_app_stats) == "function")
      helpers.assert_true(type(keystats.record_app_key) == "function")
	  helpers.assert_true(type(keystats.record_hotstring) == "function")
      helpers.assert_true(type(keystats.on_app_focus) == "function")
      helpers.assert_true(type(keystats.get_dashboard_payload) == "function")
    end)
  end)

  -- ==========================================================================
  -- 2. init()
  -- ==========================================================================

  -- Each of these four called init() and then asserted assert_true(true) — "it
  -- did not crash". init()'s job is to leave the module USABLE, so that is what
  -- is asserted now: after any of the four argument shapes, the module must
  -- accept a keystroke and count it. An init that silently failed halfway and
  -- left the collector dead passed every one of them before.
  helpers.describe("init()", function()
    --- Feeds one keystroke and returns how many the module counted for that app.
    local function keystrokes_for(app)
      keystats.on_keydown("a", 1000, app)
      local stats = keystats.get_app_stats()[app]
      return stats and stats.keystrokes or 0
    end

    it("init with no opts leaves the collector usable", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      helpers.assert_true(keystrokes_for("probe-empty-opts") > 0,
        "after init({}) a keystroke must be counted — init leaving the collector dead is the failure this covers")
    end)
    it("init with nil leaves the collector usable", function()
      keystats.init(nil)
      require("tests.support.metrics.consent_fixture").enable(keystats)
      helpers.assert_true(keystrokes_for("probe-nil-opts") > 0,
        "init(nil) must behave like init({}), not disable collection")
    end)
    it("init with a custom log_dir leaves the collector usable", function()
      keystats.init({ sqlite_path = fresh_db(), log_dir = Home.path("logs") })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      helpers.assert_true(keystrokes_for("probe-log-dir") > 0,
        "a custom log_dir must not stop keystrokes being counted")
    end)
    it("init with custom password_apps applies them", function()
      keystats.init({ sqlite_path = fresh_db(), password_apps = { "custom-vault" } })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      helpers.assert_true(keystats.is_password_app("custom-vault"),
        "a password app passed to init must be recognised — accepting the option and dropping it is the failure this covers")
    end)
  end)

  -- ==========================================================================
  -- 3. on_keydown()
  -- ==========================================================================

  -- Same treatment: these three fed the collector and asserted nothing about
  -- what it recorded, so a no-op on_keydown passed all three.
  helpers.describe("on_keydown()", function()
    it("a keystroke is counted against its app", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      local before = (keystats.get_app_stats()["kd-firefox"] or {}).keystrokes or 0
      keystats.on_keydown("a", 1000, "kd-firefox")
      local after = (keystats.get_app_stats()["kd-firefox"] or {}).keystrokes or 0
      helpers.assert_eq(after, before + 1, "on_keydown must increment the app's keystroke count by exactly one")
    end)

    it("a keystroke with no app_id is still counted somewhere", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      local function total()
        local n = 0
        for _, s in pairs(keystats.get_app_stats()) do n = n + (s.keystrokes or 0) end
        return n
      end
      local before = total()
      keystats.on_keydown("b", 2000)
      helpers.assert_eq(total(), before + 1,
        "a keystroke with no app id must be attributed to a fallback bucket, not dropped")
    end)

    it("500 keystrokes across five apps are all counted", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      local before = {}
      for i = 0, 4 do
        before["vol-app" .. i] = (keystats.get_app_stats()["vol-app" .. i] or {}).keystrokes or 0
      end
      for i = 1, 500 do
        keystats.on_keydown("x", i * 10, "vol-app" .. (i % 5))
      end
      local counted = 0
      for i = 0, 4 do
        local now = (keystats.get_app_stats()["vol-app" .. i] or {}).keystrokes or 0
        counted = counted + (now - before["vol-app" .. i])
      end
      helpers.assert_eq(counted, 500,
        "every keystroke must reach its app's counter — a batch that silently drops some is the failure this covers")
    end)
  end)

  -- ==========================================================================
  -- 4. Password detection
  -- ==========================================================================

  helpers.describe("password detection", function()
    it("detects known password apps", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      helpers.assert_true(keystats.is_password_app("1password"))
      helpers.assert_true(keystats.is_password_app("Bitwarden"))
      helpers.assert_true(keystats.is_password_app("org.keepass.KeePass"))
    end)
    it("covers every privacy-critical app via substring match (coverage must never narrow)", function()
      -- Privacy invariant: each of these MUST suppress keystroke logging. The
      -- match is a broad, case-insensitive substring so credential managers,
      -- their variants (keepass -> keepassxc/keepass2) and auth helpers all
      -- qualify. A future refactor that delegates to an exact-match
      -- secure_field_detector would silently stop matching these and leak
      -- keystrokes — this guard makes that regression a hard test failure.
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      local must_match = {
        "1password", "1Password.exe", "bitwarden", "Bitwarden",
        "keepass", "keepassxc", "keepass2", "org.keepassxc.KeePassXC",
        "lastpass", "gpg", "gpg-agent", "ssh-agent", "polkit",
        "polkit-gnome-authentication-agent-1", "sudo",
      }
      for _, app in ipairs(must_match) do
        helpers.assert_true(keystats.is_password_app(app),
          "keystroke logging MUST be suppressed for the secure app: " .. app)
      end
    end)
    it("matches case-insensitively so casing cannot leak keystrokes", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      helpers.assert_true(keystats.is_password_app("KEEPASSXC"), "upper-case must still match")
      helpers.assert_true(keystats.is_password_app("KeePassXC"), "mixed-case must still match")
    end)
    it("returns false for normal apps", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      helpers.assert_eq(keystats.is_password_app("firefox"), false)
      helpers.assert_eq(keystats.is_password_app("code"), false)
      helpers.assert_eq(keystats.is_password_app(""), false)
      helpers.assert_eq(keystats.is_password_app(nil), false)
    end)
    it("suppress/unsuppress cycle works", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.suppress()
      helpers.assert_true(keystats.is_suppressed())
      keystats.unsuppress()
      helpers.assert_eq(keystats.is_suppressed(), false)
    end)
    it("on_keydown is suppressed when password mode active", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.on_keydown("x", 5000, "firefox")
      local before = keystats.get_session_stats().keystrokes
      keystats.suppress()
      keystats.on_keydown("y", 6000, "1password")
      local after = keystats.get_session_stats().keystrokes
      helpers.assert_eq(after, before, "keystroke count unchanged when suppressed")
      keystats.unsuppress()
    end)
  end)

  -- ==========================================================================
  -- 5. JSON export
  -- ==========================================================================

  helpers.describe("export", function()
    it("export_session returns expected fields", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.on_keydown("t", 100, "test-app")
      local data = keystats.export_session()
      helpers.assert_true(type(data) == "table")
      helpers.assert_true(type(data.keystrokes) == "number")
      helpers.assert_true(type(data.wpm) == "number")
      helpers.assert_true(type(data.apps) == "table")
      helpers.assert_true(data.session_started_ms ~= nil)
    end)
    it("exports zero rolling speed after the typing window expires", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      local now = require("core.logger.engine.monotonic").now_ms()
      local window = require("core.timing.engine.timings").ms("keystats", "wpm_window_ms")
      local first = now - window - 2000
      keystats.on_keydown("a", first, "test-app")
      keystats.on_keydown("b", first + 200, "test-app")
      local data = keystats.export_session()
      helpers.assert_eq(data.wpm, 0, "an expired typing burst must not remain a live speed")
      helpers.assert_eq(data.keystrokes, 2)
      helpers.assert_eq(data.duration_ms, 200, "pruning the rolling window preserves session duration")
      local decoded = assert(require("core.text.engine.json").decode(keystats.export_json()))
      helpers.assert_eq(decoded.wpm, 0)
      helpers.assert_eq(keystats.export_session().duration_ms, 200, "later exports keep the same session duration")
      keystats.on_keydown("c", now - 200, "test-app")
      keystats.on_keydown("d", now - 50, "test-app")
      helpers.assert_true(keystats.export_session().wpm > 0, "new typing starts a fresh rolling window")
    end)
    it("keystats-export-physical-map: preserves sparse and dense evdev codes as JSON objects", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.record_physical_key("editor", 1, 100)
      keystats.record_physical_key("editor", 30, 200)
      local json = keystats.export_json()
      local decoded = assert(require("core.text.engine.json").decode(json))
      helpers.assert_eq(decoded.apps.editor.physical_scancodes["1"], 1)
      helpers.assert_eq(decoded.apps.editor.physical_scancodes["30"], 1)
      helpers.assert_true(json:find('"physical_scancodes":{', 1, true) ~= nil)
    end)
    it("keystats-export-physical-map: empty collections and dense codes retain object shape", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      helpers.assert_true(keystats.export_json():find('"apps":{}', 1, true) ~= nil)
      keystats.on_keydown("a", 100, "empty-physical")
      keystats.record_physical_key("dense", 1, 200)
      keystats.record_physical_key("dense", 2, 300)
      local json = keystats.export_json()
      local decoded = assert(require("core.text.engine.json").decode(json))
      helpers.assert_true(json:find('"physical_scancodes":{}', 1, true) ~= nil)
      helpers.assert_eq(decoded.apps.dense.physical_scancodes["1"], 1)
      helpers.assert_eq(decoded.apps.dense.physical_scancodes["2"], 1)
    end)
    it("export_json returns valid JSON string", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      local json = keystats.export_json()
      helpers.assert_true(type(json) == "string")
      helpers.assert_true(#json > 10)
      helpers.assert_true(json:sub(1, 1) == "{")
    end)
  end)

  -- ==========================================================================
  -- 6. File flush
  -- ==========================================================================

  helpers.describe("flush()", function()
    it("flush with configured log_dir does not crash", function()
      keystats.init({ sqlite_path = fresh_db(), log_dir = Home.path("logs") })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.on_keydown("f", 1234, "flush-test")
      -- Called directly. flush answers what it wrote, and the caller advances on it.
      local flushed = keystats.flush()
      helpers.assert_true(flushed == nil or type(flushed) == "boolean" or type(flushed) == "number",
        "flush must answer something the caller can act on")
    end)

    it("flushes one canonical raw batch and never replays it", function()
      local calls = { typing = {}, hotstrings = {}, switches = {}, app_days = {}, ngrams = {} }
      local fake_writer = {
        open_db = function() return true end,
        ensure_token_encoding = function() return true end,
        ensure_awake_definition = function() return true end,
        register_device = function() return true end,
        read_open_walk = function() return nil, true end,
        upsert_open_walk = function() return true end,
        is_available = function() return true end,
        bump_rev = function() return true end,
        insert_typing_events = function(_, events, derived)
          calls.typing[#calls.typing + 1] = events
          for _, group in ipairs(derived and derived.ngrams or {}) do
            calls.ngrams[#calls.ngrams + 1] = group.ngrams
          end
          return true
        end,
        insert_hotstring_events = function(_, events)
          calls.hotstrings[#calls.hotstrings + 1] = events
          return true
        end,
        insert_app_switch_events = function(_, events)
          calls.switches[#calls.switches + 1] = events
          return true
        end,
        upsert_app_day = function(_, _, _, fields)
          calls.app_days[#calls.app_days + 1] = fields
          return true
        end,
        upsert_ngrams = function(_, _, _, entries)
          calls.ngrams[#calls.ngrams + 1] = entries
          return true
        end,
		upsert_scancodes = function(_, _, _, entries)
		  calls.scancodes = calls.scancodes or {}
		  calls.scancodes[#calls.scancodes + 1] = entries
		  return true
		end,
      }
      -- Layered over the shared double rather than replacing it: the overrides
      -- above are what this test asserts on, and everything else the writer
      -- exports is inherited. Written out by hand, this table went stale the
      -- moment the writer grew a method, and the failure surfaced as a nil call
      -- inside the code under test.
      setmetatable(fake_writer, { __index = Fakes.sqlite_writer() })
      require("tests.support.core.sqlite_flush_fake").attach(fake_writer)
      local writer_name = "metrics.engine.journal.sqlite_writer"
      local logger_name = "metrics.engine.keystats"
      local previous_writer = package.loaded[writer_name]
      local previous_logger = package.loaded[logger_name]
      package.loaded[writer_name] = fake_writer
      package.loaded[logger_name] = nil
      local ok, err = pcall(function()
        local isolated = require(logger_name)
        isolated.init({ sqlite_path = Home.fresh_db() })
        require("tests.support.metrics.consent_fixture").enable(isolated)
        isolated.on_app_focus("org.mozilla.firefox", 1000)
		isolated.record_physical_key("org.mozilla.firefox", 30, 1100)
        isolated.on_keydown("a", 1100, "org.mozilla.firefox", 30)
        isolated.on_keydown("b", 1200, "org.mozilla.firefox")
		isolated.record_hotstring("org.mozilla.firefox", "btw", "by the way", 1300, "test", 3)
		isolated.record_synthetic_output("org.mozilla.firefox", "ok", "llm", 1350, 0, 2)
        isolated.on_app_focus("code", 2000)
        isolated.flush()

        helpers.assert_eq(#calls.typing, 1)
        helpers.assert_eq(calls.typing[1][1].app, "org.mozilla.firefox")
        helpers.assert_eq(calls.typing[1][1].text, "ab")
		helpers.assert_true(calls.typing[1][1].events_json:find('"sk":30', 1, true) ~= nil,
		  "portable manual events must retain the physical evdev scancode")
		helpers.assert_true(calls.typing[1][1].events_json:find('"s":0', 1, true) == nil,
		  "manual events must omit s:0 because Lua would treat numeric zero as synthetic")
		helpers.assert_true(calls.typing[1][1].events_json:find('"st":"hotstring"', 1, true) ~= nil,
		  "hotstring output must be persisted as tagged synthetic events")
		helpers.assert_true(calls.typing[1][1].events_json:find('"st":"llm"', 1, true) ~= nil,
		  "completed LLM output must use the same synthetic event format")
        helpers.assert_eq(#calls.hotstrings, 1)
        helpers.assert_eq(calls.hotstrings[1][1].net_saved_chars, 7)
        helpers.assert_eq(#calls.switches, 1)
        helpers.assert_eq(calls.switches[1][1].duration_ms, 1000)
        helpers.assert_true(#calls.app_days > 0)
        helpers.assert_true(#calls.ngrams > 0)
		helpers.assert_eq(calls.scancodes[1][30], 1,
		  "physical evdev counts must be persisted independently of logical output")

        isolated.flush()
        helpers.assert_eq(#calls.typing, 1, "a second flush must not replay raw typing")
        helpers.assert_eq(#calls.hotstrings, 1, "a second flush must not replay hotstrings")
        helpers.assert_eq(#calls.switches, 1, "a second flush must not replay switches")
      end)
      package.loaded[writer_name] = previous_writer
      package.loaded[logger_name] = previous_logger
      if not ok then error(err, 0) end
    end)
  end)

  -- ==========================================================================
  -- 7. Session lifecycle
  -- ==========================================================================

  helpers.describe("session lifecycle", function()
    it("full lifecycle does not crash", function()
      keystats.init({ sqlite_path = fresh_db(), log_dir = Home.path("logs") })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.on_keydown("a", 100, "app1")
      keystats.on_keydown("b", 200, "app2")
      keystats.suppress()
      keystats.on_keydown("s", 300, "1password")
      keystats.unsuppress()
      local json = keystats.export_json()
      keystats.flush()
      helpers.assert_true(type(json) == "string")
    end)
  end)

  -- ==========================================================================
  -- 8. Per-app tracking
  -- ==========================================================================

  helpers.describe("per-app tracking", function()
    it("record_app_key accumulates per-app counts", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.record_app_key("firefox", "a", 100)
      keystats.record_app_key("firefox", "b", 200)
      keystats.record_app_key("vscode", "c", 300)
      local apps = keystats.get_app_stats()
      helpers.assert_true(apps["firefox"] ~= nil)
      helpers.assert_true(apps["vscode"] ~= nil)
      helpers.assert_eq(apps["firefox"].keystrokes, 2)
      helpers.assert_eq(apps["vscode"].keystrokes, 1)
    end)
    it("get_app_stats returns table when empty", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      helpers.assert_true(type(keystats.get_app_stats()) == "table")
    end)

    it("credits a completed foreground interval without requiring a keystroke", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.on_app_focus("firefox", 1000)
      keystats.on_app_focus("code", 5000)

      local apps = keystats.get_app_stats()
      helpers.assert_eq(apps.firefox.focus_time_ms, 4000,
        "foreground time must be measured from focus transitions, not typing activity")
    end)

    it("projects per-app foreground and typing time in the shared dashboard contract", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.on_app_focus("firefox", 1000)
      keystats.record_app_key("firefox", "a", 1100)
      keystats.record_app_key("firefox", "b", 1300)
      keystats.on_app_focus("code", 5000)

      local payload = keystats.get_dashboard_payload()
      local day = payload.metrics_manifest[os.date("%Y-%m-%d")]
      helpers.assert_true(type(day) == "table", "payload must contain today")
      helpers.assert_eq(day.firefox.chars, 2)
      helpers.assert_eq(day.firefox.time, 200)
      helpers.assert_eq(day.firefox.app_time_ms, 4000)
      helpers.assert_true(type(payload.app_icons) == "table")
    end)

    it("linux-unmeasured-kpis: the dashboard payload names each unmeasured KPI with its reason", function()
      keystats.init({ sqlite_path = fresh_db() })
      local SystemMetrics = require("metrics.engine.system.metrics")
      local availability = SystemMetrics.space_change_availability()
      local unmeasured = keystats.get_dashboard_payload({ include_prefetch = false }).driver_meta.unmeasured
      helpers.assert_true(type(unmeasured) == "table", "the payload carries the unmeasured map")
      if availability.measured == false then
        helpers.assert_eq(unmeasured.space_switches, availability.reason,
          "a zero this session cannot measure must reach the page with its reason")
      else
        helpers.assert_eq(unmeasured.space_switches, nil)
      end
    end)

    it("records hotstring output and its physical trigger separately", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.record_hotstring("firefox", "btw", "by the way", 1000)

      local app = keystats.get_app_stats().firefox
      helpers.assert_eq(app.hs_chars, 10)
      helpers.assert_eq(app.hs_input_chars, 3)
      helpers.assert_eq(app.hs_triggers, 1)
    end)

	it("projects physical scancodes and generated output into separate UI fields", function()
		keystats.init({ sqlite_path = fresh_db() })
		require("tests.support.metrics.consent_fixture").enable(keystats)
		keystats.record_physical_key("firefox", 30, 1000)
		keystats.on_keydown("a", 1000, "firefox", 30)
		keystats.record_hotstring("firefox", "btw", "by", 1100, "test", 3)
		local range = keystats.get_range_payload()
		local today = range.today.firefox
		helpers.assert_eq(today.sc_kb["30"].c, 1,
			"physical heatmap must count the actual evdev key exactly once")
		helpers.assert_eq(today.c.b.hs, 1,
			"logical hotstring output must retain its source for the output view")
		helpers.assert_eq(today.c.a.hs or 0, 0,
			"manual output must not be misclassified as synthetic")
	end)

    it("counts Unicode hotstrings by character rather than UTF-8 byte", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.record_hotstring("firefox", "é", "éclair", 1000)

      local app = keystats.get_app_stats().firefox
      helpers.assert_eq(app.hs_chars, 6)
      helpers.assert_eq(app.hs_input_chars, 1)
      helpers.assert_eq(app.hs_triggers, 1)
    end)

    it("does not retain hotstring contents while password suppression is active", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.suppress()
      keystats.record_hotstring("firefox", "secret", "sensitive replacement", 1000)
      keystats.unsuppress()

      helpers.assert_eq(keystats.get_app_stats().firefox, nil,
        "suppressed expansions must leave no per-app metric record")
    end)

    it("keeps raw hotstring and foreground transitions pending for canonical persistence", function()
      local previous_writer, previous_keystats = package.loaded["metrics.engine.journal.sqlite_writer"], package.loaded["metrics.engine.keystats"]
      local writer = Fakes.sqlite_writer()
      package.loaded["metrics.engine.journal.sqlite_writer"], package.loaded["metrics.engine.keystats"] = writer, nil
      local ok, err = pcall(function()
        local collector = require("metrics.engine.keystats")
        collector.init({ sqlite_path = fresh_db() })
        require("tests.support.metrics.consent_fixture").enable(collector)
        collector.on_app_focus("before", 1000)
        collector.on_app_focus("after", 1100)
        collector.record_hotstring("after", "q", "replacement", 1200)
        helpers.assert_true(collector._pending_buffer_count_for_test() > 0)
        helpers.assert_true(collector.flush())
        helpers.assert_eq(writer.hotstrings[1].row.replacement, "replacement")
        helpers.assert_eq(writer.app_switches[1].row.prev_app, "before")
        helpers.assert_eq(writer.app_switches[1].row.next_app, "after")
        helpers.assert_eq(collector._pending_buffer_count_for_test(), 0)
      end)
      package.loaded["metrics.engine.journal.sqlite_writer"], package.loaded["metrics.engine.keystats"] = previous_writer, previous_keystats
      if not ok then error(err, 0) end
    end)
  end)

  -- ==========================================================================
  -- 9. Edge cases
  -- ==========================================================================

  helpers.describe("edge cases", function()
    it("on_keydown with nil app_id still records the keystroke", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      local function total()
        local n = 0
        for _, s in pairs(keystats.get_app_stats()) do n = n + (s.keystrokes or 0) end
        return n
      end
      local before = total()
      keystats.on_keydown("x", 100, nil)
      helpers.assert_eq(total(), before + 1,
        "a nil app id must fall back to a bucket, not silently discard the keystroke")
    end)

    -- suppress()/unsuppress() are a COUNTER in every driver, not a boolean: a
    -- pair that leaves the module suppressed silently stops all collection,
    -- which is exactly what "does not crash" could never notice.
    it("balanced suppress/unsuppress leaves collection on", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      for _ = 1, 20 do keystats.suppress(); keystats.unsuppress() end
      helpers.assert_true(not keystats.is_suppressed(),
        "20 balanced suppress/unsuppress pairs must leave the keystats collecting")

      local before = (keystats.get_app_stats()["suppress-probe"] or {}).keystrokes or 0
      keystats.on_keydown("z", 4242, "suppress-probe")
      helpers.assert_eq((keystats.get_app_stats()["suppress-probe"] or {}).keystrokes or 0, before + 1,
        "and a keystroke after them must still be counted")
    end)

    it("suppress actually stops collection until unsuppressed", function()
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      keystats.suppress()
      local before = (keystats.get_app_stats()["suppressed-probe"] or {}).keystrokes or 0
      keystats.on_keydown("z", 5252, "suppressed-probe")
      helpers.assert_eq((keystats.get_app_stats()["suppressed-probe"] or {}).keystrokes or 0, before,
        "a suppressed keystats must record nothing — without this the pair above passes on a suppress() that does nothing at all")
      keystats.unsuppress()
    end)
  end)

end)

helpers.describe("keystats events_json controls are escaped (json-controls)", function()
  it("json-controls: tab and CR travel escaped, never raw", function()
    -- Regression: the minimal encoder escaped only backslash, quote and
    -- newline, so a tab or carriage return typed or pasted into any app
    -- landed RAW inside the events_json string the flush persists — and a
    -- strict decoder on another driver rejects the row as not-JSON.
    local previous_writer = package.loaded["metrics.engine.journal.sqlite_writer"]
    local captured = {}
    package.loaded["metrics.engine.journal.sqlite_writer"] = setmetatable({
      insert_typing_events = function(_, events)
        captured[#captured + 1] = events
        return true
      end,
    }, { __index = function() return function() return true end end })
    require("tests.support.core.sqlite_flush_fake").attach(package.loaded["metrics.engine.journal.sqlite_writer"])
    local ok, err = pcall(function()
      package.loaded["core.fs.adapters.storage"] = Fakes.storage()
      package.loaded["metrics.engine.keystats"] = nil
      local kl = require("metrics.engine.keystats")
      kl.init({})
      require("tests.support.metrics.consent_fixture").enable(kl)
      kl.on_keydown("\t", 1000, "code")
      kl.on_keydown("a\rb", 1100, "code")
      kl.flush()
      helpers.assert_true(#captured >= 1 and #(captured[1] or {}) >= 1,
        "the typed events must reach the writer")
      -- The Tab closes its row (the shared row rule), so the stream spans rows.
      local parts = {}
      for _, row in ipairs(captured[1]) do parts[#parts + 1] = row.events_json end
      local payload = table.concat(parts)
      helpers.assert_true(#captured[1] == 2 and #payload > 0,
        "each row must carry its encoded keystroke stream")
      helpers.assert_true(payload:find("\t", 1, true) == nil,
        "no raw tab may reach the persisted stream")
      helpers.assert_true(payload:find("\r", 1, true) == nil,
        "no raw carriage return may reach the persisted stream")
      helpers.assert_true(payload:find('"[TAB]"', 1, true) ~= nil,
        "a tab must travel as the shared [TAB] marker")
      helpers.assert_true(payload:find("\\r", 1, true) ~= nil,
        "a carriage return must travel as an escape")
    end)
    package.loaded["metrics.engine.journal.sqlite_writer"] = previous_writer
    if not ok then error(err, 0) end
  end)
end)

helpers.describe("manual-marker-chars", function()
  it("manual-marker-chars: live reserved app labels use distinct manifest keys", function()
		keystats.init({ sqlite_path = fresh_db() })
		require("tests.support.metrics.consent_fixture").enable(keystats)
		keystats.on_keydown("a", 1000, "_system")
		keystats.on_keydown("b", 1100, "_sys")
		keystats.on_keydown("c", 1200, "~app")
		local today = os.date("%Y-%m-%d")
		local day = keystats.get_dashboard_payload({ include_prefetch = false }).metrics_manifest[today]
		helpers.assert_eq(day["~_system"].chars, 1)
		helpers.assert_eq(day["~_sys"].chars, 1)
		helpers.assert_eq(day["~~app"].chars, 1)
	end)
  it("manual-marker-chars: public corrections preserve literal typed-character counts", function()
    keystats.init({ sqlite_path = fresh_db() })
    require("tests.support.metrics.consent_fixture").enable(keystats)
    keystats.on_keydown("a", 1000, "owned-manual")
    keystats.on_keydown("[BS]", 1100, "owned-manual")
    keystats.on_keydown("b", 1200, "owned-manual")
    helpers.assert_eq(keystats.get_app_stats()["owned-manual"].keystrokes, 2)
    local today = os.date("%Y-%m-%d")
    local entry = keystats.get_dashboard_payload({ include_prefetch = false }).metrics_manifest[today]["owned-manual"]
    helpers.assert_eq(entry.chars, 2)
    helpers.assert_eq(entry.time, 200, "correction timing remains part of the existing elapsed-time policy")
  end)
  it("manual-marker-chars: correction-only software input contributes zero characters", function()
    keystats.init({ sqlite_path = fresh_db() })
    require("tests.support.metrics.consent_fixture").enable(keystats)
    keystats.on_keydown("[BS]", 1000, "owned-correction")
    keystats.on_keydown("[BS]", 1100, "owned-correction")
    helpers.assert_eq(keystats.get_app_stats()["owned-correction"].keystrokes, 0)
    local today = os.date("%Y-%m-%d")
    helpers.assert_eq(keystats.get_dashboard_payload({ include_prefetch = false }).metrics_manifest[today]["owned-correction"].chars, 0)
  end)
  it("manual-marker-chars: healthy Unicode and whitespace characters remain admitted", function()
    keystats.init({ sqlite_path = fresh_db() })
    require("tests.support.metrics.consent_fixture").enable(keystats)
    keystats.on_keydown("é", 1000, "owned-healthy")
    keystats.on_keydown(" ", 1100, "owned-healthy")
    keystats.on_keydown("\n", 1200, "owned-healthy")
    helpers.assert_eq(keystats.get_app_stats()["owned-healthy"].keystrokes, 3)
    helpers.assert_eq(keystats.get_app_stats()["owned-healthy"].typing_time_ms, 200)
  end)
  it("manual-marker-chars: direct app recording excludes only the exact correction marker", function()
    keystats.init({ sqlite_path = fresh_db() })
    require("tests.support.metrics.consent_fixture").enable(keystats)
    keystats.record_app_key("owned-direct", "[BS]", 1000)
    keystats.record_app_key("owned-direct", "[BS]x", 1100)
    keystats.record_app_key("owned-direct", "x", 1200)
    helpers.assert_eq(keystats.get_app_stats()["owned-direct"].keystrokes, 2)
    helpers.assert_eq(keystats.get_app_stats()["owned-direct"].typing_time_ms, 200)
  end)
end)

-- The hook reports a physical Backspace through its control callback, never
-- as text, and the daemon fed the keystats nothing for it: every error count,
-- hourly correction and backspace n-gram saw only a hotstring's own deletions.
helpers.describe("physical-backspace-corrections", function()
  it("physical-backspace-corrections: a press joins the stream as one manual correction", function()
    local previous_writer = package.loaded["metrics.engine.journal.sqlite_writer"]
    local captured = {}
    package.loaded["metrics.engine.journal.sqlite_writer"] = setmetatable({
      insert_typing_events = function(_, events)
        captured[#captured + 1] = events
        return true
      end,
    }, { __index = function() return function() return true end end })
    require("tests.support.core.sqlite_flush_fake").attach(package.loaded["metrics.engine.journal.sqlite_writer"])
    local ok, err = pcall(function()
      package.loaded["core.fs.adapters.storage"] = Fakes.storage()
      package.loaded["metrics.engine.keystats"] = nil
      local kl = require("metrics.engine.keystats")
      kl.init({})
      require("tests.support.metrics.consent_fixture").enable(kl)
      helpers.assert_true(type(kl.record_correction) == "function",
        "the daemon's Backspace path needs an entry point into the keystats")
      kl.on_keydown("a", 1000, "owned-physical", 30)
      kl.record_correction("owned-physical", 1100)
      kl.on_keydown("b", 1200, "owned-physical", 48)
      helpers.assert_eq(kl.get_app_stats()["owned-physical"].keystrokes, 2,
        "a correction types no character")
      local live = kl.get_range_payload().today["owned-physical"].c["[BS]"]
      helpers.assert_true(live ~= nil and live.c == 1, "the live projection counts the correction once")
      kl.flush()
      local row = captured[1] and captured[1][1]
      helpers.assert_true(row ~= nil, "the typed events must reach the writer")
      local events = require("core.text.engine.json").decode(row.events_json)
      helpers.assert_eq(#events, 3)
      helpers.assert_eq(events[2][1], "[BS]")
      helpers.assert_eq(events[2][2], 100, "the correction keeps its own inter-key delay")
      helpers.assert_eq(events[2][3].sk, 14, "the physical source key is Backspace")
      helpers.assert_nil(events[2][3].s, "a physical correction is manual, never synthetic")
    end)
    package.loaded["metrics.engine.journal.sqlite_writer"] = previous_writer
    package.loaded["metrics.engine.keystats"] = nil
    keystats = helpers.load_module("metrics.engine.keystats")
    if not ok then error(err, 0) end
  end)
  it("(ledger-markers) records Escape and the navigation keys, each closing its row as on Windows and macOS", function()
    local captured = {}
    local previous_writer = package.loaded["metrics.engine.journal.sqlite_writer"]
    package.loaded["metrics.engine.journal.sqlite_writer"] = setmetatable({
      is_available = function() return true end,
      open_db = function() return true end,
      insert_typing_events = function(_, rows) captured[#captured + 1] = rows; return true end,
    }, { __index = function() return function() return true end end })
    require("tests.support.core.sqlite_flush_fake").attach(package.loaded["metrics.engine.journal.sqlite_writer"])
    local ok, err = pcall(function()
      package.loaded["core.fs.adapters.storage"] = Fakes.storage()
      package.loaded["metrics.engine.keystats"] = nil
      local kl = require("metrics.engine.keystats")
      kl.init({})
      require("tests.support.metrics.consent_fixture").enable(kl)
      local markers = {}
      for _, name in ipairs({ "escape", "left", "right", "up", "down", "delete", "home", "end", "pageup", "pagedown", "f1", "f12" }) do
        markers[#markers + 1] = kl.row_marker(name, { mods = { shift = true } })
      end
      helpers.assert_eq(table.concat(markers, " "),
        "[ESC] [LEFT] [RIGHT] [UP] [DOWN] [DELETE] [HOME] [END] [PAGEUP] [PAGEDOWN] [F1] [F12]")
      for _, held in ipairs({ "ctrl", "alt", "meta" }) do
        helpers.assert_nil(kl.row_marker("left", { mods = { [held] = true } }), held .. " makes it a shortcut")
      end
      for _, name in ipairs({ "backspace", "insert", "tab", "enter", "shortcut" }) do
        helpers.assert_nil(kl.row_marker(name), name)
      end
      kl.on_keydown("a", 1000, "ledger", 30)
      kl.record_marker("ledger", "[ESC]", 1100, 1)
      kl.on_keydown("b", 1200, "ledger", 48)
      kl.on_keydown("\t", 1300, "ledger", 15)
      kl.on_keydown("c", 1400, "ledger", 46)
      kl.flush()
      local rows, text = {}, {}
      for _, row in ipairs(captured[1]) do
        local tokens = {}
        for _, event in ipairs(require("core.text.engine.json").decode(row.events_json)) do tokens[#tokens + 1] = event[1] end
        rows[#rows + 1], text[#text + 1] = table.concat(tokens, " "), row.text
      end
      helpers.assert_eq(rows, { "a [ESC]", "b [TAB]", "c" })
      helpers.assert_eq(text, { "a", "b\t", "c" }, "a key that types nothing adds nothing to the text")
      local first = require("core.text.engine.json").decode(captured[1][1].events_json)[2]
      helpers.assert_eq(first[2], 100)
      helpers.assert_eq(first[3].sk, 1, "the physical source key is Escape")
      helpers.assert_eq(pcall(kl.record_marker, "ledger", "x", 1500), false)
    end)
    package.loaded["metrics.engine.journal.sqlite_writer"] = previous_writer
    package.loaded["metrics.engine.keystats"] = nil
    keystats = helpers.load_module("metrics.engine.keystats")
    if not ok then error(err, 0) end
  end)
  it("physical-backspace-corrections: corrections leave the live speed unchanged", function()
    local function live_wpm(stream)
      require("metrics.engine.journal.sqlite_writer").close_db()
      keystats = helpers.load_module("metrics.engine.keystats")
      keystats.init({ sqlite_path = fresh_db() })
      require("tests.support.metrics.consent_fixture").enable(keystats)
      for _, key in ipairs(stream) do keystats.on_keydown(key[1], key[2], "owned-speed") end
      return keystats.get_live_stats(2000).wpm
    end
    local typed = { { "a", 1000 }, { "b", 1150 }, { "c", 1300 } }
    local corrected = { { "a", 1000 }, { "[BS]", 1050 }, { "[BS]", 1100 }, { "[BS]", 1120 },
      { "b", 1150 }, { "[BS]", 1200 }, { "c", 1300 } }
    local expected = live_wpm(typed)
    helpers.assert_true(expected > 0, "the healthy control produces a speed")
    helpers.assert_eq(live_wpm(corrected), expected,
      "a held Backspace must not read as a burst of fast typing")
  end)
  -- MET-17 (decided by the maintainer on 2026-11-21): the live speed counts the
  -- produced text, as macOS does; Linux added the whole output and kept the
  -- erased trigger, so a hotstring read faster than the text on the page.
  it("(met-17-2026-11-21) the live speed replays the shared produced-text vectors", function()
    local path = helpers.driver_root() .. "/../_shared/tests/corpus/metrics/live_wpm_produced_text_vectors.json"
    local file = assert(io.open(path, "r"), "live WPM produced-text vectors not found")
    local data = assert(require("core.text.engine.json").decode(file:read("*a")))
    file:close()
    local base = 1000
    local producers = {
      hotstring = function(at, count, deletes)
        keystats.record_hotstring("owned-produced", string.rep("t", deletes), string.rep("x", count),
          at, "test", deletes)
      end,
      llm = function(at, count, deletes)
        keystats.record_synthetic_output("owned-produced", string.rep("x", count), "llm", at, deletes, 0)
      end,
    }
    for name, produce in pairs(producers) do
      for _, case in ipairs(data.cases) do
        require("metrics.engine.journal.sqlite_writer").close_db()
        keystats = helpers.load_module("metrics.engine.keystats")
        keystats.init({ sqlite_path = fresh_db() })
        require("tests.support.metrics.consent_fixture").enable(keystats)
        for _, step in ipairs(case.steps) do
          if step.typed then
            keystats.on_keydown("a", base + step.at, "owned-produced")
          else
            produce(base + step.at, step.produced, step.deletes)
          end
        end
        helpers.assert_eq(keystats.get_live_stats(base + case.read_at).wpm, case.wpm,
          name .. " " .. case.id .. ": the readout counts the produced text")
      end
    end
  end)
  it("physical-backspace-corrections: corrections leave the session speed and n-grams unchanged", function()
    keystats.init({ sqlite_path = fresh_db() })
    require("tests.support.metrics.consent_fixture").enable(keystats)
    local before = keystats.get_session_stats().keystrokes
    helpers.assert_true(type(before) == "number", "the session collector reports a keystroke count")
    keystats.on_keydown("a", 1000, "owned-session")
    keystats.on_keydown("[BS]", 1100, "owned-session")
    keystats.on_keydown("[BS]", 1150, "owned-session")
    helpers.assert_eq(keystats.get_session_stats().keystrokes - before, 1,
      "only the typed character is a session keystroke")
    for _, gram in ipairs(keystats.get_ngrams(10) or {}) do
      local token = type(gram) == "table" and (gram.gram or gram[1]) or gram
      helpers.assert_true(type(token) ~= "string" or not token:find("[BS]", 1, true),
        "the session n-grams never contain the correction marker")
    end
  end)
end)

-- The flush walked each buffer on its own and credited everything still open
-- at its end: on the flush cadence every few seconds of typing was a session,
-- a word cut by a flush was two words, and the first key of a flush read as
-- typed zero milliseconds after the previous one.
helpers.describe("linux-cross-flush-walk", function()
  it("linux-cross-flush-walk: the flushes carry one session, one word and the pair across the cut", function()
    local Monotonic = require("core.logger.engine.monotonic")
    local previous_writer = package.loaded["metrics.engine.journal.sqlite_writer"]
    local previous_now = Monotonic.now_ms
    local now = 10000
    local sessions, words, bigrams, typing = {}, {}, {}, {}
    local refuse_next = false
    local writer = setmetatable({
      insert_typing_events = function(_, events)
        for _, row in ipairs(events) do typing[#typing + 1] = row end
        return true
      end,
      upsert_session = function(_, row) sessions[#sessions + 1] = row; return true end,
      upsert_ngrams = function(_, _, _, ngrams, table_name)
        local target = (table_name == "ngram_words" and words) or (table_name == "ngram_bigrams" and bigrams) or nil
        if target then
          for token, value in pairs(ngrams) do target[token] = (target[token] or 0) + value.c end
        end
        return true
      end,
    }, { __index = function() return function() return true end end })
    require("tests.support.core.sqlite_flush_fake").attach(writer)
    local start_flush = writer.start_flush
    writer.start_flush = function(...)
      if refuse_next then refuse_next = false; return nil end
      return start_flush(...)
    end
    package.loaded["metrics.engine.journal.sqlite_writer"] = writer
    local ok, err = pcall(function()
      Monotonic.now_ms = function() return now end
      package.loaded["core.fs.adapters.storage"] = Fakes.storage()
      package.loaded["metrics.engine.keystats"] = nil
      local kl = require("metrics.engine.keystats")
      kl.init({})
      require("tests.support.metrics.consent_fixture").enable(kl)
      local function type_text(text, at)
        for index = 1, #text do kl.on_keydown(text:sub(index, index), at + (index - 1) * 100, "owned-cross") end
        return at + (#text - 1) * 100
      end
      local last = type_text("hel", 10000)
      now = last + 50
      helpers.assert_true(kl.flush(), "the first flush commits")
      last = type_text("lo ", last + 100)
      now = last + 50
      refuse_next = true
      helpers.assert_eq(kl.flush(), false, "a refused flush restores its events")
      helpers.assert_true(kl.flush(), "the retry commits")
      helpers.assert_eq(#sessions, 0, "a session still open is credited when it ends, not at each flush")
      helpers.assert_eq(words.hello, 1, "the word cut by the flush is one word")
      helpers.assert_nil(words.hel)
      helpers.assert_nil(words.lo, "the refused snapshot's context was never adopted")
      helpers.assert_eq(bigrams.ll, 1, "the pair across the cut is counted once")
      helpers.assert_eq(require("core.text.engine.json").decode(typing[2].events_json)[1][2], 100,
        "the first key of a flush keeps its delay after the previous flush's last key")
      now = last + 300001
      helpers.assert_true(kl.flush(), "the settled session commits")
      helpers.assert_eq(#sessions, 1)
      helpers.assert_eq(sessions[1].count_total, 1, "six keys across three flushes are one session")
      helpers.assert_eq(sessions[1].longest_chars, 6)
      helpers.assert_true(kl.flush())
      helpers.assert_eq(#sessions, 1, "a credited session is never credited again")
    end)
    Monotonic.now_ms = previous_now
    package.loaded["metrics.engine.journal.sqlite_writer"] = previous_writer
    package.loaded["metrics.engine.keystats"] = nil
    keystats = helpers.load_module("metrics.engine.keystats")
    if not ok then error(err, 0) end
  end)
  it("linux-cross-flush-walk: shutdown credits the session still open", function()
    local previous_writer = package.loaded["metrics.engine.journal.sqlite_writer"]
    local sessions = {}
    local writer = setmetatable({
      upsert_session = function(_, row) sessions[#sessions + 1] = row; return true end,
    }, { __index = function() return function() return true end end })
    require("tests.support.core.sqlite_flush_fake").attach(writer)
    package.loaded["metrics.engine.journal.sqlite_writer"] = writer
    local ok, err = pcall(function()
      package.loaded["core.fs.adapters.storage"] = Fakes.storage()
      package.loaded["metrics.engine.keystats"] = nil
      local kl = require("metrics.engine.keystats")
      kl.init({})
      require("tests.support.metrics.consent_fixture").enable(kl)
      local Monotonic = require("core.logger.engine.monotonic")
      local at = math.floor(Monotonic.now_ms())
      kl.on_keydown("a", at, "owned-stop")
      kl.on_keydown("b", at + 100, "owned-stop")
      helpers.assert_true(kl.flush())
      helpers.assert_eq(#sessions, 0, "the session is still open")
      helpers.assert_true(kl.stop(), "shutdown settles")
      helpers.assert_eq(#sessions, 1, "the open session is credited at shutdown")
      helpers.assert_eq(sessions[1].longest_chars, 2)
    end)
    package.loaded["metrics.engine.journal.sqlite_writer"] = previous_writer
    package.loaded["metrics.engine.keystats"] = nil
    keystats = helpers.load_module("metrics.engine.keystats")
    if not ok then error(err, 0) end
  end)
end)

helpers.describe("live-source-projection", function()
	it("does not reopen focus metrics for an excluded application", function()
		keystats.init({ sqlite_path = fresh_db() })
		require("tests.support.metrics.consent_fixture").enable(keystats)
		helpers.assert_true(keystats.set_disabled_apps({ "excluded-app" }))
		keystats.observe_hold_focus("excluded-app")
		keystats.on_app_focus("excluded-app", 1000)
		helpers.assert_nil(keystats.get_app_stats()["excluded-app"])
		keystats.on_app_focus("allowed-app", 2000)
		NativeFixture.flush(keystats)
		helpers.assert_nil(keystats.get_app_stats()["excluded-app"])
	end)

	it("does not persist shortcuts from an excluded application", function()
		keystats.init({ sqlite_path = fresh_db() })
		require("tests.support.metrics.consent_fixture").enable(keystats)
		helpers.assert_true(keystats.set_disabled_apps({ "excluded-app" }))
		keystats.observe_hold_focus("excluded-app")
		keystats.record_shortcut("excluded-app", "Ctrl+S", 1000)
		keystats.record_shortcut("allowed-app", "Ctrl+S", 1000)
		NativeFixture.flush(keystats)
		local writer = require("metrics.engine.journal.sqlite_writer")
		helpers.assert_eq(writer.query_rows("SELECT app FROM events_shortcut;"), { "allowed-app" })
	end)

	it("keeps late logical metrics out of an excluded source application", function()
		keystats.init({ sqlite_path = fresh_db() })
		require("tests.support.metrics.consent_fixture").enable(keystats)
		helpers.assert_true(keystats.set_disabled_apps({ "excluded-app" }))
		keystats.on_app_focus("allowed-app", 1000)
		keystats.record_suggestion("excluded-app", "llm", 1100)
		keystats.record_hotstring("excluded-app", ";x", "private expansion", 1100)
		keystats.record_synthetic_output("excluded-app", "private completion", "llm", 1100)
		keystats.record_llm_event("excluded-app", "accepted", { prediction = "private completion" })
		keystats.record_llm_event("allowed-app", "accepted", { prediction = "allowed" })
		helpers.assert_nil(keystats.get_app_stats()["excluded-app"], "excluded source must not gain live metrics")
		NativeFixture.flush(keystats)
		local payload = keystats.get_range_payload()
		helpers.assert_nil(payload.today["excluded-app"], "excluded source must not gain persisted metrics")
		local writer = require("metrics.engine.journal.sqlite_writer")
		helpers.assert_eq(writer.query_rows("SELECT app FROM events_llm;"), { "allowed-app" },
			"only the allowed application's LLM event may reach storage")
	end)

	local function fresh_live()
		keystats = helpers.load_module("metrics.engine.keystats")
		keystats.init({ sqlite_path = fresh_db() })
		require("tests.support.metrics.consent_fixture").enable(keystats)
	end
	local function assert_tuple(payload, app, count, hs, llm, other)
		local item = payload.today[app].c.a
		helpers.assert_eq(item.c, count, "literal logical character count")
		helpers.assert_eq(item.hs, hs, "dedicated hotstring source count")
		helpers.assert_eq(item.llm, llm, "dedicated LLM source count")
		helpers.assert_eq(item.o, other, "additional synthetic source count")
	end
	local vectors = {
		{ name = "clipboard", label = "clipboard", hs = 0, llm = 0, other = 2 },
		{ name = "action", label = "action", hs = 0, llm = 0, other = 2 },
		{ name = "empty string", label = "", hs = 0, llm = 0, other = 2 },
		{ name = "case-sensitive label", label = "None", hs = 0, llm = 0, other = 2 },
		{ name = "hotstring", label = "hotstring", hs = 2, llm = 0, other = 0 },
		{ name = "llm", label = "llm", hs = 0, llm = 2, other = 0 },
		{ name = "other", label = "other", hs = 0, llm = 0, other = 2 },
		{ name = "manual marker", label = "none", hs = 0, llm = 0, other = 0 },
	}
	for _, vector in ipairs(vectors) do
		it("live-source-projection: public pending " .. vector.name, function()
			fresh_live()
			keystats.record_synthetic_output("owned-live", "aa", vector.label, 1000)
			assert_tuple(keystats.get_range_payload(), "owned-live", 2, vector.hs, vector.llm, vector.other)
		end)
	end
	it("live-source-projection: software manual input keeps all generated buckets zero", function()
		fresh_live()
		keystats.on_keydown("a", 1000, "owned-live")
		keystats.on_keydown("a", 1100, "owned-live")
		assert_tuple(keystats.get_range_payload(), "owned-live", 2, 0, 0, 0)
	end)
	it("live-source-projection: repeated projections do not consume or duplicate pending labels", function()
		fresh_live()
		keystats.record_synthetic_output("owned-live", "aa", "clipboard", 1000)
		keystats.record_synthetic_output("owned-live", "aaa", "action", 1100)
		keystats.record_synthetic_output("owned-live", "a", "hotstring", 1200)
		keystats.record_synthetic_output("owned-live", "a", "llm", 1300)
		for _ = 1, 3 do assert_tuple(keystats.get_range_payload(), "owned-live", 7, 1, 1, 5) end
	end)
	it("live-source-projection: dashboard prefetch uses the same additional label policy", function()
		fresh_live()
		keystats.record_synthetic_output("owned-live", "aa", "clipboard", 1000)
		local dashboard = keystats.get_dashboard_payload()
		helpers.assert_eq(dashboard.driver_meta.os, "linux")
		assert_tuple(dashboard._prefetch_data, "owned-live", 2, 0, 0, 2)
	end)
	it("live-source-projection: flushed other snapshot is not included in the pending source delta", function()
		fresh_live()
		keystats.record_synthetic_output("owned-live", "aa", "other", 1000)
		NativeFixture.flush(keystats)
		assert_tuple(keystats.get_range_payload(), "owned-live", 2, 0, 0, 2)
		keystats.record_synthetic_output("owned-live", "aa", "other", 1100)
		keystats.record_synthetic_output("owned-live", "aaa", "action", 1200)
		for _ = 1, 3 do assert_tuple(keystats.get_range_payload(), "owned-live", 7, 0, 0, 7) end
	end)
end)

-- Replayed terminators belong to the physical output journal, independently of
-- the logical replacement used for hotstring counters and its event row.
local function with_replayed_hotstring(options, callback)
  local names = { "metrics.engine.keystats", "metrics.engine.journal.sqlite_writer", "core.fs.adapters.storage",
    "hotstrings.engine.injector", "platform.input.keyboard_hook", "layouts.adapters.keyboard_layout", "layouts.adapters.xkb_capture" }
  local old = {}; for _, name in ipairs(names) do old[name] = package.loaded[name] end
  local Monotonic = require("core.logger.engine.monotonic")
  local previous_now, now = Monotonic.now_ms, 10000
  local world = { typing = {}, hotstrings = {}, groups = {}, app_days = {}, document = "", wire = {} }
  local injector
  local passed, failure = xpcall(function()
    local writer = Fakes.sqlite_writer()
    writer.insert_typing_events = function(_, rows)
      for _, row in ipairs(rows) do world.typing[#world.typing + 1] = row end
      return true
    end
    writer.insert_hotstring_events = function(_, rows)
      for _, row in ipairs(rows) do world.hotstrings[#world.hotstrings + 1] = row end
      return true
    end
    writer.upsert_ngrams = function(_, date, app, rows, family)
      world.groups[#world.groups + 1] = { date = date, app = app, rows = rows, family = family }
      return true
    end
    writer.upsert_app_day = function(_, _, _, fields) world.app_days[#world.app_days + 1] = fields; return true end
    require("tests.support.core.sqlite_flush_fake").attach(writer)
    package.loaded["metrics.engine.journal.sqlite_writer"] = writer
    package.loaded["core.fs.adapters.storage"] = Fakes.storage()
    package.loaded["metrics.engine.keystats"] = nil
    Monotonic.now_ms = function() return now end
    local collector = require("metrics.engine.keystats")
    assert(collector.init({ sqlite_path = "/controlled/replayed-hotstring.sqlite" }) ~= false)
    require("tests.support.metrics.consent_fixture").enable(collector)
    package.loaded["platform.input.keyboard_hook"] = { get_layout = function() return "qwerty" end,
      held_text_modifier_codes = function() return {} end,
      held_shortcut_modifier_codes = function() return {} end, held_forwarded_keys = function() return {} end,
      emergency_stop = function() world.stopped = true end }
    package.loaded["layouts.adapters.xkb_capture"] = { caps_locked = function() return false end }
    local layout = helpers.load_module("layouts.adapters.keyboard_layout")
    local codes = { A = 30, D = 32, N = 49, [" "] = 57, ["."] = 52 }
    local keys, text_of = {}, { [28] = "\n", [15] = "\t" }
    for char, code in pairs(codes) do keys[char] = { keycode = code, mods = {} }; text_of[code] = char end
    layout._set_table_for_test(keys)
    injector = helpers.load_module("hotstrings.engine.injector")
    injector._set_nanosleep_for_test(function() end)
    injector._set_uinput({ is_open = function() return true end, emit = function(code, value)
      world.wire[#world.wire + 1] = { code, value }
      if options.refuse then return false end
      if value == 1 then
        if code == 14 then world.document = world.document:sub(1, -2)
        elseif text_of[code] then world.document = world.document .. text_of[code] end
      end
      return true
    end })
    local engine = require("hotstrings.engine.matcher").new()
    assert(engine:load_mappings({ { trigger = "adn", replacement = "ADN", is_word = true,
      auto_expand = options.auto == true, is_private = options.private == true } }))
    local destination = { current = function() return true end, cached = function() return true end }
    local env = setmetatable({ injector = injector, engine = engine, keystats = collector,
      opts = { dry_run = false }, Logger = setmetatable({}, { __index = function() return function() end end }),
      Monotonic = Monotonic, _cached_app_id = "tail-editor",
      script_actions = { is_paused = function() return false end },
      secure_focus_guard = { capture_text_owner = function() return destination end,
      current_context = function() return { app_id = "tail-editor", title = "Document", native_identity = "fixture:tail" } end,
        blocks_text = function() return false end, invalidate = function() world.invalidated = true end,
        text_automation = function() return true, "field", "field_admitted" end },
      WordReset = { observe_key = function() return false end, backspace_restore_enabled = function() return false end, apply_typed_newline = function() return false end, cascade_max_arrows = function() return 0 end },
      CommitFollowup = require("hotstrings.engine.expander.commit_followup"),
      RepeatKey = { is_enabled = function() return false end },
      -- Main sizes the expansion delay from the physically held modifiers.
      keyboard_hook = { held_modifiers = function() return {} end },
      terminators_mod = { is_terminator = function(char) return char == options.tail end,
        terminator_is_consumed = function() return options.consumed == true end },
    }, { __index = _G })
    local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
    local source = assert(file:read("*a")); assert(file:close())
    local first = assert(source:find("\tlocal function handle_char(", 1, true))
    local last = assert(source:find("\n\ton_char = input_capture_gate.guard(handle_char)", first, true))
    local body = "local on_char; " .. source:sub(first, last - 1) .. "\non_char=handle_char; return on_char"
    local chunk
    if loadstring then chunk = assert(loadstring(body)); setfenv(chunk, env)
    else chunk = assert(load(body, "actual daemon hotstring character callback", "t", env)) end
    local character = chunk()
    local text = "adn" .. (options.auto and "" or options.tail) .. "ami "
    for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
      world.document = world.document .. char; now = now + 100; character(char, 30)
    end
    assert(collector.flush(), "the real collector must commit its actual journal and derived walk")
    world.events = {}
    for _, row in ipairs(world.typing) do
      for _, event in ipairs(require("core.text.engine.json").decode(row.events_json)) do world.events[#world.events + 1] = event end
    end
    world.collector = collector
    callback(world)
  end, debug.traceback)
  if injector then injector._set_uinput(nil); injector._set_nanosleep_for_test(nil) end
  Monotonic.now_ms = previous_now
  for _, name in ipairs(names) do package.loaded[name] = old[name] end
  if not passed then error(failure, 0) end
end
-- End of the isolated actual-daemon/collector replay fixture.

helpers.describe("hotstring journal retains the replayed terminator", function()
  for _, tail in ipairs({ " ", ".", "\n" }) do
    it("records the emitted separator " .. string.byte(tail) .. " before the next manual word", function()
      with_replayed_hotstring({ tail = tail }, function(world)
        helpers.assert_eq(world.document, "ADN" .. tail .. "ami ", "the actual Injector must deliver both phases")
        local manual, synthetic, erased = 0, 0, 0
        for _, event in ipairs(world.events) do
          if event[1] == require("metrics.engine.journal.row_format").canonical_token(tail) then
            if event[3] and event[3].s then synthetic = synthetic + 1 else manual = manual + 1 end
          end
          if event[1] == "[BS]" then
            helpers.assert_eq(event[3].st, "hotstring")
            helpers.assert_true(event[3].s == 1)
            erased = erased + 1
          end
        end
        helpers.assert_eq(erased, 4, "the original physical endchar was erased with the trigger")
        helpers.assert_true(manual >= 1, "the original physical delimiter must already be recorded")
        helpers.assert_eq(synthetic, 1, "the actual replay must also reach the canonical journal")
        local words = {}
        for _, group in ipairs(world.groups) do
          if group.family == "ngram_words" then for token, row in pairs(group.rows) do words[token] = row end end
        end
        helpers.assert_nil(words.ADNami, "a missing replay separator must not invent a concatenated word")
        -- The shared walker's separator set (the Windows reference) ends a word
        -- at a period too, so every replayed tail leaves "ami" its own word.
        helpers.assert_not_nil(words.ami, "the walk applies the shared word-separator policy")
        helpers.assert_nil(words["ADN.ami"], "a replayed period separates words like any other")
        helpers.assert_eq(world.hotstrings[1].replacement, "ADN", "the logical replacement excludes its replay")
        helpers.assert_eq(world.app_days[1].hs_chars, 3, "replay must not inflate generated replacement counts")
      end)
    end)
  end
  for _, options in ipairs({ { tail = " ", consumed = true }, { tail = " ", auto = true }, { tail = " ", refuse = true } }) do
    it("does not invent a replay for consumed=" .. tostring(options.consumed) .. " auto=" .. tostring(options.auto)
      .. " refused=" .. tostring(options.refuse), function()
      with_replayed_hotstring(options, function(world)
        local tails = 0
        for _, event in ipairs(world.events) do if event[1] == " " and event[3] and event[3].s then tails = tails + 1 end end
        helpers.assert_eq(tails, 0)
        helpers.assert_eq(#world.hotstrings, options.refuse and 0 or 1)
      end)
    end)
  end
  it("keeps private replacement bytes redacted while replaying its already public delimiter", function()
    with_replayed_hotstring({ tail = " ", private = true }, function(world)
      helpers.assert_eq(world.document, "ADN ami ")
      local tail, private_chars = 0, 0
      for _, event in ipairs(world.events) do
        if event[3] and event[3].s and event[1] ~= "[BS]" then
          if event[1] == " " then tail = tail + 1
          else helpers.assert_eq(event[1], "•"); private_chars = private_chars + 1 end
        end
      end
      helpers.assert_eq({ tail, private_chars }, { 1, 3 })
      helpers.assert_eq(#world.hotstrings, 0, "private logical events remain excluded")
      helpers.assert_eq(world.app_days[1].hs_chars, 3)
    end)
  end)
  for _, tail in ipairs({ false, "\t" }) do
    it("preserves dynamic logical counters with an optional journal tail=" .. tostring(tail), function()
      with_replayed_hotstring({ tail = " ", consumed = true }, function(world)
        world.collector.record_hotstring("tail-editor", "tag", "ADN", 20000, "dynamic", 3, false, tail or nil)
        helpers.assert_true(world.collector.flush())
        local events = require("core.text.engine.json").decode(world.typing[#world.typing].events_json)
        helpers.assert_eq(#events, tail and 7 or 6)
        if tail then
          helpers.assert_eq(events[#events][1], require("metrics.engine.journal.row_format").canonical_token(tail))
          helpers.assert_eq(events[#events][3], { s = 1, st = "hotstring" })
        end
        helpers.assert_eq(world.hotstrings[#world.hotstrings].replacement, "ADN")
        helpers.assert_eq(world.hotstrings[#world.hotstrings].net_saved_chars, 0)
        helpers.assert_eq(world.app_days[#world.app_days].hs_chars, 3)
        helpers.assert_eq(world.app_days[#world.app_days].hs_input_chars, 3)
      end)
    end)
  end
end)

helpers.describe("keystats cuts rows by the shared row rule (ledger-row-format)", function()
  it("the periodic flush keeps an open row and writes it once closed or idle", function()
    local RowFormat = require("metrics.engine.journal.row_format")
    local Monotonic = require("core.logger.engine.monotonic")
    local previous_writer = package.loaded["metrics.engine.journal.sqlite_writer"]
    local previous_now = Monotonic.now_ms
    local rows = {}
    package.loaded["metrics.engine.journal.sqlite_writer"] = setmetatable({
      insert_typing_events = function(_, events)
        for _, row in ipairs(events) do rows[#rows + 1] = row end
        return true
      end,
    }, { __index = function() return function() return true end end })
    require("tests.support.core.sqlite_flush_fake").attach(package.loaded["metrics.engine.journal.sqlite_writer"])
    local now = 1000
    Monotonic.now_ms = function() return now end
    local ok, err = pcall(function()
      package.loaded["core.fs.adapters.storage"] = Fakes.storage()
      package.loaded["metrics.engine.keystats"] = nil
      local kl = require("metrics.engine.keystats")
      kl.init({})
      require("tests.support.metrics.consent_fixture").enable(kl)
      kl.on_keydown("a", 1000, "code")
      kl.on_keydown("b", 1100, "code")
      now = 1200
      kl.flush_periodic()
      helpers.assert_eq(#rows, 0, "the 5 s tick must not cut the open row")
      kl.on_keydown("\n", 1300, "code")
      now = 1400
      kl.flush_periodic()
      helpers.assert_eq(#rows, 1, "Enter closes the row")
      helpers.assert_true(rows[1].events_json:find('"[ENTER]"', 1, true) ~= nil, "Enter is the shared marker")
      helpers.assert_eq(select(2, rows[1].events_json:gsub("%],", "")) + 1, 3, "the row holds the three keys")
      kl.on_keydown("c", 1500, "code")
      now = 1500 + RowFormat.IDLE_CUT_MS
      kl.flush_periodic()
      helpers.assert_eq(#rows, 2, "a row idle for the cut is written")
      kl.on_keydown("d", now + 10, "code")
      kl.flush()
      helpers.assert_eq(#rows, 3, "an explicit flush writes the open row")
      kl.on_keydown("e", now + 20, "code")
      kl.on_keydown("f", now + 30, "mail")
      kl.on_keydown("g", now + 40, "code")
      kl.flush()
      local texts = {}
      for index = 4, #rows do texts[#texts + 1] = rows[index].text end
      table.sort(texts)
      helpers.assert_eq(texts, { "e", "f", "g" }, "a switch of application closes the row it leaves")
      local before = #rows
      kl.on_keydown("h", now + 50, "code")
      kl.end_typing_burst()
      kl.on_keydown("i", now + 60, "code")
      kl.flush()
      helpers.assert_eq(#rows - before, 2, "so does another window of the same application")
    end)
    Monotonic.now_ms = previous_now
    package.loaded["metrics.engine.journal.sqlite_writer"] = previous_writer
    if not ok then error(err, 0) end
  end)

  it("dates a row by its first key and opens a new one at midnight (ledger-row-date)", function()
    local Calendar = require("metrics.engine.calendar")
    local Monotonic = require("core.logger.engine.monotonic")
    local previous_writer = package.loaded["metrics.engine.journal.sqlite_writer"]
    local previous_now, previous_capture = Monotonic.now_ms, Calendar.capture
    local rows = {}
    package.loaded["metrics.engine.journal.sqlite_writer"] = setmetatable({
      insert_typing_events = function(_, events)
        for _, row in ipairs(events) do rows[#rows + 1] = row end
        return true
      end,
    }, { __index = function() return function() return true end end })
    require("tests.support.core.sqlite_flush_fake").attach(package.loaded["metrics.engine.journal.sqlite_writer"])
    local midnight = os.time({ year = 2026, month = 12, day = 22, hour = 0 }) * 1000
    local wall = midnight - 60000
    Monotonic.now_ms = function() return wall - midnight + 100000 end
    Calendar.capture = function()
      return { wall_ms = wall, mono_ms = Monotonic.now_ms(),
        date = os.date("%Y-%m-%d", math.floor(wall / 1000)),
        ts = os.date("!%Y-%m-%d %H:%M:%S", math.floor(wall / 1000)) }
    end
    local ok, err = pcall(function()
      package.loaded["core.fs.adapters.storage"] = Fakes.storage()
      package.loaded["metrics.engine.keystats"] = nil
      local kl = require("metrics.engine.keystats")
      kl.init({})
      require("tests.support.metrics.consent_fixture").enable(kl)
      for _, key in ipairs({ { -3000, "a" }, { -1000, "b" }, { 1000, "c" }, { 2000, "d" } }) do
        wall = midnight + key[1]
        kl.on_keydown(key[2], Monotonic.now_ms(), "code")
      end
      wall = midnight + 60000
      kl.flush()
      helpers.assert_eq(#rows, 2, "no row counts keys of two days")
      helpers.assert_eq({ rows[1].text, rows[2].text }, { "ab", "cd" })
      helpers.assert_eq(rows[1].ts, os.date("!%Y-%m-%d %H:%M:%S", midnight / 1000 - 3), "the first key dates the row")
      helpers.assert_eq(rows[2].ts, os.date("!%Y-%m-%d %H:%M:%S", midnight / 1000 + 1))
    end)
    Monotonic.now_ms, Calendar.capture = previous_now, previous_capture
    package.loaded["metrics.engine.journal.sqlite_writer"] = previous_writer
    if not ok then error(err, 0) end
  end)
end)
