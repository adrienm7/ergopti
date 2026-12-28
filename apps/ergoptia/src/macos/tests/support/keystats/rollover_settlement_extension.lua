--- tests/support/keystats/rollover_settlement_extension.lua

--- Adds an unfinished word to the real rollover process fixture.
return {
 before_ingest = function(manager, date)
  local db = assert(require("metrics.engine.journal.sqlite_writer").get_db())
  assert(db:exec("UPDATE meta SET value='6' WHERE key='aggregate_cache_revision'") == 0)
  assert(manager.append_log({ type = "typing", timestamp = date .. " 23:59:58.000", app = "Editor",
   text = "hi", events = { { "h", 100, {} }, { "i", 100, {} } } }))
 end,
 after_recovery = function(db)
  local total = 0
  for row in db:nrows("SELECT c FROM ngram_words WHERE date='2026-10-20' AND app='Editor' AND token='hi'") do total = total + row.c end
  -- A refused reset commit leaves the settlement to the restarted process, whose
  -- stored context holds no word: the word cut by the restart is not counted.
  -- A committed one already counted it from the words in memory.
  local expected = os.getenv("ERGOPTI_ROLLOVER_CASE") == "reset_commit_refused" and 0 or 1
  assert(total == expected, "recovered rollover credited the old-day word " .. total .. " time(s)")
  for row in db:nrows("SELECT COUNT(*) AS others FROM ngram_words WHERE date='2026-10-20' AND token <> 'hi'") do
   assert(row.others == 0, "a part of the cut word was counted as another word")
  end
 end,
}
