--- tests/hardware/core/run_sqlite_unicode_metrics.lua
--- ==============================================================================
--- MODULE: Native Unicode Metrics Ingestion (Linux)
--- DESCRIPTION:
--- Public software metrics and actual SQLite conserve Unicode codepoint payloads.
--- The independent Python oracle checks native lengths and canonical class counts.
--- ==============================================================================

-- Genuine public software metrics ingestion; native SQLite, no clock/provider doubles.
local uv=require("luv")
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
require("core.lifecycle.engine.compat.utf8").install()
local Json=require("core.text.engine.json")
local root=assert(os.getenv("OWN_METRICS_UNICODE_ROOT"))
assert(uv.fs_mkdir(root,448))
for _,name in ipairs({"CONFIG","DATA","CACHE","STATE"}) do
 assert(uv.os_setenv("XDG_"..name.."_HOME",root.."/"..name:lower()))
end
local APP_FOLDER = require("core.fs._generated.app_dirs").linux.folder_name -- the application's XDG folder
assert(uv.fs_mkdir(root.."/config",448));assert(uv.fs_mkdir(root.."/config/" .. APP_FOLDER,448))
local cfg=assert(io.open(root.."/config/" .. APP_FOLDER .. "/config.toml","w"))
assert(cfg:write("[metrics]\nenabled = true\n") and cfg:close())
local K=require("metrics.engine.keystats")
local W=require("metrics.engine.journal.sqlite_writer")
local R=require("metrics.engine.reader.sqlite_reader")
local Clock=require("core.logger.engine.monotonic")
assert(Clock.backend()=="luv.hrtime")
K.init({sqlite_path=root.."/metrics.sqlite",log_dir=root.."/logs"})
assert(K.is_enabled() and W.is_available())
local cases={ascii="A1! \n",accent="éĀ",han="中",emoji="🙂",spaces="\194\160\226\128\175\n",combining="é"}
for name,text in pairs(cases) do
 for _,cp in utf8.codes(text) do
  K.on_keydown(utf8.char(cp),math.floor(Clock.now_ms()),"manual-"..name)
 end
end
K.record_synthetic_output("synthetic-ascii","abc","llm",math.floor(Clock.now_ms()))
K.record_synthetic_output("synthetic-unicode","Aé中🙂é\n","llm",math.floor(Clock.now_ms()))
require("tests.support.core.sqlite_flush_native").flush(K)
local manifest,complete=R.read_manifest(root.."/metrics.sqlite")
assert(complete==true)
local payload=K.get_dashboard_payload({include_prefetch=false})
assert(W.exec_sql("VACUUM INTO '"..root.."/accepted.sqlite';"))
require("tests.support.core.sqlite_flush_native").close(W)
print(Json.encode({root=root,manifest=manifest,public_manifest=payload.metrics_manifest,
 runtime=_VERSION,libuv=uv.version_string()}))
