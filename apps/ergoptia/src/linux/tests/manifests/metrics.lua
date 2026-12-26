--- tests/manifests/metrics.lua

--- ==============================================================================
--- MODULE: Linux Metrics Test Modules
--- DESCRIPTION:
--- The statistics tests of this area list (tests/manifests/area_lists.lua).
--- ==============================================================================

return {
	"tests.unit.metrics.engine.core.test_calendar_clocks",
	"tests.unit.metrics.engine.core.test_collector_session",
	"tests.unit.metrics.engine.privacy.test_left_files",
	"tests.unit.metrics.engine.privacy.test_metrics_off_writes_nothing",
	"tests.unit.metrics.engine.privacy.test_purge_imported",
	"tests.unit.metrics.engine.privacy.test_purge_unwritten",
	"tests.unit.metrics.engine.storage.test_ledger_publication_steps",
	"tests.unit.metrics.engine.storage.test_ledger_refused_write",
	"tests.unit.metrics.engine.storage.test_sqlite_child_exchange",
	"tests.unit.metrics.engine.storage.test_sqlite_child_host",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_admission",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_aggregates",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_counters",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_faults",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_flush",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_flush_receipts",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_interrupted_first_start",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_media",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_meta",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_migrations",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_open",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_raw_rows",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_refused_writes",
	"tests.unit.metrics.engine.storage.test_sqlite_writer_upgrades",
	"tests.unit.metrics.ui.test_purge_page",
}
