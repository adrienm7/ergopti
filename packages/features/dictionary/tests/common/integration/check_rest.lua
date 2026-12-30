--- dictionary/tests/integration/check_rest.lua

--- ==============================================================================
--- MODULE: When The Windows Word Engine Frees Its Memory
--- DESCRIPTION:
--- Holds host.lua to freeing no memory during a question whose answer is awaited,
--- then, over thousands of them, to a memory that stays near what the words need:
--- one step of the collector after each answer is enough. On Lua 5.4 alone, which
--- is what the Windows host embeds.
---
--- USAGE: lua replay_context_cases.lua run <engine> <generated> <shared> <catalog> <this file>
--- ==============================================================================

local reader = ...
if jit then
	io.stdout:write("ok\n")
	return
end
-- The interpreter chooses another collector than a Lua that a program embeds, as the host does.
collectgarbage("incremental")

--- The most memory, in times what the loaded words take: 1.3 is used with a rest after each answer, 2.4 without.
local MOST_MEMORY = 1.6
local QUESTIONS = 3000

local ask = require("dictionary.engine.words.host").new(reader, reader)
local function must(request, expected)
	local answer = ask(request)
	if answer ~= expected then error(("%s: « %s » instead of « %s »"):format(request:match("^[^\t]*"), answer, expected), 0) end
end

local collector, calls = collectgarbage, {}
collectgarbage = function(option, ...)
	calls[#calls + 1] = option
	return collector(option, ...)
end
local function called(request, answer, expected)
	calls = {}
	must(request, answer)
	local now = table.concat(calls, " ")
	if now ~= expected then error(("%s: the collector was told « %s », not « %s »"):format(request:match("^[^\t]*"), now, expected), 0) end
end

called("correct\tnormal\tje sius", "refused\tno open request yet", "stop restart")
must("open\t\t\tcommon/charset.txt\tlanguages/context.toml", "ok")
must("load\tfr\tcommon/dictionaries/fr.txt\tlanguages/french/context.txt", "ok")
must("languages\tfr\t", "ok")
called("correct\tnormal\tje sius", "ok\tsuis\t4\tedit\tsius", "stop restart")
called("suggest\tnormal\t1\tje pe", "ok\tpeux", "stop restart")
called("offer\tnormal\tje sius", "ok\tsuis\t4\tedit\tsius", "stop restart")
called("next\t1\tje ", "ok", "stop restart")
called("rest", "ok", "step")
collectgarbage = collector

collectgarbage()
collectgarbage()
local loaded, most = collectgarbage("count"), 0
for _ = 1, QUESTIONS do
	must("correct\tnormal\tje sius", "ok\tsuis\t4\tedit\tsius")
	most = math.max(most, collectgarbage("count"))
	must("rest", "ok")
end
if most > MOST_MEMORY * loaded then
	error(("the memory rose from %.0f to %.0f KB"):format(loaded, most), 0)
end
io.stdout:write("ok\n")
