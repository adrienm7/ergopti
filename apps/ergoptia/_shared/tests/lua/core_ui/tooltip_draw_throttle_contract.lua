--- _shared/tests/lua/core_ui/tooltip_draw_throttle_contract.lua

--- ==============================================================================
--- MODULE: Preview Draw Throttle Contract
--- DESCRIPTION:
--- Replays the shared draw timelines through a driver's own preview path: its
--- request, its hide, its timers and its renderer. Windows replays the same
--- vectors in AutoHotkey.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Timings = require("core.timing.engine.timings")

-- How long after its last event a timeline is watched, in windows.
local SETTLE_WINDOWS = 3

--- @param helpers table The driver's test helpers.
--- @param shared function Resolves a path of the shared tree.
--- @param open function Opens a fresh preview over a fake clock at 0 ms and
---   returns { request = function(rows), hide = function(), advance = function(ms),
---   draws = array of the rows drawn, close = function() }. advance() runs every
---   timer due meanwhile; the harness reads draws after each millisecond.
function M.register(helpers, shared, open)
	local path = shared("tests/corpus/tooltip/draw_throttle_vectors.json")
	local file = assert(io.open(path, "rb"))
	local corpus = Json.decode(file:read("*a"))
	file:close()

	helpers.describe("preview draw throttle corpus (preview-draw-at-once)", function()
		helpers.it("is written for the shared window", function()
			helpers.assert_eq(corpus.window_ms, Timings.ms("tooltip", "preview_render_throttle_ms"))
			helpers.assert_true(#corpus.vectors >= 8, "the corpus lost vectors")
		end)
		for _, vector in ipairs(corpus.vectors) do
			helpers.it(vector.id .. ": " .. vector.description, function()
				local preview = open()
				local seen, drawn = {}, 0
				local function collect(now)
					for index = drawn + 1, #preview.draws do seen[#seen + 1] = { at = now, rows = preview.draws[index] } end
					drawn = #preview.draws
				end
				local ok, failure = pcall(function()
					local next_event, now = 1, 0
					local last = vector.events[#vector.events].at + SETTLE_WINDOWS * corpus.window_ms
					while now <= last do
						local event = vector.events[next_event]
						while event and event.at == now do
							if event.hide then preview.hide() else preview.request(event.request) end
							helpers.assert_eq(#preview.draws, drawn, "nothing is drawn inside the key's own handling")
							next_event = next_event + 1
							event = vector.events[next_event]
						end
						preview.advance(0)
						collect(now)
						preview.advance(1)
						now = now + 1
						collect(now)
					end
				end)
				preview.close()
				if not ok then error(failure, 0) end
				helpers.assert_eq(seen, vector.draws)
			end)
		end
	end)
end

return M
