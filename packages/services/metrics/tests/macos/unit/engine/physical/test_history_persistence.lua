--- tests/unit/metrics/engine/physical/test_history_persistence.lua

--- Actual permission writers and persistence; native endpoints are explicit software models.
local function child()
-- tools/diagnostics/hs274-persistence.lua
-- Production Mac persistence/rebuild with actual SQLite and adapted native ports.
local root, temporary, source_root = assert(arg[1]), assert(arg[2]), assert(arg[3])
local driver = source_root .. "/apps/ergoptia/src/macos"
local shared = root .. "/apps/ergoptia/src/common"
package.path = driver .. "/?.lua;" .. driver .. "/?/init.lua;"
	.. root .. "/apps/ergoptia/src/macos/?.lua;" .. shared .. "/?.lua;" .. shared .. "/?/init.lua;" .. package.path
local json = require("core.text.engine.json")
local function request(message)
	message.kind = "request"
	assert(io.stdout:write(json.encode(message) .. "\n")); assert(io.stdout:flush())
	local line = assert(io.stdin:read("*l"), "SQLite parent did not return a receipt")
	return assert(json.decode(line))
end
local sqlite = { OK = 0, DONE = 101 }
-- The aggregate rebuild publishes through a private backup snapshot.
sqlite.backup_init = require("tests.support.keystats.rebuild_sqlite_bridge").backup_init(request)
function sqlite.open(path)
	local opened = request({ op = "open", path = path })
	assert(opened.ok, opened.error)
	local identity, detail = opened.value, ""
	local database = { _bridge_id = identity }
	local function call(operation, sql, values)
		local result = request({ op = operation, connection = identity, sql = sql, values = values })
		if not result.ok then detail = result.error; return nil end
		return result.value
	end
	function database:exec(sql) return call("exec", sql) or 1 end
	function database:errmsg() return detail end
	function database:close() return call("close") end
	function database:nrows(sql)
		local rows = assert(call("rows", sql), detail)
		-- SQL NULL crosses the bridge as JSON null, which the legacy decoder turns
		-- into a table; lsqlite3 returns nil, so the bridge does too (as the cold
		-- rollover bridge does). A NULL next_app is how a closed interval persists.
		for _, row in ipairs(rows) do
			for key, value in pairs(row) do if type(value) == "table" then row[key] = nil end end
		end
		local index = 0
		return function() index = index + 1; return rows[index] end
	end
	function database:prepare(sql)
		local values
		return { bind_values = function(_, ...)
			values = { ... }
			return sqlite.OK
		end,
			step = function() assert(call("bound", sql, values), detail); return sqlite.DONE end,
			finalize = function() return sqlite.OK end }
	end
	return database
end
local logs = {}
local logger = {}
for _, method in ipairs({ "trace", "debug", "info", "warn", "start", "done", "success" }) do
	logger[method] = function() end
end
function logger.error(_, message, ...) logs[#logs + 1] = string.format(message, ...) end
function logger.pcall(_, callback, ...) return pcall(callback, ...) end
local fs = {}
function fs.attributes(path, attribute)
	local response = request({ op = "stat", path = path })
	assert(response.ok, response.error)
	local stat = response.value
	if stat == false then return nil end
	local native = assert(require("lfs").attributes(path))
	local result = { mode = stat.type, size = stat.size, dev = native.dev, ino = native.ino }
	return attribute and result[attribute] or result
end
function fs.dir(path)
	local response = request({ op = "directory", path = path })
	assert(response.ok, response.error)
	local scan = { rows = response.value, index = 0 }
	return function(state) state.index = state.index + 1; return state.rows[state.index] end, scan
end
local function read(path)
	local file = io.open(path, "r")
	if not file then return nil end
	local body = file:read("*a"); file:close(); return body
end
local function write(path, body)
	local file = assert(io.open(path, "w")); assert(file:write(body)); assert(file:close()); return true
end
local timer = {}
function timer.new()
	local active = false
	return { start = function(self) active = true; return self end,
		stop = function() active = false; return true end,
		running = function() return active end }
end
-- Counted, not measured: a rebuild yields after 8 ms of processor time to a timer
-- this fixture never fires, so a slow machine left it unfinished.
local ticks = 0
function timer.absoluteTime() ticks = ticks + 1000; return ticks end
function timer.secondsSinceEpoch() return os.time() end
local file_system
require("tests.support.file_system_transaction_fixture").with_fixture(function(native)
	file_system = native.make_adapter(nil, nil, nil, require("lfs").link)
end)
local scheduled = {}
local complete_batch_offset
local function ports()
	_G.hs = { fs = fs, timer = timer, json = json,
		execute = function() return "physical-fixture-host" end,
		host = { localizedName = function() return "Fixture" end } }
	package.loaded["hs.fs"], package.loaded["hs.timer"] = fs, timer
	package.loaded["hs.json"], package.loaded["hs.sqlite3"] = json, sqlite
	package.loaded["core.logger.engine.logger"], package.loaded["core.fs.adapters.file_system"] = logger, file_system
	package.loaded["core.fs.engine.paths"] = { shared = function(path) return shared .. "/" .. path end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["core.text.engine.utils"] = { shell_quote = function(value)
		return "'" .. value:gsub("'", "'\\''") .. "'"
	end }
	package.loaded["metrics.engine.privacy.text_cipher"] = { vault_state = function() return "absent" end, is_waiting = function() return false end, is_sealing = function() return false end }
	package.loaded["core.events.timer_scheduler"] = { after = function(_, callback)
		local handle = { committed = true, timer = {} }
		scheduled[#scheduled + 1] = { handle = handle, callback = callback }
		return handle, true
	end, cancel = function(handle) handle.timer = nil; return true end, now = os.time }
	complete_batch_offset = complete_batch_offset or require("metrics.engine.reader.export")._last_complete_batch_offset
	package.loaded["metrics.engine.reader.export"] = { cleanup = function() return true end,  _last_complete_batch_offset = complete_batch_offset, init = function() end,
		sync_foreign_data_sql = function() return {} end, get_native_app_category = function() return "other" end }
end
--- Runs the recovery's scheduled slices until it ends: a rebuild publishes one
--- day per transaction and pauses between days once its slice budget is spent.
--- @param manager table The loaded log manager.
local function finish_recovery(manager)
	while manager.is_recovering() do
		local due = scheduled; scheduled = {}
		assert(#due > 0, "a running recovery scheduled no next slice")
		for _, entry in ipairs(due) do
			if entry.handle.timer ~= nil then entry.callback() end
		end
	end
end
local metrics = temporary .. "/metrics"
local identity = "physical-release-device"
local by_device = metrics .. "/by_device/" .. identity
for _, path in ipairs({ metrics, metrics .. "/by_device", by_device, temporary .. "/ergopti_metrics",
	temporary .. "/ergopti_metrics/" .. identity }) do assert(request({ op = "mkdir", path = path }).ok) end
-- This physical persistence scenario starts with the user's ignore already present.
write(metrics .. "/.gitignore", "# Fixture-owned user exclusion\n")
write(by_device .. "/device.json", json.encode({ device_id = identity, host_signature = "physical-fixture-host",
	name = "Fixture", os = "darwin", os_version = "fixture", created_at = "2026-09-12 00:00:00.000" }))

-- Actual source writers own permission receipts; only macOS leaf endpoints below are modeled.
local helpers = require("tests.helpers")
local shell = require("tests.support.layouts.physical_capture_fixture")
local state, manager, control, tracker, watchers, session
local calendar = "2026-10-05 12:00:00.000"
local observations, timers, refused = {}, {}, {}
local clock_ns = 1000000000
local function sample() clock_ns = clock_ns + 1000000; return clock_ns end
local function timer_new(delay, fn)
	local t={delay=delay, callback=fn, live=false}
	function t:start() self.live=true; return self end
	function t:stop() self.live=false; return true end
	function t:running() return self.live end
	function t:fire() assert(self.live); return self.callback() end
	timers[#timers+1]=t; return t
end
-- Next-turn work and the keystats journal drain, which waits for its sub-second
-- coalescing window; the session retry timers (1, 2 and 4 s) stay pending.
local function fires_now(t) return t.delay < 1 end
local function find(fn, key)
	for i=1,100 do local n,v=debug.getupvalue(fn,i); if n==key then return v end; if n==nil then break end end
	error("Missing actual writer upvalue: "..key)
end
package.loaded["core.logger.engine.logger"]=helpers.make_logger_stub()
helpers.load_with_stubs("shortcuts.adapters.physical_observation_clock")
helpers.with_fresh_modules({ "core.process.adapters.shell_runner" }, function()
shell.run(function(capture, observed, native)
	native.frames.clock={version=1,domain="mach_absolute_time",numer=1,denom=1}
	local leaf=hs
	leaf.timer.absoluteTime=sample
	leaf.timer.secondsSinceEpoch=os.time
	leaf.timer.new=timer_new
	leaf.timer.doAfter=function(delay,fn) return timer_new(delay,fn):start() end
	leaf.timer.delayed={new=timer_new}
	leaf.json={decode=function(line) local frame=native.dependencies.decode(line); if frame then return frame end; return json.decode(line) end,encode=json.encode}
	-- Real file/SQLite effects share the parent's exact connection and transactions.
	leaf.fs=fs
	leaf.execute=function() return "physical-fixture-host" end
	leaf.host={localizedName=function() return "Fixture" end,idleTime=function() return 0 end}
	package.loaded["hs.fs"],package.loaded["hs.sqlite3"]=fs,sqlite
	local log=helpers.make_logger_stub()
	log.error=function(_,msg,...) logs[#logs+1]=string.format(msg,...) end
	package.loaded["core.logger.engine.logger"]=log
	package.loaded["settings.engine.paths"]={metrics_dir=function() return metrics end,metrics_cache_dir=function() return temporary.."/ergopti_metrics" end,get_config_dir=function() return temporary end}
	package.loaded["core.fs.adapters.file_system"]=file_system
	package.loaded["metrics.engine.privacy.text_cipher"]={vault_state=function() return "absent" end, is_enabled=function() return false end, is_waiting=function() return false end, is_sealing=function() return false end}
	package.loaded["metrics.engine.reader.export"]=nil
	complete_batch_offset=require("metrics.engine.reader.export")._last_complete_batch_offset
	package.loaded["metrics.engine.reader.export"]={ cleanup = function() return true end, _last_complete_batch_offset=complete_batch_offset,init=function() end,sync_foreign_data_sql=function() return {} end,get_native_app_category=function() return "other" end}
	package.loaded["menu.engine.manifest_reader"]={default_for=function(path) return path:find("_minutes", 1, true) and 0 or true end}
	package.loaded["core.ui.engine.dialog_util"]={alert=function() end}
	local kc_running=false
	package.loaded["metrics.adapters.kc_bridge"]={init=function() return true end,set_log_manager=function() return true end,start=function() kc_running=true;return true end,stop=function() kc_running=false;return true end,is_running=function() return kc_running end,is_ke_managed_output_kc=function() return false end}
	package.loaded["core.process.adapters.lifecycle"]={onAppActivate=function(fn) observations.app=fn;return true end,start=function() return true end,stop=function() return true end}
	package.loaded["layouts.adapters.input_source_broker"]={subscribe=function() return true end,unsubscribe=function() return true end}
	package.loaded["platform.input.keyboard_hook"]={start=function() return true end,stop=function() return true end,isRunning=function() return true end}
	package.loaded["hotstrings.engine.expander"]={is_running=function() return false end}
	package.loaded["gestures.engine.engine"]={}
	package.loaded["gestures.engine.actions"]={}
	leaf.caffeinate={watcher={systemDidWake=1,screensDidWake=2,screensDidUnlock=3,systemWillSleep=4,screensDidSleep=5,screensDidLock=6,new=function(fn)
		observations.caffeinate=fn; local w={}; function w:start() return self end; function w:stop() return self end; return w end}}
	local app_name, title, secure="Original","Ordinary",false
	local before_query
	local app={name=function() return app_name end,bundleID=function() return "test."..app_name end,path=function() return "/"..app_name..".app" end,pid=function() return 42 end}
	local win={application=function() return app end,title=function() return title end,isFullScreen=function() return false end}
	local element={attributeValue=function(_,name) if before_query then local action=before_query;before_query=nil;action() end; if name=="AXRole" then return secure and "AXSecureTextField" or "AXTextField" end end}
	local app_element={attributeValue=function(_,name) if name=="AXFocusedUIElement" then return element end end}
	leaf.application.frontmostApplication=function() return app end
	leaf.application.watcher.activated=1
	leaf.window.focusedWindow=function() return win end
	leaf.axuielement={applicationElementForPID=function() return app_element end,applicationElement=function() return app_element end,windowElement=function() return nil end,observer={new=function()
		local o={}; function o:addWatcher() return self end; function o:removeWatcher() return self end; function o:callback(fn) observations.ax=fn;return self end;function o:start() return self end;function o:stop() return self end;return o end}}
	-- The same declared native projection leaf model as existing managed-session controls.
	local Accepted=require("metrics.engine.capture.physical_accepted_context")
	package.loaded["shortcuts.adapters.physical_history_context"]={new=function(owner,history,borrowed)
		local c,k=borrowed.capture,borrowed.clock
		local ct,kt=c.identity(),k.identity(owner)
		return Accepted.new(owner,{current=function() return c.current(ct)==true and c.admitted(ct)~=nil and k.current(owner,kt)==true end,revision=history.retained_count,convert=tonumber,resolve_interval=function(first,last) return history.resolve_interval(ct,kt,first,last) end,calendar=function() return calendar end,on_refused=function() history.stop(ct) end})
	end}
	package.loaded["core.process.adapters.shell_runner"]={spawn=native.dependencies.spawn}
	control=require("shortcuts.engine.script_control")
	manager=require("metrics.engine.journal.log_manager")
	local keystats=require("metrics.engine")
	tracker=require("metrics.engine.context_tracker")
	watchers=require("metrics.engine.system.watchers")
	state=find(keystats.notify_synthetic,"CoreState")
	-- Starts the statistics; the timers they start then repeat for the whole run.
	local function start_run()
		local before=#timers
		assert(keystats.start(control),table.concat(logs,"\n"))
		for i=before+1,#timers do timers[i].of_the_run=true end
	end
	start_run()
	for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	-- Start first: binding must observe an actual running engine, never assign enabled.
	session=assert(require("metrics.engine.capture.physical_history_session").init(4096,function(reason) refused[#refused+1]=reason end,{managed=true}))
	assert(session.start(native.options))
	native.verified();native.clocked();native.open()
	local sequence=0
	local function send(down,ticks)
		sequence=sequence+1
		native.frames.batch={version=1,kind="batch",coverage="complete",incarnation="production-fixture",lease="7",records={{sequence=tostring(sequence),device="41",timestamp=tostring(ticks),has_page=true,has_usage=true,page=7,usage=41,value=down and "1" or "0",has_cookie=true,cookie=41}}}
		observed.tasks[3].chunk(nil,"batch\n")
	end
	-- Initial posture is genuinely unknown despite actual engine enabled.
	send(true,sample());send(false,sample())
	assert(not (read(by_device.."/today.log") or ""):find("physical_press",1,true),"Unknown startup must not persist a physical press")
	for _,event in ipairs({1,2,3}) do observations.caffeinate(event) end
	for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	tracker.app_watcher_cb("Original",1,app)
	local first=clock_ns+100000000
	local last=first+800000000
	-- Delivery is delayed; current foreground changes after BOTH original ticks.
	clock_ns=last+100000000
	app_name="Latest"; tracker.app_watcher_cb("Latest",1,app)
	send(true,first)
	calendar="2026-10-06 12:00:00.000"
	send(false,last)
	assert(not (read(by_device.."/today.log") or ""):find("physical_press",1,true),"Physical FIFO must defer IO before other writers drain")
	-- An actual pause writer crosses this hold; resume cannot restore its duration.
	local pause_first=sample();send(true,pause_first)
	clock_ns=clock_ns+100000000
	assert(control.pause_all());for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end;assert(control.is_paused(),table.concat(logs,"\n"))
	clock_ns=clock_ns+100000000
	assert(control.resume_all());for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end;assert(not control.is_paused(),table.concat(logs,"\n"))
	tracker.app_watcher_cb("Latest",1,app)
	clock_ns=pause_first+800000000;send(false,clock_ns)
	-- Settle actual resumed writers and native observed posture before the next hold.
	start_run();assert(watchers.init_hardware_watchers())
	for _,event in ipairs({1,2,3}) do observations.caffeinate(event) end
	for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	-- Real private-title classification, no direct state assignment or ALLOW receipt.
	tracker.app_watcher_cb("Latest",1,app)
	local private_first=sample();send(true,private_first)
	clock_ns=clock_ns+100000000;title="Private Browsing";tracker.update_private_status()
	assert(state.is_private_window==true)
	clock_ns=clock_ns+100000000;title="Ordinary";tracker.update_private_status()
	clock_ns=private_first+800000000;send(false,clock_ns)
	local stopping=os.getenv("ERGOPTI_PERSISTENCE_CASE")=="stop"
	local stop_facts={}
	if stopping then
		observed.tasks[3].refuse_stop=true
		before_query=function()
			local module=require("metrics.engine.capture.physical_history_session")
			stop_facts.accepted=module.stop(function(complete) stop_facts.complete=complete;stop_facts.callback_retired=module.retired() end)
			stop_facts.retired_inside_source=module.retired()
		end
		tracker.app_watcher_cb("Latest",1,app)
		assert(stop_facts.accepted==true and stop_facts.retired_inside_source==false and stop_facts.complete==nil,"Explicit stop must retain actual writer/native debt")
	else
	-- Genuine normalized lost input terminates a hold without a release credit.
	start_run();assert(watchers.init_hardware_watchers())
	for _,event in ipairs({1,2,3}) do observations.caffeinate(event) end
	for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	tracker.app_watcher_cb("Latest",1,app)
	local gap_first=sample();send(true,gap_first)
	native.frames.lost={version=1,kind="lost",coverage="complete",incarnation="production-fixture",lease="7",reason="overflow"}
	observed.tasks[3].chunk(nil,"lost\n")
	assert(native.mode.credit_source()==native.mode.SOURCE_GAP)

	end
	manager.ingest_once();manager.ingest_once()
	local body=read(by_device.."/today.log")
	local db=require("metrics.engine.journal.sqlite_writer").get_db()
	local holds={};for row in db:nrows("SELECT date,app,keycode,sum_ms,count,max_ms,tap_count,hold_count FROM agg_app_day_kc_hold") do holds[#holds+1]=row end
	assert(#holds==1 and holds[1].app=="Original" and holds[1].date=="2026-10-05" and holds[1].keycode==53 and holds[1].sum_ms==800 and holds[1].count==1 and holds[1].max_ms==800 and holds[1].tap_count==0 and holds[1].hold_count==1,"Independent retained hold totals")
	local physical={};for line in body:gmatch("[^\n]+") do local entry=json.decode(line);if entry.action=="physical_press" or entry.action=="physical_release" then physical[#physical+1]=entry end end
	assert(#physical==(stopping and 4 or 5),"Only independently expected accepted presses and uncanceled release")
	assert(physical[1].app=="Original" and physical[2].app=="Original" and physical[1].timestamp=="2026-10-05 12:00:00.000" and physical[2].timestamp==physical[1].timestamp and physical[2].hold_ms==800)
	assert(session.retired()==false,"Loss native task still owns actual retirement debt")
	local function settle_and_continue()
		for _,task in ipairs(observed.tasks) do if not task.settled then task.settle() end end
		for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	end
	settle_and_continue()
	local retry_delays={}
	if stopping then
		assert(stop_facts.complete==true and stop_facts.callback_retired==false and require("metrics.engine.capture.physical_history_session").retired()==true,"Completion ACK only after source/native unwind")
	else
	for n,delay in ipairs({1,2,4}) do
		assert(session.status().state=="waiting" and session.status().retries_used==n)
		assert(native.mode.credit_source()==native.mode.SOURCE_GAP)
		local pending={};for _,t in ipairs(timers) do if t.delay==delay and t.live and not t.of_the_run then pending[#pending+1]=t end end
		assert(#pending==1,"Exactly one retained retry timer")
		retry_delays[#retry_delays+1]=delay
		local base=#observed.tasks+1;pending[1]:fire()
		observed.tasks[base].done(0);observed.tasks[base].settle()
		observed.tasks[base+1].done(0,"clock\n","");observed.tasks[base+1].settle()
		local fresh=require("tests.support.layouts.physical_stream_frames").new("fresh-"..n,tostring(n+7),{"41"})
		for k,v in pairs(fresh) do v.coverage="complete";native.frames[k]=v end
		local stream=observed.tasks[base+2]
		stream.chunk(nil,"opened\npage\nready\n")
		assert(session.status().state=="admitted" and session.status().retries_used==n,"Actual successor admission does not reset budget")
		native.frames.lost={version=1,kind="lost",coverage="complete",incarnation="fresh-"..n,lease=tostring(n+7),reason="overflow"}
		stream.chunk(nil,"lost\n")
		settle_and_continue()
	end
	assert(session.status().state=="retired" and session.status().retries_used==3)
	end
	local receipt={kind="done",status=session.status(),errors=logs,refused=refused,body=body,holds=holds,retry_delays=retry_delays,stop_facts=stop_facts}
	session.stop();for _,task in ipairs(observed.tasks) do if not task.settled then task.settle() end end
	for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	receipt.retired=session.retired()
	assert(manager.stop({process_exit=true}))
	local function snapshot()
		local database=require("metrics.engine.journal.sqlite_writer").get_db()
		local result={holds={},presses={},raw_releases=0}
		for row in database:nrows("SELECT date,app,keycode,sum_ms,count,max_ms,tap_count,hold_count FROM agg_app_day_kc_hold ORDER BY app,keycode") do result.holds[#result.holds+1]=row end
		for row in database:nrows("SELECT keycode,SUM(c) AS c FROM ngram_keycodes GROUP BY keycode ORDER BY keycode") do result.presses[#result.presses+1]=row end
		for row in database:nrows("SELECT count(*) AS count FROM events_system WHERE action='physical_release'") do result.raw_releases=row.count end
		return result
	end
	-- Stop completed before the persistence-only reload; old Session/capabilities never reopen.
	for _,name in ipairs({"core.fs.adapters.ledger_append", "metrics.engine.journal.log_manager","metrics.engine.journal.sqlite_writer","metrics.engine.aggregator.aggregator","metrics.engine.aggregator.state","metrics.engine.aggregator.core","metrics.engine.aggregator.events","metrics.engine.aggregator.sql"}) do package.loaded[name]=nil end
	ports();manager=require("metrics.engine.journal.log_manager");assert(manager.init(state))
	receipt.live=snapshot()
	for _,phase in ipairs({"rebuild_one","rebuild_two"}) do
		local database=require("metrics.engine.journal.sqlite_writer").get_db()
		assert(database:exec("UPDATE agg_app_day_kc_hold SET sum_ms=99999,count=99,max_ms=99999,tap_count=99,hold_count=99;")==sqlite.OK)
		assert(database:exec("UPDATE ngram_keycodes SET c=999;")==sqlite.OK)
		assert(database:exec("UPDATE meta SET value='0' WHERE key='aggregate_cache_revision';")==sqlite.OK)
		assert(manager.stop({process_exit=true}))
		for _,name in ipairs({"core.fs.adapters.ledger_append", "metrics.engine.journal.log_manager","metrics.engine.journal.sqlite_writer","metrics.engine.aggregator.aggregator","metrics.engine.aggregator.state","metrics.engine.aggregator.core","metrics.engine.aggregator.events","metrics.engine.aggregator.sql"}) do package.loaded[name]=nil end
		ports();manager=require("metrics.engine.journal.log_manager");assert(manager.init(state))
		finish_recovery(manager)
		receipt[phase]=snapshot()
		helpers.assert_eq(receipt[phase],receipt.live,"Real raw rebuild must recover independent totals")
	end
	assert(manager.stop({process_exit=true}))
	assert(#logs==0,table.concat(logs,"\n"))
	print(json.encode(receipt))
end,{frames={clock={version=1,domain="mach_absolute_time",numer=1,denom=1}}})
end)

end
local function media_child()
-- tools/diagnostics/hs274-persistence.lua
-- Production Mac persistence/rebuild with actual SQLite and adapted native ports.
local root, temporary, source_root = assert(arg[1]), assert(arg[2]), assert(arg[3])
local driver = source_root .. "/apps/ergoptia/src/macos"
local shared = root .. "/apps/ergoptia/src/common"
package.path = driver .. "/?.lua;" .. driver .. "/?/init.lua;"
	.. root .. "/apps/ergoptia/src/macos/?.lua;" .. shared .. "/?.lua;" .. shared .. "/?/init.lua;" .. package.path
local json = require("core.text.engine.json")
local function request(message)
	message.kind = "request"
	assert(io.stdout:write(json.encode(message) .. "\n")); assert(io.stdout:flush())
	local line = assert(io.stdin:read("*l"), "SQLite parent did not return a receipt")
	return assert(json.decode(line))
end
local sqlite = { OK = 0, DONE = 101 }
-- The aggregate rebuild publishes through a private backup snapshot.
sqlite.backup_init = require("tests.support.keystats.rebuild_sqlite_bridge").backup_init(request)
function sqlite.open(path)
	local opened = request({ op = "open", path = path })
	assert(opened.ok, opened.error)
	local identity, detail = opened.value, ""
	local database = { _bridge_id = identity }
	local function call(operation, sql, values)
		local result = request({ op = operation, connection = identity, sql = sql, values = values })
		if not result.ok then detail = result.error; return nil end
		return result.value
	end
	function database:exec(sql) return call("exec", sql) or 1 end
	function database:errmsg() return detail end
	function database:close() return call("close") end
	function database:nrows(sql)
		local rows = assert(call("rows", sql), detail)
		-- SQL NULL crosses the bridge as JSON null, which the legacy decoder turns
		-- into a table; lsqlite3 returns nil, so the bridge does too (as the cold
		-- rollover bridge does). A NULL next_app is how a closed interval persists.
		for _, row in ipairs(rows) do
			for key, value in pairs(row) do if type(value) == "table" then row[key] = nil end end
		end
		local index = 0
		return function() index = index + 1; return rows[index] end
	end
	function database:prepare(sql)
		local values
		return { bind_values = function(_, ...)
			values = { ... }
			return sqlite.OK
		end,
			step = function() assert(call("bound", sql, values), detail); return sqlite.DONE end,
			finalize = function() return sqlite.OK end }
	end
	return database
end
local logs = {}
local logger = {}
for _, method in ipairs({ "trace", "debug", "info", "warn", "start", "done", "success" }) do
	logger[method] = function() end
end
function logger.error(_, message, ...) logs[#logs + 1] = string.format(message, ...) end
function logger.pcall(_, callback, ...) return pcall(callback, ...) end
local fs = {}
function fs.attributes(path, attribute)
	local response = request({ op = "stat", path = path })
	assert(response.ok, response.error)
	local stat = response.value
	if stat == false then return nil end
	local native = assert(require("lfs").attributes(path))
	local result = { mode = stat.type, size = stat.size, dev = native.dev, ino = native.ino }
	return attribute and result[attribute] or result
end
function fs.dir(path)
	local response = request({ op = "directory", path = path })
	assert(response.ok, response.error)
	local scan = { rows = response.value, index = 0 }
	return function(state) state.index = state.index + 1; return state.rows[state.index] end, scan
end
local function read(path)
	local file = io.open(path, "r")
	if not file then return nil end
	local body = file:read("*a"); file:close(); return body
end
local function write(path, body)
	local file = assert(io.open(path, "w")); assert(file:write(body)); assert(file:close()); return true
end
local timer = {}
function timer.new()
	local active = false
	return { start = function(self) active = true; return self end,
		stop = function() active = false; return true end,
		running = function() return active end }
end
-- Counted, not measured: a rebuild yields after 8 ms of processor time to a timer
-- this fixture never fires, so a slow machine left it unfinished.
local ticks = 0
function timer.absoluteTime() ticks = ticks + 1000; return ticks end
function timer.secondsSinceEpoch() return os.time() end
local file_system
require("tests.support.file_system_transaction_fixture").with_fixture(function(native)
	file_system = native.make_adapter(nil, nil, nil, require("lfs").link)
end)
local complete_batch_offset
local function ports()
	_G.hs = { fs = fs, timer = timer, json = json,
		execute = function() return "physical-fixture-host" end,
		host = { localizedName = function() return "Fixture" end } }
	package.loaded["hs.fs"], package.loaded["hs.timer"] = fs, timer
	package.loaded["hs.json"], package.loaded["hs.sqlite3"] = json, sqlite
	package.loaded["core.logger.engine.logger"], package.loaded["core.fs.adapters.file_system"] = logger, file_system
	package.loaded["core.fs.engine.paths"] = { shared = function(path) return shared .. "/" .. path end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["core.text.engine.utils"] = { shell_quote = function(value)
		return "'" .. value:gsub("'", "'\\''") .. "'"
	end }
	package.loaded["metrics.engine.privacy.text_cipher"] = { vault_state = function() return "absent" end, is_waiting = function() return false end, is_sealing = function() return false end }
	package.loaded["core.events.timer_scheduler"] = { after = function()
		return { committed = true, timer = {} }, true
	end, cancel = function(handle) handle.timer = nil; return true end, now = os.time }
	complete_batch_offset = complete_batch_offset or require("metrics.engine.reader.export")._last_complete_batch_offset
	package.loaded["metrics.engine.reader.export"] = { cleanup = function() return true end,  _last_complete_batch_offset = complete_batch_offset, init = function() end,
		sync_foreign_data_sql = function() return {} end, get_native_app_category = function() return "other" end }
end
local metrics = temporary .. "/metrics"
local identity = "physical-release-device"
local by_device = metrics .. "/by_device/" .. identity
for _, path in ipairs({ metrics, metrics .. "/by_device", by_device, temporary .. "/ergopti_metrics",
	temporary .. "/ergopti_metrics/" .. identity }) do assert(request({ op = "mkdir", path = path }).ok) end
-- This physical persistence scenario starts with the user's ignore already present.
write(metrics .. "/.gitignore", "# Fixture-owned user exclusion\n")
write(by_device .. "/device.json", json.encode({ device_id = identity, host_signature = "physical-fixture-host",
	name = "Fixture", os = "darwin", os_version = "fixture", created_at = "2026-09-12 00:00:00.000" }))

-- Actual source writers own permission receipts; only macOS leaf endpoints below are modeled.
local helpers = require("tests.helpers")
local shell = require("tests.support.layouts.physical_capture_fixture")
local state, manager, control, tracker, watchers, session
local calendar = "2026-10-05 12:00:00.000"
local observations, timers, refused = {}, {}, {}
local clock_ns = 1000000000
local function sample() clock_ns = clock_ns + 1000000; return clock_ns end
local function timer_new(delay, fn)
	local t={delay=delay, callback=fn, live=false}
	function t:start() self.live=true; return self end
	function t:stop() self.live=false; return true end
	function t:running() return self.live end
	function t:fire() assert(self.live); return self.callback() end
	timers[#timers+1]=t; return t
end
-- Next-turn work and the keystats journal drain, which waits for its sub-second
-- coalescing window; the session retry timers (1, 2 and 4 s) stay pending.
local function fires_now(t) return t.delay < 1 end
local function find(fn, key)
	for i=1,100 do local n,v=debug.getupvalue(fn,i); if n==key then return v end; if n==nil then break end end
	error("Missing actual writer upvalue: "..key)
end
package.loaded["core.logger.engine.logger"]=helpers.make_logger_stub()
helpers.load_with_stubs("shortcuts.adapters.physical_observation_clock")
helpers.with_fresh_modules({ "core.process.adapters.shell_runner" }, function()
shell.run(function(capture, observed, native)
	native.frames.clock={version=1,domain="mach_absolute_time",numer=1,denom=1}
	local leaf=hs
	leaf.timer.absoluteTime=sample
	leaf.timer.secondsSinceEpoch=os.time
	leaf.timer.new=timer_new
	leaf.timer.doAfter=function(delay,fn) return timer_new(delay,fn):start() end
	leaf.timer.delayed={new=timer_new}
	leaf.json={decode=function(line) local frame=native.dependencies.decode(line); if frame then return frame end; return json.decode(line) end,encode=json.encode}
	-- Real file/SQLite effects share the parent's exact connection and transactions.
	leaf.fs=fs
	leaf.execute=function() return "physical-fixture-host" end
	leaf.host={localizedName=function() return "Fixture" end,idleTime=function() return 0 end}
	package.loaded["hs.fs"],package.loaded["hs.sqlite3"]=fs,sqlite
	local log=helpers.make_logger_stub()
	log.error=function(_,msg,...) logs[#logs+1]=string.format(msg,...) end
	package.loaded["core.logger.engine.logger"]=log
	package.loaded["settings.engine.paths"]={metrics_dir=function() return metrics end,metrics_cache_dir=function() return temporary.."/ergopti_metrics" end,get_config_dir=function() return temporary end}
	package.loaded["core.fs.adapters.file_system"]=file_system
	package.loaded["metrics.engine.privacy.text_cipher"]={vault_state=function() return "absent" end, is_enabled=function() return false end, is_waiting=function() return false end, is_sealing=function() return false end}
	package.loaded["metrics.engine.reader.export"]=nil
	complete_batch_offset=require("metrics.engine.reader.export")._last_complete_batch_offset
	package.loaded["metrics.engine.reader.export"]={ cleanup = function() return true end, _last_complete_batch_offset=complete_batch_offset,init=function() end,sync_foreign_data_sql=function() return {} end,get_native_app_category=function() return "other" end}
	package.loaded["menu.engine.manifest_reader"]={default_for=function(path) return path:find("_minutes", 1, true) and 0 or true end}
	package.loaded["core.ui.engine.dialog_util"]={alert=function() end}
	local kc_running=false
	package.loaded["metrics.adapters.kc_bridge"]={init=function() return true end,set_log_manager=function() return true end,start=function() kc_running=true;return true end,stop=function() kc_running=false;return true end,is_running=function() return kc_running end,is_ke_managed_output_kc=function() return false end}
	package.loaded["core.process.adapters.lifecycle"]={onAppActivate=function(fn) observations.app=fn;return true end,start=function() return true end,stop=function() return true end}
	package.loaded["layouts.adapters.input_source_broker"]={subscribe=function() return true end,unsubscribe=function() return true end}
	package.loaded["platform.input.keyboard_hook"]={start=function() return true end,stop=function() return true end,isRunning=function() return true end}
	package.loaded["hotstrings.engine.expander"]={is_running=function() return false end}
	package.loaded["gestures.engine.engine"]={}
	package.loaded["gestures.engine.actions"]={}
	leaf.caffeinate={watcher={systemDidWake=1,screensDidWake=2,screensDidUnlock=3,systemWillSleep=4,screensDidSleep=5,screensDidLock=6,new=function(fn)
		observations.caffeinate=fn; local w={}; function w:start() return self end; function w:stop() return self end; return w end}}
	local app_name, title, secure="Original","Ordinary",false
	local before_query
	local app={name=function() return app_name end,bundleID=function() return "test."..app_name end,path=function() return "/"..app_name..".app" end,pid=function() return 42 end}
	local win={application=function() return app end,title=function() return title end,isFullScreen=function() return false end}
	local element={attributeValue=function(_,name) if before_query then local action=before_query;before_query=nil;action() end; if name=="AXRole" then return secure and "AXSecureTextField" or "AXTextField" end end}
	local app_element={attributeValue=function(_,name) if name=="AXFocusedUIElement" then return element end end}
	leaf.application.frontmostApplication=function() return app end
	leaf.application.watcher.activated=1
	leaf.window.focusedWindow=function() return win end
	leaf.axuielement={applicationElementForPID=function() return app_element end,applicationElement=function() return app_element end,windowElement=function() return nil end,observer={new=function()
		local o={}; function o:addWatcher() return self end; function o:removeWatcher() return self end; function o:callback(fn) observations.ax=fn;return self end;function o:start() return self end;function o:stop() return self end;return o end}}
	-- The same declared native projection leaf model as existing managed-session controls.
	local Accepted=require("metrics.engine.capture.physical_accepted_context")
	package.loaded["shortcuts.adapters.physical_history_context"]={new=function(owner,history,borrowed)
		local c,k=borrowed.capture,borrowed.clock
		local ct,kt=c.identity(),k.identity(owner)
		return Accepted.new(owner,{current=function() return c.current(ct)==true and c.admitted(ct)~=nil and k.current(owner,kt)==true end,revision=history.retained_count,convert=tonumber,resolve_interval=function(first,last) return history.resolve_interval(ct,kt,first,last) end,calendar=function() return calendar end,on_refused=function() history.stop(ct) end})
	end}
	package.loaded["core.process.adapters.shell_runner"]={spawn=native.dependencies.spawn}
	control=require("shortcuts.engine.script_control")
	manager=require("metrics.engine.journal.log_manager")
	local keystats=require("metrics.engine")
	tracker=require("metrics.engine.context_tracker")
	watchers=require("metrics.engine.system.watchers")
	state=find(keystats.notify_synthetic,"CoreState")
	-- Starts the statistics; the timers they start then repeat for the whole run.
	local function start_run()
		local before=#timers
		assert(keystats.start(control),table.concat(logs,"\n"))
		for i=before+1,#timers do timers[i].of_the_run=true end
	end
	start_run()
	for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	-- Start first: binding must observe an actual running engine, never assign enabled.

	local History = require("metrics.engine.capture.physical_history_session")
	session = assert(History.prepare_managed_metrics(4096, function(reason) refused[#refused + 1] = reason end))
	local specs = { { id = "41", keys = { {page=7,usage=41,cookie=41}, {page=12,usage=233,cookie=233},
		{page=12,usage=205,cookie=205}, {page=12,usage=181,cookie=181}, {page=12,usage=182,cookie=182},
		{page=12,usage=111,cookie=111}, {page=12,usage=112,cookie=112}, {page=12,usage=999,cookie=999} } } }
	local baseline = require("tests.support.layouts.physical_stream_frames").new("production-fixture", "7", specs)
	for key, value in pairs(baseline) do value.coverage="complete"; native.frames[key]=value end
	assert(session.start(native.options)); native.verified(); native.clocked(); native.open()
	for _, event in ipairs({1,2,3}) do observations.caffeinate(event) end
	for _, t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	tracker.app_watcher_cb("Original",1,app)
	local sequence = 0
	local function send(page, usage, down, ticks)
		sequence=sequence+1
		native.frames.batch={version=1,kind="batch",coverage="complete",incarnation="production-fixture",lease="7",records={{sequence=tostring(sequence),device="41",timestamp=tostring(ticks),has_page=true,has_usage=true,page=page,usage=usage,value=down and "1" or "0",has_cookie=true,cookie=usage}}}
		observed.tasks[3].chunk(nil,"batch\n")
	end
	local function count(sql)
		for row in require("metrics.engine.journal.sqlite_writer").get_db():nrows(sql) do return row.n end
		error("Missing SQL count")
	end
	local writer = require("metrics.engine.journal.sqlite_writer")
	local db = writer.get_db()
	manager.ingest_once()
	local before_raw=count("SELECT count(*) AS n FROM events_system")
	local before_id=writer.get_next_event_id()
	local before_offset=count("SELECT CAST(value AS INTEGER) AS n FROM meta WHERE key='today_log_offset'")
	assert(db:exec("CREATE TEMP TRIGGER deny_media BEFORE INSERT ON ngram_media_keys BEGIN SELECT RAISE(ABORT,'controlled media INSERT refusal'); END;")==sqlite.OK)
	for _, pair in ipairs({{7,41},{12,233},{12,205},{12,181},{12,182},{12,111},{12,112},{12,999}}) do
		local first=sample();clock_ns=first+300000000
		send(pair[1],pair[2],true,first);send(pair[1],pair[2],true,first+1000000)
		send(pair[1],pair[2],false,first+251000000)
	end
	manager.ingest_once()
	local raw_media_ledger=assert(read(by_device.."/today.log"))
	for _,id in ipairs({"media.play_pause","media.next_track","media.previous_track","media.brightness_up","media.brightness_down"}) do
		assert(raw_media_ledger:find(id,1,true),"Semantic usage must reach actual FIFO raw ledger: "..id)
	end
	assert(count("SELECT count(*) AS n FROM ngram_media_keys")==0,"Failed media delta must not partially publish")
	assert(count("SELECT count(*) AS n FROM ngram_keycodes")==0,"Numeric rows in same transaction must roll back")
	assert(count("SELECT count(*) AS n FROM events_system")==before_raw,"Raw rows must roll back with derived media")
	assert(writer.get_next_event_id()==before_id,"Retry reuses actual original event IDs")
	assert(count("SELECT CAST(value AS INTEGER) AS n FROM meta WHERE key='today_log_offset'")==before_offset,"Failed ingest retains original raw offset")
	assert(db:exec("DROP TRIGGER deny_media;")==sqlite.OK)
	manager.ingest_once();manager.ingest_once()
	-- Original source pause/privacy writers cancel entire held media intervals.
	local pause_first=sample();send(12,205,true,pause_first)
	assert(control.pause_all());for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	clock_ns=clock_ns+100000000
	assert(control.resume_all());for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	start_run();assert(watchers.init_hardware_watchers())
	for _,event in ipairs({1,2,3}) do observations.caffeinate(event) end
	for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	tracker.app_watcher_cb("Original",1,app)
	clock_ns=clock_ns+300000000;send(12,205,false,clock_ns)
	local private_first=sample();send(12,181,true,private_first)
	clock_ns=clock_ns+100000000;title="Private Browsing";tracker.update_private_status();assert(state.is_private_window)
	clock_ns=clock_ns+100000000;title="Ordinary";tracker.update_private_status()
	clock_ns=clock_ns+100000000;send(12,181,false,clock_ns)
	manager.ingest_once()
	assert(session.stop())
	for _,task in ipairs(observed.tasks) do if not task.settled then task.settle() end end
	for _,t in ipairs(timers) do if fires_now(t) and t.live then t:fire() end end
	assert(session.retired())
	local function snapshot()
		local database=require("metrics.engine.journal.sqlite_writer").get_db()
		local out={media={},holds={},keyboard={},raw={}}
		for row in database:nrows("SELECT date,app,media_id,c FROM ngram_media_keys ORDER BY media_id") do out.media[#out.media+1]=row end
		for row in database:nrows("SELECT date,app,media_id,sum_ms,count,max_ms,tap_count,hold_count FROM agg_app_day_media_hold ORDER BY media_id") do out.holds[#out.holds+1]=row end
		for row in database:nrows("SELECT keycode,SUM(c) AS c FROM ngram_keycodes GROUP BY keycode ORDER BY keycode") do out.keyboard[#out.keyboard+1]=row end
		for row in database:nrows("SELECT action,count(*) AS n FROM events_system WHERE action IN ('physical_media_press','physical_media_release') GROUP BY action ORDER BY action") do out.raw[#out.raw+1]=row end
		return out
	end
	local receipt={kind="done",live=snapshot(),refused=refused,retired=session.retired()}
	-- Two canceled intervals still credit their original presses, no held duration.
	assert(manager.stop({process_exit=true}))
	local function reopen()
		for _,name in ipairs({"core.fs.adapters.ledger_append", "metrics.engine.journal.log_manager","metrics.engine.journal.sqlite_writer","metrics.engine.aggregator.aggregator","metrics.engine.aggregator.state","metrics.engine.aggregator.core","metrics.engine.aggregator.events","metrics.engine.aggregator.sql"}) do package.loaded[name]=nil end
		ports();manager=require("metrics.engine.journal.log_manager");assert(manager.init(state))
	end
	reopen();receipt.reopened=snapshot()
	local database=require("metrics.engine.journal.sqlite_writer").get_db()
	assert(database:exec("UPDATE ngram_media_keys SET c=999; UPDATE agg_app_day_media_hold SET sum_ms=999,count=1,max_ms=999,tap_count=0,hold_count=1; UPDATE ngram_keycodes SET c=999; UPDATE meta SET value='0' WHERE key='aggregate_cache_revision';")==sqlite.OK)
	assert(manager.stop({process_exit=true}));reopen();receipt.rebuilt=snapshot()
	assert(manager.stop({process_exit=true}))
	local reader=require("metrics.engine.reader.sqlite_reader")
	local manifest,complete=reader.read_manifest(temporary.."/ergopti_metrics/"..identity.."/db.sqlite","2026-10-05","2026-10-05")
	assert(complete==true,"Actual reader must acknowledge complete queries")
	receipt.projected=assert(manifest["2026-10-05"]).Original
	print(json.encode(receipt))
end,{frames={clock={version=1,domain="mach_absolute_time",numer=1,denom=1}}})
end)
end

if arg and arg[0] and arg[0]:match('test_history_persistence%.lua$') then if os.getenv("ERGOPTI_PERSISTENCE_CASE")=="media" then media_child() else child() end;os.exit(true,true) end

local h = require("tests.helpers")
local function quote(value) return "'" .. value:gsub("'", "'\\''") .. "'" end
h.describe("physical history persistence through actual source writers", function()
	h.it("retains accepted history and rebuilds real SQLite after whole-hold cancellation and bounded recovery", function()
		local driver=h.driver_root()
		local source=assert(debug.getinfo(1,"S").source):gsub("^@", "")
		local root=driver..require("core.text.engine.repo_root").UP
		local script = [[
import importlib.util,json,os,sys,tempfile
from pathlib import Path
root=Path(sys.argv[1]).resolve()
spec=importlib.util.spec_from_file_location("owned_persistence",root/"tools/diagnostics/hs274_persistence_test.py")
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);m.ROOT=root
os.environ["ERGOPTI_PHYSICAL_SOURCE_ROOT"]=str(root)
for case in ("recovery","stop"):
	os.environ["ERGOPTI_PERSISTENCE_CASE"]=case
	with tempfile.TemporaryDirectory(prefix="ergopti-history-persistence-") as temporary:
		receipt=m.run_fixture(sys.argv[2],temporary,Path(sys.argv[3]).resolve())
		expected={"holds":[{"date":"2026-10-05","app":"Original","keycode":53,"sum_ms":800,"count":1,"max_ms":800,"tap_count":0,"hold_count":1}],"presses":[{"keycode":53,"c":3 if case=="stop" else 4}],"raw_releases":1}
		if not (receipt["live"]==expected):
			raise AssertionError(receipt["live"])
		if not (receipt["rebuild_one"]==expected and receipt["rebuild_two"]==expected):
			raise AssertionError
		if not (receipt["retired"] is True):
			raise AssertionError
		if case=="recovery":
			if not (receipt["retry_delays"]==[1,2,4]):
				raise AssertionError
		if case=="recovery":
			if not (receipt["status"]["state"]=="retired" and receipt["status"]["retries_used"]==3):
				raise AssertionError
		else:
			if not (receipt["stop_facts"]=={"accepted":True,"retired_inside_source":False,"complete":True,"callback_retired":False}):
				raise AssertionError
		if not (not receipt["errors"]):
			raise AssertionError
print("PASS: actual history/file/SQLite composition, two rebuilds and bounded recovery")
]]
		local executable=os.getenv("LUA") or arg[-1]
		assert(type(executable)=="string" and executable~="","The actual suite Lua executable is required")
		local command="python3 -c "..quote(script).." "..quote(root).." "..quote(executable).." "..quote(source).." 2>&1"
		local pipe=assert(io.popen(command,"r"));local output=pipe:read("*a");local ok,kind,status=pipe:close()
		h.assert_eq(ok,true,output);h.assert_eq(kind,"exit",output);h.assert_eq(status,0,output)
		h.assert_eq(output,"PASS: actual history/file/SQLite composition, two rebuilds and bounded recovery\n")
	end)
end)


h.describe("semantic media persistence through the explicit managed factory", function()
	h.it("commits actual media FIFO rows atomically and rebuilds without numeric aliases", function()
		local driver=h.driver_root()
		local root=driver..require("core.text.engine.repo_root").UP
		local source=assert(debug.getinfo(1,"S").source):gsub("^@", "")
		local script=[[
import importlib.util,os,sys,tempfile
from pathlib import Path
root=Path(sys.argv[1]).resolve()
spec=importlib.util.spec_from_file_location("owned_media_persistence",root/"tools/diagnostics/hs274_persistence_test.py")
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);m.ROOT=root
os.environ["ERGOPTI_PHYSICAL_SOURCE_ROOT"]=str(root)
os.environ["ERGOPTI_PERSISTENCE_CASE"]="media"
with tempfile.TemporaryDirectory(prefix="ergopti-media-persistence-") as temporary:
    receipt=m.run_fixture(sys.argv[2],temporary,Path(sys.argv[3]).resolve())
    identities=["media.brightness_down","media.brightness_up","media.next_track","media.play_pause","media.previous_track"]
    expected={"media":[{"date":"2026-10-05","app":"Original","media_id":key,"c":2 if key in ("media.play_pause","media.next_track") else 1} for key in identities],
      "holds":[{"date":"2026-10-05","app":"Original","media_id":key,"sum_ms":251,"count":1,"max_ms":251,"tap_count":0,"hold_count":1} for key in identities],
      "keyboard":[{"keycode":53,"c":1},{"keycode":72,"c":1}],
      "raw":[{"action":"physical_media_press","n":7},{"action":"physical_media_release","n":5}]}
    for phase in ("live","reopened","rebuilt"):
        if receipt[phase]!=expected: raise AssertionError((phase,receipt[phase],expected))
    if receipt["retired"] is not True or receipt["refused"]: raise AssertionError(receipt)
    projected=receipt["projected"]
    if projected["media_keys"]!={key:2 if key in ("media.play_pause","media.next_track") else 1 for key in identities}: raise AssertionError(projected)
    if projected["media_hold"]!={key:{"s":251,"n":1,"m":251,"tap":0,"hold":1} for key in identities}: raise AssertionError(projected)
print("PASS: explicit managed media factory, actual FIFO/SQLite rollback/retry/reopen/rebuild/reader")
]]
		local executable=os.getenv("LUA") or arg[-1]
		assert(type(executable)=="string" and executable~="","The actual suite Lua executable is required")
		local command="python3 -c "..quote(script).." "..quote(root).." "..quote(executable).." "..quote(source).." 2>&1"
		local pipe=assert(io.popen(command,"r"));local output=pipe:read("*a");local ok,kind,status=pipe:close()
		h.assert_eq(ok,true,output);h.assert_eq(kind,"exit",output);h.assert_eq(status,0,output)
		h.assert_eq(output,"PASS: explicit managed media factory, actual FIFO/SQLite rollback/retry/reopen/rebuild/reader\n")
	end)
end)
