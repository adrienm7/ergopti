--- common/tests/lua/clipboard_history_stories.lua

--- ==============================================================================
--- MODULE: Clipboard History Stories
--- DESCRIPTION:
--- Plays a story of history_vectors.json on a history: the one reading of its
--- steps for the drivers' contract and for the replay the page's test asks.
--- The questions (search, apps, groups) are the page's: they change nothing.
--- ==============================================================================

local M = {}

--- The moment a story starts when no step says one, from the vectors.
M.NOON = 1798761600000

--- The settings a history starts from, with what a case changes.
--- @param vectors table Decoded history_vectors.json.
--- @param changes table|nil
--- @return table
function M.settings(vectors, changes)
	local settings = {}
	for name, value in pairs(vectors.settings) do settings[name] = value end
	for name, value in pairs(changes or {}) do settings[name] = value end
	return settings
end

local function id_of(history, text)
	for _, clip in ipairs(history.clips) do
		if clip.text == text then return clip.id end
	end
	error("the story names a copy that is gone: " .. tostring(text))
end

local STEPS = {
	copy = function(history, step, state)
		history:tidy(state.at)
		history:copy(step.text, step, state.at)
	end,
	picture = function(history, step, state)
		local clip = history:copy_picture({ mime = "image/png", bytes = 1, digest = step.name }, step, state.at)
		if clip then state.names[clip.id] = step.name end
	end,
	pin = function(history, step) history:patch(id_of(history, step.text), { pinned = step.pinned }) end,
	sort = function(history, step) history:patch(id_of(history, step.text), { name = step.name, group = step.group }) end,
	rank = function(history, step) history:patch(id_of(history, step.text), { rank = step.rank }) end,
	remove = function(history, step, state) state.removed = history:remove({ id_of(history, step.text) }) end,
	clear = function(history, _, state) state.removed = history:clear() end,
	restore = function(history, _, state) history:restore(state.removed) end,
	tidy = function(history, _, state) history:tidy(state.at) end,
	settings = function(history, step) history:configure(step.settings) end,
	search = function() end,
	apps = function() end,
	groups = function() end,
}

--- Plays every step of a story.
--- @param history table history.lua's, opened with the story's settings.
--- @param story table One of the vectors' stories.
--- @param after function Called after each step with its index, the history and the
---   names of the pictures by id.
function M.play(history, story, after)
	local state = { at = M.NOON, names = {} }
	for index, step in ipairs(story.steps) do
		state.at = step.at or state.at
		local play = STEPS[step["do"]]
		if not play then error("the story has an unknown step: " .. tostring(step["do"])) end
		play(history, step, state)
		after(index, history, state.names)
	end
end

return M
