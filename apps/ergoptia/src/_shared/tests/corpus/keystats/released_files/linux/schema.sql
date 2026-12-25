CREATE TABLE meta (
	key   TEXT PRIMARY KEY,
	value TEXT NOT NULL
);
CREATE TABLE devices (
	device_id                  TEXT PRIMARY KEY,
	name                       TEXT NOT NULL,
	os                         TEXT NOT NULL CHECK (os IN ('darwin','windows','linux')),
	os_version                 TEXT,
	host_signature             TEXT NOT NULL,
	created_at                 TEXT NOT NULL,
	updated_at                 TEXT NOT NULL,
	-- Watermark of the data.sql file under by_device/<device_id>/ that the
	-- LOCAL db.sqlite has already ingested. Tracked per device because the
	-- local sqlite cumulates events from every device's data.sql.
	imported_data_sql_size     INTEGER NOT NULL DEFAULT 0,
	imported_data_sql_sha256   TEXT
);
CREATE TABLE events_typing (
	device_id          TEXT NOT NULL,
	id                 INTEGER NOT NULL,
	ts                 TEXT NOT NULL,                 -- "YYYY-MM-DD HH:MM:SS.mmm"
	date               TEXT NOT NULL,                 -- "YYYY-MM-DD" (denormalized for fast filtering)
	app                TEXT NOT NULL,
	app_category       TEXT,
	title              TEXT,
	url                TEXT,
	field_role         TEXT,
	layout             TEXT,
	document_path      TEXT,
	is_fullscreen      INTEGER NOT NULL,
	in_meeting         INTEGER NOT NULL,
	mouse_clicks       INTEGER NOT NULL,
	mouse_scrolls      INTEGER NOT NULL,
	mouse_distance_px  INTEGER NOT NULL,
	pause_before_ms    INTEGER,
	battery_level      INTEGER,
	audio_volume       REAL,
	wpm                REAL,
	text               TEXT NOT NULL,
	rich_text          TEXT,
	events_json        TEXT NOT NULL,                 -- compact JSON of the per-keystroke array
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_typing_date_app    ON events_typing(date, app);
CREATE INDEX idx_events_typing_device_date ON events_typing(device_id, date);
CREATE INDEX idx_events_typing_device_ts_id ON events_typing(device_id, ts, id);
CREATE TABLE events_app_switch (
	device_id   TEXT NOT NULL,
	id          INTEGER NOT NULL,
	ts          TEXT NOT NULL,
	date        TEXT NOT NULL,
	prev_app    TEXT,
	next_app    TEXT,
	duration_ms INTEGER NOT NULL,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_app_switch_date ON events_app_switch(date);
CREATE TABLE events_window_switch (
	device_id   TEXT NOT NULL,
	id          INTEGER NOT NULL,
	ts          TEXT NOT NULL,
	date        TEXT NOT NULL,
	app         TEXT NOT NULL,
	prev_title  TEXT,
	next_title  TEXT,
	duration_ms INTEGER NOT NULL,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE TABLE events_shortcut (
	device_id TEXT NOT NULL,
	id        INTEGER NOT NULL,
	ts        TEXT NOT NULL,
	date      TEXT NOT NULL,
	app       TEXT NOT NULL,
	key       TEXT NOT NULL,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_shortcut_date_app ON events_shortcut(date, app);
CREATE TABLE events_system (
	device_id     TEXT NOT NULL,
	id            INTEGER NOT NULL,
	ts            TEXT NOT NULL,
	date          TEXT NOT NULL,
	action        TEXT NOT NULL,                     -- sleep|wake|lock|unlock|wifi_change|power_change|audio_change|space_change|system_load
	metadata_json TEXT,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_system_date_action ON events_system(date, action);
CREATE TABLE events_hotstring (
	device_id        TEXT NOT NULL,
	id               INTEGER NOT NULL,
	ts               TEXT NOT NULL,
	date             TEXT NOT NULL,
	app              TEXT NOT NULL,
	kind             TEXT NOT NULL CHECK (kind IN ('fired','suggested','dismissed','hotstring_near_miss','manual_typed_known_trigger')),
	trigger          TEXT NOT NULL,
	replacement      TEXT NOT NULL,
	h_type           TEXT,
	net_saved_chars  INTEGER,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_hotstring_date_kind ON events_hotstring(date, kind);
CREATE TABLE events_llm (
	device_id            TEXT NOT NULL,
	id                   INTEGER NOT NULL,
	ts                   TEXT NOT NULL,
	date                 TEXT NOT NULL,
	app                  TEXT NOT NULL,
	kind                 TEXT NOT NULL CHECK (kind IN ('generation','suggested','dismissed','accepted')),
	context              TEXT,
	predictions_json     TEXT,
	prediction           TEXT,
	all_predictions_json TEXT,
	chosen_index         INTEGER,
	deletes              INTEGER,
	deleted_text         TEXT,
	net_saved_chars      INTEGER,
	count                INTEGER,
	prompt_tokens        INTEGER,
	completion_tokens    INTEGER,
	total_tokens         INTEGER,
	est_cost_usd         REAL,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_llm_date_kind ON events_llm(date, kind);
CREATE TABLE events_session (
	device_id   TEXT NOT NULL,
	id          INTEGER NOT NULL,
	ts          TEXT NOT NULL,
	date        TEXT NOT NULL,
	kind        TEXT NOT NULL CHECK (kind IN ('session_start','session_end','idle_start','idle_end')),
	duration_ms INTEGER,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE TABLE events_mouse (
	device_id   TEXT NOT NULL,
	id          INTEGER NOT NULL,
	ts          TEXT NOT NULL,
	date        TEXT NOT NULL,
	kind        TEXT NOT NULL,
	app         TEXT NOT NULL,
	meta_json   TEXT,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_mouse_date ON events_mouse(date);
CREATE TABLE events_ergo (
	device_id   TEXT NOT NULL,
	id          INTEGER NOT NULL,
	ts          TEXT NOT NULL,
	date        TEXT NOT NULL,
	kind        TEXT NOT NULL,
	app         TEXT NOT NULL,
	meta_json   TEXT,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_ergo_date ON events_ergo(date);
CREATE TABLE events_window_topo (
	device_id   TEXT NOT NULL,
	id          INTEGER NOT NULL,
	ts          TEXT NOT NULL,
	date        TEXT NOT NULL,
	kind        TEXT NOT NULL,
	app         TEXT NOT NULL,
	meta_json   TEXT,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_window_topo_date ON events_window_topo(date);
CREATE TABLE events_av (
	device_id   TEXT NOT NULL,
	id          INTEGER NOT NULL,
	ts          TEXT NOT NULL,
	date        TEXT NOT NULL,
	kind        TEXT NOT NULL,
	app         TEXT NOT NULL,
	meta_json   TEXT,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_av_date ON events_av(date);
CREATE TABLE events_network (
	device_id   TEXT NOT NULL,
	id          INTEGER NOT NULL,
	ts          TEXT NOT NULL,
	date        TEXT NOT NULL,
	kind        TEXT NOT NULL,
	app         TEXT NOT NULL,
	meta_json   TEXT,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_network_date ON events_network(date);
CREATE TABLE events_clipboard (
	device_id   TEXT NOT NULL,
	id          INTEGER NOT NULL,
	ts          TEXT NOT NULL,
	date        TEXT NOT NULL,
	kind        TEXT NOT NULL,
	app         TEXT NOT NULL,
	meta_json   TEXT,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_clipboard_date ON events_clipboard(date);
CREATE TABLE events_roi (
	device_id   TEXT NOT NULL,
	id          INTEGER NOT NULL,
	ts          TEXT NOT NULL,
	date        TEXT NOT NULL,
	kind        TEXT NOT NULL,
	app         TEXT NOT NULL,
	meta_json   TEXT,
	utc_offset_min INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499)),
	PRIMARY KEY (device_id, id)
);
CREATE INDEX idx_events_roi_date ON events_roi(date);
CREATE TABLE agg_app_day (
	device_id      TEXT NOT NULL,
	date           TEXT NOT NULL,
	app            TEXT NOT NULL,
	chars          INTEGER NOT NULL DEFAULT 0,
	pauses         INTEGER NOT NULL DEFAULT 0,
	time_ms        INTEGER NOT NULL DEFAULT 0,
	think_time_ms  INTEGER NOT NULL DEFAULT 0,
	hs_chars       INTEGER NOT NULL DEFAULT 0,
	llm_chars      INTEGER NOT NULL DEFAULT 0,
	hs_triggers    INTEGER NOT NULL DEFAULT 0,
	llm_triggers   INTEGER NOT NULL DEFAULT 0,
	hs_suggested   INTEGER NOT NULL DEFAULT 0,
	llm_suggested  INTEGER NOT NULL DEFAULT 0,
	hs_input_chars INTEGER NOT NULL DEFAULT 0,
	llm_input_chars INTEGER NOT NULL DEFAULT 0,
	app_time_ms    INTEGER NOT NULL DEFAULT 0,
	category       TEXT,
	PRIMARY KEY (device_id, date, app)
);
CREATE INDEX idx_agg_app_day_date ON agg_app_day(date);
CREATE INDEX idx_agg_app_day_app  ON agg_app_day(app);
CREATE TABLE agg_app_day_buckets (
	device_id          TEXT NOT NULL,
	date               TEXT NOT NULL,
	app                TEXT NOT NULL,
	bucket_ms          INTEGER NOT NULL,             -- 1000 / 2000 / 3000 / 5000 / 10000 / 20000 / 30000 / 60000
	time_sum           INTEGER NOT NULL DEFAULT 0,
	credited           INTEGER NOT NULL DEFAULT 0,
	hs_input_time_sum  INTEGER NOT NULL DEFAULT 0,
	hs_input_credited  INTEGER NOT NULL DEFAULT 0,
	llm_input_time_sum INTEGER NOT NULL DEFAULT 0,
	llm_input_credited INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app, bucket_ms)
);
CREATE TABLE agg_app_day_burst (
	device_id              TEXT NOT NULL,
	date                   TEXT NOT NULL,
	app                    TEXT NOT NULL,
	count_total            INTEGER NOT NULL DEFAULT 0,
	max_cpm                REAL NOT NULL DEFAULT 0,
	max_chars              INTEGER NOT NULL DEFAULT 0,
	length_buckets_json    TEXT NOT NULL DEFAULT '{}',
	inter_delay_count      INTEGER NOT NULL DEFAULT 0,
	inter_delay_sum        INTEGER NOT NULL DEFAULT 0,
	inter_delay_sumsq      INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app)
);
CREATE TABLE agg_app_day_session (
	device_id        TEXT NOT NULL,
	date             TEXT NOT NULL,
	app              TEXT NOT NULL,
	count_total      INTEGER NOT NULL DEFAULT 0,
	longest_ms       INTEGER NOT NULL DEFAULT 0,
	longest_chars    INTEGER NOT NULL DEFAULT 0,
	total_active_ms  INTEGER NOT NULL DEFAULT 0,
	durations_json   TEXT NOT NULL DEFAULT '[]',     -- last 100 sessions
	PRIMARY KEY (device_id, date, app)
);
CREATE TABLE agg_app_day_chars_class (
	device_id       TEXT NOT NULL,
	date            TEXT NOT NULL,
	app             TEXT NOT NULL,
	letter          INTEGER NOT NULL DEFAULT 0,
	digit           INTEGER NOT NULL DEFAULT 0,
	punct           INTEGER NOT NULL DEFAULT 0,
	space           INTEGER NOT NULL DEFAULT 0,
	other           INTEGER NOT NULL DEFAULT 0,
	first_typed_min TEXT,                            -- "HH:MM"
	last_typed_min  TEXT,
	PRIMARY KEY (device_id, date, app)
);
CREATE TABLE agg_app_day_errors (
	device_id           TEXT NOT NULL,
	date                TEXT NOT NULL,
	app                 TEXT NOT NULL,
	bs_total            INTEGER NOT NULL DEFAULT 0,
	cascade_count       INTEGER NOT NULL DEFAULT 0,
	cascade_max_len     INTEGER NOT NULL DEFAULT 0,
	recovery_sum_ms     INTEGER NOT NULL DEFAULT 0,
	recovery_count      INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app)
);
CREATE TABLE agg_app_day_ergo (
	device_id                 TEXT NOT NULL,
	date                      TEXT NOT NULL,
	app                       TEXT NOT NULL,
	same_finger_streak_max    INTEGER NOT NULL DEFAULT 0,
	same_hand_streak_max      INTEGER NOT NULL DEFAULT 0,
	auto_repeat_count         INTEGER NOT NULL DEFAULT 0,
	focus_to_first_key_sum_ms INTEGER NOT NULL DEFAULT 0,
	focus_to_first_key_count  INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app)
);
CREATE TABLE agg_app_day_layouts (
	device_id TEXT NOT NULL,
	date      TEXT NOT NULL,
	app       TEXT NOT NULL,
	layout    TEXT NOT NULL,
	count     INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app, layout)
);
CREATE TABLE agg_app_day_kc_hold (
	device_id  TEXT NOT NULL,
	date       TEXT NOT NULL,
	app        TEXT NOT NULL,
	keycode    INTEGER NOT NULL,
	sum_ms     INTEGER NOT NULL DEFAULT 0,
	count      INTEGER NOT NULL DEFAULT 0,
	max_ms     INTEGER NOT NULL DEFAULT 0,
	tap_count  INTEGER NOT NULL DEFAULT 0,
	hold_count INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app, keycode)
);
CREATE INDEX idx_agg_app_day_kc_hold_keycode ON agg_app_day_kc_hold(keycode);
CREATE TABLE agg_app_day_titles (
	device_id TEXT NOT NULL,
	date      TEXT NOT NULL,
	app       TEXT NOT NULL,
	title     TEXT NOT NULL,
	c         INTEGER NOT NULL DEFAULT 0,
	ms        INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app, title)
);
CREATE TABLE agg_app_day_hourly (
	device_id      TEXT NOT NULL,
	date           TEXT NOT NULL,
	app            TEXT NOT NULL,
	hour           TEXT NOT NULL,                    -- "00".."23"
	c              INTEGER NOT NULL DEFAULT 0,
	e              INTEGER NOT NULL DEFAULT 0,
	em             INTEGER NOT NULL DEFAULT 0,
	es             INTEGER NOT NULL DEFAULT 0,
	e_buckets_json TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (device_id, date, app, hour)
);
CREATE TABLE agg_app_day_hourly_min5 (
	device_id      TEXT NOT NULL,
	date           TEXT NOT NULL,
	app            TEXT NOT NULL,
	slot           TEXT NOT NULL,                    -- "HH:MM" 5-min step
	c              INTEGER NOT NULL DEFAULT 0,
	e              INTEGER NOT NULL DEFAULT 0,
	es             INTEGER NOT NULL DEFAULT 0,
	e_buckets_json TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (device_id, date, app, slot)
);
CREATE TABLE agg_app_day_switches_to (
	device_id TEXT NOT NULL,
	date      TEXT NOT NULL,
	app_from  TEXT NOT NULL,
	app_to    TEXT NOT NULL,
	count     INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app_from, app_to)
);
CREATE TABLE agg_system_day (
	device_id        TEXT NOT NULL,
	date             TEXT NOT NULL,
	wifi_changes     INTEGER NOT NULL DEFAULT 0,
	space_switches  INTEGER NOT NULL DEFAULT 0,
	battery_sum      INTEGER,
	battery_count    INTEGER,
	battery_min      INTEGER,
	battery_max      INTEGER,
	audio_muted_ms   INTEGER NOT NULL DEFAULT 0,
	locked_ms        INTEGER NOT NULL DEFAULT 0,
	sleep_ms         INTEGER NOT NULL DEFAULT 0,
	awake_ms         INTEGER NOT NULL DEFAULT 0,
	passive_count    INTEGER NOT NULL DEFAULT 0,
	night_wake_count INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date)
);
CREATE TABLE ngram_chars (
	device_id TEXT NOT NULL,
	date      TEXT NOT NULL,
	app       TEXT NOT NULL,
	token     TEXT NOT NULL,
	c         INTEGER NOT NULL DEFAULT 0,
	td        INTEGER NOT NULL DEFAULT 0,
	cd        INTEGER NOT NULL DEFAULT 0,
	e         INTEGER NOT NULL DEFAULT 0,
	esrc_json TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (device_id, date, app, token)
);
CREATE INDEX idx_ngram_chars_date_count ON ngram_chars(date, c DESC);
CREATE TABLE ngram_bigrams (
	device_id TEXT NOT NULL, date TEXT NOT NULL, app TEXT NOT NULL,
	token TEXT NOT NULL,
	c INTEGER NOT NULL DEFAULT 0,
	td INTEGER NOT NULL DEFAULT 0,
	cd INTEGER NOT NULL DEFAULT 0,
	e INTEGER NOT NULL DEFAULT 0,
	esrc_json TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (device_id, date, app, token)
);
CREATE INDEX idx_ngram_bigrams_date_count ON ngram_bigrams(date, c DESC);
CREATE TABLE ngram_trigrams (
	device_id TEXT NOT NULL, date TEXT NOT NULL, app TEXT NOT NULL,
	token TEXT NOT NULL,
	c INTEGER NOT NULL DEFAULT 0,
	td INTEGER NOT NULL DEFAULT 0,
	cd INTEGER NOT NULL DEFAULT 0,
	e INTEGER NOT NULL DEFAULT 0,
	esrc_json TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (device_id, date, app, token)
);
CREATE INDEX idx_ngram_trigrams_date_count ON ngram_trigrams(date, c DESC);
CREATE TABLE ngram_quadgrams (
	device_id TEXT NOT NULL, date TEXT NOT NULL, app TEXT NOT NULL,
	token TEXT NOT NULL,
	c INTEGER NOT NULL DEFAULT 0,
	td INTEGER NOT NULL DEFAULT 0,
	cd INTEGER NOT NULL DEFAULT 0,
	e INTEGER NOT NULL DEFAULT 0,
	esrc_json TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (device_id, date, app, token)
);
CREATE INDEX idx_ngram_quadgrams_date_count ON ngram_quadgrams(date, c DESC);
CREATE TABLE ngram_pentagrams (
	device_id TEXT NOT NULL, date TEXT NOT NULL, app TEXT NOT NULL,
	token TEXT NOT NULL,
	c INTEGER NOT NULL DEFAULT 0,
	td INTEGER NOT NULL DEFAULT 0,
	cd INTEGER NOT NULL DEFAULT 0,
	e INTEGER NOT NULL DEFAULT 0,
	esrc_json TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (device_id, date, app, token)
);
CREATE INDEX idx_ngram_pentagrams_date_count ON ngram_pentagrams(date, c DESC);
CREATE TABLE ngram_hexagrams (
	device_id TEXT NOT NULL, date TEXT NOT NULL, app TEXT NOT NULL,
	token TEXT NOT NULL,
	c INTEGER NOT NULL DEFAULT 0,
	td INTEGER NOT NULL DEFAULT 0,
	cd INTEGER NOT NULL DEFAULT 0,
	e INTEGER NOT NULL DEFAULT 0,
	esrc_json TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (device_id, date, app, token)
);
CREATE INDEX idx_ngram_hexagrams_date_count ON ngram_hexagrams(date, c DESC);
CREATE TABLE ngram_heptagrams (
	device_id TEXT NOT NULL, date TEXT NOT NULL, app TEXT NOT NULL,
	token TEXT NOT NULL,
	c INTEGER NOT NULL DEFAULT 0,
	td INTEGER NOT NULL DEFAULT 0,
	cd INTEGER NOT NULL DEFAULT 0,
	e INTEGER NOT NULL DEFAULT 0,
	esrc_json TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (device_id, date, app, token)
);
CREATE INDEX idx_ngram_heptagrams_date_count ON ngram_heptagrams(date, c DESC);
CREATE TABLE ngram_words (
	device_id TEXT NOT NULL, date TEXT NOT NULL, app TEXT NOT NULL,
	token TEXT NOT NULL,
	c INTEGER NOT NULL DEFAULT 0,
	td INTEGER NOT NULL DEFAULT 0,
	cd INTEGER NOT NULL DEFAULT 0,
	e INTEGER NOT NULL DEFAULT 0,
	esrc_json TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (device_id, date, app, token)
);
CREATE INDEX idx_ngram_words_date_count ON ngram_words(date, c DESC);
CREATE TABLE ngram_word_bigrams (
	device_id TEXT NOT NULL, date TEXT NOT NULL, app TEXT NOT NULL,
	token TEXT NOT NULL,
	c INTEGER NOT NULL DEFAULT 0,
	td INTEGER NOT NULL DEFAULT 0,
	cd INTEGER NOT NULL DEFAULT 0,
	e INTEGER NOT NULL DEFAULT 0,
	esrc_json TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (device_id, date, app, token)
);
CREATE INDEX idx_ngram_word_bigrams_date_count ON ngram_word_bigrams(date, c DESC);
CREATE TABLE ngram_shortcuts (
	device_id TEXT NOT NULL,
	date      TEXT NOT NULL,
	app       TEXT NOT NULL,
	token     TEXT NOT NULL,
	c         INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app, token)
);
CREATE TABLE ngram_shortcut_bigrams (
	device_id TEXT NOT NULL,
	date      TEXT NOT NULL,
	app       TEXT NOT NULL,
	token     TEXT NOT NULL,
	c         INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app, token)
);
CREATE TABLE ngram_keycodes (
	device_id TEXT NOT NULL,
	date      TEXT NOT NULL,
	app       TEXT NOT NULL,
	keycode   INTEGER NOT NULL,
	c         INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app, keycode)
);
CREATE TABLE ngram_scancodes (
	device_id TEXT NOT NULL,
	date      TEXT NOT NULL,
	app       TEXT NOT NULL,
	scancode  INTEGER NOT NULL,
	c         INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, date, app, scancode)
);
CREATE TABLE view_cache (
	cache_key        TEXT PRIMARY KEY,
	computed_at      TEXT NOT NULL,
	data_json        TEXT NOT NULL,
	depends_on_today INTEGER NOT NULL DEFAULT 0,
	size_bytes       INTEGER NOT NULL,
	rev              INTEGER NOT NULL                -- snapshot of meta.rev at compute time
);
CREATE INDEX idx_view_cache_today ON view_cache(depends_on_today);
CREATE INDEX idx_view_cache_size  ON view_cache(size_bytes DESC);
CREATE TABLE ngram_media_keys (
    device_id TEXT NOT NULL,
    date TEXT NOT NULL,
    app TEXT NOT NULL,
    media_id TEXT NOT NULL CHECK (media_id IN (
        'media.play_pause', 'media.next_track', 'media.previous_track',
        'media.brightness_up', 'media.brightness_down')),
    c INTEGER NOT NULL CHECK (typeof(c) = 'integer' AND c BETWEEN 1 AND 9007199254740991),
    PRIMARY KEY (device_id, date, app, media_id)
);
CREATE TABLE agg_app_day_media_hold (
    device_id TEXT NOT NULL,
    date TEXT NOT NULL,
    app TEXT NOT NULL,
    media_id TEXT NOT NULL CHECK (media_id IN (
        'media.play_pause', 'media.next_track', 'media.previous_track',
        'media.brightness_up', 'media.brightness_down')),
    sum_ms INTEGER NOT NULL CHECK (typeof(sum_ms) = 'integer' AND sum_ms BETWEEN 0 AND 9007199254740991),
    count INTEGER NOT NULL CHECK (typeof(count) = 'integer' AND count BETWEEN 1 AND 9007199254740991),
    max_ms INTEGER NOT NULL CHECK (typeof(max_ms) = 'integer' AND max_ms BETWEEN 0 AND 9223372036854),
    tap_count INTEGER NOT NULL CHECK (typeof(tap_count) = 'integer' AND tap_count BETWEEN 0 AND 9007199254740991),
    hold_count INTEGER NOT NULL CHECK (typeof(hold_count) = 'integer' AND hold_count BETWEEN 0 AND 9007199254740991),
    CHECK (tap_count + hold_count = count AND sum_ms >= max_ms),
    PRIMARY KEY (device_id, date, app, media_id)
);
CREATE INDEX idx_events_system_action_ts ON events_system(action, ts);
CREATE TRIGGER metrics_purge_apply AFTER INSERT ON events_system
WHEN NEW.action = 'metrics_purge'
BEGIN
	DELETE FROM events_typing WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_app_switch WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_window_switch WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_shortcut WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_system WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END AND action <> 'metrics_purge';
	DELETE FROM events_hotstring WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_llm WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_session WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_mouse WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_ergo WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_window_topo WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_av WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_network WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_clipboard WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM events_roi WHERE ts <= CASE WHEN utc_offset_min IS NOT NULL OR device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN json_extract(NEW.metadata_json, '$.utc') ELSE CASE WHEN NEW.utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', NEW.ts, printf('%+d minutes', NEW.utc_offset_min)) ELSE NEW.ts END END;
	DELETE FROM agg_app_day WHERE date <= NEW.date;
	DELETE FROM agg_app_day_buckets WHERE date <= NEW.date;
	DELETE FROM agg_app_day_burst WHERE date <= NEW.date;
	DELETE FROM agg_app_day_session WHERE date <= NEW.date;
	DELETE FROM agg_app_day_chars_class WHERE date <= NEW.date;
	DELETE FROM agg_app_day_errors WHERE date <= NEW.date;
	DELETE FROM agg_app_day_ergo WHERE date <= NEW.date;
	DELETE FROM agg_app_day_layouts WHERE date <= NEW.date;
	DELETE FROM agg_app_day_kc_hold WHERE date <= NEW.date;
	DELETE FROM agg_app_day_titles WHERE date <= NEW.date;
	DELETE FROM agg_app_day_hourly WHERE date <= NEW.date;
	DELETE FROM agg_app_day_hourly_min5 WHERE date <= NEW.date;
	DELETE FROM agg_app_day_switches_to WHERE date <= NEW.date;
	DELETE FROM agg_system_day WHERE date <= NEW.date;
	DELETE FROM ngram_chars WHERE date <= NEW.date;
	DELETE FROM ngram_bigrams WHERE date <= NEW.date;
	DELETE FROM ngram_trigrams WHERE date <= NEW.date;
	DELETE FROM ngram_quadgrams WHERE date <= NEW.date;
	DELETE FROM ngram_pentagrams WHERE date <= NEW.date;
	DELETE FROM ngram_hexagrams WHERE date <= NEW.date;
	DELETE FROM ngram_heptagrams WHERE date <= NEW.date;
	DELETE FROM ngram_words WHERE date <= NEW.date;
	DELETE FROM ngram_word_bigrams WHERE date <= NEW.date;
	DELETE FROM ngram_shortcuts WHERE date <= NEW.date;
	DELETE FROM ngram_shortcut_bigrams WHERE date <= NEW.date;
	DELETE FROM ngram_keycodes WHERE date <= NEW.date;
	DELETE FROM ngram_scancodes WHERE date <= NEW.date;
	DELETE FROM ngram_media_keys WHERE date <= NEW.date;
	DELETE FROM agg_app_day_media_hold WHERE date <= NEW.date;
	DELETE FROM view_cache;
END;
CREATE TRIGGER metrics_purge_guard_typing BEFORE INSERT ON events_typing
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_app_switch BEFORE INSERT ON events_app_switch
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_window_switch BEFORE INSERT ON events_window_switch
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_shortcut BEFORE INSERT ON events_shortcut
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_system BEFORE INSERT ON events_system
WHEN NEW.action <> 'metrics_purge' AND NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_hotstring BEFORE INSERT ON events_hotstring
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_llm BEFORE INSERT ON events_llm
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_session BEFORE INSERT ON events_session
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_mouse BEFORE INSERT ON events_mouse
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_ergo BEFORE INSERT ON events_ergo
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_window_topo BEFORE INSERT ON events_window_topo
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_av BEFORE INSERT ON events_av
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_network BEFORE INSERT ON events_network
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_clipboard BEFORE INSERT ON events_clipboard
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
CREATE TRIGGER metrics_purge_guard_roi BEFORE INSERT ON events_roi
WHEN NEW.ts <= (SELECT max(CASE WHEN NEW.utc_offset_min IS NOT NULL OR (SELECT os FROM devices WHERE device_id = NEW.device_id) = 'linux' THEN json_extract(metadata_json, '$.utc') ELSE CASE WHEN utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', ts, printf('%+d minutes', utc_offset_min)) ELSE ts END END) FROM events_system WHERE action = 'metrics_purge')
BEGIN SELECT RAISE(IGNORE); END;
