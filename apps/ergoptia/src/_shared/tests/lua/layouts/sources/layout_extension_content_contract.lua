--- _shared/tests/lua/layouts/sources/layout_extension_content_contract.lua

--- ==============================================================================
--- MODULE: Layout Extension Content Contract
--- DESCRIPTION:
--- What a layout's extension files must be before anything is fetched or
--- written, how they are fetched and verified one after the other, how a
--- generation is staged without ever changing one, and which folders the
--- extension scanners are given. The network, the digest and the files are
--- small stand-ins with the signatures of the drivers' ports.
--- ==============================================================================

local M = {}

local MANIFEST, KEYLAYOUT, RULES = "manifest.toml", "sample.keylayout", "hotstrings/demo.toml"

--- A digest stand-in: 64 hexadecimal digits that depend on the text alone.
local function digest_of(text)
	return string.format("%02x%02x", #text % 256, text:byte(1) or 0):rep(16)
end

-- The bytes the entry below declares.
local CONTENT = { [MANIFEST] = "name = 1", [KEYLAYOUT] = "<keyboard/>", [RULES] = "[rules]" }

--- One declared file of the entry.
local function declared(path, folder)
	return { path = path, file = (folder or "sample") .. "/" .. path, size = #CONTENT[path], sha256 = digest_of(CONTENT[path]) }
end

--- A valid entry whose extension folder is named after its family.
local function entry_of()
	return { id = "sample", extension = { id = "family", name = "Family", sha256 = ("d"):rep(64),
		files = { declared(MANIFEST), declared(KEYLAYOUT), declared(RULES, "family") } } }
end

--- The entry after one change.
local function changed(change)
	local entry = entry_of()
	change(entry, entry.extension, entry.extension.files)
	return entry
end

--- The inventory's own fields and its aggregate bound.
local function inventory_cases(helpers, Extension)
	helpers.it("refuses an entry without a valid id or a complete extension record", function()
		helpers.assert_eq({ Extension.validate(entry_of()) }, { true })
		for label, entry in pairs({
			text = "sample",
			number = 5,
			layout_id = changed(function(entry) entry.id = "../x" end),
			no_layout_id = changed(function(entry) entry.id = nil end),
		}) do
			helpers.assert_eq({ Extension.validate(entry) }, { false, "invalid layout id" }, label)
		end
		for label, change in pairs({
			missing = function(entry) entry.extension = nil end,
			no_id = function(_, extension) extension.id = nil end,
			upper_id = function(_, extension) extension.id = "Family" end,
			digit_id = function(_, extension) extension.id = "1family" end,
			path_id = function(_, extension) extension.id = "family/x" end,
			short_digest = function(_, extension) extension.sha256 = ("d"):rep(63) end,
			long_digest = function(_, extension) extension.sha256 = ("d"):rep(65) end,
			upper_digest = function(_, extension) extension.sha256 = ("D"):rep(64) end,
			no_digest = function(_, extension) extension.sha256 = nil end,
			no_files = function(_, extension) extension.files = nil end,
			no_name = function(_, extension) extension.name = nil end,
			empty_name = function(_, extension) extension.name = "" end,
		}) do
			helpers.assert_eq({ Extension.validate(changed(change)) },
				{ false, "invalid layout extension inventory" }, label)
		end
	end)

	helpers.it("requires the manifest and the layout's own .keylayout", function()
		for _, index in ipairs({ 1, 2 }) do
			local ok, reason = Extension.validate(changed(function(_, _, files) table.remove(files, index) end))
			helpers.assert_eq(ok, false)
			helpers.assert_contains(reason, "missing its manifest or keylayout")
		end
		helpers.assert_eq((Extension.validate(changed(function(_, _, files) table.remove(files, 3) end))), true)
	end)

	helpers.it("holds all the files together to the download bound, inclusive", function()
		local total = #CONTENT[MANIFEST] + #CONTENT[KEYLAYOUT] + #CONTENT[RULES]
		helpers.assert_eq(total, 26)
		helpers.assert_eq((Extension.validate(entry_of(), 26)), true)
		helpers.assert_eq({ Extension.validate(entry_of(), 25) },
			{ false, "layout extension exceeds the download bound" })
	end)
end

--- Each declared file.
local function file_cases(helpers, Extension)
	--- Validates the entry with one more file at the given path.
	local function with_path(path)
		return (Extension.validate(changed(function(_, _, files)
			files[4] = { path = path, file = "sample/" .. tostring(path), size = 1, sha256 = ("a"):rep(64) }
		end)))
	end

	helpers.it("admits only the paths an extension may hold", function()
		for _, path in ipairs({ "hotstrings/a.toml", "hotstrings/a-b_2.toml", "shortcuts/menu.lua", "shortcuts/menu.ahk",
			"README", "LICENSE-MIT", "README.txt", "NOTICE_2.txt" }) do
			helpers.assert_eq(with_path(path), true, path)
		end
		for _, path in ipairs({ "hotstrings/Demo.toml", "hotstrings/../x.toml", "hotstrings/a/b.toml", "hotstrings/a.lua",
			"shortcuts/other.lua", "shortcuts/menu.sh", "readme.txt", "README.md", "README.txt.lua", "../README",
			"/README", "other.keylayout", "x/manifest.toml", "" }) do
			helpers.assert_eq(with_path(path), false, path)
		end
	end)

	helpers.it("refuses a file that is malformed, foreign or declared twice", function()
		for label, change in pairs({
			text = function(_, _, files) files[3] = "README" end,
			number = function(_, _, files) files[3] = 5 end,
			no_path = function(_, _, files) files[3].path = nil end,
			number_path = function(_, _, files) files[3].path = 5 end,
			other_folder = function(_, _, files) files[3].file = "other/" .. RULES end,
			other_name = function(_, _, files) files[3].file = "family/README" end,
			twice = function(_, _, files) files[4] = declared(RULES) end,
			no_size = function(_, _, files) files[3].size = nil end,
			text_size = function(_, _, files) files[3].size = "7" end,
			negative_size = function(_, _, files) files[3].size = -1 end,
			fraction_size = function(_, _, files) files[3].size = 1.5 end,
			digest = function(_, _, files) files[3].sha256 = ("g"):rep(64) end,
		}) do
			helpers.assert_eq({ Extension.validate(changed(change)) },
				{ false, "invalid or duplicate layout extension file" }, label)
		end
		helpers.assert_eq((Extension.validate(changed(function(_, _, files) files[3].size = 0 end))), true, "an empty file")
	end)
end

-- The registry settings a download needs.
local SETTINGS = { max_file_bytes = 26, timeout_ms = 50, url_template = "https://example.test/{branch}/{folder}/{path}",
	owner = "owner", repo = "repo", branch = "dev", folder = "registry" }

--- Ports serving CONTENT, noting what was asked; `replies` overrides what a
--- path's request answers.
local function ports(replies)
	local log = { gets = {}, digests = {}, results = {} }
	local deps = { transport = {
		get = function(url, headers, timeout_ms, callback)
			log.gets[#log.gets + 1] = { url = url, headers = headers, timeout_ms = timeout_ms }
			local path = url:match("registry/[a-z]+/(.+)$")
			local reply = replies and replies[path]
			if reply then callback(reply[1], reply[2], reply[3], {}, reply[4]) else callback(200, CONTENT[path], nil, {}) end
		end,
		sha256 = function(text, callback)
			log.digests[#log.digests + 1] = text
			callback(digest_of(text))
		end,
	} }
	return deps, log
end

--- Acquires an entry and returns every answer given.
local function acquire(Extension, deps, entry)
	local answers = {}
	Extension.acquire(SETTINGS, entry or entry_of(), deps, function(ok, detail, report)
		answers[#answers + 1] = { ok = ok, detail = detail, report = report }
	end)
	return answers
end

--- Downloads and their verification.
local function download_cases(helpers, Extension)
	helpers.it("fetches each file in order with the registry's address, name and delay", function()
		local deps, log = ports()
		helpers.assert_eq(acquire(Extension, deps), { { ok = true, detail = CONTENT } })
		local urls = {}
		for index, request in ipairs(log.gets) do
			urls[index] = request.url
			helpers.assert_eq(request.timeout_ms, 50)
			helpers.assert_eq(request.headers, { ["User-Agent"] = require("layouts.engine.registry.registry_core").USER_AGENT })
		end
		helpers.assert_eq(urls, { "https://example.test/dev/registry/sample/manifest.toml",
			"https://example.test/dev/registry/sample/sample.keylayout",
			"https://example.test/dev/registry/family/hotstrings/demo.toml" })
	end)

	helpers.it("asks for nothing when the inventory is refused or over the bound", function()
		local deps, log = ports()
		local entry = changed(function(_, _, files) files[1].size = 9 end)
		helpers.assert_eq(acquire(Extension, deps, entry),
			{ { ok = false, detail = "layout extension exceeds the download bound" } })
		helpers.assert_eq(#log.gets, 0)
	end)

	helpers.it("stops at the first file that is not answered, with the transport's reason and report", function()
		local report = { kind = "proxy" }
		for _, case in ipairs({
			{ { 407, nil, "proxy refused", report }, "proxy refused", report },
			{ { 404, "x" }, "404" },
			{ { nil, nil, "timeout" }, "timeout" },
		}) do
			local deps, log = ports({ [KEYLAYOUT] = case[1] })
			helpers.assert_eq(acquire(Extension, deps), { { ok = false, detail = case[2], report = case[3] } })
			helpers.assert_eq(#log.gets, 2, "the third file is not asked for")
		end
		local deps = ports({ [MANIFEST] = { "200", CONTENT[MANIFEST] } })
		helpers.assert_eq(acquire(Extension, deps)[1].ok, true, "a status given as text is a status")
	end)

	helpers.it("refuses bytes of another size before their digest, and of another digest", function()
		for _, body in ipairs({ "name = 12", "", false }) do
			local deps, log = ports({ [MANIFEST] = { 200, body or nil } })
			helpers.assert_eq(acquire(Extension, deps), { { ok = false, detail = "extension file size mismatch" } })
			helpers.assert_eq(#log.digests, 0)
		end
		local deps, log = ports({ [MANIFEST] = { 200, "xame = 1" } })
		helpers.assert_eq(acquire(Extension, deps), { { ok = false, detail = "extension checksum mismatch: manifest.toml" } })
		helpers.assert_eq(#log.gets, 1)
		deps = ports()
		deps.transport.sha256 = function(_, callback) callback(nil, "no digest program") end
		helpers.assert_eq(acquire(Extension, deps),
			{ { ok = false, detail = "extension checksum mismatch: no digest program" } })
	end)
end

--- Ports that answer later, and more than once.
local function repeated_answer_cases(helpers, Extension)
	--- Ports keeping every callback until the test answers it.
	local function pending(read_bundled)
		local gets, digests = {}, {}
		return { read_bundled = read_bundled, transport = {
			get = function(_, _, _, callback) gets[#gets + 1] = callback end,
			sha256 = function(text, callback)
				digests[#digests + 1] = function() callback(digest_of(text)) end
			end,
		} }, gets, digests
	end

	helpers.it("keeps the first answer of a request and of a digest", function()
		local deps, gets, digests = pending()
		local answers = acquire(Extension, deps)
		gets[1](200, CONTENT[MANIFEST])
		gets[1](500, nil, "connection lost")
		helpers.assert_eq(answers, {}, "a late failure does not undo an answered request")
		digests[1]()
		digests[1]()
		helpers.assert_eq(#gets, 2, "the second file is asked for once, the third not yet")
		gets[2](200, CONTENT[KEYLAYOUT])
		digests[2]()
		gets[3](200, CONTENT[RULES])
		helpers.assert_eq(answers, {}, "nothing is delivered before the last digest")
		digests[3]()
		digests[3]()
		helpers.assert_eq(answers, { { ok = true, detail = CONTENT } })
	end)

	helpers.it("downloads a refused shipped copy once when its digest answers twice", function()
		local deps, gets, digests = pending(function() return "xame = 1" end)
		acquire(Extension, deps)
		helpers.assert_eq(#gets, 0, "nothing is downloaded before the shipped copy is judged")
		digests[1]()
		digests[1]()
		helpers.assert_eq(#gets, 1)
	end)
end

--- Files the app already ships.
local function bundled_cases(helpers, Extension)
	--- Ports whose app ships the given files.
	local function shipping(files)
		local deps, log = ports()
		deps.read_bundled = function(file) return files[file] end
		return deps, log
	end

	helpers.it("takes a shipped file with the declared digest without downloading it", function()
		local deps, log = shipping({ ["sample/" .. MANIFEST] = CONTENT[MANIFEST], ["family/" .. RULES] = CONTENT[RULES] })
		helpers.assert_eq(acquire(Extension, deps), { { ok = true, detail = CONTENT } })
		helpers.assert_eq(#log.gets, 1)
		helpers.assert_contains(log.gets[1].url, KEYLAYOUT)
	end)

	helpers.it("downloads a file whose shipped copy differs in size or digest", function()
		local deps, log = shipping({ ["sample/" .. MANIFEST] = "older", ["sample/" .. KEYLAYOUT] = "[keyboard/>" })
		helpers.assert_eq(acquire(Extension, deps), { { ok = true, detail = CONTENT } })
		helpers.assert_eq(#log.gets, 3)
		helpers.assert_eq(log.digests[1], CONTENT[MANIFEST], "a copy of another size is not even hashed")
	end)
end

--- Writing a verified generation.
local function stage_cases(helpers, Extension)
	local ROOT = "/state/extensions/sample/" .. ("d"):rep(64)
	--- A disk noting its writes in order.
	local function disk(files)
		local writes = {}
		return { read = function(path) return files[path] end,
			write = function(path, text) writes[#writes + 1] = path; files[path] = text; return true end }, writes
	end

	helpers.it("writes every file under its generation, and nothing already there", function()
		local files = { [ROOT .. "/family/" .. KEYLAYOUT] = CONTENT[KEYLAYOUT] }
		local deps, writes = disk(files)
		helpers.assert_eq({ Extension.stage("/state/", entry_of(), CONTENT, deps) }, { true })
		helpers.assert_eq(writes, { ROOT .. "/family/" .. MANIFEST, ROOT .. "/family/" .. RULES })
		helpers.assert_eq(files[ROOT .. "/family/" .. RULES], CONTENT[RULES])
	end)

	helpers.it("refuses to change a staged file, and reports a failed write at once", function()
		local deps, writes = disk({ [ROOT .. "/family/" .. MANIFEST] = "other" })
		helpers.assert_eq({ Extension.stage("/state/", entry_of(), CONTENT, deps) },
			{ false, "immutable extension content changed" })
		helpers.assert_eq(writes, {})
		local attempts = 0
		helpers.assert_eq({ Extension.stage("/state/", entry_of(), CONTENT, {
			read = function() return nil end,
			write = function() attempts = attempts + 1; return false, "disk full" end,
		}) }, { false, "disk full" })
		helpers.assert_eq(attempts, 1)
	end)

	helpers.it("writes nothing when the entry or its content is incomplete", function()
		local deps, writes = disk({})
		helpers.assert_eq({ Extension.stage("/state/", { id = "../x" }, CONTENT, deps) }, { false, "invalid layout id" })
		for _, rules in ipairs({ false, "[rule]" }) do
			local content = { [MANIFEST] = CONTENT[MANIFEST], [KEYLAYOUT] = CONTENT[KEYLAYOUT], [RULES] = rules or nil }
			helpers.assert_eq({ Extension.stage("/state/", entry_of(), content, deps) },
				{ false, "incomplete verified extension content" })
		end
		helpers.assert_eq(writes, {})
	end)
end

--- The folders given to the extension scanners.
local function root_cases(helpers, Extension)
	helpers.it("lists the installed generations in order, layouts without an extension aside", function()
		local second = changed(function(entry, extension, files)
			entry.id, extension.sha256 = "azerty", ("e"):rep(64)
			files[1].file, files[2].path, files[2].file = "azerty/manifest.toml", "azerty.keylayout", "azerty/azerty.keylayout"
		end)
		local third = changed(function(_, extension) extension.sha256 = ("c"):rep(64) end)
		helpers.assert_eq(Extension.roots("/state/", { layouts = { a = entry_of(), b = second, c = third, plain = { id = "plain" } } }), {
			"/state/extensions/azerty/" .. ("e"):rep(64),
			"/state/extensions/sample/" .. ("c"):rep(64),
			"/state/extensions/sample/" .. ("d"):rep(64),
		})
		local broken = changed(function(_, extension) extension.name = nil end)
		helpers.assert_eq({ pcall(Extension.roots, "/state/", { layouts = { a = broken } }) },
			{ false, "invalid layout extension inventory" })
	end)

	helpers.it("gives the shipped family's folder when the app ships its manifest", function()
		local settings, asked = { ergopti_family = "family" }, {}
		local function exists(path) asked[#asked + 1] = path; return true end
		helpers.assert_eq(Extension.shipped_root("/app/registry/", settings, exists), { pack = "/app/registry/family" })
		helpers.assert_eq(asked, { "/app/registry/family/manifest.toml" })
		helpers.assert_eq(Extension.shipped_root("/app/registry/", settings, function() return false end), nil)
		helpers.assert_eq(Extension.shipped_root(nil, settings, exists), nil)
		helpers.assert_eq(Extension.shipped_root("", settings, exists), nil)
		helpers.assert_eq(#asked, 1, "no folder, nothing to look for")
	end)

	helpers.it("requires the registry settings and an exists function", function()
		local exists = function() return true end
		for label, arguments in pairs({ no_settings = { nil, exists }, bad_family = { { ergopti_family = "../x" }, exists },
			no_exists = { { ergopti_family = "family" }, nil } }) do
			local ok, err = pcall(Extension.shipped_root, "/app/", arguments[1], arguments[2])
			helpers.assert_eq(ok, false, label)
			helpers.assert_eq(err, "shipped_root needs the registry settings and an exists function", label)
		end
		-- The caller's mistake is reported even where no registry is shipped.
		helpers.assert_eq(pcall(Extension.shipped_root, nil, { ergopti_family = "family" }, nil), false)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Extension = require("layouts.engine.composer.extension")
	helpers.describe("layout extension content (shared contract)", function()
		inventory_cases(helpers, Extension)
		file_cases(helpers, Extension)
		download_cases(helpers, Extension)
		repeated_answer_cases(helpers, Extension)
		bundled_cases(helpers, Extension)
		stage_cases(helpers, Extension)
		root_cases(helpers, Extension)
	end)
end

return M
