--- tests/unit/metrics/engine/storage/test_open_rows.lua

--- ==============================================================================
--- MODULE: The Typing Row Still Being Written
--- DESCRIPTION:
--- A periodic write leaves the row being typed out of the database and puts it
--- back afterwards. Only the newest run of an application, still warm, is that
--- row: every older one is finished and must never take another key.
--- ==============================================================================

local helpers = require("tests.helpers")
local OpenRows = require("metrics.engine.journal.open_rows")
local RowFormat = require("metrics.engine.journal.row_format")

local NOW = 1000000

--- The longest silence after which a row is still open.
local function idle_gap()
	local gap = 0
	while not RowFormat.is_idle(gap) do gap = gap + 1000 end
	return gap
end

local function run(last_key_ms, opened_ms, closed)
	return { last_key_ms = last_key_ms, opened_ms = opened_ms, closed = closed }
end

helpers.describe("metrics rows: what a periodic write holds back", function()
	helpers.it("holds the newest warm run and closes every older one", function()
		local first, second, third = run(NOW - 300), run(NOW - 200), run(NOW - 100)
		local streams = { editor = { runs = { first, second, third } } }
		local held = OpenRows.hold(streams, NOW)
		helpers.assert_true(rawequal(held.editor, third))
		helpers.assert_eq(streams.editor.runs, { first, second })
		helpers.assert_eq({ first.closed, second.closed, third.closed }, { true, true })
	end)

	helpers.it("writes a run gone quiet, never to be added to again", function()
		local quiet = run(NOW - idle_gap())
		local streams = { editor = { runs = { quiet } } }
		helpers.assert_eq(OpenRows.hold(streams, NOW), {})
		helpers.assert_eq(streams.editor.runs, { quiet })
		helpers.assert_eq(quiet.closed, true)
	end)

	helpers.it("judges a run without a key by when it opened, and one without either as finished", function()
		local opened, unknown = run(nil, NOW - 10), run(nil, nil)
		local streams = { editor = { runs = { opened } }, shell = { runs = { unknown } } }
		local held = OpenRows.hold(streams, NOW)
		helpers.assert_true(rawequal(held.editor, opened))
		helpers.assert_nil(held.shell)
		helpers.assert_eq(unknown.closed, true)
	end)

	helpers.it("leaves a closed run and an empty stream as they are", function()
		local done = run(NOW - 10, nil, true)
		local streams = { editor = { runs = { done } }, shell = { runs = {} } }
		helpers.assert_eq(OpenRows.hold(streams, NOW), {})
		helpers.assert_eq(streams, { editor = { runs = { done } }, shell = { runs = {} } })
	end)
end)

helpers.describe("metrics rows: putting the held run back", function()
	helpers.it("appends it to what the application has typed since, or to a new stream", function()
		local held_editor, held_shell, newer = run(1), run(2), run(3)
		local streams = { editor = { runs = { newer } } }
		OpenRows.reinstall(streams, { editor = held_editor, shell = held_shell })
		helpers.assert_eq(#streams.editor.runs, 2)
		helpers.assert_true(rawequal(streams.editor.runs[2], held_editor))
		helpers.assert_true(rawequal(streams.shell.runs[1], held_shell))
		helpers.assert_eq(#streams.shell.runs, 1)
	end)
end)
