--- _shared/ai/engine/ollama/install_errors.lua

--- ==============================================================================
--- MODULE: Managed Ollama Install Error Classes
--- DESCRIPTION:
--- Names why a managed Ollama runtime install failed, from one evidence line,
--- with the closed classes of _shared/ai/data/ollama_install_errors.json, and
--- holds the free-space rule checked before its download. The macOS and Linux
--- drivers read the data file and hand it here; the Windows driver applies the
--- same file (windows/ai/engine/ollama/install_errors.ahk). The three suites
--- replay _shared/tests/corpus/llm/ollama_install_error_vectors.json.
--- ==============================================================================

local M = {}

--- Admits the decoded data file; a malformed one is a broken install.
--- @param data table Decoded ollama_install_errors.json.
--- @return table classifier { classify(evidence), message_key(class), pull_failure(pull_class) }.
function M.new(data)
	if type(data) ~= "table" or data.schema_version ~= 1 or type(data.messages) ~= "table"
		or type(data.classes) ~= "table" or #data.classes == 0 then
		error("ollama_install_errors.json is malformed", 2)
	end
	-- The class an install failure shows when no row matches.
	local unmatched = data.unmatched
	if type(unmatched) ~= "string" or type(data.messages[unmatched]) ~= "string" then
		error("ollama_install_errors.json names no message for its unmatched class", 2)
	end
	local rows = {}
	for index, row in ipairs(data.classes) do
		local needle, class = type(row) == "table" and row[1], type(row) == "table" and row[2]
		if type(needle) ~= "string" or needle == "" or needle ~= needle:lower()
			or type(class) ~= "string" or type(data.messages[class]) ~= "string" then
			error("ollama_install_errors.json class row " .. index .. " is malformed", 2)
		end
		rows[index] = { needle, class }
	end
	local messages = {}
	for class, key in pairs(data.messages) do
		if type(class) ~= "string" or type(key) ~= "string" or not key:match("^ollama%.install_error%.[a-z_]+$") then
			error("ollama_install_errors.json message of " .. tostring(class) .. " is malformed", 2)
		end
		messages[class] = key
	end
	-- A failed pull's own presentation: a full disk is one cause whether the
	-- runtime or a model fills it (OLL-14), a missing network is no fault.
	if type(data.pull) ~= "table" or type(data.pull_messages) ~= "table" or type(data.pull_levels) ~= "table" then
		error("ollama_install_errors.json names no pull classes", 2)
	end
	local pull_messages = {}
	for class, key in pairs(data.pull_messages) do
		if type(class) ~= "string" or class == "" or type(key) ~= "string"
			or not key:match("^ollama%.pull_error%.[a-z_]+$") then
			error("ollama_install_errors.json pull message of " .. tostring(class) .. " is malformed", 2)
		end
		pull_messages[class] = key
	end
	local pull_levels = {}
	for class in pairs(pull_messages) do
		local level = data.pull_levels[class]
		if level ~= "info" and level ~= "error" then
			error("ollama_install_errors.json pull level of " .. class .. " is malformed", 2)
		end
		pull_levels[class] = level
	end
	local pulls = {}
	for pull_class, class in pairs(data.pull) do
		if type(pull_class) ~= "string" or pull_class == "" or type(class) ~= "string" or not pull_messages[class] then
			error("ollama_install_errors.json pull class " .. tostring(pull_class) .. " is malformed", 2)
		end
		pulls[pull_class] = class
	end
	local classifier = {}

	--- Names the class of one failure, first matching row wins.
	--- @param evidence string The driver's evidence line.
	--- @return string class A class of the data file, the unmatched one when no row matches.
	function classifier.classify(evidence)
		if type(evidence) ~= "string" then error("install failure evidence must be a string", 2) end
		local lowered = evidence:lower()
		for _, row in ipairs(rows) do
			if lowered:find(row[1], 1, true) then return row[2] end
		end
		return unmatched
	end

	--- The locale key a class shows.
	--- @param class string A class classify() returned.
	--- @return string key
	function classifier.message_key(class)
		local key = messages[class]
		if not key then error("unknown Ollama install error class " .. tostring(class), 2) end
		return key
	end

	--- The presentation of a failed model pull whose pull class has one (a full
	--- disk, a missing network); any other pull keeps its generic failure.
	--- @param pull_class string A class of ollama_pull_errors.json.
	--- @return string|nil class The presentation class.
	--- @return string|nil key The locale key, its %s the model tag.
	--- @return string|nil level "info" when the cause is no fault, else "error".
	function classifier.pull_failure(pull_class)
		if type(pull_class) ~= "string" then error("pull class must be a string", 2) end
		local class = pulls[pull_class]
		if not class then return nil, nil, nil end
		return class, pull_messages[class], pull_levels[class]
	end

	return classifier
end

--- Tells whether the pinned archive may start downloading: the archive, the
--- runtime it unpacks to and the registry margin must be free on the install
--- volume, since the archive stays until its extraction ends (OLL-14).
--- @param asset_bytes number Pinned archive size.
--- @param unpacked_bytes number Pinned unpacked runtime size.
--- @param margin_bytes number [limits] ollama_install_free_space_margin_bytes.
--- @param free_bytes number Bytes free for the user on the install volume.
--- @return boolean fits
function M.fits(asset_bytes, unpacked_bytes, margin_bytes, free_bytes)
	local values = { asset_bytes, unpacked_bytes, margin_bytes, free_bytes }
	for index = 1, 4 do
		local value = values[index]
		if type(value) ~= "number" or value < 0 or value % 1 ~= 0 then
			error("free-space inputs must be non-negative integers", 2)
		end
	end
	return free_bytes >= asset_bytes + unpacked_bytes + margin_bytes
end

--- A reader of ollama_install_errors.json that builds its classifier once.
--- @param resolve function resolve(relative) -> path of a shared file, or nil.
--- @param read function read(path) -> text, or nil and the reason.
--- @return function classifier classifier() -> table; an unreadable or malformed
---   data file raises.
function M.loader(resolve, read)
	local classifier = nil
	return function()
		if classifier then return classifier end
		local path = resolve("ai/data/ollama_install_errors.json")
		if type(path) ~= "string" or path == "" then error("ollama_install_errors.json is not in the shared tree", 2) end
		local text, reason = read(path)
		if type(text) ~= "string" then error("ollama_install_errors.json is unreadable: " .. tostring(reason), 2) end
		local ok, decoded = pcall(require("core.text.engine.json").decode, text)
		if not ok or type(decoded) ~= "table" then
			error("ollama_install_errors.json is not JSON: " .. tostring(decoded), 2)
		end
		classifier = M.new(decoded)
		return classifier
	end
end

return M
