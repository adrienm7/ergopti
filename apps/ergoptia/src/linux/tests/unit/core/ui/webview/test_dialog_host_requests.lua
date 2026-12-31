--- tests/unit/core/ui/webview/test_dialog_host_requests.lua

--- ==============================================================================
--- MODULE: Dialog Host Requests
--- DESCRIPTION:
--- What the dialog program accepts on its command line, what it refuses, the
--- private text it consumes, how it publishes an answer, the record of a
--- guarded run and how it binds GTK. No display is opened.
--- ==============================================================================

local h = require("tests.helpers")
local Host = h.load_module("core.ui.ui.dialog_host")
--- The product's display name, as the app folders spell it.
local PRODUCT = require("core.fs._generated.app_dirs").macos.folder_name

--- A writer double that keeps what it received.
local function sink()
	local writer = { text = "" }
	function writer:write(...)
		for index = 1, select("#", ...) do self.text = self.text .. tostring((select(index, ...))) end
		return self
	end
	function writer:flush() return self end
	return writer
end

--- A private folder for one case, removed afterwards.
local function in_folder(body)
	local luv = require("luv")
	local folder = assert(luv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/dialog-host.XXXXXX"))
	local ok, failure = pcall(body, folder)
	for _, name in ipairs({ "text", "record" }) do os.remove(folder .. "/" .. name) end
	luv.fs_rmdir(folder)
	if not ok then error(failure, 0) end
end

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	file:write(text)
	file:close()
end

h.describe("dialog host: command line", function()
	h.it("reads options in both spellings, switches, columns and values", function()
		local request = Host.parse({ "--entry", "--title", "T", "--text=a=b", "plain", "--hide-text", "-x", "--",
			"--save", "--" })
		h.assert_eq(request, { kind = "entry", options = { title = "T", text = "a=b", ["hide-text"] = true },
			columns = {}, values = { "plain", "-x", "--save", "--" } })
		request = Host.parse({ "--list", "--column", "a", "--column=b", "1", "2", "--print-column=2",
			"--hide-column", "1", "--width=300", "--height=200" })
		h.assert_eq(request.columns, { "a", "b" })
		h.assert_eq(request.options, { ["print-column"] = 2, ["hide-column"] = 1, width = 300, height = 200 })
		h.assert_eq(Host.parse({ "--question", "--text=" }).options.text, "")
		h.assert_eq(Host.parse({ "--question", "--extra-button=Later" }).options["extra-button"], "Later")
		h.assert_eq(Host.parse({ "--file-selection", "--save" }).options.save, true)
		h.assert_eq(Host.parse({ "--entry", "--accept=symbol" }).options.accept, "symbol")
		h.assert_eq(Host.parse({ "--entry", "--accept=symbol-or-empty" }).options.accept, "symbol-or-empty")
		h.assert_eq(Host.parse({ "--question", "--text-file=/p" }).options["text-file"], "/p")
		h.assert_eq(Host.parse({ "--list", "--column=a" }).values, {})
	end)

	h.it("refuses a command line it cannot show, naming why", function()
		local cases = {
			{ {}, "no dialog kind" },
			{ { "--title=x" }, "no dialog kind" },
			{ { "--info", 4 }, "argument 2 is not a string" },
			{ { "--info", "--error" }, "two dialog kinds: info and error" },
			{ { "--info=1" }, "unknown option --info=1" },
			{ { "--info", "--save=1" }, "unknown option --save=1" },
			{ { "--info", "--nope" }, "unknown option --nope" },
			{ { "--info", "--title" }, "--title needs a value" },
			{ { "--info", "stray" }, "unexpected value stray" },
			{ { "--info", "--extra-button=x" }, "--extra-button applies to a question only" },
			{ { "--question", "--extra-button=" }, "--extra-button needs a label" },
			{ { "--question", "--text-file=/p", "--text=a" }, "--text and --text-file" },
			{ { "--entry", "--save" }, "--save applies to a file only" },
			{ { "--file-selection", "--save", "--directory" }, "--save applies to a file only" },
			{ { "--question", "--accept=symbol" }, "--accept applies to an entry only" },
			{ { "--entry", "--accept=other" }, "unknown --accept rule other" },
			{ { "--entry", "--width=0" }, "--width must be a positive integer" },
			{ { "--entry", "--height=1.5" }, "--height must be a positive integer" },
			{ { "--entry", "--print-column=x" }, "--print-column must be a positive integer" },
			{ { "--entry", "--hide-column=-1" }, "--hide-column must be a positive integer" },
			{ { "--list" }, "a list needs at least one --column" },
			{ { "--list", "--column=a", "--column=b", "1" }, "the list values do not fill whole rows" },
			{ { "--list", "--column=a", "--print-column=2" }, "--print-column names no column" },
			{ { "--list", "--column=a", "--hide-column=2" }, "--hide-column names no column" },
		}
		for index, case in ipairs(cases) do
			local request, reason = Host.parse(case[1])
			h.assert_nil(request, "case " .. index)
			h.assert_eq(reason, case[2], "case " .. index)
		end
		h.assert_eq(Host.parse({ "--entry", "--width=1" }).options.width, 1)
		local ok, failure = pcall(Host.parse, "--info")
		h.assert_eq(ok, false)
		h.assert_contains(tostring(failure), "argv must be a table")
	end)

	h.it("splits the values into whole rows", function()
		h.assert_eq(Host.rows({ columns = { "a", "b" }, values = { "1", "2", "3", "4" } }), { { "1", "2" }, { "3", "4" } })
		h.assert_eq(Host.rows({ columns = { "a" }, values = {} }), {})
	end)

	h.it("splits a file filter into its name and patterns", function()
		h.assert_eq({ Host.file_filter("  Images | *.png  *.jpg  ") }, { "Images", { "*.png", "*.jpg" } })
		h.assert_eq({ Host.file_filter("*.json") }, { "*.json", { "*.json" } })
	end)
end)

h.describe("dialog host: command line (2)", function()
	h.it("names its exit statuses, and a window after the product unless told", function()
		h.assert_eq({ Host.EXIT_ACCEPTED, Host.EXIT_CANCELLED, Host.EXIT_USAGE, Host.EXIT_UNAVAILABLE,
			Host.EXIT_IO_ERROR }, { 0, 1, 2, 69, 74 })
		h.assert_eq(Host.window_title({ options = {} }), PRODUCT)
		h.assert_eq(Host.window_title({ options = { title = "" } }), "")
		h.assert_eq(Host.window_title({ options = { title = "T" } }), "T")
	end)

	h.it("accepts exactly one character for a wrap symbol, or none for a closing one", function()
		local one, optional = Host.ACCEPT_RULES.symbol, Host.ACCEPT_RULES["symbol-or-empty"]
		h.assert_eq({ one("é"), one(""), one("ab") }, { true, false, false })
		h.assert_eq({ optional("é"), optional(""), optional("ab") }, { true, true, false })
	end)
end)

--- Runs main with a binder that only reports it was reached.
local function main(argv, binder)
	local out, err = sink(), sink()
	return Host.main(argv, out, err, binder), out, err
end

h.describe("dialog host: running a request", function()
	h.it("says why a command line or a display is refused", function()
		local bound = 0
		local status, out, err = main({ "--nope" }, function() bound = bound + 1 end)
		h.assert_eq(status, 2)
		h.assert_eq(err.text, "ergopti dialog: unknown option --nope\n")
		h.assert_eq(bound, 0)
		status, out, err = main({ "--info" }, function() return nil, "no screen" end)
		h.assert_eq(status, 69)
		h.assert_eq(err.text, "ergopti dialog: no screen\n")
		h.assert_eq(out.text, "")
	end)

	h.it("consumes the private text file before binding GTK", function()
		in_folder(function(folder)
			local path = folder .. "/text"
			write(path, "a secret")
			local present
			local status = main({ "--question", "--text-file=" .. path }, function()
				present = read(path)
				return nil, "stop"
			end)
			h.assert_eq(status, 69)
			h.assert_nil(present, "already deleted")
		end)
	end)

	h.it("closes the private text file it read", function()
		local open, closed = io.open, 0
		io.open = function(path, ...)
			if path ~= "/private/text" then return open(path, ...) end
			return { read = function() return "a secret" end, close = function() closed = closed + 1; return true end }
		end
		local ok, failure = pcall(main, { "--question", "--text-file=/private/text" }, function() return nil, "stop" end)
		io.open = open
		if not ok then error(failure, 0) end
		h.assert_eq(closed, 1)
	end)

	h.it("fails rather than show a text it cannot read and remove", function()
		local function refused(path)
			local bound = 0
			local status, _, err = main({ "--question", "--text-file=" .. path }, function() bound = bound + 1 end)
			h.assert_eq(status, 74)
			h.assert_eq(err.text, "ergopti dialog: the --text-file cannot be read and removed\n")
			h.assert_eq(bound, 0)
		end
		refused("/nonexistent/dialog-text")
		in_folder(function(folder)
			local path = folder .. "/text"
			write(path, "a secret")
			local remove = os.remove
			os.remove = function() return nil, "busy" end
			local ok, failure = pcall(refused, path)
			os.remove = remove
			if not ok then error(failure, 0) end
		end)
	end)
end)

h.describe("dialog host: running a request (2)", function()
	h.it("fails when the answer cannot be written out", function()
		local answer_lib = function()
			return { gtk = setmetatable({}, { __index = function(_, name)
				return function()
					if name == "gtk_dialog_run" then return -5 end
					if name == "gtk_entry_get_text" then return "answer" end
					return name
				end
			end }), ffi = { string = function(value) return value end }, glib = { g_dgettext = function(_, id) return id end } }
		end
		local breaks = {
			write_raises = function(out) out.write = function() error("closed") end end,
			write_refused = function(out) out.write = function() return nil end end,
			flush_raises = function(out) out.flush = function() error("closed") end end,
			flush_refused = function(out) out.flush = function() return false end end,
		}
		for name, break_out in pairs(breaks) do
			local out, err = sink(), sink()
			break_out(out)
			h.assert_eq(Host.main({ "--entry" }, out, err, answer_lib), 74, name)
			h.assert_eq(err.text, "ergopti dialog: could not publish the answer\n", name)
		end
		local out, broken = sink(), sink()
		out.write = function() return nil end
		broken.write = function() error("closed too") end
		h.assert_eq(Host.main({ "--entry" }, out, broken, answer_lib), 74, "a closed stderr changes nothing")
		local status, accepted = main({ "--entry" }, answer_lib)
		h.assert_eq({ status, accepted.text }, { 0, "answer\n" })
	end)
end)

h.describe("dialog host: guarded run", function()
	h.it("records the refused dialog and its case instead of showing it", function()
		in_folder(function(folder)
			local record, err = folder .. "/record", sink()
			h.assert_eq(Host.refuse_guarded({ "--info", "--title=A" }, record, "case one", err), 69)
			h.assert_eq(err.text, "ergopti dialog: refused under the test runner\n")
			Host.refuse_guarded({ "--entry" }, record, "", sink())
			Host.refuse_guarded({ "--list", "--column=a" }, record, nil, sink())
			h.assert_eq(read(record), "case one\t--info A\noutside any test case\t--entry \n"
				.. "outside any test case\t--list \n")
		end)
	end)

	h.it("reports refused arguments and an unwritable record", function()
		in_folder(function(folder)
			local err = sink()
			h.assert_eq(Host.refuse_guarded({ "--nope" }, folder .. "/record", nil, err), 2)
			h.assert_eq(err.text, "ergopti dialog: unknown option --nope\n")
			h.assert_nil(read(folder .. "/record"))
		end)
		local err = sink()
		h.assert_eq(Host.refuse_guarded({ "--info" }, "/nonexistent/record", nil, err), 74)
		h.assert_eq(err.text, "ergopti dialog: the test runner's dialog record cannot be written: /nonexistent/record\n")
		h.assert_eq(Host.refuse_guarded({ "--info" }, "/dev/full", nil, sink()), 74, "a full disk is no record")
	end)
end)

--- Binds over a scripted ffi.
--- @param present table Sonames that load.
--- @param display number gtk_init_check's answer.
local function bind_with(present, display)
	local tried = {}
	local ffi = {
		cdef = function(text) tried.declared = text:find("gtk_init_check", 1, true) ~= nil end,
		load = function(name)
			tried[#tried + 1] = name
			if not present[name] then error("absent") end
			return { name = name, gtk_init_check = function() return display end }
		end,
	}
	local held = package.loaded.ffi
	package.loaded.ffi = ffi
	local ok, lib, reason = pcall(Host.bind)
	package.loaded.ffi = held
	assert(ok, lib)
	return lib, reason, tried, ffi
end

h.describe("dialog host: GTK binding", function()
	h.it("loads the three libraries, newest soname first, and opens the display", function()
		local present = { ["libgtk-3.so.0"] = true, ["libglib-2.0.so.0"] = true, ["libgobject-2.0.so.0"] = true }
		local lib, _, tried, ffi = bind_with(present, 1)
		h.assert_eq(tried.declared, true)
		h.assert_eq({ tried[1], tried[2], tried[3] }, { "libgtk-3.so.0", "libglib-2.0.so.0", "libgobject-2.0.so.0" })
		h.assert_true(lib.ffi == ffi)
		h.assert_eq({ lib.gtk.name, lib.glib.name, lib.gobject.name },
			{ "libgtk-3.so.0", "libglib-2.0.so.0", "libgobject-2.0.so.0" })
		lib = bind_with({ ["libgtk-3.so"] = true, ["libglib-2.0.so"] = true, ["libgobject-2.0.so"] = true }, 1)
		h.assert_eq({ lib.gtk.name, lib.glib.name, lib.gobject.name },
			{ "libgtk-3.so", "libglib-2.0.so", "libgobject-2.0.so" })
	end)

	h.it("says why nothing can be shown", function()
		local all = { "libgtk-3.so.0", "libglib-2.0.so.0", "libgobject-2.0.so.0" }
		for _, missing in ipairs(all) do
			local present = {}
			for _, name in ipairs(all) do present[name] = name ~= missing end
			h.assert_eq(select(2, bind_with(present, 1)), "GTK 3 is not installed", missing)
		end
		local lib, reason = bind_with({ [all[1]] = true, [all[2]] = true, [all[3]] = true }, 0)
		h.assert_nil(lib)
		h.assert_eq(reason, "GTK 3 cannot open the display")
	end)
end)
