--- tests/unit/dictionary/test_word_downloads_mutation.lua

--- ==============================================================================
--- MODULE: Word Downloads (macOS) — Exact Effects
--- DESCRIPTION:
--- What the word engine and its files ask of a Mac: the download and the
--- redirects it follows, the folders, the digest, the clock and the turns of the
--- loop, each over a recorded owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")

local MODULE = "dictionary.engine.word_downloads"
local DIGEST = string.rep("ab", 32)
local MODEL_DIGEST = string.rep("cd", 32)
local KEYS_PATH = "/shared/layouts/data/keycodes/physical_keys.json"
local KEYS = '{"keys":{"KeyA":{"hs":0},"F1":{"hs":122},"Space":{"hs":49}}}'
local LIST = '{"release_download":"https://example.org/{tag}/{asset}","languages":[{"code":"fr","asset":"words-fr.gz",'
	.. '"bytes":4,"sha256":"' .. DIGEST .. '","next_word":{"asset":"next-word-fr.bin","bytes":8,"sha256":"'
	.. MODEL_DIGEST .. '"}}]}'
local Packed = require("dictionary.engine.words.packed")

--- The files of the Mac: contents by path, every write recorded.
local function file_system_of(world)
	return {
		read = function(path) return world.files[path] end,
		write = function(path, text)
			world.writes[#world.writes + 1] = { path, text }
			return table.unpack(world.write_answer, 1, 2)
		end,
		exists = function(path) return world.files[path] ~= nil end,
		delete = function(path) world.deleted[#world.deleted + 1] = path; return world.delete_answer end,
		path_status = function(path) return table.unpack(world.statuses[path] or { "absent" }) end,
	}
end

--- The owners the module asks, each recording what it was given.
local function owners_of(world, logger)
	return {
		[MODULE] = false, ["core.logger.engine.logger"] = logger, ["core.fs.adapters.file_system"] = world.file_system,
		["dictionary.engine.word_files"] = { new = function(ports) world.ports = ports; return "word files" end },
		["core.crypto.crypto"] = { sha256_bytes = function(bytes) world.digested = bytes; return world.digest end },
		["settings.engine.paths"] = {
			get_config_dir = function() return "/cfg//" end, cache_dir = function() return "/cache" end,
			ensure_dir = function(dir) world.made[#world.made + 1] = dir; return world.made_answer end,
		},
		["updater.engine"] = { build_identity = function() return world.identity end },
		["core.events.timer_scheduler"] = {
			after = function(...) world.timer = { ... }; return {}, world.committed end,
			now_ns = function() return 7500000 end,
		},
		["core.network.engine.failure"] = { canonical_loader = function(load, read)
			world.contract = { load("contract"), read }
			return function() return { classify = function(...) return { "class", ... } end } end
		end, is_offline = function(_, receipt) return receipt == "no network" end },
		["layouts.engine.registry.emulation"] = { status = function() return world.emulation end },
		["keyboard.adapters.system_layout"] = { key = function(code) return world.typed[code] end },
		["core.fs.engine.paths"] = { shared = function(name) return "/shared/" .. name end },
		["core.network.adapters.managed_http_worker"] = { new = function(options)
			world.worker = options
			return { get = function(url, headers, answered)
				world.asked[#world.asked + 1] = url
				return world.get(url, headers, answered)
			end }
		end },
		["core.timing.engine.timings"] = { ms = function(section, name)
			return section == "adapters" and ({ word_files_timeout_ms = 9000, word_files_retry_ms = 60000 })[name] or nil
		end },
		["core.fs.engine.dir"] = { try_entries = function(dir) return { "in " .. dir }, "a second result" end },
	}
end

--- Runs body with the ports of the word engine over recorded owners.
--- @param identity any What the updater says of this build.
--- @param body function body(ports, world)
local function with_ports(identity, body)
	local logger, lines = Recorder.logger()
	local world = { lines = lines, identity = identity, writes = {}, deleted = {}, made = {}, asked = {}, statuses = {},
		files = { ["/data/word_downloads.json"] = LIST, [KEYS_PATH] = KEYS }, write_answer = { true }, delete_answer = true, made_answer = true,
		committed = true, digest = DIGEST,
		emulation = {}, typed = { [0] = "q", [122] = "f1", [49] = "space" } }
	world.file_system = file_system_of(world)
	Recorder.with_modules(owners_of(world, logger), function() body(require(MODULE).ports("/data"), world) end)
end

local RELEASE = { kind = "release", version = "1.2.3" }

--- Runs body with the ports of the files of words.
local function with_files(body)
	with_ports(RELEASE, function(ports, world)
		ports.files(function() end, Packed.WORDS)
		body(world.ports, world)
	end)
end

--- Downloads over the answers given, in order, and returns what the caller was told.
local function fetched(files, world, answers)
	local told, turn = {}, 0
	world.get = function(_, _, answered) turn = turn + 1; answered(answers[turn] or answers[#answers]); return true end
	files.fetch("https://example.org/a", "/cache/a", 4, function(...) told[#told + 1] = { n = select("#", ...), ... } end)
	return told
end





-- ==================================
-- ==================================
-- ======= 1/ The word engine =======
-- ==================================
-- ==================================

local function register_engine()
	helpers.it("gives the word engine its data, its clock and the keys in use", function()
		with_ports(RELEASE, function(ports, world)
			helpers.assert_eq(ports.shared_dir, "/data")
			helpers.assert_eq(ports.now_ms(), 7.5)
			for _, case in ipairs({ { { active = true, id = "ergopti" }, "ergopti" }, { { active = false, id = "ergopti" } },
				{ { active = 1, id = "ergopti" } }, { { active = true, id = 3 } }, { {} } }) do
				world.emulation = case[1]
				helpers.assert_eq(ports.keyboard(), case[2])
			end
			helpers.assert_eq({ ports.key_text("KeyA"), ports.key_text("F1") == nil, ports.key_text("Space") == nil },
				{ "q", true, true }, "a key that types nothing carries a name")
			helpers.assert_eq(ports.decode_json("[1]"), { 1 })
			helpers.assert_true(rawequal(ports.read, world.file_system.read))
			helpers.assert_eq({ world.worker.timeout_sec, world.worker.classify("receipt") }, { 9, { "class", "receipt", {} } })
			helpers.assert_eq(world.contract, { "/shared/contract", world.file_system.read })
		end)
	end)

	helpers.it("asks again later for the words still missing, and says when it cannot", function()
		with_files(function(files, world)
			local function again() end
			files.later(again)
			helpers.assert_eq({ world.timer, world.lines }, { { 60, again }, {} })
			world.committed = false
			files.later(again)
			helpers.assert_eq(world.lines, { "error dictionary.word_downloads The words still missing cannot be asked for again." })
		end)
	end)

	helpers.it("runs a slice on a later turn, and says when it cannot", function()
		with_ports(RELEASE, function(ports, world)
			local function slice() end
			ports.defer(slice)
			helpers.assert_eq({ world.timer, world.lines }, { { 0, slice }, {} })
			for _, answer in ipairs({ false, 1 }) do
				world.committed = answer
				ports.defer(slice)
				helpers.assert_eq(Recorder.take(world.lines),
					{ "error dictionary.word_downloads A slice of the words could not be scheduled." })
			end
		end)
	end)

	helpers.it("names the list of words it does not find", function()
		with_ports(RELEASE, function(_, world)
			world.files = {}
			local ok, failure = pcall(require(MODULE).ports, "/data")
			helpers.assert_eq({ ok, tostring(failure):match("word_downloads%.json.*$") }, { false, "word_downloads.json missing" })
		end)
	end)
end





-- ============================
-- ============================
-- ======= 2/ The files =======
-- ============================
-- ============================

local function register_files()
	helpers.it("offers the files of the release that runs, none to any other build", function()
		with_ports(RELEASE, function(ports, world)
			local function arrived() end
			helpers.assert_eq(ports.files(arrived, Packed.WORDS), "word files")
			helpers.assert_eq(world.ports.dir, "/cache/dictionary/words")
			helpers.assert_eq(world.ports.offers, { { code = "fr", url = "https://example.org/v1.2.3/words-fr.gz", bytes = 4,
				sha256 = DIGEST, name = "words-fr-abababababababab.txt" } })
			helpers.assert_true(rawequal(world.ports.arrived, arrived) and rawequal(world.ports.defer, ports.defer)
				and rawequal(world.ports.read, world.file_system.read) and rawequal(world.ports.write, world.file_system.write))
		end)
		for _, identity in ipairs({ { kind = "development", version = "1.2.3" }, 3, false }) do
			with_ports(identity, function(ports, world)
				ports.files(function() end, Packed.WORDS)
				helpers.assert_eq(world.ports.offers, {}, tostring(identity))
			end)
		end
	end)

	helpers.it("offers the next-word models of the release beside the words, as they come", function()
		with_ports(RELEASE, function(ports, world)
			ports.files(function() end, Packed.MODELS)
			helpers.assert_true(rawequal(world.ports.kind, Packed.MODELS), "the kind of the models")
			helpers.assert_eq(world.ports.offers, { { code = "fr", url = "https://example.org/v1.2.3/next-word-fr.bin",
				bytes = 8, sha256 = MODEL_DIGEST, name = "next-word-fr-cdcdcdcdcdcdcdcd.bin" } })
		end)
	end)

	helpers.it("lists and makes a folder", function()
		with_files(function(files, world)
			helpers.assert_eq(files.list("/cache/words"), nil)
			world.files["/cache/words"] = true
			helpers.assert_eq({ files.list("/cache/words") }, { { "in /cache/words" } })
			helpers.assert_eq({ files.ensure_dir("/cache/words"), world.made }, { true, { "/cache/words/" } })
			world.made_answer = 1
			helpers.assert_eq(files.ensure_dir("/cache/words"), false)
		end)
	end)

	helpers.it("measures, digests, renames and deletes a file", function()
		with_files(function(files, world)
			world.statuses = { ["/a"] = { "present", { size = 12 } }, ["/b"] = { "unreadable", { size = 3 } }, ["/c"] = { "present" } }
			helpers.assert_eq({ files.size("/a"), files.size("/b") == nil, files.size("/c") == nil }, { 12, true, true })
			world.files["/a"] = "bytes"
			local told
			local function done(...) told = { n = select("#", ...), ... } end
			files.sha256("/a", done)
			helpers.assert_eq({ told, world.digested }, { { n = 2, DIGEST }, "bytes" })
			world.digest = ""
			files.sha256("/gone", done)
			helpers.assert_eq({ told, world.digested }, { { n = 2, nil, "the SHA-256 digest is unavailable" }, "" })
			helpers.assert_eq({ files.delete("/gone"), world.deleted }, { true, {} })
			helpers.assert_eq({ files.delete("/a"), world.deleted }, { true, { "/a" } })
			world.delete_answer = false
			helpers.assert_eq(files.delete("/a"), false)
			local rename = os.rename
			os.rename = function(...) return { ... }, "why" end
			local answer, why = files.rename("/a", "/b")
			os.rename = rename
			helpers.assert_eq({ answer, why }, { { "/a", "/b" }, "why" })
		end)
	end)
end





-- =============================
-- =============================
-- ======= 3/ A download =======
-- =============================
-- =============================

local WHOLE = { status = 200, body = "mots" }

local function register_download()
	helpers.it("writes the answer that has the bytes announced", function()
		with_files(function(files, world)
			helpers.assert_eq(fetched(files, world, { WHOLE }), { { n = 1, true } })
			helpers.assert_eq({ world.asked, world.writes }, { { "https://example.org/a" }, { { "/cache/a", "mots" } } })
			local headed = { status = 200, body = "mots", headers = { Location = "https://elsewhere.org/" } }
			helpers.assert_eq(fetched(files, world, { headed }), { { n = 1, true } }, "only a redirect moves")
			world.write_answer = { 1, "disk full" }
			helpers.assert_eq(fetched(files, world, { WHOLE }), { { n = 2, false, "disk full" } })
		end)
	end)

	helpers.it("writes nothing of any other answer, and says what came", function()
		with_files(function(files, world)
			for _, case in ipairs({
				{ { status = 404, body = "mots" }, "HTTP 404 ", false }, { { status = 0, error = "timeout" }, "HTTP 0 timeout", false },
				{ { status = 0, error = "offline", failure_receipt = "no network" }, "HTTP 0 offline", true },
				{ { status = 200 }, "HTTP 200 ", false }, { { status = 200, body = "mot" }, "the answer has 3 bytes, not 4" },
				{ { status = 302, headers = "Location: /" }, "HTTP 302 ", false },
				{ { status = 302, headers = { [1] = "https://b.org/", Location = 3, Server = "https://b.org/" } }, "HTTP 302 ", false },
				{ { status = 299, headers = { Location = "https://b.org/" } }, "HTTP 299 ", false },
				{ { status = 400, headers = { Location = "https://b.org/" } }, "HTTP 400 ", false },
				{ { status = 302, headers = { Location = "http://b.org/https://" } }, "a redirect away from HTTPS" },
			}) do
				helpers.assert_eq(fetched(files, world, { case[1], WHOLE }), { { n = case[3] == nil and 2 or 4, false, case[2],
					case[3], case[3] ~= nil and case[1].status or nil } }, case[2])
			end
			helpers.assert_eq({ #world.asked, world.writes }, { 10, {} })
		end)
	end)

	helpers.it("follows three redirects, however the header is written, and no fourth", function()
		with_files(function(files, world)
			local function to(status, name, address) return { status = status, headers = { [name] = address } } end
			local hops = { to(300, "Location", "https://b.org/"), to(399, "location", "https://c.org/"),
				to(302, "LOCATION", "https://d.org/") }
			helpers.assert_eq(fetched(files, world, { hops[1], hops[2], hops[3], WHOLE }), { { n = 1, true } })
			helpers.assert_eq(world.asked, { "https://example.org/a", "https://b.org/", "https://c.org/", "https://d.org/" })
			world.asked = {}
			helpers.assert_eq(fetched(files, world, { hops[3] }), { { n = 4, false, "HTTP 302 ", false, 302 } })
			helpers.assert_eq(#world.asked, 4)
		end)
	end)

	helpers.it("says why a download was refused", function()
		with_files(function(files, world)
			for _, case in ipairs({ { function() error("no worker", 0) end, "no worker" }, { function() return false end, "false" },
				{ function() return 1 end, "1" } }) do
				local told = {}
				world.get = case[1]
				files.fetch("https://example.org/a", "/cache/a", 4, function(...) told[#told + 1] = { ... } end)
				helpers.assert_eq(told, { { false, "the download was refused: " .. case[2] } })
			end
		end)
	end)
end

helpers.describe("word downloads (macOS)", function()
	register_engine()
	register_files()
	register_download()
end)
