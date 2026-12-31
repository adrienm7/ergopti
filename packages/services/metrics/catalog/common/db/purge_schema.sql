-- _shared/metrics/data/db/purge_schema.sql
--
-- ============================================================================
-- ERGOPTI METRICS — PURGE TOMBSTONES
--
-- The dashboard's Purge removes the metrics on every device (maintainer
-- decision 2026-11-06). The owning writer appends one dated tombstone, an
-- events_system row whose action is 'metrics_purge', to its append-only
-- ledger. Every store applies it here, in SQLite, so the local writer, the
-- local replay and every foreign-ledger importer share one rule:
--   * inserting a tombstone deletes every raw row up to its instant, on every
--     device, and every derived row up to its date;
--   * a raw row not later than the newest tombstone is ignored, so a sibling
--     device's ledger replayed afterwards never brings a purged row back.
-- The tombstone carries its instant in UTC under metadata_json.utc. A row in
-- UTC (one with utc_offset_min, every row since the maintainer decision KMD-1
-- of 2026-11-11, or an older row of a device registered as 'linux') is
-- compared with that one; an older macOS or Windows row held local time and is
-- compared with the tombstone's local time (its ts, plus its own offset when
-- it has one). A disk or a sync can damage a tombstone, and a text that is no
-- time, a letter for example, sorts after every date: held against it as it is,
-- every row would go. So a time counts only when it reads as a date and an hour
-- that exist. Without its UTC instant a tombstone is held at its own ts, without
-- its ts at its UTC instant, and with neither it erases nothing
-- (_shared/tests/corpus/keystats/purge_damaged_vectors.json).
-- Each driver runs this file after schema.sql and
-- media_schema.sql on every open; every statement is idempotent. Derived rows
-- of the purge day that a later flush adds back stay.
--
-- A Purge also erases the typed text from the ledger files (maintainer decision
-- 2026-12-26). The tombstone is made durable first; each device then rewrites
-- its own data.sql, never a sibling's, after its own purge and after replaying
-- a sibling's tombstone: a temporary file beside it holds the heading, the
-- newest tombstone and every row later than it, is flushed, and atomically
-- replaces the old one. Which entries stay is M.ledger_survivors
-- (metrics/engine/maintenance.lua), with the comparisons of the triggers below.
-- Batches stay whole (BEGIN ... COMMIT) with their surviving rows, with their
-- « ingest batch » and « day rollover » markers and the newest consumed
-- position. A rewrite that is refused leaves the purge unfinished: it is
-- reported as such and retried at the next start. A reader keeping a position
-- in the file notices the replaced file by its identity (its content), or has
-- its position reset by the writer in the same durable step, never by size
-- alone: the new file can grow past an old position before it is read again.
-- INSERT OR IGNORE and the guards below import no row twice and bring none back.
-- ============================================================================

CREATE INDEX IF NOT EXISTS idx_events_system_action_ts ON events_system(action, ts);

-- What each tombstone is held at: utc, local and day, NULL for one that tells no
-- time, which no row is compared with. A text is a time when SQLite reads it back as it is written, which
-- refuses its shorthands (now, a number of days) and the days it would move.
-- LIMIT -1 keeps every row and has SQLite read the metadata once, not at each use:
-- the guards below ask this view for every row they admit. Every column it reads has
-- a name of its own there, without which SQLite cannot rename one in the table.
CREATE VIEW IF NOT EXISTS metrics_purges AS
SELECT device_id, id, utc, coalesce(own_local, utc) AS local,
	CASE WHEN utc IS NOT NULL THEN coalesce(own_day, substr(coalesce(own_local, utc), 1, 10)) END AS day
FROM (
	SELECT device_id, id, coalesce(said, own) AS utc, own_day,
		strftime('%Y-%m-%d %H:%M:%S', substr(own, 1, 19), printf('%+d minutes', utc_offset_min)) || substr(own, 20) AS own_local
	FROM (
		SELECT device_id, id, utc_offset_min,
			CASE WHEN datetime(substr(said, 1, 19), '+0 seconds') = replace(substr(said, 1, 19), 'T', ' ') THEN said END AS said,
			CASE WHEN datetime(substr(stamp, 1, 19), '+0 seconds') = replace(substr(stamp, 1, 19), 'T', ' ') THEN stamp END AS own,
			CASE WHEN date(dated, '+0 days') = dated THEN dated END AS own_day
		FROM (
			SELECT device_id AS device_id, id AS id, ts AS stamp, date AS dated, utc_offset_min AS utc_offset_min,
				CASE WHEN json_valid(metadata_json) THEN json_extract(metadata_json, '$.utc') END AS said
			FROM events_system WHERE action = 'metrics_purge' LIMIT -1
		)
	)
);

-- Written before the times of a tombstone were checked: CREATE TRIGGER IF NOT
-- EXISTS would leave them in a store that has them, so the checked ones have
-- names of their own.
DROP TRIGGER IF EXISTS metrics_purge_apply;
DROP TRIGGER IF EXISTS metrics_purge_guard_typing;
DROP TRIGGER IF EXISTS metrics_purge_guard_app_switch;
DROP TRIGGER IF EXISTS metrics_purge_guard_window_switch;
DROP TRIGGER IF EXISTS metrics_purge_guard_shortcut;
DROP TRIGGER IF EXISTS metrics_purge_guard_system;
DROP TRIGGER IF EXISTS metrics_purge_guard_hotstring;
DROP TRIGGER IF EXISTS metrics_purge_guard_llm;
DROP TRIGGER IF EXISTS metrics_purge_guard_session;
DROP TRIGGER IF EXISTS metrics_purge_guard_mouse;
DROP TRIGGER IF EXISTS metrics_purge_guard_ergo;
DROP TRIGGER IF EXISTS metrics_purge_guard_window_topo;
DROP TRIGGER IF EXISTS metrics_purge_guard_av;
DROP TRIGGER IF EXISTS metrics_purge_guard_network;
DROP TRIGGER IF EXISTS metrics_purge_guard_clipboard;
DROP TRIGGER IF EXISTS metrics_purge_guard_roi;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_apply AFTER INSERT ON events_system
WHEN NEW.action = 'metrics_purge'
BEGIN
	DELETE FROM events_typing WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_app_switch WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_window_switch WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_shortcut WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_system WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END AND action <> 'metrics_purge';
	DELETE FROM events_hotstring WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_llm WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_session WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_mouse WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_ergo WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_window_topo WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_av WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_network WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_clipboard WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM events_roi WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN (SELECT utc FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) ELSE (SELECT local FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id) END;
	DELETE FROM agg_app_day WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_buckets WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_burst WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_session WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_chars_class WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_errors WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_ergo WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_layouts WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_kc_hold WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_titles WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_hourly WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_hourly_min5 WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_switches_to WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_system_day WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_chars WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_bigrams WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_trigrams WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_quadgrams WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_pentagrams WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_hexagrams WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_heptagrams WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_words WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_word_bigrams WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_shortcuts WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_shortcut_bigrams WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_keycodes WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_scancodes WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM ngram_media_keys WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM agg_app_day_media_hold WHERE date <= (SELECT day FROM metrics_purges WHERE device_id = NEW.device_id AND id = NEW.id);
	DELETE FROM view_cache;
END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_typing BEFORE INSERT ON events_typing
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_app_switch BEFORE INSERT ON events_app_switch
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_window_switch BEFORE INSERT ON events_window_switch
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_shortcut BEFORE INSERT ON events_shortcut
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_system BEFORE INSERT ON events_system
WHEN NEW.action <> 'metrics_purge' AND NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_hotstring BEFORE INSERT ON events_hotstring
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_llm BEFORE INSERT ON events_llm
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_session BEFORE INSERT ON events_session
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_mouse BEFORE INSERT ON events_mouse
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_ergo BEFORE INSERT ON events_ergo
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_window_topo BEFORE INSERT ON events_window_topo
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_av BEFORE INSERT ON events_av
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_network BEFORE INSERT ON events_network
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_clipboard BEFORE INSERT ON events_clipboard
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;

CREATE TRIGGER IF NOT EXISTS metrics_purge_timed_guard_roi BEFORE INSERT ON events_roi
WHEN NEW.ts <= CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN (SELECT max(utc) FROM metrics_purges) ELSE (SELECT max(local) FROM metrics_purges) END
BEGIN SELECT RAISE(IGNORE); END;
