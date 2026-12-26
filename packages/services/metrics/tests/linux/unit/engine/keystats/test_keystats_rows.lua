--- tests/unit/metrics/engine/keystats/test_keystats_rows.lua

--- ==============================================================================
--- MODULE: Keystats Ledger Rows (Linux)
--- DESCRIPTION:
--- Drives the real keystats with a recording database writer and checks the rows
--- it cuts by the shared row rule: which keys close a row, what the periodic
--- flush leaves open, and the day a row belongs to.
--- ==============================================================================

local helpers = require("tests.helpers")
local Home = require("tests.support.metrics.home_fixture")
local Fakes = helpers.load_module("tests.fakes")

--- Runs a case on a fresh collector.
--- @param body function (keystats, rows, clock): rows receives every typing row
---   written; clock.now is the monotonic time in milliseconds.
local function it(name, body)
  Home.it(name, function()
    local Monotonic = require("core.logger.engine.monotonic")
    local WRITER, KEYSTATS = "metrics.engine.journal.sqlite_writer", "metrics.engine.keystats"
    local restore, previous_now = helpers.keep_loaded({ WRITER, KEYSTATS, "core.fs.adapters.storage" }), Monotonic.now_ms
    local rows, clock = {}, { now = 1000 }
    package.loaded[WRITER] = setmetatable({
      is_available = function() return true end,
      open_db = function() return true end,
      insert_typing_events = function(_, events)
        for _, row in ipairs(events) do rows[#rows + 1] = row end
        return true
      end,
    }, { __index = function() return function() return true end end })
    require("tests.support.core.sqlite_flush_fake").attach(package.loaded[WRITER])
    Monotonic.now_ms = function() return clock.now end
    package.loaded["core.fs.adapters.storage"] = Fakes.storage()
    package.loaded[KEYSTATS] = nil
    local ok, failure = pcall(function()
      local keystats = require(KEYSTATS)
      keystats.init({})
      require("tests.support.metrics.consent_fixture").enable(keystats)
      body(keystats, rows, clock)
    end)
    Monotonic.now_ms = previous_now
    restore()
    if not ok then error(failure, 0) end
  end)
end

--- The tokens and the text of each row.
local function contents(rows)
  local tokens, texts = {}, {}
  for index, row in ipairs(rows) do
    local names = {}
    for _, event in ipairs(require("core.text.engine.json").decode(row.events_json)) do names[#names + 1] = event[1] end
    tokens[index], texts[index] = table.concat(names, " "), row.text
  end
  return tokens, texts
end

helpers.describe("keystats row markers (ledger-markers)", function()
  it("(ledger-markers) records Escape and the navigation keys, each closing its row as on Windows and macOS", function(kl, rows)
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
    local tokens, texts = contents(rows)
    helpers.assert_eq(tokens, { "a [ESC]", "b [TAB]", "c" })
    helpers.assert_eq(texts, { "a", "b\t", "c" }, "a key that types nothing adds nothing to the text")
    local first = require("core.text.engine.json").decode(rows[1].events_json)[2]
    helpers.assert_eq(first[2], 100)
    helpers.assert_eq(first[3].sk, 1, "the physical source key is Escape")
    helpers.assert_eq(pcall(kl.record_marker, "ledger", "x", 1500), false)
  end)
end)

helpers.describe("keystats cuts rows by the shared row rule (ledger-row-format)", function()
  it("the periodic flush keeps an open row and writes it once closed or idle", function(kl, rows, clock)
    local RowFormat = require("metrics.engine.journal.row_format")
    kl.on_keydown("a", 1000, "code")
    kl.on_keydown("b", 1100, "code")
    clock.now = 1200
    kl.flush_periodic()
    helpers.assert_eq(#rows, 0, "the 5 s tick must not cut the open row")
    kl.on_keydown("\n", 1300, "code")
    clock.now = 1400
    kl.flush_periodic()
    helpers.assert_eq(#rows, 1, "Enter closes the row")
    helpers.assert_true(rows[1].events_json:find('"[ENTER]"', 1, true) ~= nil, "Enter is the shared marker")
    helpers.assert_eq(select(2, rows[1].events_json:gsub("%],", "")) + 1, 3, "the row holds the three keys")
    kl.on_keydown("c", 1500, "code")
    clock.now = 1500 + RowFormat.IDLE_CUT_MS
    kl.flush_periodic()
    helpers.assert_eq(#rows, 2, "a row idle for the cut is written")
    kl.on_keydown("d", clock.now + 10, "code")
    kl.flush()
    helpers.assert_eq(#rows, 3, "an explicit flush writes the open row")
  end)

  it("another application or window closes the row it leaves", function(kl, rows, clock)
    kl.on_keydown("e", clock.now + 20, "code")
    kl.on_keydown("f", clock.now + 30, "mail")
    kl.on_keydown("g", clock.now + 40, "code")
    kl.flush()
    local texts = {}
    for index = 1, #rows do texts[#texts + 1] = rows[index].text end
    table.sort(texts)
    helpers.assert_eq(texts, { "e", "f", "g" }, "a switch of application closes the row it leaves")
    local before = #rows
    kl.on_keydown("h", clock.now + 50, "code")
    kl.end_typing_burst()
    kl.on_keydown("i", clock.now + 60, "code")
    kl.flush()
    helpers.assert_eq(#rows - before, 2, "so does another window of the same application")
  end)

  it("dates a row by its first key and opens a new one at midnight (ledger-row-date)", function(kl, rows, clock)
    local Calendar = require("metrics.engine.calendar")
    local previous_capture = Calendar.capture
    local midnight = os.time({ year = 2026, month = 12, day = 22, hour = 0 })
    local function utc(at) return os.date("!%Y-%m-%d %H:%M:%S", midnight + at) end
    local at = 0
    Calendar.capture = function()
      return { wall_ms = (midnight + at) * 1000, mono_ms = clock.now, date = os.date("%Y-%m-%d", midnight + at), ts = utc(at) }
    end
    local ok, failure = pcall(function()
      for _, key in ipairs({ { -3, "a" }, { -1, "b" }, { 1, "c" }, { 2, "d" } }) do
        at, clock.now = key[1], 100000 + key[1] * 1000
        kl.on_keydown(key[2], clock.now, "code")
      end
      at, clock.now = 60, 160000
      kl.flush()
    end)
    Calendar.capture = previous_capture
    if not ok then error(failure, 0) end
    local _, texts = contents(rows)
    helpers.assert_eq(texts, { "ab", "cd" }, "no row counts keys of two days")
    helpers.assert_eq({ rows[1].ts, rows[2].ts }, { utc(-3), utc(1) }, "the first key dates the row")
  end)
end)
