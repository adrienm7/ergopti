--- tests/unit/metrics/engine/journal/test_log_manager_rebuild_sqlite.lua

--- A fresh cache is rebuilt from the ledger against a real SQLite (Python
--- bridge): every row is counted once across a day rollover, no derived table
--- keeps an old row, and a newly readable key rebuilds the totals again.
local TYPING_EVENTS = '[["h",100,{}],["i",100,{}]]'

local function typing_row(device, id, date)
 return "INSERT OR IGNORE INTO events_typing(device_id,id,ts,date,app,is_fullscreen,in_meeting,mouse_clicks,"
  .. "mouse_scrolls,mouse_distance_px,text,events_json,utc_offset_min) VALUES ('" .. device .. "'," .. id .. ",'" .. date
  .. " 10:00:00.000','" .. date .. "','Editor',0,0,0,0,0,'hi','" .. TYPING_EVENTS .. "',0);\n"
end

local function batch(from, to, rows)
 return "-- === ingest batch 2026-03-05 10:00:00.000 (offset " .. from .. " -> " .. to .. ", 1 entry(ies)) ===\n"
  .. "BEGIN TRANSACTION;\n" .. table.concat(rows) .. "COMMIT;\n"
end

local function ledger()
 return batch(0, 40, { typing_row('mine', 1, '2026-03-04') })
  .. "-- === day rollover 2026-03-04 -> 2026-03-05 ===\n"
  .. batch(0, 90, { typing_row('mine', 2, '2026-03-05'),
   "INSERT OR IGNORE INTO events_app_switch(device_id,id,ts,date,prev_app,next_app,duration_ms) VALUES "
    .. "('mine',7,'2026-03-05 10:00:01.000','2026-03-05','Editor','Mail',5000);\n" })
end

--- Puts one outdated row, dated long ago, in every derived table of the cache.
local function stale_rows(db)
 local names = {}
 for row in db:nrows("SELECT name FROM sqlite_master WHERE type='table' AND (name LIKE 'agg\\_%' ESCAPE '\\' "
  .. "OR name LIKE 'ngram\\_%' ESCAPE '\\')") do names[#names + 1] = row.name end
 for _, name in ipairs(names) do
  local columns, values = {}, {}
  for column in db:nrows("PRAGMA table_info(" .. name .. ")") do
   columns[#columns + 1] = column.name
   values[#values + 1] = column.name == 'device_id' and "'mine'" or column.name == 'date' and "'1999-01-01'" or column.name == 'media_id' and "'media.next_track'" or column.name == 'count' and '2'
    or column.type:upper():find('TEXT') and "'stale'" or '1'
  end
  assert(db:exec("INSERT OR REPLACE INTO " .. name .. "(" .. table.concat(columns, ',') .. ") VALUES ("
   .. table.concat(values, ',') .. ")") == 0, name .. ': ' .. tostring(db:errmsg()))
 end
 return names
end

--- Reads what the rebuild published, then what a rereading request does.
--- @param shared table { tables, keys } shared with the ports.
local function inspect(manager, world, db, shared)
 local function number(sql)
  local value
  for row in db:nrows(sql) do value = row.n end
  return value
 end
 local function stale()
  local n = 0
  for _, name in ipairs(shared.tables) do
   n = n + number("SELECT COUNT(*) AS n FROM " .. name .. " WHERE date='1999-01-01'")
  end
  return n
 end
 local result = { tables = #shared.tables, stale = stale(), chars = {}, errors = {} }
 for row in db:nrows("SELECT date,c FROM ngram_chars WHERE device_id='mine' AND token='h' ORDER BY date") do
  result.chars[#result.chars + 1] = row.date .. ':' .. row.c
 end
 result.switches = number("SELECT COUNT(*) AS n FROM agg_app_day_switches_to WHERE device_id='mine'")
 for _, key in ipairs({ 'next_event_id', 'today_log_offset', 'today_log_date', 'aggregate_cache_revision' }) do
  for row in db:nrows("SELECT value FROM meta WHERE key='" .. key .. "'") do result[key] = row.value end
 end
 result.pending = number("SELECT COUNT(*) AS n FROM meta WHERE key IN "
  .. "('local_ledger_replay','aggregate_recovery_progress')")
 local function reread(tried)
  assert(db:exec("INSERT OR REPLACE INTO meta(key,value) VALUES('aggregate_unread:mine','" .. tried .. "')") == 0)
  stale_rows(db)
  manager.reread_sealed()
  manager.ingest_once()
  return stale()
 end
 shared.keys = 'k1'
 result.same_keys, result.new_keys = reread('k1'), reread('k0')
 result.marks = number("SELECT COUNT(*) AS n FROM meta WHERE key='aggregate_unread:mine'")
 for _, line in ipairs(world.logs) do
  if line:match('^error') then result.errors[#result.errors + 1] = line end
 end
 return result
end

--- Reads the real files the ledger lives in; the cache itself looks new.
local function real_files(world)
 world.attributes = function(path)
  if path:find('db.sqlite', 1, true) then return nil end
  local handle = io.open(path, 'rb')
  if not handle then return nil end
  local size = handle:seek('end'); handle:close()
  return { mode = 'file', size = size }
 end
 world.read = function(path)
  local handle = io.open(path, 'rb')
  if not handle then return nil end
  local content = handle:read('*a'); handle:close()
  return content
 end
end

--- Replaces the scripted cache, walker and readers by the real ones.
local function real_ports(sqlite, shared)
 local helpers = require('tests.helpers')
 package.loaded['metrics.engine.privacy.text_cipher'] = { is_waiting = function() return false end,
  is_enabled = function() return false end, is_sealing = function() return false end,
  readable_keys = function() return shared.keys end, decrypt = function(value) return value end }
 local writer = helpers.load_with_stubs('metrics.engine.journal.sqlite_writer', { sqlite3 = sqlite })
 local open = writer.open_db
 writer.open_db = function()
  if not open() then return false end
  if not shared.tables then shared.tables = stale_rows(writer.get_db()) end
  return true
 end
 local export = helpers.load_with_stubs('metrics.engine.reader.export')
 export.sync_foreign_data_sql = function() return {} end
 export.init = function() end
 package.loaded['metrics.engine.reader.export'] = export
 local aggregator = helpers.load_with_stubs('metrics.engine.aggregator.aggregator', { sqlite3 = sqlite })
 package.loaded['metrics.engine.aggregator.aggregator'] = aggregator
end

local function child()
 local temporary = assert(arg[2])
 local driver = assert(arg[0]:match('^(.*)/tests/unit/'))
 local shared_dir = driver .. '/../_shared'
 package.path = driver .. '/?.lua;' .. driver .. '/?/init.lua;' .. shared_dir .. '/?.lua;' .. shared_dir
  .. '/?/init.lua;' .. package.path
 local json = require('core.text.engine.json')
 local function request(message)
  message.kind = 'request'
  assert(io.stdout:write(json.encode(message) .. '\n')); assert(io.stdout:flush())
  return assert(json.decode(assert(io.stdin:read('*l'))))
 end
 local sqlite = require('tests.support.keystats.rebuild_sqlite_bridge').new(request)
 local with_manager = require('tests.unit.metrics.engine.journal.manager_fixture')
 local World = require('tests.support.metrics.log_manager_recovery_world')
 local device_dir = temporary .. '/metrics/by_device/mine'
 assert(os.execute("mkdir -p '" .. device_dir .. "' '" .. temporary .. "/cache/mine'"))
 local file = assert(io.open(device_dir .. '/data.sql', 'wb')); assert(file:write(ledger())); assert(file:close())
 local result, shared = nil, { keys = '' }
 with_manager(function(manager, world)
  local writer = package.loaded['metrics.engine.journal.sqlite_writer']
  result = inspect(manager, world, assert(writer.get_db()), shared)
  assert(writer.close_db())
 end, function(world, state)
  state.LOG_DIR, state.CACHE_DIR = temporary .. '/metrics', temporary .. '/cache'
  world.devices = { 'mine' }
  world.files[state.LOG_DIR .. '/by_device/mine/device.json'] = require('hs.json').encode({ device_id = 'mine',
   host_signature = 'HOST-UUID-1234', name = 'Mac', os = 'darwin', os_version = '1', created_at = '2026-01-01',
   schema_version = 1 })
  World.record_logs(world)
  real_files(world)
  world.hs = { sqlite3 = sqlite }
  real_ports(sqlite, shared)
 end)
 result.kind = 'done'
 print(json.encode(result))
end
if arg and arg[0] and arg[0]:match('test_log_manager_rebuild_sqlite%.lua$') then child(); return end

local helpers = require('tests.helpers')
local quote = require('core.text.engine.utils_core').shell_quote
local source = assert(debug.getinfo(1, 'S').source):gsub('^@', '')
helpers.describe('a fresh cache rebuilt from the ledger on real SQLite', function()
 helpers.it('counts each row once, replaces every derived table and rereads for a new key', function()
  local script = [[
import importlib.util,sys,tempfile
from pathlib import Path
root=Path(sys.argv[1]).resolve()
spec=importlib.util.spec_from_file_location('rebuild_bridge',root/'tests/support/keystats/rebuild_sqlite_bridge.py')
bridge=importlib.util.module_from_spec(spec);spec.loader.exec_module(bridge)
with tempfile.TemporaryDirectory(prefix='rebuild-ledger-') as tmp:
 r=bridge.run_fixture(sys.argv[2],Path(sys.argv[3]).resolve(),root,tmp)
 assert r['errors'] in ([],{}),r
 assert r['tables']>20 and r['stale']==0,('every derived table is replaced',r)
 assert r['chars']==['2026-03-04:1','2026-03-05:1'],('each key counted once on its day',r)
 assert r['switches']==1,r
 assert r['next_event_id']=='8' and r['today_log_offset']=='90' and r['today_log_date']=='2026-03-05',r
 assert r['aggregate_cache_revision']=='6' and r['pending']==0,r
 assert r['same_keys']==r['tables'],('the same keys rebuild nothing',r)
 assert r['new_keys']==0 and r['marks']==0,('a new key rebuilds the totals',r)
print('PASS')
]]
  local lua = os.getenv('LUA') or arg[-1]
  local command = 'python3 -c ' .. quote(script) .. ' ' .. quote(helpers.driver_root())
   .. ' ' .. quote(lua) .. ' ' .. quote(source) .. ' 2>&1'
  local pipe = assert(io.popen(command, 'r')); local output = pipe:read('*a'); local ok = pipe:close()
  helpers.assert_eq(ok, true, output); helpers.assert_eq(output, 'PASS\n')
 end)
end)
