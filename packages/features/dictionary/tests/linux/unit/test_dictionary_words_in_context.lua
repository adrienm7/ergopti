--- tests/unit/dictionary/test_dictionary_words_in_context.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Linux) — The Word Engine Shared With The Phones
--- DESCRIPTION:
--- What the layer hands the daemon from the word engine shared with the phones:
--- a correction and a completion, the word it learns, the word Backspace keeps,
--- the languages it follows.
--- Then the transaction that brings a language's words (word_files.lua), on
--- recorded effects: checked before it is kept, one download at a time.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")

local WORD_FILES = "dictionary.engine.word_files"
local LOGGER = "core.logger.engine.shim"

--- A layer whose word engine answers, only as a case says.
local function words_ready(adjust)
	return Fixture.initialised(function(state, ports)
		state.words.ready, state.words.slips, state.words.endings = true, {}, {}
		if adjust then adjust(state, ports) end
	end)
end





-- ==============================
-- ==============================
-- ======= 1/ The layer =========
-- ==============================
-- ==============================

helpers.describe("dictionary layer with the word engine shared with the phones", function()
	helpers.it("corrects from the text before the cursor, as an autocorrection hotstring", function()
		local layer, state = words_ready(function(s)
			s.words.slips.sius = { text = "suis", kind = "edit" }
		end)
		helpers.assert_eq(layer.is_ready(), true)
		helpers.assert_eq(Fixture.results(layer.correction(Fixture.finished("je sius ", { learnable = true }))), { n = 1, {
			trigger = "sius", typed_trigger = "sius", replacement = "suis", backspace_count = 5, terminator = " ",
			end_char = true, consume_terminator = false, replay_terminator = " ", final_result = false,
			group = "ledger_category", section = "ledger_section", is_private = false,
			dictionary = { kind = "edit", word = "sius", learnable = true },
		} })
		helpers.assert_eq(state.words.calls, { { n = 4, "correct", "je sius", "normal", " " } })
	end)

	helpers.it("says what kind of mistake it corrected, never the word", function()
		local layer, state = words_ready(function(s) s.words.slips.sius = { text = "suis", kind = "edit" } end)
		Recorder.take(state.lines)
		layer.correction(Fixture.finished("je sius "))
		helpers.assert_eq(state.lines, { "debug dictionary.layer Correction (edit): 4 char(s) replaced." })
	end)

	helpers.it("keeps the word typed when Backspace takes a correction back", function()
		local layer, state = words_ready()
		layer.undone({ kind = "edit", word = "sius" })
		layer.undone({ kind = "accent", language = "fr" })
		layer.undone(nil)
		helpers.assert_eq(state.words.calls, { { n = 2, "keep", "sius" } })
	end)
end)

helpers.describe("the bubble with the word engine shared with the phones", function()
	helpers.it("offers the best ending of the word typed, and Tab types its missing letters", function()
		local layer, state = words_ready(function(s) s.words.endings.pe = "peux" end)
		helpers.assert_eq(Fixture.results(layer.on_key(Fixture.typing("je pe"))), { n = 1, true })
		helpers.assert_eq(state.words.calls, { { n = 4, "best_ending", "pe", "je pe", "normal" } })
		helpers.assert_eq(state.shown[1].to_type, "peux")
		helpers.assert_eq(state.shown[1].chunks, { { type = "equal", text = "pe" }, { type = "insert", text = "ux" } })
		helpers.assert_eq(state.shown[1].shortcut_label, "<key.accept>")
		helpers.assert_eq(Fixture.results(layer.handle_shortcut(Fixture.press({}))), { n = 1, true })
		local injected = Fixture.calls_of(state, "inject")
		helpers.assert_eq(injected[1][1], 0)
		helpers.assert_eq(injected[1][2], "ux")
		helpers.assert_eq(Fixture.calls_of(state, "record_completion"), { { n = 4, "pe", "peux", 0, "ledger_category" } })
	end)

	helpers.it("offers a correction instead of making it, and Tab types it over the words it reads", function()
		local layer, state = words_ready(function(s)
			s.settings.correct, s.settings.completion = "offer", false
			s.words.corrections["la homme"] = { text = "l’homme", erase = 8, kind = "join", word = "la homme" }
			s.words.offers["la homme"] = s.words.corrections["la homme"]
		end)
		helpers.assert_eq(Fixture.results(layer.on_key(Fixture.typing("la homme"))), { n = 1, true })
		helpers.assert_eq(state.shown[1].chunks, { { type = "insert", text = "l’homme" } })
		helpers.assert_eq(Fixture.results(layer.handle_shortcut(Fixture.press({}))), { n = 1, true })
		local injected = Fixture.calls_of(state, "inject")
		helpers.assert_eq({ injected[1][1], injected[1][2] }, { 8, "l’homme" })
		helpers.assert_eq(Fixture.results(layer.correction(Fixture.finished("la homme "))), { n = 2, nil, "off" },
			"the end of the word changes nothing")
	end)

	helpers.it("offers the word that follows after a space, never after another end of word", function()
		local layer, state = words_ready(function(s)
			s.words.following["je "], s.words.following["je,"] = "suis", "suis"
		end)
		helpers.assert_eq(Fixture.results(layer.on_key(Fixture.typing("je,", { is_terminator = true }))),
			{ n = 2, false, "word_end" })
		helpers.assert_eq(Fixture.results(layer.on_key(Fixture.typing("je ", { is_terminator = true }))), { n = 1, true })
		helpers.assert_eq(state.shown[1].to_type, "suis")
		helpers.assert_eq(Fixture.results(layer.on_key(Fixture.typing("tu ", { is_terminator = true }))),
			{ n = 2, false, "no_completion" })
	end)
end)

helpers.describe("what the word engine shared with the phones is told", function()
	helpers.it("tells the word engine each letter erased, once it answers", function()
		local layer, state = words_ready(function(s) s.buffer = "je siu" end)
		layer.erased()
		helpers.assert_eq(state.words.calls, { { n = 2, "erased", "je siu" } })
		state.words.ready = false
		layer.erased()
		helpers.assert_eq(#state.words.calls, 1)
	end)

	helpers.it("follows the languages of the settings, and lets them go when both switches are off", function()
		local layer, state = words_ready(function(s) s.typed_lists = { { "en" }, { "de", "fr" } } end)
		layer.apply_settings("test")
		helpers.assert_eq(state.words.calls, {
			{ n = 2, "configure", { grammar = true, words_mild = false, learn_times = 2, completion = true } },
			{ n = 4, "follow", { "fr" }, { { "en" }, { "de", "fr" } }, state.settings.next_word },
		})
		Recorder.take(state.words.calls)
		state.settings.correct, state.settings.completion = "off", false
		helpers.assert_eq(layer.apply_settings("test"), "off")
		helpers.assert_eq(state.words.calls, { { n = 1, "release" } })
	end)
end)

helpers.describe("dictionary layer learning the words typed", function()
	helpers.it("learns a word it leaves, never one of a protected field", function()
		local layer, state = words_ready()
		helpers.assert_eq(Fixture.results(layer.correction(Fixture.finished("le zorblax ", { learnable = true }))), { n = 2, nil, "no_correction" })
		helpers.assert_eq(state.words.calls, { { n = 4, "correct", "le zorblax", "normal", " " }, { n = 3, "learn", "le zorblax", " " } })
		Recorder.take(state.words.calls)
		helpers.assert_eq(Fixture.results(layer.correction(Fixture.finished("le zorblax ", { blocked = true }))),
			{ n = 2, nil, "protected_field" })
		helpers.assert_eq(state.words.calls, {}, "nothing typed in a protected field is read")
	end)

	helpers.it("learns nothing in a window that may not teach", function()
		local layer, state = words_ready()
		helpers.assert_eq(Fixture.results(layer.correction(Fixture.finished("le zorblax ", { learnable = false }))),
			{ n = 2, nil, "no_correction" })
		helpers.assert_eq(state.words.calls, { { n = 4, "correct", "le zorblax", "normal", " " } })
	end)

	helpers.it("learns nothing new once the switch is off, and still keeps the word of a correction taken back", function()
		local layer, state = words_ready(function(s) s.settings.learn = false end)
		helpers.assert_eq(Fixture.results(layer.correction(Fixture.finished("le zorblax ", { learnable = true }))), { n = 2, nil, "no_correction" })
		helpers.assert_eq(state.words.calls, { { n = 4, "correct", "le zorblax", "normal", " " } })
		layer.undone({ kind = "edit", word = "sius" })
		helpers.assert_eq(state.words.calls[2], { n = 2, "keep", "sius" })
	end)

	helpers.it("learns without correcting while completion alone is on, never in a protected field", function()
		local layer, state = words_ready(function(s)
			s.settings.correct = "off"
			s.words.slips.sius = { text = "suis", kind = "edit" }
		end)
		helpers.assert_eq(Fixture.results(layer.correction(Fixture.finished("je sius ", { learnable = true }))), { n = 2, nil, "off" })
		helpers.assert_eq(state.words.calls, { { n = 3, "learn", "je sius", " " } })
		Recorder.take(state.words.calls)
		helpers.assert_eq(Fixture.results(layer.correction(Fixture.finished("je sius ", { blocked = true }))),
			{ n = 2, nil, "protected_field" })
		state.settings.learn = false
		helpers.assert_eq(Fixture.results(layer.correction(Fixture.finished("je sius ", { learnable = true }))), { n = 2, nil, "off" })
		helpers.assert_eq(state.words.calls, {})
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ The files =========
-- ==============================
-- ==============================

local DIR = "/data/dictionary/words"
-- « 3\nfr\nmots » as gzip packs it: the file a download writes, before it is unpacked.
local PACKED = ("1f8b080000000000020333e64a2be2cacd2f2906007206d18c09000000"):gsub("%x%x",
	function(hex) return string.char(tonumber(hex, 16)) end)
local OFFER = { code = "fr", url = "https://example.org/v1.2.3/words-fr.gz", bytes = 10, sha256 = string.rep("ab", 32),
	name = "words-fr-abababababababab.txt" }

--- Word files over recorded effects: a folder of names, and answers a case sets.
local function files_over(names)
	local state = { names = names, events = {}, arrived = {}, size = 10, digest = OFFER.sha256 }
	local function event(...) state.events[#state.events + 1] = table.concat({ ... }, " ") end
	local logger, lines = Recorder.logger()
	--- How each line was logged, in order.
	function state.levels()
		local levels = {}
		for i, line in ipairs(lines) do levels[i] = line:match("^%a+") end
		return levels
	end
	local Files = Recorder.with_modules({ [WORD_FILES] = false, [LOGGER] = logger }, function()
		return require(WORD_FILES)
	end)
	state.files = Files.new({
		dir = DIR, offers = { OFFER }, kind = require("dictionary.engine.words.packed").WORDS,
		list = function() return state.names end,
		ensure_dir = function() return true end,
		fetch = function(url, path, bytes, done) event("fetch", url, path, bytes); state.fetched = done end,
		size = function() return state.size end,
		sha256 = function(path, done) event("sha256", path); done(state.digest) end,
		read = function(path) event("read", path); return PACKED end,
		write = function(path, text) event("write", path, text); return true end,
		defer = function(fn) fn() end,
		later = function(fn) state.retry = fn end,
		rename = function(from, to)
			event("rename", from, to)
			state.names[#state.names + 1] = to:match("[^/]+$")
			return true
		end,
		delete = function(path)
			event("delete", path)
			local name = path:match("[^/]+$")
			for i, other in ipairs(state.names) do
				if other == name then table.remove(state.names, i) break end
			end
			return true
		end,
		arrived = function(code) state.arrived[#state.arrived + 1] = code end,
	})
	return state
end

helpers.describe("word files (Linux)", function()
	helpers.it("downloads the words of a language once, checks them, then puts them in place", function()
		local state = files_over({ "words-fr-0123456789abcdef.txt" })
		helpers.assert_eq(state.files:stored("fr"), DIR .. "/words-fr-0123456789abcdef.txt", "an earlier version serves")
		state.files:sync({ "fr" })
		state.files:sync({ "fr" })
		helpers.assert_eq(state.events, { "fetch " .. OFFER.url .. " " .. DIR .. "/" .. OFFER.name .. ".part.gz 10" },
			"one download, asked twice")
		state.fetched(true)
		helpers.assert_eq(state.events, {
			"fetch " .. OFFER.url .. " " .. DIR .. "/" .. OFFER.name .. ".part.gz 10",
			"sha256 " .. DIR .. "/" .. OFFER.name .. ".part.gz",
			"read " .. DIR .. "/" .. OFFER.name .. ".part.gz",
			"write " .. DIR .. "/" .. OFFER.name .. ".part 3\nfr\nmots",
			"rename " .. DIR .. "/" .. OFFER.name .. ".part " .. DIR .. "/" .. OFFER.name,
			"delete " .. DIR .. "/" .. OFFER.name .. ".part.gz",
			"delete " .. DIR .. "/" .. OFFER.name .. ".part",
			"delete " .. DIR .. "/words-fr-0123456789abcdef.txt",
		})
		helpers.assert_eq(state.arrived, { "fr" })
		helpers.assert_eq(state.files:stored("fr"), DIR .. "/" .. OFFER.name)
	end)

	helpers.it("keeps nothing of a file of another size or digest", function()
		for _, case in ipairs({ { size = 9 }, { digest = string.rep("cd", 32) } }) do
			local state = files_over({})
			state.size = case.size or state.size
			state.digest = case.digest or state.digest
			state.files:sync({ "fr" })
			state.fetched(true)
			helpers.assert_eq(state.arrived, {}, "nothing arrived")
			helpers.assert_eq(state.files:stored("fr"), nil, "nothing is in place")
			for _, event in ipairs(state.events) do
				helpers.assert_eq(event:match("^write") or event:match("^rename"), nil, "nothing unchecked is unpacked")
			end
		end
	end)

	helpers.it("keeps nothing of a file that does not unpack", function()
		local state = files_over({})
		state.files.deps.read = function() return PACKED:sub(1, 12) end
		state.files:sync({ "fr" })
		state.fetched(true)
		helpers.assert_eq(state.arrived, {})
		helpers.assert_eq(state.files:stored("fr"), nil)
	end)

	helpers.it("deletes the words of a language no longer written", function()
		local state = files_over({ OFFER.name })
		state.files:sync({})
		helpers.assert_eq(state.events, { "delete " .. DIR .. "/" .. OFFER.name })
		helpers.assert_eq(state.files:stored("fr"), nil)
	end)

	helpers.it("says calmly that the computer has no network, once, and asks again later", function()
		local state = files_over({})
		state.files:sync({ "fr" })
		state.fetched(false, "no network", true)
		state.retry()
		state.fetched(false, "no network", true)
		state.retry()
		state.fetched(false, "HTTP 404")
		helpers.assert_eq(state.levels(), { "start", "info", "start", "debug", "start", "error" })
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ The downloads =========
-- ==================================
-- ==================================

--- The effect that downloads, over an operation a case describes, and what it told.
local function fetched_with(operation, started)
	local told, cancelled = {}, 0
	operation.cancel = function() cancelled = cancelled + 1 end
	local deps = Recorder.with_modules({
		["dictionary.engine.word_downloads"] = false,
		[WORD_FILES] = { new = function(deps) return deps end, UNFOLLOWED = require(WORD_FILES).UNFOLLOWED },
		["core.network.adapters.http_client"] = { download = function() return started, operation end },
	}, function()
		return require("dictionary.engine.word_downloads").files({ languages = {} }, nil, print, print, print,
			require("dictionary.engine.words.packed").WORDS)
	end)
	deps.fetch(OFFER.url, DIR .. "/x", OFFER.bytes, function(...) told[#told + 1] = { ... } end)
	return told, cancelled
end

helpers.describe("the download of a word file (Linux)", function()
	helpers.it("says why the client took none", function()
		local told = fetched_with({ settled_result = function() return { ok = false, error = "HTTP client stopped" } end }, false)
		helpers.assert_eq(told, { { false, "the download was not admitted: HTTP client stopped" } })
	end)

	helpers.it("gives up a download whose end cannot be followed, so that the other languages come", function()
		local told, cancelled = fetched_with({ on_settled = function() return false end }, true)
		helpers.assert_eq(told, { { false, "the end of the download could not be followed" } })
		helpers.assert_eq(cancelled, 1)
	end)

	helpers.it("tells a computer without a network from a refusal", function()
		for _, case in ipairs({ { { backend = "native_socket", stage = "connect", failure_provenance = "verified",
			native_errno_domain = "posix", native_errno = "ENETUNREACH" }, true }, { {}, false } }) do
			local told = fetched_with({
				is_settled = function() return true end,
				on_settled = function() return true end,
				settled_result = function() return { ok = false, status = 0, error = "failed", failure_receipt = case[1] } end,
			}, true)
			helpers.assert_eq(told, { { false, "failed", case[2], 0 } })
		end
	end)
end)
