--- tests/hardware/core/run_sqlite_manifest_completion.lua
--- Real SQLite refusal/recovery through public collector and projection APIs.
--- Owned software output and temporary schema obstructions only; no mocks or hardware claims.
local uv = require("luv")
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
require("core.lifecycle.engine.compat.utf8").install()
local root = assert(uv.fs_mkdtemp("/tmp/ergopti-manifest-receipt-XXXXXX"))
for _, name in ipairs({ "CONFIG", "DATA", "CACHE", "STATE" }) do
	assert(uv.os_setenv("XDG_" .. name .. "_HOME", root .. "/" .. name:lower()))
end
assert(uv.fs_mkdir(root .. "/config", 448))
local APP_FOLDER = require("core.fs.engine.app_dirs").linux.folder_name -- the application's XDG folder
assert(uv.fs_mkdir(root .. "/config/" .. APP_FOLDER, 448))
local config = assert(io.open(root .. "/config/" .. APP_FOLDER .. "/config.toml", "w"))
assert(config:write("[metrics]\nenabled = true\n") and config:close())
local Keystats = require("metrics.engine.keystats")
local Writer = require("tests.support.metrics.engine.storage.writer_rows").over(require("metrics.engine.journal.sqlite_writer"))
local Reader = require("metrics.engine.reader.sqlite_reader")
local path = root .. "/metrics.sqlite"
local checks, failures = 0, 0
local function check(name, test)
	checks = checks + 1
	local ok, err = xpcall(test, debug.traceback)
	if ok then print("PASS " .. name) else
		failures = failures + 1
		io.stderr:write("FAIL " .. name .. ": " .. tostring(err) .. "\n")
	end
end
local function chars(manifest)
	local count = 0
	for _, apps in pairs(manifest) do
		for _, entry in pairs(apps) do count = count + (entry.llm_chars or 0) end
	end
	return count
end
local function payload()
	local result, reason = Keystats.get_dashboard_payload({ include_prefetch = false })
	assert(type(result) == "table" and reason == nil, "healthy dashboard projection must acknowledge its public payload")
	assert(type(result.metrics_manifest) == "table", "healthy dashboard projection must retain its manifest")
	return result.metrics_manifest
end
Keystats.init({ sqlite_path = path, log_dir = root .. "/logs" })
assert(Keystats.is_enabled() and Writer.is_available())
check("healthy empty native projection acknowledges completion", function()
	local manifest, complete = Reader.read_manifest(path)
	assert(next(manifest) == nil and complete == true)
end)
Keystats.record_synthetic_output("owned-cache", "abc", "llm", 1000)
require("tests.support.core.sqlite_flush_native").flush(Keystats)
local date = assert(Writer.query_rows("SELECT date FROM agg_app_day LIMIT 1;"))[1]
local app = assert(Writer.query_rows("SELECT app FROM agg_app_day LIMIT 1;"))[1]
assert(Writer.upsert_errors("owned-extra", { date = date, app = app, bs_total = 7 }))
assert(Writer.upsert_session("owned-extra", { date = date, app = app, count_total = 2, durations = { 4, 5 } }))
local function cell(manifest) return manifest[date] and manifest[date][app] or {} end
local accepted = table.concat(assert(Writer.query_rows("SELECT date,app,llm_chars,llm_triggers FROM agg_app_day;")), "\n")
local revision = assert(Writer.get_revision())
check("actual accepted collector flush reaches the public dashboard", function() assert(chars(payload()) == 3) end)
for _, table_name in ipairs({ "agg_app_day", "agg_app_day_errors", "agg_app_day_session" }) do
	Keystats.clear_cache()
	assert(Writer.exec_sql("ALTER TABLE " .. table_name .. " RENAME TO owned_hidden;"))
	local partial, complete = Reader.read_manifest(path)
	local refused_payload, refusal = Keystats.get_dashboard_payload({ include_prefetch = false })
	assert(Writer.exec_sql("ALTER TABLE owned_hidden RENAME TO " .. table_name .. ";"))
	check("native refusal in " .. table_name .. " preserves the partial first return without acknowledging completion", function()
		assert(complete == false)
		assert(chars(partial) == (table_name == "agg_app_day" and 0 or 3))
		-- Categories live in the app category file, so a hidden SQLite table only
		-- degrades the manifest: the payload keeps the partial public manifest.
		assert(type(refused_payload) == "table" and refusal == nil,
			"an independently refused SQLite table retains the public partial manifest")
		assert(chars(refused_payload.metrics_manifest) == chars(partial))
	end)
	local fresh, recovered = Reader.read_manifest(path)
	local rebuilt = payload()
	check("same-revision recovery after " .. table_name .. " refusal rebuilds the public cache", function()
		assert(recovered == true and chars(fresh) == 3)
		assert(chars(rebuilt) == 3, "refused partial projection remained cached after native recovery")
		assert(cell(rebuilt).bs_total == 7 and cell(rebuilt).session_count_total == 2,
			"refused derived pass remained omitted from the recovered public cache")
		assert(Writer.get_revision() == revision)
		assert(table.concat(assert(Writer.query_rows("SELECT date,app,llm_chars,llm_triggers FROM agg_app_day;")), "\n") == accepted)
	end)
end
-- Obstruct only a manifest-derived table: category projection still needs its
-- primary table before cache lookup, even when the manifest cache is complete.
assert(Writer.exec_sql("ALTER TABLE agg_app_day_errors RENAME TO owned_hidden;"))
local cached = payload()
assert(Writer.exec_sql("ALTER TABLE owned_hidden RENAME TO agg_app_day_errors;"))
check("successful completed projection retains healthy cache reuse", function()
	assert(chars(cached) == 3 and cell(cached).bs_total == 7 and cell(cached).session_count_total == 2,
		"a completed revision cache must retain even the temporarily hidden derived table")
end)
Keystats.clear_cache()
check("explicit cache clear still rebuilds the healthy native projection", function() assert(chars(payload()) == 3) end)
check("a damaged app category file refuses the complete public dashboard", function()
	local category_path = root .. "/config/" .. APP_FOLDER .. "/" .. require("metrics.engine.apps.category_store").FILE_NAME
	local file = assert(io.open(category_path, "wb"))
	assert(file:write("{ not a category document"))
	assert(file:close())
	Keystats.clear_cache()
	local refused, reason = Keystats.get_dashboard_payload({ include_prefetch = false })
	assert(os.remove(category_path))
	assert(refused == nil and reason == "app category file unavailable",
		"a damaged category source must refuse the dashboard, never read it as empty")
end)
require("tests.support.core.sqlite_flush_native").close(Writer)
local function remove_owned(file_path)
	local stat = assert(uv.fs_lstat(file_path))
	if stat.type == "directory" then
		for name in uv.fs_scandir_next, assert(uv.fs_scandir(file_path)) do remove_owned(file_path .. "/" .. name) end
		assert(uv.fs_rmdir(file_path))
	else assert(uv.fs_unlink(file_path)) end
end
remove_owned(root)
assert(checks == 11, "all native completion and public cache controls must execute")
print(string.format("Native SQLite manifest completion: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
