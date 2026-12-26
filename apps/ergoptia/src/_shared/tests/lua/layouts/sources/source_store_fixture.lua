--- _shared/tests/lua/layouts/sources/source_store_fixture.lua

--- ==============================================================================
--- MODULE: Layout Source Store Fixture
--- DESCRIPTION:
--- The settings table and the in-memory disk the two contracts of the layout
--- source store share. The bounds are small, so a case can stand on each side
--- of one; the ports have the signatures source_store.lua documents.
--- ==============================================================================

local M = {}

--- The [source] table of the layout defaults, every field valid.
--- @param overrides table|nil Fields to replace.
--- @return table source
function M.source(overrides)
	local source = {
		folder = "sources", last_file = "last", nav_file = "nav.toml",
		compiled_suffix = ".compiled.json", compiled_format = "compiled-x", compiled_version = 3,
		max_file_bytes = 13, max_name_length = 12, max_export_suffix = 3,
		export_extensions = { "zip", "klc" }, pick_extensions = { "toml", "keylayout", "kbe", "xkb_symbols" },
		failures = { invalid = "bad_file", write = "not_written", saved = "not_read" },
	}
	for field, value in pairs(overrides or {}) do source[field] = value end
	return source
end

--- The settings the store reads from that table.
--- @param Store table The module under test.
--- @param overrides table|nil As M.source.
--- @return table settings
function M.settings(Store, overrides)
	return (assert(Store.settings({ source = M.source(overrides) })))
end

--- A store over an in-memory disk.
--- @param Store table The module under test.
--- @param overrides table|nil Ports to replace.
--- @return table operations
--- @return table disk Path -> text.
--- @return table trace { events = writes and deletions in order, levels = log levels }
function M.store(Store, overrides)
	local disk, trace = {}, { events = {}, levels = {} }
	local env = {
		settings = M.settings(Store, { max_file_bytes = 64, max_name_length = 40 }),
		config_dir = "/config/",
		read = function(path) return disk[path] end,
		read_bounded = function(path, max_bytes)
			local text = disk[path]
			if text == nil then return nil, "absent" end
			if #text > max_bytes then return nil, "too_large" end
			return text, "ok"
		end,
		exists = function(path)
			if type(path) ~= "string" then error("exists takes a path", 2) end
			return disk[path] ~= nil
		end,
		write = function(path, text)
			trace.events[#trace.events + 1] = "write " .. path
			disk[path] = text
			return true
		end,
		delete = function(path)
			trace.events[#trace.events + 1] = "delete " .. path
			disk[path] = nil
			return true
		end,
		log = function(level) trace.levels[#trace.levels + 1] = level end,
	}
	for port, value in pairs(overrides or {}) do env[port] = value end
	return Store.new(env), disk, trace
end

return M
