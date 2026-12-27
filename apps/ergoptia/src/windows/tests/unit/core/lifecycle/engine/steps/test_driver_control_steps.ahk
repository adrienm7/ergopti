; tests/unit/core/lifecycle/engine/steps/test_driver_control_steps.ahk

; ==============================================================================
; MODULE: Reload Asked From Outside
; DESCRIPTION:
; The declaration of the control, the requests and the results it judges, then a
; session started, asked and retired (driver_control_body.ahk). A line is what is
; given, the state of the session, its files, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class _DCSPiece {
	static Tagged := ",.tmp-PID,0,0,0,1,,DriverControl_LeaveUnflushed=1)"
	static Session := '{"schema":1,"driver":"windows","pid":OWN,"token":"TOKEN"}\n'
	static Requested := '{"schema":1,"request_id":"id-1","state":"requested","driver_pid":OWN,"successor_pid":66}\n'
	static Busy := '{"schema":1,"request_id":"id-1","state":"refused","driver_pid":OWN,"reason":"busy"}\n'
	static Refused := '{"schema":1,"request_id":"id-1","state":"refused","driver_pid":OWN,"reason":"refused"}\n'
	static Failed := '{"schema":1,"request_id":"id-1","state":"refused","driver_pid":OWN,"reason":"failed"}\n'
	static Malformed := '{"schema":1,"request_id":null,"state":"refused","driver_pid":OWN,"reason":"malformed"}\n'
	static Done := '{"schema":1,"request_id":"i","state":"completed","driver_pid":5,"successor_pid":5}\n'
	static Lit := " active started handled 1 "
	static Files := "known heard files driver_control.json,o.txt,s.json | "
	static Taken := "read(r.txt,300) delete(r.txt) pending "
	static Admitted := "I<Reload request id-1 admitted; the reload owner decides.> reload(0,0,1,1) "
	static Given := " I<Reload request id-1 requested; successor pid 66 completes it once ready.>!"
	static Opened := "control(m,t,r,1,1,c) listen "
	static Ready := "control(777,timer,ready,1,1,created) listen "
	static Undone := "raised Error The driver control "
	static Read := " | read(d)"
}

; The declaration.
__DCS_Declared() {
	P := _DCSPiece
	return ["declared", "13" . P.Read,
		"declared nowhere", P.Undone . "declaration could not be read: d" . P.Read,
		"declared as a list", P.Undone . "declaration is not an object." . P.Read,
		"declared without files", P.Undone . "declaration lacks files." . P.Read,
		"declared without folders", P.Undone . "declaration lacks folders." . P.Read,
		"declared without max_request_bytes", P.Undone . "declaration lacks max_request_bytes." . P.Read,
		"declared without pending_ttl_seconds", P.Undone . "declaration lacks pending_ttl_seconds." . P.Read,
		"declared without reasons", P.Undone . "declaration lacks reasons." . P.Read,
		"declared without request_id_pattern", P.Undone . "declaration lacks request_id_pattern." . P.Read,
		"declared without schema", P.Undone . "declaration lacks schema." . P.Read,
		"declared without states", P.Undone . "declaration lacks states." . P.Read,
		"declared without timeout_reason", P.Undone . "declaration lacks timeout_reason." . P.Read,
		"declared without token_hex_length", P.Undone . "declaration lacks token_hex_length." . P.Read,
		"declared without windows_message", P.Undone . "declaration lacks windows_message." . P.Read,
		"declared, schema as 2", P.Undone . "declaration has an unsupported shape." . P.Read,
		"declared, token_hex_length as 63", P.Undone . "declaration has an unsupported shape." . P.Read,
		"declared, max_request_bytes as 127", P.Undone . "declaration has an unsupported shape." . P.Read,
		"declared, max_request_bytes as 128", "13" . P.Read,
		'declared, max_request_bytes as "300"', P.Undone . "declaration has an unsupported shape." . P.Read,
		'declared, request_id_pattern as "^[a-z]$"', P.Undone . "request identifier differs from the policy this port enforces." . P.Read,
		"declared, files as []", P.Undone . "file session must be a plain name." . P.Read,
		'declared, files as {"session":"s","request":"r"}', P.Undone . "file result must be a plain name." . P.Read,
		'declared, files as {"session":"s","request":"r/x","result":"o"}', P.Undone . "file request must be a plain name." . P.Read,
		'declared, files as {"session":"","request":"r","result":"o"}', P.Undone . "file session must be a plain name." . P.Read,
		"declared, folders as []", P.Undone . "declaration has no Windows folder." . P.Read,
		"declared, folders as {}", P.Undone . "declaration has no Windows folder." . P.Read,
		'declared, folders as {"windows":5}', P.Undone . "declaration has no Windows folder." . P.Read,
		'declared, folders as {"windows":{"segments":["a"]}}', P.Undone . "declaration has no Windows folder." . P.Read,
		'declared, folders as {"windows":{"base":"","segments":["a"]}}', P.Undone . "declaration has no Windows folder." . P.Read,
		'declared, folders as {"windows":{"base":5,"segments":["a"]}}', P.Undone . "declaration has no Windows folder." . P.Read,
		'declared, folders as {"windows":{"base":"B"}}', P.Undone . "declaration has no Windows folder." . P.Read,
		'declared, folders as {"windows":{"base":"B","segments":[]}}', P.Undone . "declaration has no Windows folder." . P.Read,
		'declared, windows_message as ""', P.Undone . "declaration names no window message." . P.Read,
		"declared, windows_message as 5", P.Undone . "declaration names no window message." . P.Read,
		'declared, states as ["requested","claimed","refused","completed"]', P.Undone . "state timeout is not declared." . P.Read,
		'declared, states as ["requested","claimed","refused","completed","timeout","timeout"]', P.Undone . "states hold an invalid or duplicate name." . P.Read,
		'declared, reasons as ["deadline",""]', P.Undone . "reasons hold an invalid or duplicate name." . P.Read,
		'declared, reasons as ["deadline",5]', P.Undone . "reasons hold an invalid or duplicate name." . P.Read,
		'declared, reasons as ["deadline","deadline"]', P.Undone . "reasons hold an invalid or duplicate name." . P.Read,
		"declared, pending_ttl_seconds as 9", P.Undone . "pending lifetime must be an integer from 10 to 3600." . P.Read,
		"declared, pending_ttl_seconds as 10", "13" . P.Read,
		"declared, pending_ttl_seconds as 3600", "13" . P.Read,
		"declared, pending_ttl_seconds as 3601", P.Undone . "pending lifetime must be an integer from 10 to 3600." . P.Read,
		'declared, pending_ttl_seconds as "120"', P.Undone . "pending lifetime must be an integer from 10 to 3600." . P.Read,
		'declared, timeout_reason as "late"', P.Undone . "timeout reason must be a declared reason." . P.Read,
		"declared, timeout_reason as 5", P.Undone . "timeout reason must be a declared reason." . P.Read,
		'declared, states as ["claimed","refused","completed","timeout"]', P.Undone . "state requested is not declared." . P.Read,
		'declared, states as ["requested","refused","completed","timeout"]', P.Undone . "state claimed is not declared." . P.Read,
		'declared, states as ["requested","claimed","completed","timeout"]', P.Undone . "state refused is not declared." . P.Read,
		'declared, states as ["requested","claimed","refused","timeout"]', P.Undone . "state completed is not declared." . P.Read,
		"folder", "F:\x\App\control |",
		"folder without base", P.Undone . "folder has no base: HOME is not set. |",
		"folder of a number", P.Undone . "folder has no base: HOME is not set. |"]
}

; The requests, their tokens and their names.
__DCS_Asked() {
	P := _DCSPiece
	return ["request", "id-1 reason - echoed - |",
		"request without a known token", P.Undone . "session token is malformed. |",
		"request of a number", "- reason malformed echoed - |",
		"request empty", "- reason malformed echoed - |",
		"request broken", "- reason malformed echoed - |",
		"request as a list", "- reason malformed echoed - |",
		"request with more", "- reason malformed echoed id-1 |",
		"request with a name in capitals", "- reason malformed echoed id-1 |",
		"request, request_id as nothing", "- reason malformed echoed - |",
		"request, request_id as 5", "- reason malformed echoed - |",
		'request, request_id as ""', "- reason malformed echoed - |",
		'request, request_id as "a b"', "- reason malformed echoed - |",
		'request, request_id as "64 a"', "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa reason - echoed - |",
		'request, request_id as "64 aa"', "- reason malformed echoed - |",
		'request, request_id as "é"', "- reason malformed echoed - |",
		"request, schema as nothing", "- reason malformed echoed id-1 |",
		"request, schema as 2", "- reason malformed echoed id-1 |",
		'request, schema as "1"', "- reason malformed echoed id-1 |",
		"request, schema as 1.0", "- reason malformed echoed id-1 |",
		"request, schema as true", "- reason malformed echoed id-1 |",
		"request, token as nothing", "- reason malformed echoed id-1 |",
		"request, token as 5", "- reason malformed echoed id-1 |",
		'request, token as "64 a"', "- reason unauthenticated echoed id-1 |",
		'request, token as "TOKEN"', "- reason unauthenticated echoed id-1 |",
		'request, token as "23456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0"', "- reason unauthenticated echoed id-1 |",
		'request, token as "TOKEN0"', "- reason unauthenticated echoed id-1 |",
		'request, token as ""', "- reason unauthenticated echoed id-1 |",
		"request as long as it may", "id-1 reason - echoed - |",
		"request too long", "- reason malformed echoed - |",
		"tokens alike", "1 |",
		"tokens apart at first", "0 |",
		"tokens apart at last", "0 |",
		"tokens crossed", "0 |",
		"tokens empty", "1 |",
		"tokens of a number", "0 |",
		"tokens of another case", "0 |",
		"tokens of numbers", "0 |",
		"tokens of other lengths", "0 |",
		"session text", '{"schema":1,"driver":"windows","pid":5,"token":"TOKEN"}\n |',
		"session text of nobody", P.Undone . "session needs a process id and a token. |",
		"session text of a word", P.Undone . "session needs a process id and a token. |",
		"session text without token", P.Undone . "session needs a process id and a token. |"]
}

; The results, and what a driver that starts owes.
__DCS_Results1() {
	P := _DCSPiece
	return ["result, none", "raised Error Unknown driver control result state:  |",
		"result, refused", '{"schema":1,"request_id":null,"state":"refused","driver_pid":5,"reason":"busy"}\n |',
		"result, refused badly named", "raised Error Invalid driver control result request id. |",
		"result, refused by a word", "raised Error The result needs the writing driver's process id. |",
		"result, refused by name", '{"schema":1,"request_id":"i","state":"refused","driver_pid":5,"reason":"busy"}\n |',
		"result, refused by nobody", "raised Error The result needs the writing driver's process id. |",
		"result, refused by one", '{"schema":1,"request_id":null,"state":"refused","driver_pid":1,"reason":"busy"}\n |',
		"result, refused late", "raised Error Reason deadline does not fit a refused. |",
		"result, refused with a deadline", "raised Error A refused carries no deadline. |",
		"result, refused with a successor", "raised Error A refused names no successor. |",
		"result, refused without reason", "raised Error Unknown driver control refusal reason:  |",
		"result, requested without name", "raised Error Only a refusal may lack its request id. |",
		"result, timeout", '{"schema":1,"request_id":"i","state":"timeout","driver_pid":5,"reason":"deadline"}\n |',
		"result, timeout for another reason", "raised Error Reason busy does not fit a timeout. |",
		"result, timeout without name", "raised Error Only a refusal may lack its request id. |",
		"result, unknown", "raised Error Unknown driver control result state: x |",
		"result, claimed", '{"schema":1,"request_id":"i","state":"claimed","driver_pid":5,"successor_pid":5,"deadline":9}\n |',
		"result, claimed for another", "raised Error claimed is written by the successor itself. |",
		"result, claimed without deadline", "raised Error A claim keeps the deadline. |",
		"result, completed", P.Done . " |",
		"result, completed for another", "raised Error completed is written by the successor itself. |",
		"result, completed with a deadline", "raised Error A completed result carries no deadline. |",
		"result, completed without successor", "raised Error A completed result names its successor. |",
		"result, deadline as a word", "raised Error The deadline must be a positive integer. |",
		"result, deadline of nothing", "raised Error The deadline must be a positive integer. |",
		"result, deadline of one", '{"schema":1,"request_id":"i","state":"requested","driver_pid":5,"successor_pid":null,"deadline":1}\n |',
		"result, requested", '{"schema":1,"request_id":"i","state":"requested","driver_pid":5,"successor_pid":6}\n |',
		"result, requested by nobody named", '{"schema":1,"request_id":"i","state":"requested","driver_pid":5,"successor_pid":null,"deadline":9}\n |',
		"result, requested for a word", "raised Error A requested result names its successor. |",
		"result, requested for one", '{"schema":1,"request_id":"i","state":"requested","driver_pid":5,"successor_pid":1}\n |',
		"result, requested for zero", "raised Error A requested result names its successor. |",
		"result, requested with a reason", "raised Error Only a refusal carries a reason. |",
		"result, requested with both", "raised Error A requested result carries no deadline. |",
		"result, requested without deadline", "raised Error A pending request carries its deadline. |",
		"owed", "completed " . P.Done . " / " . P.Done . " |",
		"owed nothing", "- - / - |",
		"owed by a number", "- - / - |",
		"owed broken", "- - / - |",
		"owed as a list", "- - / - |",
		"owed too much", "- - / - |",
		"owed as much as may be", "completed " . P.Done . " / " . P.Done . " |",
		"owed, a bad name", "- - / - |",
		"owed, a deadline", "- - / - |",
		"owed, a deadline in words", "- - / - |",
		"owed, a reason", "completed " . P.Done . " / " . P.Done . " |",
		"owed, a schema in words", "- - / - |",
		"owed, a state in capitals", "- - / - |",
		"owed, a successor in words", "- - / - |",
		"owed, a true deadline", "- - / - |",
		"owed, a true schema", "- - / - |",
		"owed, another schema", "- - / - |",
		"owed, another successor", "- - / - |",
		"owed, completed", "- - / - |",
		"owed, more", "- - / - |",
		"owed, no name", "- - / - |",
		"owed, no pid", "completed " . P.Done . " / " . P.Done . " |",
		"owed, no schema", "- - / - |",
		"owed, no state", "- - / - |",
		"owed, no successor", "- - / - |",
		"owed claimed, early", "completed " . P.Done . " / - |",
		"owed claimed, in time", "completed " . P.Done . " / - |",
		"owed claimed, late", 'timeout {"schema":1,"request_id":"i","state":"timeout","driver_pid":5,"reason":"deadline"}\n / - |',
		"owed for anyone, early", 'claimed {"schema":1,"request_id":"i","state":"claimed","driver_pid":5,"successor_pid":5,"deadline":100}\n / - |',
		"owed for anyone, in time", 'claimed {"schema":1,"request_id":"i","state":"claimed","driver_pid":5,"successor_pid":5,"deadline":100}\n / - |',
		"owed for anyone, late", 'timeout {"schema":1,"request_id":"i","state":"timeout","driver_pid":5,"reason":"deadline"}\n / - |',
		"owed for anyone, with a deadline of nothing", "- - / - |",
		"owed for anyone, with a deadline of one", 'claimed {"schema":1,"request_id":"i","state":"claimed","driver_pid":5,"successor_pid":5,"deadline":1}\n / - |',
		"owed for anyone, with half a deadline", "- - / - |",
		"owed for anyone, without deadline", "- - / - |",
		"owed for anyone, long in bytes", 'claimed {"schema":1,"request_id":"i","state":"claimed","driver_pid":5,"successor_pid":5,"deadline":100}\n / - |']
}

; The results, and what a driver that starts owes.
__DCS_Results2() {
	P := _DCSPiece
	return ["owed by name, long in bytes", "completed " . P.Done . " / " . P.Done . " |",
		"owed for anyone, long in bytes, once", "- - / - |",
		"owed by name, long in bytes, once", "- - / - |",
		"owed for anyone, long in letters", 'claimed {"schema":1,"request_id":"i","state":"claimed","driver_pid":5,"successor_pid":5,"deadline":100}\n / - |',
		"owed by name, long in letters", "completed " . P.Done . " / " . P.Done . " |",
		"owed for anyone, long in letters, once", "- - / - |",
		"owed by name, long in letters, once", "- - / - |",
		"owed for anyone, a bad name", "- - / - |",
		"owed for anyone, a schema in words", "- - / - |",
		"owed for anyone, a true schema", "- - / - |",
		"owed for anyone, another schema", "- - / - |",
		"owed for anyone, more", "- - / - |",
		"owed for anyone, no name", "- - / - |",
		"owed for anyone, no schema", "- - / - |",
		"owed claimed, a driver in words", "- - / - |",
		"owed claimed, a successor in words", "- - / - |",
		"owed claimed, another driver", "- - / - |",
		"owed claimed, another successor", "- - / - |",
		"owed claimed, half a deadline", "- - / - |",
		"owed claimed, no deadline", "- - / - |",
		"owed claimed, no driver", "- - / - |"]
}

; A session started and retired.
__DCS_Sessions() {
	P := _DCSPiece
	return ["session for nobody", "raised ValueError The driver control session needs a folder and a process id. |",
		"session for a word", "raised ValueError The driver control session needs a folder and a process id. |",
		"session for one", "made idle handled 0 files driver_control.json |",
		"session nowhere", "raised ValueError The driver control session needs a folder and a process id. |",
		"session in a number", "raised ValueError The driver control session needs a folder and a process id. |",
		"session without doors", "raised TypeError The driver control session needs its token port. |",
		"session without token", "raised TypeError The driver control session needs its token port. |",
		"session with a word for token", "raised TypeError The driver control session needs its token port. |",
		"session without endpoint", "raised TypeError The driver control session needs its endpoint port. |",
		"session with a word for endpoint", "raised TypeError The driver control session needs its endpoint port. |",
		"session without reload", "raised TypeError The driver control session needs its reload port. |",
		"session with a word for reload", "raised TypeError The driver control session needs its reload port. |",
		"session without pending", "raised TypeError The driver control session needs its pending port. |",
		"session with a word for pending", "raised TypeError The driver control session needs its pending port. |",
		"session without observe_refusal", "raised TypeError The driver control session needs its observe_refusal port. |",
		"session with a word for observe_refusal", "raised TypeError The driver control session needs its observe_refusal port. |",
		"start", "started active started handled 0 known heard files driver_control.json,s.json | folder(F:) read(o.txt,300) token(64) " . P.Opened . "write(s.json," . P.Session . P.Tagged,
		"start without folder1", "started active started handled 0 known heard files driver_control.json,s.json | read(o.txt,300) token(64) " . P.Opened . "write(s.json," . P.Session . P.Tagged,
		"start without read1", "started active started handled 0 known heard files driver_control.json,s.json | token(64) " . P.Opened . "write(s.json," . P.Session . P.Tagged,
		"start without token1", "raised The driver control token source returned a malformed token. idle started closed handled 0 files driver_control.json |",
		"start without control1", "started active started handled 0 known heard files driver_control.json,s.json | listen write(s.json," . P.Session . P.Tagged,
		"start without listen1", "started active started handled 0 known heard files driver_control.json,s.json | write(s.json," . P.Session . P.Tagged,
		"start without write1", "raised The driver control session file could not be published: disk full idle started closed handled 0 known heard files driver_control.json | deaf read(s.json,300)",
		"start without folder1 raising", "raised no folder1 idle started closed handled 0 files driver_control.json |",
		"start without read1 raising", "raised no read1 idle started closed handled 0 files driver_control.json |",
		"start without token1 raising", "raised no token1 idle started closed handled 0 files driver_control.json |",
		"start without control1 raising", "raised no control1 idle started closed handled 0 known files driver_control.json | read(s.json,300)",
		"start without listen1 raising", "raised no listen1 idle started closed handled 0 known heard files driver_control.json | deaf read(s.json,300)",
		"start without write1 raising", "raised no write1 idle started closed handled 0 known heard files driver_control.json | deaf read(s.json,300)",
		"start, retired meanwhile", "started active started handled 0 known heard files driver_control.json,s.json | folder(F:) read(o.txt,300) token(64) " . P.Opened . "write(s.json," . P.Session . P.Tagged,
		"start, retired meanwhile, Retire during folder1", "raised The driver control session was retired during startup. idle started closed handled 0 files driver_control.json |",
		"start, retired meanwhile, Retire during read1", "raised The driver control session was retired during startup. idle started closed handled 0 files driver_control.json |",
		"start, retired meanwhile, Retire during token1", "raised The driver control session was retired during startup. idle started closed handled 0 files driver_control.json |",
		"start, retired meanwhile, Retire during control1", "raised The driver control session was retired during startup. idle started closed handled 0 known heard files driver_control.json | read(s.json,300) deaf read(s.json,300)",
		"start, retired meanwhile, Retire during listen1", "raised The driver control session was retired during startup. idle started closed handled 0 known heard files driver_control.json | deaf read(s.json,300) deaf read(s.json,300)",
		"start twice", P.Undone . "session cannot start twice or after retirement. | folder(F:) read(o.txt,300) token(64) " . P.Opened . "write(s.json," . P.Session . P.Tagged,
		"start once retired", P.Undone . "session cannot start twice or after retirement. |",
		"start with a bad token", "raised The driver control token source returned a malformed token. idle started closed handled 0 files driver_control.json | folder(F:) read(o.txt,300) token(64)",
		"start, nothing let go", "raised no ear then no end idle started closed handled 0 known heard files driver_control.json | folder(F:) read(o.txt,300) token(64) " . P.Opened . "deaf read(s.json,300)",
		"start owing", '{"schema":1,"request_id":"i","state":"completed","driver_pid":OWN,"successor_pid":OWN}\n active started handled 0 ' . P.Files . 'folder(F:) read(o.txt,300) write(o.txt,{"schema":1,"request_id":"i","state":"completed","driver_pid":OWN,"successor_pid":OWN}\n' . P.Tagged . " OK<Reload request completed in successor pid OWN.> token(64) " . P.Opened . "write(s.json," . P.Session . P.Tagged,
		"start owing without read1", '{"driver_pid":3,"request_id":"i","schema":1,"state":"requested","successor_pid":OWN} active started handled 0 ' . P.Files . "token(64) " . P.Opened . "write(s.json," . P.Session . P.Tagged,
		"start owing without write1", P.Undone . "result file could not be published: disk full |",
		"start owing without write2", P.Undone . "session file could not be published: disk full | deaf read(s.json,300)",
		"start owing without read1 raising", "raised Error no read1 |",
		"start owing without write1 raising", "raised Error no write1 |",
		"start owing without write2 raising", "raised Error no write2 | deaf read(s.json,300)",
		"start owing, retired meanwhile", '{"schema":1,"request_id":"i","state":"completed","driver_pid":OWN,"successor_pid":OWN}\n active started handled 0 ' . P.Files . 'folder(F:) read(o.txt,300) write(o.txt,{"schema":1,"request_id":"i","state":"completed","driver_pid":OWN,"successor_pid":OWN}\n' . P.Tagged . " OK<Reload request completed in successor pid OWN.> token(64) " . P.Opened . "write(s.json," . P.Session . P.Tagged,
		"start owing, retired meanwhile, Retire during read1", P.Undone . "session was retired during startup. |",
		"start owing, retired meanwhile, Retire during write1", P.Undone . "session was retired during startup. | OK<Reload request completed in successor pid OWN.>",
		"start owing, retired meanwhile, Retire during write2", P.Undone . "session was retired during startup. | deaf read(s.json,300) deaf read(s.json,300) delete(s.json)",
		"start owing, retired as it reads", P.Undone . "session was retired during startup. | folder(F:) read(o.txt,300)",
		"start owing late", '{"schema":1,"request_id":"i","state":"timeout","driver_pid":OWN,"reason":"deadline"}\n active started handled 0 ' . P.Files . 'folder(F:) read(o.txt,300) write(o.txt,{"schema":1,"request_id":"i","state":"timeout","driver_pid":OWN,"reason":"deadline"}\n' . P.Tagged . " W<A pending reload request passed its deadline before this driver was ready; reported as timeout.> token(64) " . P.Opened . "write(s.json," . P.Session . P.Tagged,
		"start owing in time", '{"schema":1,"request_id":"i","state":"claimed","driver_pid":OWN,"successor_pid":OWN,"deadline":99999999999}\n active started handled 0 ' . P.Files . 'folder(F:) read(o.txt,300) write(o.txt,{"schema":1,"request_id":"i","state":"claimed","driver_pid":OWN,"successor_pid":OWN,"deadline":99999999999}\n' . P.Tagged . " token(64) " . P.Opened . "write(s.json," . P.Session . P.Tagged,
		"start owing nobody", '{"driver_pid":3,"request_id":"i","schema":1,"state":"requested","successor_pid":6} active started handled 0 ' . P.Files . "folder(F:) read(o.txt,300) token(64) " . P.Opened . "write(s.json," . P.Session . P.Tagged,
		"stop", "- idle started closed handled 0 known heard files driver_control.json | deaf read(s.json,300) delete(s.json)",
		"stop without deaf1", "- idle started closed handled 0 known heard files driver_control.json | read(s.json,300) delete(s.json)",
		"stop without read1", "- idle started closed handled 0 known heard files driver_control.json,s.json |",
		"stop without delete1", "- idle started closed handled 0 known heard files driver_control.json,s.json | E<The driver control session file could not be withdrawn.>",
		"stop without deaf1 raising", "raised Error no deaf1 | read(s.json,300) delete(s.json)",
		"stop without read1 raising", "raised Error no read1 |",
		"stop without delete1 raising", "raised Error no delete1 |",
		"stop unknown", "- idle closed handled 0 files driver_control.json |",
		"stop, another session written", "- idle started closed handled 0 known heard files driver_control.json,s.json | deaf read(s.json,300)",
		"stop, a session that only names the token", "- idle started closed handled 0 known heard files driver_control.json,s.json | deaf read(s.json,300)",
		"stop, a session whose token goes on", "- idle started closed handled 0 known heard files driver_control.json,s.json | deaf read(s.json,300)",
		"stop, a session written in capitals", "- idle started closed handled 0 known heard files driver_control.json,s.json | deaf read(s.json,300)",
		"stop, its file gone", "- idle started closed handled 0 known heard files driver_control.json | deaf read(s.json,300)",
		"path", "F:\r.txt idle handled 0 files driver_control.json |",
		"clock", "1 |"]
}

; A session asked.
__DCS_Asking() {
	P := _DCSPiece
	return ["ask", "1 result " . P.Requested . P.Lit . "owes id-1 " . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given,
		"ask without read1", "0 result " . P.Malformed . P.Lit . P.Files . "size(r.txt) delete(r.txt) W<Reload request refused: malformed.> write(o.txt," . P.Malformed . P.Tagged,
		"ask without delete1", '0 result {"schema":1,"request_id":null,"state":"refused","driver_pid":OWN,"reason":"failed"}\n' . P.Lit . 'known heard files driver_control.json,o.txt,r.txt,s.json | E<The reload request file could not be consumed; request refused.> write(o.txt,{"schema":1,"request_id":null,"state":"refused","driver_pid":OWN,"reason":"failed"}\n' . P.Tagged,
		"ask without pending1", "1 result " . P.Requested . P.Lit . "owes id-1 " . P.Files . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given,
		"ask without reload1", "0 result " . P.Busy . P.Lit . P.Files . "W<Reload request id-1 refused: the reload owner did not start a successor.>! write(o.txt," . P.Busy . P.Tagged . "!",
		"ask without pending2", "0 result " . P.Failed . P.Lit . P.Files . "E<Reload request id-1 started without a named successor.>! write(o.txt," . P.Failed . P.Tagged . "!",
		"ask without observe1", "0 result " . P.Busy . P.Lit . P.Files . "write(o.txt," . P.Busy . P.Tagged . "!",
		"ask without write1", "1 result none" . P.Lit . "owes id-1 known heard files driver_control.json,s.json | E<The reload result could not be written: The driver control result file could not be published: disk full.>!" . P.Given,
		"ask without read1 raising", "raised Error no read1 |",
		"ask without delete1 raising", "raised Error no delete1 |",
		"ask without pending1 raising", "raised Error no pending1 |",
		"ask without reload1 raising", "raised Error no reload1 |",
		"ask without pending2 raising", "raised Error no pending2 |",
		"ask without observe1 raising", "0 result " . P.Busy . P.Lit . P.Files . "E<Reload refusal observation failed: no observe1.>! write(o.txt," . P.Busy . P.Tagged . "!",
		"ask without write1 raising", "1 result none" . P.Lit . "owes id-1 known heard files driver_control.json,s.json | E<The reload result could not be written: no write1.>!" . P.Given,
		"ask during a reload", "1 result " . P.Requested . P.Lit . "owes id-1 " . P.Files . P.Taken . "observe(1,1) I<Reload request id-1 joined the reload in flight (successor pid 66); no second reload.> write(o.txt," . P.Requested . P.Tagged,
		"ask during a reload without read1", "0 result " . P.Malformed . P.Lit . P.Files . "size(r.txt) delete(r.txt) W<Reload request refused: malformed.> write(o.txt," . P.Malformed . P.Tagged,
		"ask during a reload without delete1", '0 result {"schema":1,"request_id":null,"state":"refused","driver_pid":OWN,"reason":"failed"}\n' . P.Lit . 'known heard files driver_control.json,o.txt,r.txt,s.json | E<The reload request file could not be consumed; request refused.> write(o.txt,{"schema":1,"request_id":null,"state":"refused","driver_pid":OWN,"reason":"failed"}\n' . P.Tagged,
		"ask during a reload without pending1", "1 result " . P.Requested . P.Lit . "owes id-1 " . P.Files . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given,
		"ask during a reload without observe1", "0 result " . P.Busy . P.Lit . P.Files . "write(o.txt," . P.Busy . P.Tagged,
		"ask during a reload without write1", "1 result none" . P.Lit . "owes id-1 known heard files driver_control.json,s.json | E<The reload result could not be written: The driver control result file could not be published: disk full.>",
		"ask during a reload without read1 raising", "raised Error no read1 |",
		"ask during a reload without delete1 raising", "raised Error no delete1 |",
		"ask during a reload without pending1 raising", "raised Error no pending1 |",
		"ask during a reload without observe1 raising", "0 result " . P.Busy . P.Lit . P.Files . "E<Reload refusal observation failed: no observe1.> write(o.txt," . P.Busy . P.Tagged,
		"ask during a reload without write1 raising", "1 result none" . P.Lit . "owes id-1 known heard files driver_control.json,s.json | E<The reload result could not be written: no write1.>",
		"ask nothing", "0 result none" . P.Lit . "known heard files driver_control.json,s.json | read(r.txt,300) size(r.txt) W<Reload control rang without a request file.>",
		"ask badly", '0 result {"schema":1,"request_id":"id-1","state":"refused","driver_pid":OWN,"reason":"malformed"}\n' . P.Lit . P.Files . 'read(r.txt,300) delete(r.txt) W<Reload request refused: malformed.> write(o.txt,{"schema":1,"request_id":"id-1","state":"refused","driver_pid":OWN,"reason":"malformed"}\n' . P.Tagged,
		"ask without a name", "0 result " . P.Malformed . P.Lit . P.Files . "read(r.txt,300) delete(r.txt) W<Reload request refused: malformed.> write(o.txt," . P.Malformed . P.Tagged,
		"ask what cannot be read", "0 result " . P.Malformed . P.Lit . P.Files . "read(r.txt,300) size(r.txt) delete(r.txt) W<Reload request refused: malformed.> write(o.txt," . P.Malformed . P.Tagged,
		"ask an empty file", "0 result " . P.Malformed . P.Lit . P.Files . "read(r.txt,300) size(r.txt) delete(r.txt) W<Reload request refused: malformed.> write(o.txt," . P.Malformed . P.Tagged,
		"ask once retired", "0 active started closed handled 0 known heard files driver_control.json,s.json |",
		"ask before the start", "0 idle handled 0 files driver_control.json |",
		"ask, refused during a reload", "0 result " . P.Refused . P.Lit . P.Files . P.Taken . "observe(1,1) W<Reload request id-1 refused by the reload owner: keys held.> write(o.txt," . P.Refused . P.Tagged . " I<Reload request id-1 joined the reload in flight (successor pid 66); no second reload.>",
		"ask, refused while started", "0 result " . P.Refused . P.Lit . P.Files . P.Taken . P.Admitted . "W<Reload request id-1 refused by the reload owner: keys held.> write(o.txt," . P.Refused . P.Tagged . " pending!",
		"ask, refused at a stage", "0 result " . P.Busy . P.Lit . P.Files . P.Taken . P.Admitted . "W<Reload request id-1 refused at stage spawn.> W<Reload request id-1 refused at stage write.> W<Reload request id-1 refused: the reload owner did not start a successor.>! write(o.txt," . P.Busy . P.Tagged . "!",
		"ask, refused later", "1 result " . P.Refused . P.Lit . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given . " W<Reload request id-1 refused by the reload owner: late.> write(o.txt," . P.Refused . P.Tagged . " told -",
		"ask, refused later twice", "1 result " . P.Refused . P.Lit . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given . " W<Reload request id-1 refused by the reload owner: late.> write(o.txt," . P.Refused . P.Tagged . " told 0",
		"ask, refused later without reason", "1 result " . P.Refused . P.Lit . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given . " W<Reload request id-1 refused by the reload owner: .> write(o.txt," . P.Refused . P.Tagged,
		"ask, retired then refused", "1 result " . P.Requested . " idle started closed handled 1 known heard files driver_control.json,o.txt | " . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given . " deaf read(s.json,300) delete(s.json) told 0",
		"ask, refused later as another asks", "1 result " . P.Requested . P.Lit . "owes id-2 " . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given . " W<Reload request id-1 refused by the reload owner: late.> told 0",
		"ask, started true as a word", "0 result " . P.Busy . P.Lit . P.Files . P.Taken . P.Admitted . "W<Reload request id-1 refused: the reload owner did not start a successor.>! write(o.txt," . P.Busy . P.Tagged . "!",
		"ask, observed true as a word", "0 result " . P.Busy . P.Lit . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Busy . P.Tagged . "!",
		"ask, started two", "0 result " . P.Busy . P.Lit . P.Files . P.Taken . P.Admitted . "W<Reload request id-1 refused: the reload owner did not start a successor.>! write(o.txt," . P.Busy . P.Tagged . "!",
		"ask, observed two", "0 result " . P.Busy . P.Lit . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Busy . P.Tagged . "!",
		"ask, a pid in words", "0 result " . P.Failed . P.Lit . P.Files . P.Taken . P.Admitted . "pending! E<Reload request id-1 started without a named successor.>! write(o.txt," . P.Failed . P.Tagged . "!",
		"ask during a pid in words", "1 result " . P.Requested . P.Lit . "owes id-1 " . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given,
		"ask, a pid of nothing", "0 result " . P.Failed . P.Lit . P.Files . P.Taken . P.Admitted . "pending! E<Reload request id-1 started without a named successor.>! write(o.txt," . P.Failed . P.Tagged . "!",
		"ask during a pid of nothing", "1 result " . P.Requested . P.Lit . "owes id-1 " . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given,
		"ask, a pid of one", '1 result {"schema":1,"request_id":"id-1","state":"requested","driver_pid":OWN,"successor_pid":1}\n' . P.Lit . "owes id-1 " . P.Files . P.Taken . P.Admitted . 'pending! observe(1,1)! write(o.txt,{"schema":1,"request_id":"id-1","state":"requested","driver_pid":OWN,"successor_pid":1}\n' . P.Tagged . "! I<Reload request id-1 requested; successor pid 1 completes it once ready.>!",
		"ask during a pid of one", '1 result {"schema":1,"request_id":"id-1","state":"requested","driver_pid":OWN,"successor_pid":1}\n' . P.Lit . "owes id-1 " . P.Files . P.Taken . 'observe(1,1) I<Reload request id-1 joined the reload in flight (successor pid 1); no second reload.> write(o.txt,{"schema":1,"request_id":"id-1","state":"requested","driver_pid":OWN,"successor_pid":1}\n' . P.Tagged,
		"ask, a successor without pid", "0 result " . P.Failed . P.Lit . P.Files . P.Taken . P.Admitted . "pending! E<Reload request id-1 started without a named successor.>! write(o.txt," . P.Failed . P.Tagged . "!",
		"ask during a successor without pid", "1 result " . P.Requested . P.Lit . "owes id-1 " . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given,
		"ask, a word for successor", "0 result " . P.Failed . P.Lit . P.Files . P.Taken . P.Admitted . "pending! E<Reload request id-1 started without a named successor.>! write(o.txt," . P.Failed . P.Tagged . "!",
		"ask during a word for successor", "1 result " . P.Requested . P.Lit . "owes id-1 " . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given,
		"ask, no successor", "0 result " . P.Failed . P.Lit . P.Files . P.Taken . P.Admitted . "pending! E<Reload request id-1 started without a named successor.>! write(o.txt," . P.Failed . P.Tagged . "!",
		"ask during no successor", "1 result " . P.Requested . P.Lit . "owes id-1 " . P.Files . P.Taken . P.Admitted . "pending! observe(1,1)! write(o.txt," . P.Requested . P.Tagged . "!" . P.Given]
}

; The control of the driver, and what Windows gives it.
__DCS_Whole() {
	P := _DCSPiece
	return ["control", "ready active started handled 0 known heard files App\control\s.json,driver_control.json | S<Starting the local reload control…> read(driver_control.json) environment(HOME) RegisterWindowMessageW(App.Reload) folder(F:\App\control) read(App\control\o.txt,300) BCryptGenRandom(0,32,32,2) message 3 " . P.Ready . 'write(App\control\s.json,{"schema":1,"driver":"windows","pid":OWN,"token":"072c51769bc0e50a2f54799ec3e80d32577ca1c6eb10355a7fa4c9ee13385d82"}\n' . P.Tagged . " OK<Local reload control ready.>",
		"control without read1", "raised The driver control declaration could not be read: S:\diagnostics\data\control\driver_control.json free | E<Local reload control could not start: The driver control declaration could not be read: S:\diagnostics\data\control\driver_control.json.>",
		"control without environment1", "raised The driver control folder has no base: HOME is not set. free | RegisterWindowMessageW(App.Reload) E<Local reload control could not start: The driver control folder has no base: HOME is not set..>",
		"control without RegisterWindowMessageW1", "raised " . OSError(5).Message . " free | E<Local reload control could not start: " . OSError(5).Message . ".>",
		"control without folder1", "ready active started handled 0 known heard files App\control\s.json,driver_control.json | read(App\control\o.txt,300) BCryptGenRandom(0,32,32,2) message 3 " . P.Ready . 'write(App\control\s.json,{"schema":1,"driver":"windows","pid":OWN,"token":"072c51769bc0e50a2f54799ec3e80d32577ca1c6eb10355a7fa4c9ee13385d82"}\n' . P.Tagged . " OK<Local reload control ready.>",
		"control without read2", "ready active started handled 0 known heard files App\control\s.json,driver_control.json | BCryptGenRandom(0,32,32,2) message 3 " . P.Ready . 'write(App\control\s.json,{"schema":1,"driver":"windows","pid":OWN,"token":"072c51769bc0e50a2f54799ec3e80d32577ca1c6eb10355a7fa4c9ee13385d82"}\n' . P.Tagged . " OK<Local reload control ready.>",
		"control without BCryptGenRandom1", "ready active started handled 0 known heard files App\control\s.json,driver_control.json | message 3 " . P.Ready . 'write(App\control\s.json,{"schema":1,"driver":"windows","pid":OWN,"token":"072c51769bc0e50a2f54799ec3e80d32577ca1c6eb10355a7fa4c9ee13385d82"}\n' . P.Tagged . " OK<Local reload control ready.>",
		"control without control1", 'ready active started handled 0 known heard files App\control\s.json,driver_control.json | listen write(App\control\s.json,{"schema":1,"driver":"windows","pid":OWN,"token":"072c51769bc0e50a2f54799ec3e80d32577ca1c6eb10355a7fa4c9ee13385d82"}\n' . P.Tagged . " OK<Local reload control ready.>",
		"control without listen1", 'ready active started handled 0 known heard files App\control\s.json,driver_control.json | write(App\control\s.json,{"schema":1,"driver":"windows","pid":OWN,"token":"072c51769bc0e50a2f54799ec3e80d32577ca1c6eb10355a7fa4c9ee13385d82"}\n' . P.Tagged . " OK<Local reload control ready.>",
		"control without write1", "raised The driver control session file could not be published: disk full free | deaf read(App\control\s.json,300) deaf read(App\control\s.json,300) I<Local reload control retired.> E<Local reload control could not start: The driver control session file could not be published: disk full.>",
		"control without read1 raising", "raised no read1 free | E<Local reload control could not start: no read1.>",
		"control without environment1 raising", "raised no environment1 free | E<Local reload control could not start: no environment1.>",
		"control without RegisterWindowMessageW1 raising", "raised no RegisterWindowMessageW1 free | E<Local reload control could not start: no RegisterWindowMessageW1.>",
		"control without folder1 raising", "raised no folder1 free | I<Local reload control retired.> E<Local reload control could not start: no folder1.>",
		"control without read2 raising", "raised no read2 free | I<Local reload control retired.> E<Local reload control could not start: no read2.>",
		"control without BCryptGenRandom1 raising", "raised no BCryptGenRandom1 free | I<Local reload control retired.> E<Local reload control could not start: no BCryptGenRandom1.>",
		"control without control1 raising", "raised no control1 free | read(App\control\s.json,300) read(App\control\s.json,300) I<Local reload control retired.> E<Local reload control could not start: no control1.>",
		"control without listen1 raising", "raised no listen1 free | deaf read(App\control\s.json,300) deaf read(App\control\s.json,300) I<Local reload control retired.> E<Local reload control could not start: no listen1.>",
		"control without write1 raising", "raised no write1 free | deaf read(App\control\s.json,300) deaf read(App\control\s.json,300) I<Local reload control retired.> E<Local reload control could not start: no write1.>",
		"control twice", P.Undone . "already has an owner. | S<Starting the local reload control…> read(driver_control.json) environment(HOME) RegisterWindowMessageW(App.Reload) folder(F:\App\control) read(App\control\o.txt,300) BCryptGenRandom(0,32,32,2) message 3 " . P.Ready . 'write(App\control\s.json,{"schema":1,"driver":"windows","pid":OWN,"token":"072c51769bc0e50a2f54799ec3e80d32577ca1c6eb10355a7fa4c9ee13385d82"}\n' . P.Tagged . " OK<Local reload control ready.>",
		"control of a trial", "ready active started handled 0 known heard files driver_control.json,trial\App\control\s.json | S<Starting the local reload control…> read(driver_control.json) RegisterWindowMessageW(App.Reload) folder(F:\trial\App\control) read(trial\App\control\o.txt,300) BCryptGenRandom(0,32,32,2) message 3 " . P.Ready . 'write(trial\App\control\s.json,{"schema":1,"driver":"windows","pid":OWN,"token":"072c51769bc0e50a2f54799ec3e80d32577ca1c6eb10355a7fa4c9ee13385d82"}\n' . P.Tagged . " OK<Local reload control ready.>",
		"control, nothing let go", "raised no ear then no end free | S<Starting the local reload control…> read(driver_control.json) environment(HOME) RegisterWindowMessageW(App.Reload) folder(F:\App\control) read(App\control\o.txt,300) BCryptGenRandom(0,32,32,2) message 3 " . P.Ready . "deaf read(App\control\s.json,300) deaf read(App\control\s.json,300) I<Local reload control retired.> E<Local reload control could not start: no ear.>",
		"control, the second end refused", "raised no ear then no second end owned | S<Starting the local reload control…> read(driver_control.json) environment(HOME) RegisterWindowMessageW(App.Reload) folder(F:\App\control) read(App\control\o.txt,300) BCryptGenRandom(0,32,32,2) message 3 " . P.Ready . "deaf read(App\control\s.json,300) deaf read(App\control\s.json,300) E<Local reload control could not start: no ear.>",
		"control asked", "0" . P.Lit . "known heard files App\control\s.json,driver_control.json,r.txt | S<Starting the local reload control…> read(driver_control.json) environment(HOME) RegisterWindowMessageW(App.Reload) folder(F:\App\control) read(App\control\o.txt,300) BCryptGenRandom(0,32,32,2) message 3 " . P.Ready . 'write(App\control\s.json,{"schema":1,"driver":"windows","pid":OWN,"token":"072c51769bc0e50a2f54799ec3e80d32577ca1c6eb10355a7fa4c9ee13385d82"}\n' . P.Tagged . " OK<Local reload control ready.> read(App\control\r.txt,300) size(App\control\r.txt) W<Reload control rang without a request file.>",
		"control retired", "0 idle started closed handled 0 known heard files driver_control.json | deaf read(App\control\s.json,300) delete(App\control\s.json) I<Local reload control retired.>",
		"control retired twice", "- idle started closed handled 0 known heard files driver_control.json | deaf read(App\control\s.json,300) delete(App\control\s.json) I<Local reload control retired.>",
		"control that stays", "raised Error no end | deaf read(App\control\s.json,300) delete(App\control\s.json)",
		"message", "777 | RegisterWindowMessageW(App.Reload)",
		"message without RegisterWindowMessageW1", "raised OSError " . OSError(5).Message . " at DriverControl_RegisterMessage [The driver control message could not be registered.] |",
		"message without RegisterWindowMessageW1 raising", "raised Error no RegisterWindowMessageW1 |",
		"message without name", "raised ValueError The driver control message needs a name. |",
		"message of a number", "raised ValueError The driver control message needs a name. |",
		"digits 8", "072c5176 | BCryptGenRandom(0,4,4,2)",
		"digits 2", "07 | BCryptGenRandom(0,1,1,2)",
		"digits 0", "raised ValueError The driver control token needs an even number of digits. |",
		"digits -2", "raised ValueError The driver control token needs an even number of digits. |",
		"digits 3", "raised ValueError The driver control token needs an even number of digits. |",
		"digits in words", "raised ValueError The driver control token needs an even number of digits. |",
		"digits 1.0", "raised ValueError The driver control token needs an even number of digits. |",
		"digits refused", "raised OSError " . OSError(5).Message . " at DriverControl_RandomHex [The driver control token could not be generated.] | BCryptGenRandom(0,4,4,2)"]
}

__DCS_All() {
	Expected := __DCS_Declared()
	Expected.Push(__DCS_Asked()*)
	Expected.Push(__DCS_Results1()*)
	Expected.Push(__DCS_Results2()*)
	Expected.Push(__DCS_Sessions()*)
	Expected.Push(__DCS_Asking()*)
	Expected.Push(__DCS_Whole()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\driver_control_body.ahk"))
}
Test("driver control: one request gives one answer, whatever is refused, and only to who knows the token (driver-control-steps)", __DCS_All)
