--- _shared/tests/lua/clipboard_history_replay.lua

--- ==============================================================================
--- MODULE: Clipboard History Replay
--- DESCRIPTION:
--- Runs the stories of history_vectors.json through the shared keeping rules and
--- prints the copies left after each step, for the test of the page's rules
--- (test-clipboard-history-rules.cjs), which searches among them.
--- Usage: lua clipboard_history_replay.lua <the _shared folder>
--- ==============================================================================

local shared = assert(arg[1], "the _shared folder is needed")
package.path = shared .. "/?.lua;" .. shared .. "/?/init.lua;" .. package.path

local History = require("clipboard.engine.history")
local Json = require("core.text.engine.json")
local Stories = require("tests.lua.clipboard_history_stories")

local function decoded(path)
	local handle = assert(io.open(shared .. "/" .. path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return Json.decode(text)
end

local rules = decoded("clipboard/clipboard.json")
local told = {}
for _, story in ipairs(decoded("tests/corpus/clipboard/history_vectors.json").stories) do
	local lists = {}
	Stories.play(History.new({ rules = rules, settings = story.settings }), story, function(index, history)
		local clips = {}
		for place, clip in ipairs(history.clips) do
			clips[place] = Json.encode({ at = clip.at, text = clip.text, pinned = clip.pinned, name = clip.name,
				group = clip.group, rank = clip.rank, sensitive = clip.sensitive, app = clip.app, label = clip.label })
		end
		lists[index] = "[" .. table.concat(clips, ",") .. "]"
	end)
	told[#told + 1] = Json.encode(story.name) .. ":[" .. table.concat(lists, ",") .. "]"
end
io.write("{" .. table.concat(told, ",") .. "}")
