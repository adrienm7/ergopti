--- _shared/hotstrings/engine/catalogue/palette_ports.lua

--- ==============================================================================
--- MODULE: Hotstring Palette Ports (Shared)
--- DESCRIPTION:
--- The ports of one palette session (palette_session.lua) that the macOS and
--- Linux hosts answer alike: the listed rows and their records, the clipboard,
--- the requests to the personal editor and the past searches. The host supplies
--- what differs: its live mappings, its keys, how it types and pauses.
--- ==============================================================================

local Catalogue = require("hotstrings.engine.catalogue.palette_catalogue")

local M = {}

local REQUIRED = { "mappings", "category_label", "keys", "insert", "after_close", "open_editor", "pause" }

--- Builds the ports of one session over its host.
--- @param host table { clipboard = the driver's clipboard adapter,
---   recall = { history } kept from one opening to the next, mappings() -> live
---   mappings, category_label(group) -> string, keys() -> the page's keys,
---   insert(record) -> scheduled, after_close(fn) runs fn once the palette closed,
---   open_editor(intent) -> opened, pause(minutes) -> committed }.
--- @param options table What this opening asks: { query? = the opening filter,
---   catalogue? = { entries, records }, the only rows to list instead of all the
---   mappings, chosen(record)? types the record instead of host.insert }.
--- @return table ports The ports palette_session.new takes.
function M.new(host, options)
	for _, name in ipairs(REQUIRED) do
		if type(host[name]) ~= "function" then error("The hotstring palette host lacks " .. name .. ".", 2) end
	end
	local clipboard, recall = host.clipboard, host.recall
	local entries, records = {}, {}
	return {
		query = options.query,
		entries = function()
			if options.catalogue then entries, records = options.catalogue.entries, options.catalogue.records
			else entries, records = Catalogue.build(host.mappings(), host.category_label) end
			return entries
		end,
		categories = function() return Catalogue.categories(entries) end,
		keys = host.keys,
		clipboard = function()
			local text, reason = clipboard.read_for_display()
			return { text = text, concealed = reason == "concealed" or nil }
		end,
		history = function() return recall.history end,
		remember = function(history) recall.history = history end,
		insert = function(entry)
			local record = records[entry.id]
			if not options.chosen then return host.insert(record) end
			host.after_close(function() options.chosen(record) end)
			return true
		end,
		copy = function(entry) return clipboard.write(records[entry.id].output) == true end,
		share = function(line) return clipboard.write(line) == true end,
		edit = function(entry) return host.open_editor({ kind = "edit", trigger = records[entry.id].trigger }) end,
		create = function(trigger, output)
			return host.open_editor({ kind = "create", trigger = trigger, output = output })
		end,
		pause = host.pause,
		cancel = function() end,
	}
end

return M
