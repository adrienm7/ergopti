// apps/ergoptia/src/windows/tests/unit/platform/native/editor_replace_edges_test.c
/*
 * MODULE: Edges of the Editor Replacement
 * DESCRIPTION:
 * The replacement writes in the user's document. The matrix beside the source
 * runs it on a real Edit; here the editor is a small scripted one, so that each
 * message can be refused, answered late or overtaken by the user at each step.
 * Before the text is touched, any doubt leaves the document as it was; after, it
 * is said to be uncertain and never done again.
 *
 * FEATURES & RATIONALE:
 * 1. The source is compiled as it ships, without its test seams.
 * 2. The worker runs in the test's own thread: nothing here waits or races.
 */
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <stdbool.h>
#include <wchar.h>
#include "c_cases.h"

static HANDLE WINAPI the_process(DWORD access, BOOL inherit, DWORD pid);
static HANDLE WINAPI made_event(LPSECURITY_ATTRIBUTES security, BOOL manual, BOOL set, LPCWSTR name);
static HANDLE WINAPI made_thread(LPSECURITY_ATTRIBUTES security, SIZE_T stack, LPTHREAD_START_ROUTINE run, LPVOID with, DWORD flags, LPDWORD id);
static BOOL WINAPI closed(HANDLE handle);
static BOOL WINAPI signaled(HANDLE handle);
static DWORD WINAPI waited(HANDLE handle, DWORD ms);
static DWORD WINAPI thread_of(HWND window, LPDWORD pid);
static HWND WINAPI in_front(void);
static BOOL WINAPI focus_of(DWORD thread, PGUITHREADINFO info);
static BOOL WINAPI child_of(HWND parent, HWND child);
static int WINAPI class_of(HWND window, LPWSTR name, int capacity);
static LONG_PTR WINAPI style_of(HWND window, int index);
static LRESULT WINAPI sent(HWND window, UINT message, WPARAM word, LPARAM pointer, UINT flags, UINT ms, PDWORD_PTR result);
static LPVOID WINAPI allocated(HANDLE heap, DWORD flags, SIZE_T bytes);
static BOOL WINAPI released(HANDLE heap, DWORD flags, LPVOID memory);
static ULONGLONG WINAPI now(void);
static void WINAPI slept(DWORD ms);
static BOOL WINAPI held(DWORD flags, LPCWSTR address, HMODULE *module);
static BOOL WINAPI let_go(HMODULE module);
static void WINAPI ended(HMODULE module, DWORD code);
static void WINAPI locked(PSRWLOCK lock);
static void WINAPI unlocked(PSRWLOCK lock);
static void WINAPI shared(PSRWLOCK lock);
static void WINAPI unshared(PSRWLOCK lock);
#define OpenProcess the_process
#define CreateEventW made_event
#define CreateThread made_thread
#define CloseHandle closed
#define SetEvent signaled
#define WaitForSingleObject waited
#define GetWindowThreadProcessId thread_of
#define GetForegroundWindow in_front
#define GetGUIThreadInfo focus_of
#define IsChild child_of
#define GetClassNameW class_of
#define GetWindowLongPtrW style_of
#define SendMessageTimeoutW sent
#define HeapAlloc allocated
#define HeapFree released
#define GetTickCount64 now
#define Sleep slept
#define GetModuleHandleExW held
#define FreeLibrary let_go
#define FreeLibraryAndExitThread ended
#define AcquireSRWLockExclusive locked
#define ReleaseSRWLockExclusive unlocked
#define AcquireSRWLockShared shared
#define ReleaseSRWLockShared unshared
#include "editor_replace.c"
#undef HeapAlloc
#undef HeapFree

enum { PID = 4000, THREAD = 41, TOKEN = 9 };
#define HANDLE_OF(number) ((HANDLE)(LONG_PTR)(number))
#define PROCESS HANDLE_OF(0x100)
#define DECISION HANDLE_OF(0x200)
#define WORKER HANDLE_OF(0x300)
#define WINDOW ((HWND)HANDLE_OF(0x10))
#define CONTROL ((HWND)HANDLE_OF(0x20))
#define MODULE ((HMODULE)HANDLE_OF(0x400))

/* ==================================== */
/* ======= 1/ The scripted editor ======= */
/* ==================================== */

static struct {
	wchar_t *text;
	size_t room;
	DWORD start, end;
	const wchar_t *kind;
	LONG_PTR style;
	DWORD thread, window_pid, control_pid;
	HWND front, focus;
	bool child, alive, no_gui, control_gone;
} g_editor;
/* The program the editor belongs to. */
static DWORD g_pid = PID;

/* What happens to the editor, and before which message or which wait. */
typedef enum Trouble {
	NOTHING, REFUSED_MESSAGE, SILENT_MESSAGE, OTHER_WINDOW, OTHER_FOCUS, OTHER_TEXT, OTHER_LENGTH, CARET_MOVED,
	SELECTION_MADE, PROGRAM_ENDED, READ_ONLY, WINDOW_GONE, OTHER_PROGRAM, OTHER_CONTROL_PROGRAM, MOVED_AWAY,
	OTHER_KIND, NO_KIND, NO_GUI, SHORT_ANSWER, TROUBLE_COUNT
} Trouble;
static Trouble g_trouble;
static int g_trouble_at;
static int g_messages;
static DWORD g_refusal = ERROR_ACCESS_DENIED;
/* Runs before each message, or each time the worker looks who is in front, with its number. */
static void (*g_on_message)(int number);
static void (*g_on_look)(int number);
static int g_looks;
/* How many times the replacement was said to be ready. */
static int g_ready;
/* The number of the message that first touched the document, or 0. */
static int g_touched;

static void write_text(const wchar_t *text)
{
	size_t length = wcslen(text);
	if (g_editor.text == NULL || length + 1 > g_editor.room) {
		free(g_editor.text);
		g_editor.room = length + 64;
		g_editor.text = malloc(g_editor.room * sizeof(wchar_t));
		CHECK(g_editor.text != NULL);
	}
	wmemcpy(g_editor.text, text, length + 1);
}

static void open_editor(const wchar_t *kind, const wchar_t *text, DWORD caret)
{
	wchar_t *kept = g_editor.text;
	size_t room = g_editor.room;
	memset(&g_editor, 0, sizeof(g_editor));
	g_editor.text = kept;
	g_editor.room = room;
	write_text(text);
	g_editor.start = g_editor.end = caret;
	g_editor.kind = kind;
	g_editor.thread = THREAD;
	g_editor.window_pid = g_editor.control_pid = g_pid;
	g_editor.front = WINDOW;
	g_editor.focus = CONTROL;
	g_editor.child = g_editor.alive = true;
	g_trouble = NOTHING;
	g_trouble_at = g_messages = g_touched = g_looks = g_ready = 0;
}

static void trouble(void)
{
	switch (g_trouble) {
	case OTHER_WINDOW: g_editor.front = (HWND)HANDLE_OF(0x11); break;
	case OTHER_FOCUS: g_editor.focus = (HWND)HANDLE_OF(0x21); break;
	case OTHER_TEXT: g_editor.text[0] ^= 1; break;
	case OTHER_LENGTH: {
		wchar_t longer[64];
		swprintf(longer, 64, L"%ls!", g_editor.text);
		write_text(longer);
		break;
	}
	case CARET_MOVED: g_editor.start = g_editor.end = g_editor.end == 0 ? 1 : 0; break;
	case SELECTION_MADE: g_editor.start = g_editor.end == 0 ? 1 : 0; break;
	case PROGRAM_ENDED: g_editor.alive = false; break;
	case READ_ONLY: g_editor.style = ES_READONLY | ES_MULTILINE; break;
	case WINDOW_GONE: g_editor.thread = 0; break;
	case OTHER_PROGRAM: g_editor.window_pid = PID + 1; break;
	case OTHER_CONTROL_PROGRAM: g_editor.control_pid = PID + 1; break;
	case MOVED_AWAY: g_editor.child = false; break;
	case OTHER_KIND: g_editor.kind = wcscmp(g_editor.kind, L"Edit") == 0 ? L"RichEditD2DPT" : L"Edit"; break;
	case NO_KIND: g_editor.kind = NULL; break;
	case NO_GUI: g_editor.no_gui = true; break;
	default: break;
	}
}

static LRESULT WINAPI sent(HWND window, UINT message, WPARAM word, LPARAM pointer, UINT flags, UINT ms, PDWORD_PTR result)
{
	CHECK(window == CONTROL && ms == 100 && flags == (SMTO_ABORTIFHUNG | SMTO_BLOCK | SMTO_ERRORONEXIT));
	/* An old error would be taken for this message's own. */
	CHECK(GetLastError() == ERROR_SUCCESS);
	bool troubled = ++g_messages == g_trouble_at;
	if (troubled) {
		if (g_trouble == REFUSED_MESSAGE) {
			SetLastError(g_refusal);
			return 0;
		}
		if (g_trouble == SILENT_MESSAGE) return 0;
		trouble();
	}
	if (g_on_message != NULL) g_on_message(g_messages);
	size_t length = wcslen(g_editor.text);
	*result = 1;
	switch (message) {
	case WM_GETTEXTLENGTH:
		/* Windows asks for two zeros. */
		CHECK(word == 0 && pointer == 0);
		*result = length;
		break;
	case WM_GETTEXT:
		wcsncpy((wchar_t *)pointer, g_editor.text, word);
		((wchar_t *)pointer)[word - 1] = 0;
		*result = wcslen((wchar_t *)pointer) - (troubled && g_trouble == SHORT_ANSWER ? 1 : 0);
		break;
	case EM_GETSEL:
		*(DWORD *)word = g_editor.start;
		*(DWORD *)pointer = g_editor.end;
		break;
	case EM_SETSEL:
		if (g_touched == 0) g_touched = g_messages;
		CHECK(word <= (WPARAM)pointer && (size_t)pointer <= length);
		g_editor.start = (DWORD)word;
		g_editor.end = (DWORD)pointer;
		break;
	case EM_REPLACESEL: {
		/* One Ctrl+Z gives the user's text back. */
		CHECK(word == TRUE);
		const wchar_t *with = (const wchar_t *)pointer;
		wchar_t *whole = calloc(length + wcslen(with) + 1, sizeof(wchar_t));
		CHECK(whole != NULL);
		wmemcpy(whole, g_editor.text, g_editor.start);
		wcscpy(whole + g_editor.start, with);
		wcscat(whole, g_editor.text + g_editor.end);
		g_editor.start = g_editor.end = g_editor.start + (DWORD)wcslen(with);
		write_text(whole);
		free(whole);
		break;
	}
	default: CHECK(!"a message no editor was asked before");
	}
	SetLastError(ERROR_INVALID_DATA);
	return 1;
}

static DWORD WINAPI thread_of(HWND window, LPDWORD pid)
{
	CHECK(window == WINDOW || window == CONTROL);
	/* Of a window that is gone, Windows says nothing and writes nothing. */
	if (window == CONTROL && g_editor.control_gone) return 0;
	*pid = window == WINDOW ? g_editor.window_pid : g_editor.control_pid;
	return g_editor.thread;
}
static HWND WINAPI in_front(void)
{
	++g_looks;
	if (g_on_look != NULL) g_on_look(g_looks);
	return g_editor.front;
}
static BOOL WINAPI focus_of(DWORD thread, PGUITHREADINFO info)
{
	CHECK(info->cbSize == sizeof(*info) && thread == g_editor.thread);
	if (g_editor.no_gui) return FALSE;
	info->hwndFocus = g_editor.focus;
	return TRUE;
}
static BOOL WINAPI child_of(HWND parent, HWND child)
{
	CHECK(parent == WINDOW && child == CONTROL);
	return g_editor.child;
}
static int WINAPI class_of(HWND window, LPWSTR name, int capacity)
{
	CHECK(window == CONTROL && capacity == 64);
	if (g_editor.kind == NULL) return 0;
	wcscpy(name, g_editor.kind);
	return (int)wcslen(name);
}
static LONG_PTR WINAPI style_of(HWND window, int index)
{
	CHECK(window == CONTROL && index == GWL_STYLE);
	return g_editor.style;
}

/* ============================== */
/* ======= 2/ The system ======= */
/* ============================== */

static int g_open, g_blocks, g_modules;
static int g_no_block_at, g_block;
static enum { ALL_GIVEN, NO_PROCESS, NO_EVENT, NO_THREAD, NO_MODULE } g_missing;
static bool g_decided, g_not_signaled, g_running;
static LPTHREAD_START_ROUTINE g_run;
static LPVOID g_with;
static void (*g_when_ready)(void);
static void (*g_while_waiting)(void);
static ULONGLONG g_now;

static HANDLE WINAPI the_process(DWORD access, BOOL inherit, DWORD pid)
{
	CHECK(access == SYNCHRONIZE && !inherit && pid == g_pid);
	if (g_missing == NO_PROCESS) return NULL;
	++g_open;
	return PROCESS;
}
static HANDLE WINAPI made_event(LPSECURITY_ATTRIBUTES security, BOOL manual, BOOL set, LPCWSTR name)
{
	CHECK(security == NULL && !manual && !set && name == NULL);
	if (g_missing == NO_EVENT) return NULL;
	++g_open;
	g_decided = false;
	return DECISION;
}
static HANDLE WINAPI made_thread(LPSECURITY_ATTRIBUTES security, SIZE_T stack, LPTHREAD_START_ROUTINE run, LPVOID with, DWORD flags, LPDWORD id)
{
	CHECK(security == NULL && stack == 0 && flags == 0 && id == NULL);
	if (g_missing == NO_THREAD) return NULL;
	++g_open;
	g_run = run;
	g_with = with;
	g_running = true;
	return WORKER;
}
static BOOL WINAPI closed(HANDLE handle)
{
	CHECK(handle == PROCESS || handle == DECISION || handle == WORKER);
	--g_open;
	return TRUE;
}
static BOOL WINAPI signaled(HANDLE handle)
{
	CHECK(handle == DECISION);
	if (g_not_signaled) {
		SetLastError(ERROR_INVALID_HANDLE);
		return FALSE;
	}
	g_decided = true;
	return TRUE;
}
static DWORD WINAPI waited(HANDLE handle, DWORD ms)
{
	if (handle == PROCESS) {
		CHECK(ms == 0);
		return g_editor.alive ? WAIT_TIMEOUT : WAIT_OBJECT_0;
	}
	if (handle == WORKER) {
		CHECK(ms == 0);
		return g_running ? WAIT_TIMEOUT : WAIT_OBJECT_0;
	}
	CHECK(handle == DECISION && ms == 1000);
	++g_ready;
	if (g_when_ready != NULL) g_when_ready();
	return g_decided ? WAIT_OBJECT_0 : WAIT_TIMEOUT;
}
enum { LEAD = 32 };
static LPVOID WINAPI allocated(HANDLE heap, DWORD flags, SIZE_T bytes)
{
	CHECK(flags == HEAP_ZERO_MEMORY);
	if (++g_block == g_no_block_at) return NULL;
	++g_blocks;
	/* The end of each block is guarded: one unit too many is seen when it is freed. The guard
	 * differs from one block to the next, so that copying one over another is seen too. */
	static unsigned char mark = 0x20;
	mark = mark == 0x7E ? 0x21 : (unsigned char)(mark + 1);
	char *block = HeapAlloc(heap, flags, bytes + LEAD + 8);
	CHECK(block != NULL);
	*(SIZE_T *)block = bytes;
	block[8] = (char)mark;
	/* What stands before the text could pass for its beginning. */
	wmemset((wchar_t *)(block + 16), L'b', (LEAD - 16) / sizeof(wchar_t));
	memset(block + LEAD + bytes, mark, 8);
	return block + LEAD;
}
static BOOL WINAPI released(HANDLE heap, DWORD flags, LPVOID memory)
{
	CHECK(flags == 0 && memory != NULL);
	char *block = (char *)memory - LEAD;
	SIZE_T bytes = *(SIZE_T *)block;
	for (int at = 0; at < 8; ++at) CHECK(block[LEAD + bytes + at] == block[8]);
	--g_blocks;
	/* What is read after this is no text any more. */
	memset(block, 0xDD, bytes + LEAD + 8);
	return HeapFree(heap, flags, block);
}
static ULONGLONG WINAPI now(void) { return g_now; }
/* The lock: Windows raises an error when it is given back without being held. */
static int g_held;
static void WINAPI locked(PSRWLOCK lock)
{
	CHECK(lock == &g_editor_lock && g_held == 0);
	g_held = 1;
}
static void WINAPI unlocked(PSRWLOCK lock)
{
	CHECK(lock == &g_editor_lock && g_held == 1);
	g_held = 0;
}
static void WINAPI shared(PSRWLOCK lock)
{
	CHECK(lock == &g_editor_lock && g_held == 0);
	g_held = 2;
}
static void WINAPI unshared(PSRWLOCK lock)
{
	CHECK(lock == &g_editor_lock && g_held == 2);
	g_held = 0;
}
static void WINAPI slept(DWORD ms)
{
	CHECK(ms == 5);
	g_now += ms;
	if (g_while_waiting != NULL) g_while_waiting();
}
static BOOL WINAPI held(DWORD flags, LPCWSTR address, HMODULE *module)
{
	CHECK(flags == GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS && address == (LPCWSTR)(uintptr_t)&EditorThread);
	if (g_missing == NO_MODULE) return FALSE;
	++g_modules;
	*module = MODULE;
	return TRUE;
}
static BOOL WINAPI let_go(HMODULE module)
{
	CHECK(module == MODULE);
	--g_modules;
	return TRUE;
}
static void WINAPI ended(HMODULE module, DWORD code)
{
	CHECK(code == 0);
	(void)let_go(module);
}

/* ================================== */
/* ======= 3/ One replacement ======= */
/* ================================== */

static int32_t begin(const wchar_t *deleted, const wchar_t *inserted)
{
	return ErgoptiEditor_Begin(TOKEN, (uint64_t)(uintptr_t)WINDOW, (uint64_t)(uintptr_t)CONTROL, g_pid,
		(const uint16_t *)deleted, (const uint16_t *)inserted);
}
static uint32_t phase_of(uint32_t *error)
{
	uint32_t phase = 0, told = 0;
	CHECK(ErgoptiEditor_Poll(TOKEN, &phase, &told) == ERGOPTI_NAV_STATUS_OK);
	/* Asking changes nothing: a second look sees the same. */
	uint32_t phase_again = 0, told_again = 0;
	CHECK(ErgoptiEditor_Poll(TOKEN, &phase_again, &told_again) == ERGOPTI_NAV_STATUS_OK);
	CHECK(phase_again == phase && told_again == told);
	if (error != NULL) *error = told;
	return phase;
}
static void agree(void)
{
	CHECK(phase_of(NULL) == ERGOPTI_EDITOR_READY);
	CHECK(ErgoptiEditor_Decide(TOKEN, 1) == ERGOPTI_NAV_STATUS_OK);
}
/* Runs the worker to its end and closes it: nothing may be left. */
static uint32_t run(uint32_t *error)
{
	CHECK(phase_of(NULL) == ERGOPTI_EDITOR_PREPARING);
	CHECK(ErgoptiEditor_IsBusy() && ErgoptiEditor_Close(TOKEN) == ERGOPTI_NAV_STATUS_BUSY);
	CHECK(g_run(g_with) == 0);
	g_running = false;
	uint32_t phase = phase_of(error);
	CHECK(ErgoptiEditor_Close(TOKEN) == ERGOPTI_NAV_STATUS_OK);
	CHECK(!ErgoptiEditor_IsBusy() && g_open == 0 && g_blocks == 0 && g_modules == 0);
	return phase;
}

/* The user typed « btw » and it becomes a sentence, in both kinds of editor. */
static void what_is_written(void)
{
	static const struct { const char *what; const wchar_t *kind, *text; DWORD caret; const wchar_t *deleted, *inserted, *becomes; DWORD after; } rows[] = {
		{"in the middle", L"Edit", L"so btw no", 6, L"btw", L"by the way", L"so by the way no", 13},
		{"at the start", L"Edit", L"btw", 3, L"btw", L"b", L"b", 1},
		{"at the end", L"RichEditD2DPT", L"so btw", 6, L"btw", L"by", L"so by", 5},
		{"nothing instead", L"Edit", L"abc", 2, L"b", L"", L"ac", 1},
		{"nothing taken", L"Edit", L"abc", 1, L"", L"X", L"aXbc", 2},
		{"nothing at all", L"Edit", L"", 0, L"", L"", L"", 0},
		{"a picture", L"Edit", L"a\xD83D\xDE00z", 3, L"\xD83D\xDE00", L"b", L"abz", 2},
		{"beside pictures", L"Edit", L"\xD83D\xDE00x\xD83D\xDE00", 3, L"x", L"yy", L"\xD83D\xDE00yy\xD83D\xDE00", 4},
		{"lone halves", L"Edit", L"\xDE00x\xD83D", 2, L"x", L"y", L"\xDE00y\xD83D", 2},
		{"plain lines", L"Edit", L"a\r\nb", 4, L"\r\nb", L"\r\nc\n", L"a\r\nc\n", 5},
		/* A rich editor counts one unit for a line end, however it is written. */
		{"rich lines", L"RichEditD2DPT", L"a\rb", 3, L"\r\nb", L"\r\nc\nd\re", L"a\rc\rd\re", 7}
	};
	g_when_ready = agree;
	for (size_t index = 0; index < ARRAYSIZE(rows); ++index) {
		ROW("%s", rows[index].what);
		open_editor(rows[index].kind, rows[index].text, rows[index].caret);
		CHECK(begin(rows[index].deleted, rows[index].inserted) == ERGOPTI_NAV_STATUS_OK);
		uint32_t error = 99;
		CHECK(run(&error) == ERGOPTI_EDITOR_SUCCESS && error == 0);
		CHECK(wcscmp(g_editor.text, rows[index].becomes) == 0);
		CHECK(g_editor.start == rows[index].after && g_editor.end == rows[index].after);
	}
}

/* What is not there is not taken: the document stays, whatever was asked. */
static void what_is_not_there(void)
{
	static const struct { const char *what; const wchar_t *text; DWORD start, end; const wchar_t *deleted; } rows[] = {
		{"another word", L"so btx no", 6, 6, L"btw"},
		{"the word elsewhere", L"btw so no", 6, 6, L"btw"},
		{"too near the start", L"tw", 2, 2, L"btw"},
		{"a selection", L"so btw no", 3, 6, L"btw"},
		{"a caret outside", L"btw", 4, 4, L"btw"},
		{"half a picture taken", L"\xD83D\xDE00", 2, 2, L"\xDE00"},
		{"a caret inside a picture", L"a\xD83D\xDE00", 2, 2, L"\xD83D"},
		{"a caret inside the first picture", L"\xDBFF\xDC00", 1, 1, L"\xDBFF"},
		{"a caret inside the last picture", L"\xD800\xDFFF", 1, 1, L"\xD800"}
	};
	g_when_ready = agree;
	for (size_t index = 0; index < ARRAYSIZE(rows); ++index) {
		ROW("%s", rows[index].what);
		open_editor(L"Edit", rows[index].text, rows[index].end);
		g_editor.start = rows[index].start;
		CHECK(begin(rows[index].deleted, L"by the way") == ERGOPTI_NAV_STATUS_OK);
		CHECK(run(NULL) == ERGOPTI_EDITOR_REFUSED);
		CHECK(wcscmp(g_editor.text, rows[index].text) == 0 && g_touched == 0);
	}
	ROW("a unit beside a picture is no half");
	static const wchar_t *const whole[] = {L"\xD7FF\xDC00", L"\xDC00\xDC00", L"\xD800\xDBFF", L"\xD800\xE000"};
	for (size_t index = 0; index < ARRAYSIZE(whole); ++index) {
		open_editor(L"Edit", whole[index], 1);
		const wchar_t first[2] = {whole[index][0], 0};
		CHECK(begin(first, L"x") == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_SUCCESS);
	}
}

/* The messages of one whole replacement, in order: three to read the text, one its caret;
 * the same again once agreed; the selection, its caret, the text, then a last reading. */
enum { PREPARED = 4, AGREED = 8, SELECTED = 9, LAST = 15 };

static bool is_message_trouble(Trouble trouble) { return trouble == REFUSED_MESSAGE || trouble == SILENT_MESSAGE; }

/* Each trouble before each message. */
static void the_user_goes_elsewhere(void)
{
	g_when_ready = agree;
	for (Trouble what = NOTHING; what < TROUBLE_COUNT; ++what)
		for (int at = 1; at <= LAST; ++at) {
			ROW("trouble %d before message %d", (int)what, at);
			open_editor(L"Edit", L"so btw no", 6);
			g_trouble = what;
			g_trouble_at = at;
			CHECK(begin(L"btw", L"by the way") == ERGOPTI_NAV_STATUS_OK);
			uint32_t error = 99;
			uint32_t phase = run(&error);
			CHECK(error == (what == REFUSED_MESSAGE ? ERROR_ACCESS_DENIED : what == SILENT_MESSAGE ? ERROR_TIMEOUT : 0u));
			if (what == NOTHING) {
				CHECK(phase == ERGOPTI_EDITOR_SUCCESS && g_messages == LAST && g_touched == SELECTED);
				continue;
			}
			bool reads_text = at % 4 == 2 && at < AGREED;
			if (what == SHORT_ANSWER && !reads_text && at != 13) {
				/* Only the message that gives the text can cut it. */
				CHECK(phase == ERGOPTI_EDITOR_SUCCESS);
				continue;
			}
			/* A text changed before its first reading is simply the document. */
			if (at <= 2 && what == OTHER_TEXT) {
				CHECK(phase == ERGOPTI_EDITOR_SUCCESS && wcscmp(g_editor.text, L"ro by the way no") == 0);
				continue;
			}
			if (at == 1 && what == OTHER_LENGTH) {
				CHECK(phase == ERGOPTI_EDITOR_SUCCESS && wcscmp(g_editor.text, L"so by the way no!") == 0);
				continue;
			}
			/* The selection about to be made hides what the caret did before. */
			if (at == SELECTED && (what == CARET_MOVED || what == SELECTION_MADE)) {
				CHECK(phase == ERGOPTI_EDITOR_SUCCESS);
				continue;
			}
			/* The text was read already: only the caret is asked last. */
			if ((at == LAST && (what == OTHER_TEXT || what == OTHER_LENGTH)) || (at == LAST - 1 && what == OTHER_TEXT)) {
				CHECK(phase == ERGOPTI_EDITOR_SUCCESS);
				continue;
			}
			/* Changed after the last reading before the writing: written, then found different. */
			if ((at == AGREED && (what == OTHER_TEXT || what == OTHER_LENGTH)) || (at == AGREED - 1 && what == OTHER_TEXT)) {
				CHECK(phase == ERGOPTI_EDITOR_INDETERMINATE);
				continue;
			}
			if (at < SELECTED) {
				CHECK(phase == ERGOPTI_EDITOR_REFUSED && g_touched == 0);
			} else CHECK(phase == ERGOPTI_EDITOR_INDETERMINATE);
			/* After a doubt, nothing more is written; a text changed elsewhere is seen once it is. */
			if (at == 10 && what != OTHER_TEXT && what != OTHER_LENGTH) CHECK(wcsstr(g_editor.text, L"by the way") == NULL);
			/* A first look that fails may only mean the last character is not there yet: it looks again. */
			if (is_message_trouble(what) && at > PREPARED) CHECK(g_messages == at);
		}
}

/* Whoever took the place of the editor before it was looked at. */
static void not_the_editor_any_more(void)
{
	g_when_ready = agree;
	for (Trouble what = OTHER_WINDOW; what < SHORT_ANSWER; ++what) {
		if (what >= OTHER_TEXT && what <= SELECTION_MADE) continue;
		ROW("trouble %d", (int)what);
		open_editor(L"RichEditD2DPT", L"so btw no", 6);
		CHECK(begin(L"btw", L"by the way") == ERGOPTI_NAV_STATUS_OK);
		g_trouble = what;
		trouble();
		CHECK(run(NULL) == ERGOPTI_EDITOR_REFUSED);
		/* Nothing was asked of it, and the caller was never told it could go on. */
		CHECK(g_messages == 0 && g_ready == 0 && wcscmp(g_editor.text, L"so btw no") == 0);
	}
	/* The editor closes as it is looked at: its place is no program's, not even that of number 1. */
	ROW("an editor that is gone");
	g_pid = 1;
	open_editor(L"Edit", L"so btw no", 6);
	CHECK(begin(L"btw", L"by the way") == ERGOPTI_NAV_STATUS_OK);
	g_editor.control_gone = true;
	CHECK(run(NULL) == ERGOPTI_EDITOR_REFUSED && g_messages == 0);
}

/* ========================== */
/* ======= 4/ Consent ======= */
/* ========================== */

static void disagree(void)
{
	CHECK(ErgoptiEditor_Decide(TOKEN, 0) == ERGOPTI_NAV_STATUS_OK);
	CHECK(ErgoptiEditor_Decide(TOKEN, 1) == ERGOPTI_NAV_STATUS_INVALID_STATE);
}
static void agree_once(void)
{
	CHECK(ErgoptiEditor_Decide(TOKEN, 2) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiEditor_Decide(TOKEN + 1, 1) == ERGOPTI_NAV_STATUS_OWNER_MISMATCH);
	CHECK(ErgoptiEditor_Decide(TOKEN, 1) == ERGOPTI_NAV_STATUS_OK);
	CHECK(ErgoptiEditor_Decide(TOKEN, 1) == ERGOPTI_NAV_STATUS_INVALID_STATE);
	CHECK(ErgoptiEditor_Decide(TOKEN, 0) == ERGOPTI_NAV_STATUS_INVALID_STATE);
}
static void agree_in_vain(void)
{
	g_not_signaled = true;
	CHECK(ErgoptiEditor_Decide(TOKEN, 1) == ERGOPTI_NAV_STATUS_OS_ERROR);
	g_not_signaled = false;
	uint32_t error = 0;
	CHECK(phase_of(&error) == ERGOPTI_EDITOR_READY && error == ERROR_INVALID_HANDLE);
}
static void say_nothing(void) {}

static void only_with_consent(void)
{
	static const struct { const char *what; void (*ready)(void); uint32_t phase; } rows[] = {
		{"yes, once", agree_once, ERGOPTI_EDITOR_SUCCESS}, {"no", disagree, ERGOPTI_EDITOR_REFUSED},
		{"no answer", say_nothing, ERGOPTI_EDITOR_REFUSED}, {"a yes that is lost", agree_in_vain, ERGOPTI_EDITOR_REFUSED}
	};
	for (size_t index = 0; index < ARRAYSIZE(rows); ++index) {
		ROW("%s", rows[index].what);
		g_when_ready = rows[index].ready;
		open_editor(L"Edit", L"btw", 3);
		CHECK(begin(L"btw", L"x") == ERGOPTI_NAV_STATUS_OK);
		/* Too early: nothing is prepared yet. */
		CHECK(ErgoptiEditor_Decide(TOKEN, 1) == ERGOPTI_NAV_STATUS_OWNER_MISMATCH);
		CHECK(run(NULL) == rows[index].phase);
		CHECK((g_touched != 0) == (rows[index].phase == ERGOPTI_EDITOR_SUCCESS));
		CHECK(ErgoptiEditor_Decide(TOKEN, 1) == ERGOPTI_NAV_STATUS_OWNER_MISMATCH);
	}
}

/* Once the user leaves, the editor is asked nothing more. */
static void agree_and_leave(void)
{
	agree();
	g_editor.front = (HWND)HANDLE_OF(0x11);
}
/* A yes is taken once: what is said afterwards comes too late, at each step. */
static void too_late(int message)
{
	if (message <= PREPARED) return;
	bool writing = message >= SELECTED;
	CHECK(phase_of(NULL) == (writing ? ERGOPTI_EDITOR_EMITTING : ERGOPTI_EDITOR_READY));
	const int32_t answer = writing ? ERGOPTI_NAV_STATUS_OWNER_MISMATCH : ERGOPTI_NAV_STATUS_INVALID_STATE;
	CHECK(ErgoptiEditor_Decide(TOKEN, 0) == answer && ErgoptiEditor_Decide(TOKEN, 1) == answer);
}
static void after_the_yes(void)
{
	g_when_ready = agree_and_leave;
	open_editor(L"Edit", L"btw", 3);
	CHECK(begin(L"btw", L"x") == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_REFUSED);
	CHECK(g_messages == PREPARED);
	g_when_ready = agree;
	g_on_message = too_late;
	open_editor(L"Edit", L"btw", 3);
	CHECK(begin(L"btw", L"x") == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_SUCCESS);
	CHECK(g_messages == LAST);
}

/* ============================================ */
/* ======= 5/ A character not there yet ======= */
/* ============================================ */

static int g_naps;
static int g_shows_at;
static const wchar_t *g_shows;
static DWORD g_shows_caret;
static void it_shows(void)
{
	if (++g_naps != g_shows_at) return;
	write_text(g_shows);
	g_editor.start = g_editor.end = g_shows_caret;
}

/* The key was seen before the editor showed it: the worker waits for that one only. */
static void a_character_not_there_yet(void)
{
	static const struct { const char *what; const wchar_t *text; DWORD caret; const wchar_t *deleted; int at; const wchar_t *shows; DWORD moves;
		uint32_t phase; const wchar_t *becomes; int naps; } rows[] = {
		{"a letter", L"so bt no", 5, L"btw", 1, L"so btw no", 6, ERGOPTI_EDITOR_SUCCESS, L"so X no", 1},
		{"a letter, later", L"so bt no", 5, L"btw", 49, L"so btw no", 6, ERGOPTI_EDITOR_SUCCESS, L"so X no", 49},
		{"at the last moment", L"so bt no", 5, L"btw", 50, L"so btw no", 6, ERGOPTI_EDITOR_SUCCESS, L"so X no", 50},
		{"too late", L"so bt no", 5, L"btw", 51, L"so btw no", 6, ERGOPTI_EDITOR_REFUSED, L"so bt no", 50},
		{"a picture", L"so bt", 5, L"bt\xD83D\xDE00", 2, L"so bt\xD83D\xDE00", 7, ERGOPTI_EDITOR_SUCCESS, L"so X", 2},
		{"half a picture", L"so bt", 5, L"bt\xD83D\xDE00", 2, L"so bt\xD83D", 6, ERGOPTI_EDITOR_REFUSED, L"so bt\xD83D", 2},
		{"another letter", L"so bt no", 5, L"btw", 2, L"so btx no", 6, ERGOPTI_EDITOR_REFUSED, L"so btx no", 2},
		{"the letter elsewhere", L"so bt no", 5, L"btw", 2, L"so bt now", 5, ERGOPTI_EDITOR_REFUSED, L"so bt now", 2},
		{"the letter without its caret", L"so bt no", 5, L"btw", 2, L"so btw no", 5, ERGOPTI_EDITOR_REFUSED, L"so btw no", 2},
		{"only the caret", L"so bt no", 5, L"btw", 2, L"so bt no", 6, ERGOPTI_EDITOR_REFUSED, L"so bt no", 2},
		{"at the start of the text", L"bt", 2, L"btw", 1, L"btw", 3, ERGOPTI_EDITOR_SUCCESS, L"X", 1},
		{"one letter missing of two", L"b", 1, L"bt", 1, L"bt", 2, ERGOPTI_EDITOR_SUCCESS, L"X", 1},
		/* No beginning is there: nothing says the caret stands where the user typed. */
		{"a word of one letter", L"", 0, L"b", 1, L"b", 1, ERGOPTI_EDITOR_REFUSED, L"", 0},
		{"a word of one picture", L"", 0, L"\xD83D\xDE00", 1, L"\xD83D\xDE00", 2, ERGOPTI_EDITOR_REFUSED, L"", 0},
		{"a word of one picture, half there", L"\xD83D", 1, L"\xD83D\xDE00", 1, L"\xD83D\xDE00", 2, ERGOPTI_EDITOR_REFUSED, L"\xD83D", 0},
		{"two letters missing", L"so b no", 4, L"btw", 1, L"so btw no", 6, ERGOPTI_EDITOR_REFUSED, L"so b no", 0},
		{"too near the start", L"t", 1, L"btw", 1, L"btw", 3, ERGOPTI_EDITOR_REFUSED, L"t", 0},
		{"a caret outside", L"bt", 3, L"btw", 1, L"btw", 3, ERGOPTI_EDITOR_REFUSED, L"bt", 0},
		/* Each half alone is a letter of its own. */
		{"a lone second half", L"ab", 2, L"ab\xDE00", 1, L"ab\xDE00", 3, ERGOPTI_EDITOR_SUCCESS, L"X", 1},
		{"a lone first half", L"ab", 2, L"ab\xD83D", 1, L"ab\xD83D", 3, ERGOPTI_EDITOR_SUCCESS, L"X", 1},
		{"after the pictures", L"a\xD83D", 2, L"a\xD83D\xE000", 1, L"a\xD83D\xE000", 3, ERGOPTI_EDITOR_SUCCESS, L"X", 1},
		{"after the first halves", L"a\xDC00", 2, L"a\xDC00\xDC00", 1, L"a\xDC00\xDC00", 3, ERGOPTI_EDITOR_SUCCESS, L"X", 1},
		{"the first picture", L"ab", 2, L"ab\xD800\xDC00", 1, L"ab\xD800\xDC00", 4, ERGOPTI_EDITOR_SUCCESS, L"X", 1},
		{"the last picture", L"ab", 2, L"ab\xDBFF\xDFFF", 1, L"ab\xDBFF\xDFFF", 4, ERGOPTI_EDITOR_SUCCESS, L"X", 1}
	};
	g_when_ready = agree;
	g_while_waiting = it_shows;
	for (size_t index = 0; index < ARRAYSIZE(rows); ++index) {
		ROW("%s", rows[index].what);
		open_editor(L"Edit", rows[index].text, rows[index].caret);
		g_naps = 0;
		g_shows_at = rows[index].at;
		g_shows = rows[index].shows;
		g_shows_caret = rows[index].moves;
		CHECK(begin(rows[index].deleted, L"X") == ERGOPTI_NAV_STATUS_OK);
		CHECK(run(NULL) == rows[index].phase);
		CHECK(wcscmp(g_editor.text, rows[index].becomes) == 0);
		CHECK(g_naps == rows[index].naps);
	}
	ROW("a selection made meanwhile");
	open_editor(L"Edit", L"so bt no", 5);
	g_editor.start = 3;
	g_naps = g_shows_at = 0;
	CHECK(begin(L"btw", L"X") == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_REFUSED && g_naps == 0);
}

/* The user leaves while the worker waits for the character. */
static void leaving_while_it_waits(void)
{
	g_when_ready = agree;
	g_while_waiting = it_shows;
	/* Four messages of the first look, four of the second; then four at each nap. */
	for (Trouble what = REFUSED_MESSAGE; what < TROUBLE_COUNT; ++what)
		for (int at = 5; at <= 12; ++at) {
			ROW("trouble %d before message %d", (int)what, at);
			open_editor(L"Edit", L"so bt no", 5);
			g_naps = 0;
			g_shows_at = 3;
			g_shows = L"so btw no";
			g_shows_caret = 6;
			g_trouble = what;
			g_trouble_at = at;
			CHECK(begin(L"btw", L"X") == ERGOPTI_NAV_STATUS_OK);
			uint32_t phase = run(NULL);
			if (what == SHORT_ANSWER && at != 6 && at != 10) {
				CHECK(phase == ERGOPTI_EDITOR_SUCCESS);
				continue;
			}
			/* What it had not looked at yet, and what the character then wrote over. */
			bool unseen = (what == OTHER_TEXT && (at == 5 || at == 6 || at == 11 || at == 12)) || (what == OTHER_LENGTH && (at == 5 || at == 12));
			if (unseen && (at == 5 || at == 6)) {
				/* It waits for this other text to grow: it never does so exactly. */
				CHECK(phase == ERGOPTI_EDITOR_REFUSED && g_naps == 3);
				continue;
			}
			CHECK(phase == ERGOPTI_EDITOR_REFUSED && g_touched == 0);
		}
}

/* A first look that fails is not tried again when there is no character to wait for. */
static void nothing_to_wait_for(void)
{
	static const wchar_t *const words[] = {L"", L"w", L"\xD83D\xDE00"};
	g_when_ready = agree;
	/* The number of this error is 1: asked twice, it is told twice. */
	g_refusal = ERROR_INVALID_FUNCTION;
	for (size_t index = 0; index < ARRAYSIZE(words); ++index) {
		ROW("word %zu", index);
		open_editor(L"Edit", words[index], (DWORD)wcslen(words[index]));
		g_trouble = REFUSED_MESSAGE;
		g_trouble_at = 1;
		CHECK(begin(words[index], L"X") == ERGOPTI_NAV_STATUS_OK);
		uint32_t error = 99;
		CHECK(run(&error) == ERGOPTI_EDITOR_REFUSED && error == ERROR_INVALID_FUNCTION);
		CHECK(g_messages == 1 && g_ready == 0 && wcscmp(g_editor.text, words[index]) == 0);
	}
}

/* The user leaves at one look of the worker, and may be back at the next. */
static int g_leaves_at, g_back_at, g_erases_at;
static void leaves_and_comes_back(int look)
{
	if (look == g_erases_at) {
		write_text(L"so bt no");
		g_editor.start = g_editor.end = 5;
	}
	if (look == g_leaves_at) g_editor.front = (HWND)HANDLE_OF(0x11);
	if (look == g_back_at) g_editor.front = WINDOW;
}

/* The last message of the waiting: the character is there, the user is not. */
static void leaves_again(int message)
{
	if (message == 12) g_editor.front = (HWND)HANDLE_OF(0x11);
}

/* Nothing of a first look is left when the second one is made, however either ends. */
static void two_looks(void)
{
	g_when_ready = agree;
	g_while_waiting = it_shows;
	g_shows = L"so btw no";
	g_shows_caret = 6;
	g_shows_at = 1;
	for (int at = 1; at <= 3; ++at) {
		ROW("the text could not be read at message %d", at);
		open_editor(L"Edit", L"so bt no", 5);
		g_naps = 0;
		g_trouble = REFUSED_MESSAGE;
		g_trouble_at = at;
		CHECK(begin(L"btw", L"X") == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_SUCCESS);
		CHECK(wcscmp(g_editor.text, L"so X no") == 0);
	}
	/* One look before the reading and one after, one before the waiting, one at each nap. */
	static const struct { const char *what; const wchar_t *text; DWORD caret; int erases, leaves, back; uint32_t phase; int naps; const wchar_t *becomes; } rows[] = {
		{"gone once the character shows", L"so bt no", 5, 0, 4, 0, ERGOPTI_EDITOR_REFUSED, 1, L"so btw no"},
		{"gone and back, the character erased and typed again", L"so btw no", 6, 2, 2, 3, ERGOPTI_EDITOR_SUCCESS, 1, L"so X no"},
		{"the same, then gone again", L"so btw no", 6, 2, 2, 3, ERGOPTI_EDITOR_REFUSED, 1, L"so btw no"},
		{"gone while it waits, and back at once", L"so bt no", 5, 0, 3, 4, ERGOPTI_EDITOR_REFUSED, 1, L"so bt no"}
	};
	g_on_look = leaves_and_comes_back;
	for (size_t index = 0; index < ARRAYSIZE(rows); ++index) {
		ROW("%s", rows[index].what);
		open_editor(L"Edit", rows[index].text, rows[index].caret);
		g_naps = 0;
		/* The last one comes back before the character shows: it had left all the same. */
		g_shows_at = index == 3 ? 3 : 1;
		g_erases_at = rows[index].erases;
		g_leaves_at = rows[index].leaves;
		g_back_at = rows[index].back;
		g_on_message = index == 2 ? leaves_again : NULL;
		CHECK(begin(L"btw", L"X") == ERGOPTI_NAV_STATUS_OK);
		CHECK(run(NULL) == rows[index].phase && g_naps == rows[index].naps);
		CHECK(wcscmp(g_editor.text, rows[index].becomes) == 0);
	}
}

/* ================================ */
/* ======= 6/ What is refused ======= */
/* ================================ */

static void a_wrong_call(void)
{
	const uint16_t *text = (const uint16_t *)L"a";
	const uint64_t window = (uint64_t)(uintptr_t)WINDOW, control = (uint64_t)(uintptr_t)CONTROL;
	open_editor(L"Edit", L"a", 1);
	CHECK(ErgoptiEditor_Begin(0, window, control, PID, text, text) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiEditor_Begin(TOKEN, 0, control, PID, text, text) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiEditor_Begin(TOKEN, window, 0, PID, text, text) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiEditor_Begin(TOKEN, window, control, 0, text, text) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiEditor_Begin(TOKEN, window, control, PID, NULL, text) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiEditor_Begin(TOKEN, window, control, PID, text, NULL) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	/* Its own window would keep pointers into a stack that is gone. */
	CHECK(ErgoptiEditor_Begin(TOKEN, window, control, GetCurrentProcessId(), text, text) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	static const wchar_t *const kinds[] = {NULL, L"Edi", L"Edit2", L"RichEdit20W", L"richeditd2dpt", L""};
	for (size_t index = 0; index < ARRAYSIZE(kinds); ++index) {
		ROW("kind %zu", index);
		g_editor.kind = kinds[index];
		CHECK(begin(L"a", L"b") == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
		CHECK(!ErgoptiEditor_IsBusy() && g_blocks == 0 && g_open == 0);
	}
	uint32_t phase = 7, error = 7;
	CHECK(ErgoptiEditor_Poll(TOKEN, NULL, &error) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiEditor_Poll(TOKEN, &phase, NULL) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiEditor_Poll(TOKEN, &phase, &error) == ERGOPTI_NAV_STATUS_OWNER_MISMATCH);
	CHECK(ErgoptiEditor_Close(TOKEN) == ERGOPTI_NAV_STATUS_OWNER_MISMATCH);
	CHECK(ErgoptiEditor_Decide(TOKEN, 1) == ERGOPTI_NAV_STATUS_OWNER_MISMATCH);
	g_editor.kind = L"Edit";
	CHECK(begin(L"a", L"b") == ERGOPTI_NAV_STATUS_OK);
	CHECK(ErgoptiEditor_Poll(TOKEN + 1, &phase, &error) == ERGOPTI_NAV_STATUS_OWNER_MISMATCH);
	CHECK(phase == 7 && error == 7);
	CHECK(ErgoptiEditor_Close(TOKEN + 1) == ERGOPTI_NAV_STATUS_OWNER_MISMATCH);
	/* One replacement at a time, and no stop meanwhile. */
	CHECK(begin(L"a", L"b") == ERGOPTI_NAV_STATUS_BUSY);
	CHECK(!ErgoptiEditor_TryFenceAdmission());
	g_when_ready = agree;
	CHECK(run(NULL) == ERGOPTI_EDITOR_SUCCESS);
	CHECK(ErgoptiEditor_TryFenceAdmission());
	CHECK(!ErgoptiEditor_TryFenceAdmission());
	CHECK(begin(L"a", L"b") == ERGOPTI_NAV_STATUS_BUSY);
	ErgoptiEditor_UnfenceAdmission();
	open_editor(L"Edit", L"a", 1);
	CHECK(begin(L"a", L"b") == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_SUCCESS);
}

static void the_system_refuses(void)
{
	for (int missing = NO_PROCESS; missing <= NO_MODULE; ++missing) {
		ROW("missing %d", missing);
		open_editor(L"Edit", L"a", 1);
		g_missing = missing;
		CHECK(begin(L"a", L"b") == ERGOPTI_NAV_STATUS_OS_ERROR);
		CHECK(!ErgoptiEditor_IsBusy() && g_open == 0 && g_blocks == 0 && g_modules == 0);
	}
	g_missing = ALL_GIVEN;
	g_when_ready = agree;
	/* Each block of memory in turn: three to begin, then those of the worker. */
	for (int at = 1; at <= 11; ++at) {
		ROW("block %d", at);
		open_editor(L"Edit", L"so btw no", 6);
		g_block = 0;
		g_no_block_at = at;
		int32_t answer = begin(L"btw", L"by the way");
		if (at <= 3) {
			CHECK(answer == ERGOPTI_NAV_STATUS_OS_ERROR && !ErgoptiEditor_IsBusy() && g_blocks == 0 && g_open == 0);
			continue;
		}
		CHECK(answer == ERGOPTI_NAV_STATUS_OK);
		uint32_t phase = run(NULL);
		if (at <= 6) CHECK(phase == ERGOPTI_EDITOR_REFUSED && g_touched == 0);
		else if (at <= 8) CHECK(phase == ERGOPTI_EDITOR_REFUSED && g_touched == 0);
		else if (at <= 10) CHECK(phase == ERGOPTI_EDITOR_INDETERMINATE);
		else CHECK(phase == ERGOPTI_EDITOR_SUCCESS);
	}
	g_while_waiting = it_shows;
	for (int at = 7; at <= 14; ++at) {
		ROW("block %d while it waits", at);
		open_editor(L"Edit", L"so bt no", 5);
		g_naps = 0;
		g_shows_at = 2;
		g_shows = L"so btw no";
		g_shows_caret = 6;
		g_block = 0;
		g_no_block_at = at;
		CHECK(begin(L"btw", L"X") == ERGOPTI_NAV_STATUS_OK);
		CHECK(run(NULL) == ERGOPTI_EDITOR_REFUSED && g_touched == 0);
	}
	g_no_block_at = 0;
}

/* The largest document, and one unit more. */
static void the_largest_document(void)
{
	enum { MOST = 1024 * 1024 };
	wchar_t *text = malloc((MOST + 2) * sizeof(wchar_t));
	CHECK(text != NULL);
	wmemset(text, L'a', MOST + 1);
	text[MOST + 1] = 0;
	g_when_ready = agree;
	ROW("too long a word");
	open_editor(L"Edit", L"a", 1);
	CHECK(begin(text, L"b") == ERGOPTI_NAV_STATUS_OS_ERROR);
	CHECK(begin(L"a", text) == ERGOPTI_NAV_STATUS_OS_ERROR);
	ROW("a word without an end");
	/* The page after its last unit cannot be read: it is refused before that. */
	const SIZE_T bytes = (MOST + 1) * sizeof(wchar_t), page = 4096, room = (bytes + page - 1) / page * page;
	char *pages = VirtualAlloc(NULL, room + page, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
	DWORD before;
	CHECK(pages != NULL && VirtualProtect(pages + room, page, PAGE_NOACCESS, &before));
	wchar_t *endless = (wchar_t *)(pages + room - bytes);
	wmemset(endless, L'a', MOST + 1);
	CHECK(begin(endless, L"b") == ERGOPTI_NAV_STATUS_OS_ERROR);
	CHECK(VirtualFree(pages, 0, MEM_RELEASE));
	ROW("too long a document");
	open_editor(L"Edit", text, 1);
	CHECK(begin(L"a", L"b") == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_REFUSED && g_touched == 0);
	text[MOST] = 0;
	ROW("a document that becomes too long");
	open_editor(L"Edit", text, MOST);
	CHECK(begin(L"a", L"bc") == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_REFUSED && g_touched == 0);
	ROW("the longest");
	open_editor(L"Edit", text, MOST);
	CHECK(begin(L"a", L"b") == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_SUCCESS);
	CHECK(g_editor.text[MOST - 1] == L'b');
	ROW("the longest words");
	open_editor(L"Edit", text, MOST);
	CHECK(begin(text, text) == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_SUCCESS);
	ROW("a character that would not fit");
	open_editor(L"Edit", text, MOST);
	g_while_waiting = it_shows;
	g_naps = g_shows_at = 0;
	CHECK(begin(L"aab", L"X") == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_REFUSED && g_naps == 0);
	text[MOST - 1] = 0;
	open_editor(L"Edit", text, MOST - 1);
	CHECK(begin(L"aab", L"X") == ERGOPTI_NAV_STATUS_OK && run(NULL) == ERGOPTI_EDITOR_REFUSED && g_naps == 50);
	free(text);
}

static const CCase tests[] = {
		{"what is written", what_is_written},
		{"what is not there", what_is_not_there},
		{"the user goes elsewhere", the_user_goes_elsewhere},
		{"not the editor any more", not_the_editor_any_more},
		{"only with consent", only_with_consent},
		{"after the yes", after_the_yes},
		{"a character not there yet", a_character_not_there_yet},
		{"leaving while it waits", leaving_while_it_waits},
		{"nothing to wait for", nothing_to_wait_for},
		{"two looks", two_looks},
		{"a wrong call", a_wrong_call},
		{"the system refuses", the_system_refuses},
		{"the largest document", the_largest_document}
	};
RUN_CASES(tests)
