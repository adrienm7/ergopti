// apps/ergoptia/src/windows/tests/unit/platform/native/nav_hook_thread_test.c

/*
 * MODULE: Life of the Keyboard Hook Thread
 * DESCRIPTION:
 * One thread owns the keyboard hook: it starts, answers each key, puts its hook
 * back in front and leaves. Windows is a small scripted system here, whose every
 * call can be refused in turn: whatever it refuses, the caller is told, no hook
 * stays installed, and no handle stays open.
 *
 * FEATURES & RATIONALE:
 * 1. The source is compiled as it ships, without its test seams.
 * 2. Time is a number the test advances and only one thread runs at once: the
 *    other goes on when a wait hands it the turn, so no case depends on a delay.
 * 3. A wait, a hook or a message sent while the lock is held would freeze the
 *    keyboard of the whole session: the scripted system refuses all of them.
 */
#include <windows.h>
#include <stdbool.h>
#include "c_cases.h"

/* What the portable header leaves out of the keyboard flags the source pins. */
#define KEYEVENTF_UNICODE 4u

static BOOL made_lock(CRITICAL_SECTION *lock, DWORD spins, DWORD flags);
static void entered(CRITICAL_SECTION *lock);
static void left(CRITICAL_SECTION *lock);
static HANDLE made_event(void *security, BOOL manual, BOOL set, const void *name);
static BOOL event_set(HANDLE event);
static BOOL event_reset(HANDLE event);
static HANDLE made_thread(void *security, size_t stack, DWORD (*run)(LPVOID), LPVOID with, DWORD flags, DWORD *id);
static DWORD waited(HANDLE handle, DWORD milliseconds);
static BOOL closed(HANDLE handle);
static HANDLE made_timer(void *security, const void *name, DWORD flags, DWORD access);
static BOOL timer_set(HANDLE timer, const LARGE_INTEGER *due, LONG period, void *done, void *with, BOOL wake);
static HHOOK hooked(int kind, LRESULT (*proc)(int, WPARAM, LPARAM), HINSTANCE module, DWORD thread);
static BOOL unhooked(HHOOK hook);
static LRESULT passed_on(HHOOK hook, int code, WPARAM message, LPARAM data);
typedef void (*Watcher)(HWINEVENTHOOK, DWORD, HWND, LONG, LONG, DWORD, DWORD);
static HWINEVENTHOOK watched(DWORD first, DWORD last, HINSTANCE module, Watcher proc, DWORD process, DWORD thread, DWORD flags);
static BOOL unwatched(HWINEVENTHOOK watch);
static DWORD waited_for_messages(DWORD count, const HANDLE *handles, BOOL all, DWORD milliseconds, DWORD wake);
static BOOL peeked(MSG *message, HWND window, UINT first, UINT last, UINT remove);
static void translated(const MSG *message);
static void dispatched(const MSG *message);
static BOOL posted(HWND window, UINT message, WPARAM word, LPARAM data);
static UINT typed(UINT count, INPUT *inputs, int size);
static SHORT key_state(int vk);
static DWORD this_thread(void);
static HWND in_front(void);
static DWORD thread_of(HWND window, DWORD *process);
static DWORD this_process(void);
static BOOL focus_of(DWORD thread, GUITHREADINFO *focus);
static BOOL is_inside(HWND parent, HWND child);
static BOOL counted(LARGE_INTEGER *counter);

#undef CreateEventW
#undef SetEvent
#undef ResetEvent
#undef GetAsyncKeyState
#undef GetCurrentThreadId
#undef SetWindowsHookExW
#undef UnhookWindowsHookEx
#undef CallNextHookEx
#undef SetWinEventHook
#undef UnhookWinEvent
#undef SendInput
#undef PostMessageW
#undef PeekMessageW
#undef TranslateMessage
#undef DispatchMessageW
#undef MsgWaitForMultipleObjects
#undef CreateWaitableTimerExW
#undef SetWaitableTimer
#define InitializeCriticalSectionEx made_lock
#define EnterCriticalSection entered
#define LeaveCriticalSection left
#define CreateEventW made_event
#define SetEvent event_set
#define ResetEvent event_reset
#define CreateThread made_thread
#define WaitForSingleObject waited
#define CloseHandle closed
#define CreateWaitableTimerExW made_timer
#define SetWaitableTimer timer_set
#define SetWindowsHookExW hooked
#define UnhookWindowsHookEx unhooked
#define CallNextHookEx passed_on
#define SetWinEventHook watched
#define UnhookWinEvent unwatched
#define MsgWaitForMultipleObjects waited_for_messages
#define PeekMessageW peeked
#define TranslateMessage translated
#define DispatchMessageW dispatched
#define PostMessageW posted
#define SendInput typed
#define GetAsyncKeyState key_state
#define GetCurrentThreadId this_thread
#define GetForegroundWindow in_front
#define GetWindowThreadProcessId thread_of
#define GetCurrentProcessId this_process
#define GetGUIThreadInfo focus_of
#define IsChild is_inside
#define QueryPerformanceCounter counted
#define ErgoptiEditor_IsBusy editor_is_busy
#include "nav_event_owner.c"

#define COUNT(table) (sizeof(table) / sizeof(table[0]))
/* A window of AutoHotkey, the control in it, the message it wakes on. */
#define WINDOW ((HWND)(uintptr_t)0x700)
#define CONTROL ((HWND)(uintptr_t)0x701)
#define STRANGER ((HWND)(uintptr_t)0x900)
enum { WAKE = 0x8123, WINDOW_THREAD = 0x55, PROCESS = 0x99, HOOK_THREAD = 0x777, NEXT_ANSWER = 0x5A5A };
enum { DOWN = WM_KEYDOWN, UP = WM_KEYUP };

/* ======================================= */
/* ======= 1/ The Scripted Windows ======= */
/* ======================================= */

/* The calls Windows may refuse; each refusal has its own error, 900 and its place. */
typedef enum Door {
	MAKE_LOCK, MAKE_EVENT, SET_EVENT, RESET_EVENT, MAKE_THREAD, WAIT, MAKE_TIMER, SET_TIMER,
	HOOK, UNHOOK, WATCH, MESSAGE_WAIT, READ_FOCUS, COUNTER, DOORS
} Door;
#define ERROR_OF(door) (900u + (door))
static unsigned g_calls[DOORS], g_refused[DOORS];
static bool refused(Door door)
{
	unsigned at = g_calls[door]++;
	bool no = at < 32 && (g_refused[door] >> at & 1u) != 0;
	/* A call that succeeds leaves any error behind it: it must have been read before. */
	SetLastError(no ? ERROR_OF(door) : 77u);
	return no;
}
/* Refuses the calls of one door named by the bits, counted from now. */
static void refuse(Door door, unsigned which)
{
	g_calls[door] = 0;
	g_refused[door] = which;
}

static int g_depth;
/* What another thread does as soon as the lock is free. */
static void (*g_when_left)(void);
static bool g_lock_made;
static BOOL made_lock(CRITICAL_SECTION *lock, DWORD spins, DWORD flags)
{
	CHECK(lock == &g_nav_state.lock && flags == 0 && !g_lock_made);
	if (refused(MAKE_LOCK)) return FALSE;
	g_lock_made = true;
	return TRUE;
}
static void entered(CRITICAL_SECTION *lock)
{
	CHECK(lock == &g_nav_state.lock && g_lock_made && g_depth >= 0);
	++g_depth;
}
static void left(CRITICAL_SECTION *lock)
{
	CHECK(lock == &g_nav_state.lock);
	--g_depth;
	CHECK(g_depth >= 0);
	if (g_when_left != NULL && g_depth == 0) g_when_left();
}

typedef enum Kind { EVENT = 1, TIMER, THREAD, KEY_HOOK, WATCH_HOOK } Kind;
typedef struct Object {
	Kind kind;
	bool open, set, armed;
	int64_t due;
	LRESULT (*proc)(int, WPARAM, LPARAM);
	Watcher watcher;
} Object;
static Object g_objects[96];
static int g_object_count;
static int64_t g_now;
/* Windows gives the number of a closed thread to the next one, sometimes. */
static bool g_reuses_numbers;
static Object *made(Kind kind)
{
	for (int index = 0; g_reuses_numbers && kind == THREAD && index < g_object_count; ++index)
		if (g_objects[index].kind == THREAD && !g_objects[index].open) {
			g_objects[index] = (Object){.kind = kind, .open = true};
			return &g_objects[index];
		}
	CHECK(g_object_count < (int)COUNT(g_objects));
	Object *object = &g_objects[g_object_count++];
	*object = (Object){.kind = kind, .open = true};
	return object;
}
static Object *opened(HANDLE handle, Kind kind)
{
	Object *object = handle;
	CHECK(object >= g_objects && object < g_objects + g_object_count);
	CHECK(object->open && (kind == 0 || object->kind == kind));
	return object;
}
static int open_count(Kind kind)
{
	int count = 0;
	for (int index = 0; index < g_object_count; ++index)
		count += g_objects[index].open && g_objects[index].kind == kind;
	return count;
}
static void nothing_left(void)
{
	for (int index = 0; index < g_object_count; ++index) CHECK(!g_objects[index].open);
	CHECK(g_depth == 0);
}

static HANDLE made_event(void *security, BOOL manual, BOOL set, const void *name)
{
	CHECK(security == NULL && manual && name == NULL);
	if (refused(MAKE_EVENT)) return NULL;
	Object *event = made(EVENT);
	event->set = set;
	return event;
}
static _Thread_local bool t_worker;
static void (*g_when_reset)(void);
static BOOL event_set(HANDLE handle)
{
	Object *event = opened(handle, EVENT);
	/* Between the lock and the signal another caller could close the event, and Windows
	 * give its number to one that is not meant: only the thread itself may do without. */
	CHECK(t_worker || g_depth == 1);
	if (refused(SET_EVENT)) return FALSE;
	event->set = true;
	return TRUE;
}
static BOOL event_reset(HANDLE handle)
{
	Object *event = opened(handle, EVENT);
	if (g_when_reset != NULL) {
		void (*then)(void) = g_when_reset;
		g_when_reset = NULL;
		then();
	}
	if (refused(RESET_EVENT)) return FALSE;
	event->set = false;
	return TRUE;
}

/* The two threads and the turn: the hook thread only runs while a wait lends it. */
static pthread_mutex_t g_turn_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_turn_given = PTHREAD_COND_INITIALIZER;
static bool g_worker_turn;
static struct {
	pthread_t thread;
	DWORD (*run)(LPVOID);
	LPVOID with;
	Object *handle;
	bool begun, alive;
} g_worker;
/* How many waits the hook thread sleeps through, what runs before it, where it lingers and for how many. */
static int g_asleep, g_lingers_for;
static void (*g_before_worker)(void);
enum { WHILE_HOOKING = 1, WHILE_CLOSING_ITS_TIMER = 2 };
static int g_lingers;

static void give_turn(bool worker)
{
	CHECK(g_depth == 0);
	pthread_mutex_lock(&g_turn_lock);
	g_worker_turn = worker;
	pthread_cond_broadcast(&g_turn_given);
	while (g_worker_turn != t_worker) pthread_cond_wait(&g_turn_given, &g_turn_lock);
	pthread_mutex_unlock(&g_turn_lock);
}
static void *worker_body(void *unused)
{
	(void)unused;
	t_worker = true;
	pthread_mutex_lock(&g_turn_lock);
	while (!g_worker_turn) pthread_cond_wait(&g_turn_given, &g_turn_lock);
	pthread_mutex_unlock(&g_turn_lock);
	if (g_before_worker != NULL) g_before_worker();
	CHECK(g_worker.run(g_worker.with) == 0);
	CHECK(g_depth == 0);
	pthread_mutex_lock(&g_turn_lock);
	g_worker.alive = false;
	g_worker.handle->set = true;
	g_worker_turn = false;
	pthread_cond_broadcast(&g_turn_given);
	pthread_mutex_unlock(&g_turn_lock);
	return NULL;
}
static HANDLE made_thread(void *security, size_t stack, DWORD (*run)(LPVOID), LPVOID with, DWORD flags, DWORD *id)
{
	CHECK(security == NULL && stack == 0 && flags == 0 && id == NULL && !g_worker.alive);
	if (refused(MAKE_THREAD)) return NULL;
	g_worker.run = run;
	g_worker.with = with;
	g_worker.handle = made(THREAD);
	g_worker.begun = false;
	g_worker.alive = true;
	return g_worker.handle;
}
static void let_it_run(void)
{
	CHECK(!t_worker);
	if (!g_worker.alive) return;
	if (g_asleep > 0) {
		--g_asleep;
		return;
	}
	if (!g_worker.begun) {
		g_worker.begun = true;
		CHECK(pthread_create(&g_worker.thread, NULL, worker_body, NULL) == 0);
	}
	give_turn(true);
	if (!g_worker.alive) CHECK(pthread_join(g_worker.thread, NULL) == 0);
}
static void linger(int where)
{
	if ((g_lingers & where) == 0) return;
	g_lingers &= ~where;
	g_asleep = g_lingers_for;
	give_turn(false);
}
/* What another caller does once a wait has answered, and how many answers go before. */
static void (*g_when_waited)(void);
static int g_waits_before;
static HANDLE g_replaced;
static DWORD answered(DWORD answer)
{
	if (g_when_waited != NULL && g_waits_before-- == 0) {
		void (*then)(void) = g_when_waited;
		g_when_waited = NULL;
		then();
	}
	return answer;
}
static DWORD waited(HANDLE handle, DWORD milliseconds)
{
	Object *object = opened(handle, 0);
	if (t_worker) {
		/* It holds the keyboard of everyone: it looks, it never waits here. */
		CHECK(milliseconds == 0 && object->kind == EVENT);
		return object->set ? WAIT_OBJECT_0 : WAIT_TIMEOUT;
	}
	CHECK(g_depth == 0);
	if (refused(WAIT)) return WAIT_FAILED;
	if (!object->set && milliseconds != 0) let_it_run();
	if (object->set) return answered(WAIT_OBJECT_0);
	g_now += (int64_t)milliseconds * 10000;
	return answered(WAIT_TIMEOUT);
}
static BOOL closed(HANDLE handle)
{
	Object *object = opened(handle, 0);
	CHECK(object->kind == EVENT || object->kind == TIMER || object->kind == THREAD);
	/* A thread that still runs may use all it was given: its end comes first. */
	if (object->kind == THREAD) CHECK(!g_worker.alive);
	object->open = false;
	if (object->kind == TIMER) linger(WHILE_CLOSING_ITS_TIMER);
	return TRUE;
}

/* The two kinds of timers this Windows knows; an old one lacks the fine kind. */
static bool g_fine_timers = true;
static HANDLE made_timer(void *security, const void *name, DWORD flags, DWORD access)
{
	CHECK(security == NULL && name == NULL && access == TIMER_ALL_ACCESS);
	CHECK(flags == 0 || flags == CREATE_WAITABLE_TIMER_HIGH_RESOLUTION);
	if (refused(MAKE_TIMER) || (flags != 0 && !g_fine_timers)) return NULL;
	return made(TIMER);
}
static BOOL timer_set(HANDLE handle, const LARGE_INTEGER *due, LONG period, void *done, void *with, BOOL wake)
{
	Object *timer = opened(handle, TIMER);
	/* A delay is negative, in tenths of a microsecond; it neither repeats nor wakes the PC. */
	CHECK(due->QuadPart < 0 && period == 0 && done == NULL && with == NULL && !wake);
	if (refused(SET_TIMER)) return FALSE;
	timer->set = false;
	timer->armed = true;
	timer->due = g_now - due->QuadPart;
	return TRUE;
}
/* Time goes on, and the hook thread answers what it brings. */
static void after_ms(int milliseconds)
{
	g_now += (int64_t)milliseconds * 10000;
	for (int index = 0; index < g_object_count; ++index) {
		Object *timer = &g_objects[index];
		if (timer->open && timer->armed && timer->due <= g_now) {
			timer->armed = false;
			timer->set = true;
		}
	}
	let_it_run();
}

/* The messages of the hook thread: a zero ends them. */
static UINT g_messages[8];
static int g_message_count, g_message_at, g_translated, g_dispatched;
static bool g_queue_made;
static DWORD waited_for_messages(DWORD count, const HANDLE *handles, BOOL all, DWORD milliseconds, DWORD wake)
{
	CHECK(t_worker && g_depth == 0 && count == 2 && !all && milliseconds == INFINITE && wake == QS_ALLINPUT);
	Object *stop = opened(handles[0], EVENT), *timer = opened(handles[1], TIMER);
	for (;;) {
		CHECK(g_calls[MESSAGE_WAIT] < 1000);
		if (refused(MESSAGE_WAIT)) return WAIT_FAILED;
		if (stop->set) return WAIT_OBJECT_0;
		if (timer->set) {
			timer->set = false;
			return WAIT_OBJECT_0 + 1;
		}
		if (g_message_at < g_message_count) return WAIT_OBJECT_0 + 2;
		give_turn(false);
	}
}
static BOOL peeked(MSG *message, HWND window, UINT first, UINT last, UINT remove)
{
	CHECK(t_worker && window == NULL);
	if (remove == PM_NOREMOVE) {
		CHECK(first == WM_USER && last == WM_USER);
		g_queue_made = true;
		return FALSE;
	}
	CHECK(first == 0 && last == 0);
	if (g_message_at == g_message_count) return FALSE;
	message->message = g_messages[g_message_at++];
	return TRUE;
}
static void translated(const MSG *message)
{
	CHECK(message->message == g_messages[g_message_at - 1] && g_translated == g_dispatched);
	++g_translated;
}
static void dispatched(const MSG *message)
{
	CHECK(message->message == g_messages[g_message_at - 1]);
	CHECK(++g_dispatched == g_translated);
}
static void tell_the_thread(UINT first, UINT second, UINT third)
{
	g_message_at = 0;
	g_message_count = 3;
	g_messages[0] = first;
	g_messages[1] = second;
	g_messages[2] = third;
	let_it_run();
}

/* The newest hook is asked first. */
static HHOOK hooked(int kind, LRESULT (*proc)(int, WPARAM, LPARAM), HINSTANCE module, DWORD thread)
{
	CHECK(kind == WH_KEYBOARD_LL && proc != NULL && module == NULL && thread == 0 && g_depth == 0);
	/* Windows calls a low-level hook through the messages of the thread that installed it. */
	CHECK(!t_worker || g_queue_made);
	linger(WHILE_HOOKING);
	if (refused(HOOK)) return NULL;
	Object *hook = made(KEY_HOOK);
	hook->proc = proc;
	return hook;
}
static BOOL unhooked(HHOOK handle)
{
	Object *hook = opened(handle, KEY_HOOK);
	if (refused(UNHOOK)) return FALSE;
	hook->open = false;
	return TRUE;
}
static Object *front_hook(void)
{
	for (int index = g_object_count - 1; index >= 0; --index)
		if (g_objects[index].open && g_objects[index].kind == KEY_HOOK) return &g_objects[index];
	return NULL;
}
static HWINEVENTHOOK watched(DWORD first, DWORD last, HINSTANCE module, Watcher proc, DWORD process, DWORD thread, DWORD flags)
{
	/* EVENT_SYSTEM_DESKTOPSWITCH, of every program. */
	CHECK(first == 0x20 && last == 0x20 && module == NULL && process == 0 && thread == 0 && flags == WINEVENT_OUTOFCONTEXT);
	if (refused(WATCH)) return NULL;
	Object *watch = made(WATCH_HOOK);
	watch->watcher = proc;
	return watch;
}
static BOOL unwatched(HWINEVENTHOOK handle)
{
	opened(handle, WATCH_HOOK)->open = false;
	return TRUE;
}

/* What reached the next hook, and what it does meanwhile. */
static struct { HHOOK hook; int code; WPARAM message; LPARAM data; } g_next;
static int g_next_count;
static void (*g_while_passing)(void);
static LRESULT passed_on(HHOOK hook, int code, WPARAM message, LPARAM data)
{
	CHECK(g_depth == 0);
	g_next.hook = hook;
	g_next.code = code;
	g_next.message = message;
	g_next.data = data;
	++g_next_count;
	if (g_while_passing != NULL) g_while_passing();
	return NEXT_ANSWER;
}
static int g_posted;
static BOOL posted(HWND window, UINT message, WPARAM word, LPARAM data)
{
	CHECK(g_depth == 0 && window == WINDOW && message == WAKE && word == 0 && data == 0);
	++g_posted;
	return TRUE;
}
static UINT typed(UINT count, INPUT *inputs, int size)
{
	(void)inputs;
	CHECK(g_depth == 0 && size == 40);
	return count;
}
static bool g_keys_down[256];
static SHORT key_state(int vk)
{
	return g_keys_down[vk] ? (SHORT)0x8000 : 0;
}
static DWORD this_thread(void)
{
	return t_worker ? HOOK_THREAD : 1;
}
static int g_editor_busy;
int editor_is_busy(void)
{
	return g_editor_busy;
}

/* The desktop the trace looks at. */
static HWND g_front = WINDOW, g_focus = CONTROL;
static DWORD g_window_thread = WINDOW_THREAD, g_window_process = PROCESS, g_own_process = PROCESS;
static int64_t g_counter = 1000;
static HWND in_front(void)
{
	return g_front;
}
static DWORD thread_of(HWND window, DWORD *process)
{
	CHECK(window == WINDOW && process != NULL);
	*process = g_window_process;
	return g_window_thread;
}
static DWORD this_process(void)
{
	return g_own_process;
}
static BOOL focus_of(DWORD thread, GUITHREADINFO *focus)
{
	/* Windows refuses a structure without its size. */
	CHECK(thread == g_window_thread && focus->cbSize == sizeof(*focus));
	CHECK(focus->flags == 0 && focus->hwndFocus == NULL && focus->hwndActive == NULL && focus->rcCaret.bottom == 0);
	/* What a refused structure holds is no answer. */
	focus->hwndFocus = g_focus;
	if (refused(READ_FOCUS)) return FALSE;
	return TRUE;
}
static BOOL is_inside(HWND parent, HWND child)
{
	return parent == WINDOW && child == CONTROL;
}
static BOOL counted(LARGE_INTEGER *counter)
{
	if (refused(COUNTER)) return FALSE;
	counter->QuadPart = g_counter;
	return TRUE;
}

/* What the stack held before a call is anything. */
__attribute__((noinline)) static void soil(void)
{
	volatile unsigned char used[16384];
	for (size_t index = 0; index < sizeof(used); ++index) used[index] = 0xAA;
}

/* ============================ */
/* ======= 2/ Shortcuts ======= */
/* ============================ */

static int32_t start(void)
{
	return ErgoptiNav_Start((uintptr_t)WINDOW, WAKE);
}
static void begin(void)
{
	CHECK(start() == ERGOPTI_NAV_STATUS_OK);
	CHECK(g_depth == 0 && front_hook() != NULL);
}
static void end(void)
{
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_OK);
	nothing_left();
}
static uint32_t last_error(void)
{
	const uint32_t error = ErgoptiNav_GetLastOsError();
	CHECK(g_depth == 0);
	return error;
}

/* Windows shows one key to the newest hook; what the hook answers. */
static KBDLLHOOKSTRUCT g_key;
static LRESULT key(WPARAM message, DWORD vk, DWORD scan, DWORD flags, uint64_t extra)
{
	const Object *hook = front_hook();
	CHECK(hook != NULL);
	g_key = (KBDLLHOOKSTRUCT){.vkCode = vk, .scanCode = scan, .flags = flags, .time = 40, .dwExtraInfo = (ULONG_PTR)extra};
	soil();
	const LRESULT answer = hook->proc(HC_ACTION, message, (LPARAM)&g_key);
	CHECK(g_depth == 0);
	return answer;
}
#define A_KEY 0x41, 0x1E, 0, 0
#define TWO_KEY 0x32, 0x03, 0, 0
#define SHIFT_KEY 0xA0, 0x2A, 0, 0
/* The first and last marks of AutoHotkey's own Send, and the mark of our replay. */
#define AHK_FIRST 0xFFC3D3E9ull
#define AHK_LAST 0xFFC3D44Full
#define REPLAYED 0x4552475054524D31ull

static ErgoptiNav_HookOrderStats stats(void)
{
	ErgoptiNav_HookOrderStats now;
	memset(&now, 0xAA, sizeof(now));
	now.struct_size = 48;
	CHECK(ErgoptiNav_GetHookOrderStats(&now) == ERGOPTI_NAV_STATUS_OK && g_depth == 0);
	return now;
}
static uint32_t held(uint16_t scan)
{
	ErgoptiNav_KeyPress press = {.struct_size = 24};
	CHECK(ErgoptiNav_QueryKeyPress(scan, &press) == ERGOPTI_NAV_STATUS_OK && g_depth == 0);
	return press.flags;
}
static uint64_t press_number(uint16_t scan)
{
	ErgoptiNav_KeyPress press = {.struct_size = 24};
	CHECK(ErgoptiNav_QueryKeyPress(scan, &press) == ERGOPTI_NAV_STATUS_OK);
	return press.press_sequence;
}
static void watch_is(uint32_t installed, uint64_t resets)
{
	uint32_t watching = 9;
	uint64_t let_go = 9;
	CHECK(ErgoptiNav_GetKeyLedgerHealth(&watching, &let_go) == ERGOPTI_NAV_STATUS_OK && g_depth == 0);
	CHECK(watching == installed && let_go == resets);
}

/* Up and Down turn, the digits choose: three predictions are shown, the first is chosen. */
static void show_predictions(void)
{
	ErgoptiNav_Binding plan[12];
	uint64_t generation = 0, ticket = 0;
	memset(plan, 0, sizeof(plan));
	for (int index = 0; index < 12; ++index) {
		plan[index].axis = ERGOPTI_NAV_AXIS_VK;
		if (index < 2) {
			plan[index].action = ERGOPTI_NAV_ACTION_CYCLE;
			plan[index].code = index == 0 ? VK_UP : VK_DOWN;
			plan[index].pass_through = 1;
			plan[index].delta = index == 0 ? -1 : 1;
		} else {
			plan[index].action = ERGOPTI_NAV_ACTION_JUMP;
			plan[index].code = (uint16_t)(0x30 + (index - 1) % 10);
			plan[index].target = (uint8_t)(index - 1);
		}
	}
	const ErgoptiNav_Owner owner = {.token = 5, .epoch = 1, .slot_count = 3, .active_index = 1};
	CHECK(ErgoptiNav_PreparePlan(plan, 12, &generation) == ERGOPTI_NAV_STATUS_OK);
	CHECK(ErgoptiNav_CommitPlan(generation) == ERGOPTI_NAV_STATUS_OK);
	CHECK(ErgoptiNav_BeginOwnerSwap(0, &owner, &ticket) == ERGOPTI_NAV_STATUS_OK);
	CHECK(ErgoptiNav_CommitOwnerSwap(ticket) == ERGOPTI_NAV_STATUS_OK);
}
/* AutoHotkey paints the choice of the digit two. */
static void paint(void)
{
	ErgoptiNav_Receipt receipt;
	CHECK(ErgoptiNav_PollReceipt(&receipt) == ERGOPTI_NAV_STATUS_OK && receipt.target_index == 2);
	CHECK(ErgoptiNav_CompleteReceipt(receipt.sequence, 5, 2) == ERGOPTI_NAV_STATUS_OK && g_depth == 0);
}

/* ======================================== */
/* ======= 3/ How It Starts and Ends ======= */
/* ======================================== */

static void a_whole_life(void)
{
	/* What the memory of an earlier life could hold. */
	g_nav_state.last_os_error = 5;
	g_nav_state.hook_keys_seen = g_nav_state.hook_injected_armed = 5;
	g_nav_state.hook_reinstalls = g_nav_state.hook_reinstall_failures = 5;
	g_nav_state.hook_failure_error = 5;
	g_nav_state.key_ledger_resets = 5;
	g_nav_state.reassert_stage = NAV_HOOK_REASSERT_FIRST;
	g_nav_state.key_ledger.slots[3] = (ErgoptiLedger_Slot){.sc = 0x1E, .state = 1, .sequence = 7};
	g_nav_state.physical_modifiers_lr = 0x10;
	g_keys_down[VK_LSHIFT] = true;
	begin();
	/* The event telling it was ready is closed; what the thread needs is not. */
	CHECK(open_count(EVENT) == 1 && open_count(TIMER) == 1 && open_count(THREAD) == 1);
	CHECK(open_count(KEY_HOOK) == 1 && open_count(WATCH_HOOK) == 1 && g_now == 0);
	CHECK(last_error() == 0 && held(0x1E) == 0);
	ErgoptiNav_HookOrderStats now = stats();
	CHECK(now.timer_high_resolution == 1 && now.keys_seen == 0 && now.injected_armed == 0);
	CHECK(now.reinstalls == 0 && now.reinstall_failures == 0 && now.last_failure_error == 0);
	watch_is(1, 0);
	CHECK(g_nav_state.running == 1 && g_nav_state.thread_id == HOOK_THREAD);
	CHECK(g_nav_state.hook == front_hook() && g_nav_state.ready_event == NULL);
	CHECK(g_nav_state.reassert_stage == NAV_HOOK_REASSERT_IDLE);
	/* A key down before the hook is known to Windows, never taken for a press it saw. */
	CHECK(g_nav_state.downstream_modifiers_lr == 0x10 && g_nav_state.physical_modifiers_lr == 0);
	CHECK(key(DOWN, A_KEY) == NEXT_ANSWER && held(0x1E) == 1);
	end();
	CHECK(g_now == 0 && last_error() == 0 && held(0x1E) == 0);
	watch_is(0, 0);
	CHECK(g_nav_state.running == 0 && g_nav_state.thread_id == 0 && g_nav_state.hook == NULL);
	CHECK(g_nav_state.thread_handle == NULL && g_nav_state.stop_event == NULL && g_nav_state.reassert_timer == NULL);
	CHECK(g_nav_state.wake_window == NULL && g_nav_state.wake_message == 0);
	/* Another life begins as the first one. */
	begin();
	CHECK(stats().keys_seen == 0);
	end();
}

static void a_start_without_a_window(void)
{
	CHECK(ErgoptiNav_Start(0, WAKE) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiNav_Start((uintptr_t)WINDOW, 0) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(g_object_count == 0 && g_depth == 0);
	/* The smallest of each is one. */
	CHECK(ErgoptiNav_Start(1, 1) == ERGOPTI_NAV_STATUS_OK);
	CHECK(g_nav_state.wake_window == (HWND)(uintptr_t)1 && g_nav_state.wake_message == 1);
	end();
}

/* Each call Windows refuses to a start: it is told, and nothing stays behind. */
static void a_start_windows_refuses(void)
{
	const struct { const char *what; Door door; unsigned which; uint32_t error; } rows[] = {
		{"the event telling it is ready", MAKE_EVENT, 1, 901},
		{"the event telling to stop", MAKE_EVENT, 2, 901},
		{"the thread", MAKE_THREAD, 1, 904},
		{"both timers", MAKE_TIMER, 3, 906},
		{"the hook", HOOK, 1, 908}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		refuse(rows[index].door, rows[index].which);
		CHECK(start() == ERGOPTI_NAV_STATUS_OS_ERROR);
		CHECK(last_error() == rows[index].error);
		nothing_left();
		CHECK(g_calls[WATCH] == 0 && g_now == 0);
		CHECK(g_nav_state.thread_handle == NULL && g_nav_state.ready_event == NULL && g_nav_state.stop_event == NULL);
		CHECK(g_nav_state.wake_window == NULL && g_nav_state.wake_message == 0);
		CHECK(!g_nav_state.running && !g_nav_state.suspended && !g_nav_state.startup_cancelled);
		CHECK(g_nav_state.hook == NULL && g_nav_state.reassert_timer == NULL);
		/* The next one starts: the refusal left nothing in its way. */
		begin();
		CHECK(last_error() == 0);
		end();
		refuse(WATCH, 0);
	}
}

static void a_second_start(void)
{
	begin();
	const NavState *state = &g_nav_state;
	const HANDLE stop_event = state->stop_event;
	CHECK(ErgoptiNav_Start((uintptr_t)STRANGER, WAKE + 1) == ERGOPTI_NAV_STATUS_ALREADY_STARTED && g_depth == 0);
	CHECK(open_count(EVENT) == 1 && open_count(THREAD) == 1 && open_count(KEY_HOOK) == 1);
	CHECK(state->stop_event == stop_event && state->wake_window == WINDOW && state->wake_message == WAKE);
	end();
}

/* An older Windows has no fine timer: the plain one serves, and the figures tell it. */
static void an_older_windows(void)
{
	g_fine_timers = false;
	begin();
	CHECK(stats().timer_high_resolution == 0 && last_error() == 0 && open_count(TIMER) == 1);
	end();
	/* Without a watch of the desktop, the keyboard still works and the health tells it. */
	refuse(WATCH, 1);
	begin();
	watch_is(0, 0);
	CHECK(last_error() == 0 && key(DOWN, A_KEY) == NEXT_ANSWER);
	end();
}

/* The thread is too slow: its start is given up, and it is made to leave at once. */
static void a_start_too_slow(void)
{
	g_asleep = 1;
	CHECK(start() == ERGOPTI_NAV_STATUS_TIMEOUT);
	CHECK(last_error() == ERROR_TIMEOUT && g_now == 5000 * 10000 && g_calls[HOOK] == 0);
	nothing_left();
	CHECK(g_nav_state.thread_handle == NULL && g_nav_state.ready_event == NULL && g_nav_state.stop_event == NULL);
	CHECK(g_nav_state.wake_window == NULL && g_nav_state.wake_message == 0);
	CHECK(!g_nav_state.suspended && !g_nav_state.startup_cancelled);
	begin();
	CHECK(last_error() == 0);
	end();
}

/* It was installing its hook when it was given up: it removes it, and tells nothing of its own. */
static void a_start_given_up_while_hooking(void)
{
	/* A receipt or a key owed keeps an ordinary stop waiting, never this one. */
	g_editor_busy = 1;
	g_lingers = WHILE_HOOKING;
	CHECK(start() == ERGOPTI_NAV_STATUS_TIMEOUT);
	CHECK(last_error() == ERROR_TIMEOUT && g_calls[HOOK] == 1);
	CHECK(g_nav_state.thread_start_status == ERGOPTI_NAV_STATUS_TIMEOUT);
	nothing_left();
	g_editor_busy = 0;
	/* Windows refuses the hook afterwards: the first reason stays the one told. */
	g_lingers = WHILE_HOOKING;
	refuse(HOOK, 1);
	CHECK(start() == ERGOPTI_NAV_STATUS_TIMEOUT);
	CHECK(last_error() == ERROR_TIMEOUT && g_nav_state.thread_start_status == ERGOPTI_NAV_STATUS_TIMEOUT);
	nothing_left();
	/* Nor does the hook it cannot remove replace it. */
	g_lingers = WHILE_HOOKING;
	refuse(UNHOOK, 1);
	CHECK(start() == ERGOPTI_NAV_STATUS_TIMEOUT);
	CHECK(last_error() == ERROR_TIMEOUT && open_count(KEY_HOOK) == 1);
}

static void a_start_that_cannot_wait(void)
{
	g_asleep = 1;
	refuse(WAIT, 1);
	CHECK(start() == ERGOPTI_NAV_STATUS_OS_ERROR && last_error() == ERROR_OF(WAIT));
	CHECK(g_now == 5000 * 10000 && open_count(THREAD) == 1);
	CHECK(g_nav_state.thread_start_status == ERGOPTI_NAV_STATUS_OS_ERROR);
	end();
	CHECK(g_calls[HOOK] == 0);
}

/* The thread answers neither the start nor its end: what it may still use is kept, for Stop. */
static void a_thread_that_does_not_answer(void)
{
	begin();
	end();
	refuse(HOOK, 0);
	refuse(MAKE_TIMER, 0);
	g_asleep = 2;
	CHECK(start() == ERGOPTI_NAV_STATUS_TIMEOUT && g_now == 10000 * 10000);
	CHECK(open_count(THREAD) == 1 && open_count(EVENT) == 2);
	CHECK(g_nav_state.suspended == 1 && g_nav_state.startup_cancelled == 1);
	CHECK(start() == ERGOPTI_NAV_STATUS_ALREADY_STARTED && open_count(EVENT) == 2);
	/* It wakes up at last: it answers, and leaves without touching the keyboard. */
	let_it_run();
	CHECK(!g_worker.alive && ((Object *)g_nav_state.ready_event)->set);
	end();
	CHECK(g_calls[HOOK] == 0 && g_calls[MAKE_TIMER] == 0 && last_error() == 0);
	CHECK(!g_nav_state.suspended && !g_nav_state.startup_cancelled);
	begin();
	end();
}

/* It told its failure, then lingers before it ends: its handles wait for Stop. */
static void a_failure_that_lingers(void)
{
	g_lingers = WHILE_CLOSING_ITS_TIMER;
	g_lingers_for = 1;
	refuse(HOOK, 1);
	CHECK(start() == ERGOPTI_NAV_STATUS_OS_ERROR && last_error() == ERROR_OF(HOOK));
	CHECK(g_now == 5000 * 10000 && open_count(THREAD) == 1 && open_count(EVENT) == 2);
	CHECK(g_nav_state.suspended == 1 && g_nav_state.startup_cancelled == 1);
	CHECK(((Object *)g_nav_state.stop_event)->set);
	CHECK(start() == ERGOPTI_NAV_STATUS_ALREADY_STARTED);
	end();
	begin();
	end();
}

/* A start given up is taking its hook away: nothing begins to trace it. */
static void given_up_and_slow_to_leave(void)
{
	g_lingers = WHILE_HOOKING | WHILE_CLOSING_ITS_TIMER;
	CHECK(start() == ERGOPTI_NAV_STATUS_TIMEOUT && open_count(KEY_HOOK) == 1 && g_nav_state.running == 1);
	CHECK(ErgoptiNav_StartHookTrace((uintptr_t)WINDOW, 60, 7) == ERGOPTI_NAV_STATUS_BUSY && g_depth == 0);
	let_it_run();
	end();
}

static void failed_meanwhile(void)
{
	g_nav_state.last_os_error = 6;
}
/* An error another call met while it started is not erased by a hook that is well. */
static void an_error_told_meanwhile(void)
{
	g_before_worker = failed_meanwhile;
	begin();
	CHECK(last_error() == 6);
	g_before_worker = NULL;
	end();
}

static void told_to_stop(void)
{
	CHECK(SetEvent(g_nav_state.stop_event));
}
/* Another thread stops it before it began: it never touches the keyboard. */
static void stopped_before_it_began(void)
{
	g_nav_state.thread_start_status = ERGOPTI_NAV_STATUS_OK;
	g_before_worker = told_to_stop;
	CHECK(start() == ERGOPTI_NAV_STATUS_INVALID_STATE);
	CHECK(g_calls[HOOK] == 0 && g_calls[MAKE_TIMER] == 0 && g_now == 0);
	nothing_left();
	CHECK(g_nav_state.wake_window == NULL && g_nav_state.wake_message == 0);
	g_before_worker = NULL;
	begin();
	end();
}

/* Nobody waits for its answer any more: the thread asks nothing of the events it lacks. */
static void nobody_waits_for_it(void)
{
	CHECK(NavEnsureInitialized());
	t_worker = true;
	g_nav_state.startup_cancelled = 1;
	CHECK(NavHookThreadMain(NULL) == 0);
	g_nav_state.startup_cancelled = 0;
	Object *stop = made(EVENT);
	stop->set = true;
	g_nav_state.stop_event = stop;
	CHECK(NavHookThreadMain(NULL) == 0);
	g_nav_state.stop_event = NULL;
	CHECK(closed(stop) && g_calls[HOOK] == 0);
	refuse(MAKE_TIMER, 3);
	CHECK(NavHookThreadMain(NULL) == 0);
	CHECK(g_nav_state.last_os_error == ERROR_OF(MAKE_TIMER) && !g_nav_state.running);
	nothing_left();
}

/* What a finished thread leaves is handed over once, and forgotten. */
static void the_handles_of_a_finished_thread(void)
{
	static NavState state;
	HANDLE thread = NULL, ready = NULL, stop = NULL;
	state.thread_handle = (HANDLE)(uintptr_t)1;
	state.ready_event = (HANDLE)(uintptr_t)2;
	state.stop_event = (HANDLE)(uintptr_t)3;
	state.hook = (HHOOK)(uintptr_t)4;
	state.thread_id = 5;
	state.running = 1;
	NavDetachThreadHandlesLocked(&state, &thread, &ready, &stop);
	CHECK(thread == (HANDLE)(uintptr_t)1 && ready == (HANDLE)(uintptr_t)2 && stop == (HANDLE)(uintptr_t)3);
	/* Whoever waited on them can tell that they are gone. */
	static const NavState empty = {.thread_serial = 1};
	CHECK(memcmp(&state, &empty, sizeof(empty)) == 0);
}

/* ============================================ */
/* ======= 4/ Stop, and What It Waits For ======= */
/* ============================================ */

/* A digit was swallowed: its release and its receipt are owed before the hook may go. */
static void a_stop_with_a_key_still_down(void)
{
	begin();
	show_predictions();
	CHECK(key(DOWN, TWO_KEY) == 1 && g_posted == 1 && g_next_count == 0);
	CHECK(held(0x03) == (ERGOPTI_NAV_KEY_REAL_DOWN | ERGOPTI_NAV_KEY_HIDDEN));
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOP_PENDING && g_depth == 0 && g_now == 0);
	let_it_run();
	CHECK(open_count(KEY_HOOK) == 1 && open_count(THREAD) == 1);
	CHECK(!((Object *)g_nav_state.stop_event)->set);
	/* Asked again, it says so again, without making AutoHotkey wait. */
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOP_PENDING && g_now == 0);
	let_it_run();
	/* The digits pass from now on, and the release of the swallowed one does not. */
	CHECK(key(DOWN, 0x33, 0x04, 0, 0) == NEXT_ANSWER);
	CHECK(key(UP, TWO_KEY) == 1 && held(0x03) == 0);
	let_it_run();
	CHECK(open_count(KEY_HOOK) == 1);
	paint();
	/* The last debt paid tells the thread by itself. */
	let_it_run();
	CHECK(open_count(KEY_HOOK) == 0 && open_count(WATCH_HOOK) == 0 && open_count(TIMER) == 0);
	CHECK(g_nav_state.running == 0);
	const unsigned waits = g_calls[WAIT];
	end();
	CHECK(g_now == 0 && g_calls[WAIT] == waits + 1);
	/* It is done: the next start answers digits again. */
	begin();
	show_predictions();
	CHECK(key(DOWN, TWO_KEY) == 1 && key(UP, TWO_KEY) == 1);
	paint();
	end();
}

/* Stop asked again of a thread that ended does not wait; one that did not end is told pending. */
static void a_stop_asked_again(void)
{
	begin();
	g_asleep = 1;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOP_PENDING);
	CHECK(last_error() == ERROR_TIMEOUT && g_now == 5000 * 10000);
	CHECK(open_count(THREAD) == 1 && g_nav_state.suspended == 1 && g_nav_state.draining == 1);
	/* The second only looks. */
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOP_PENDING && g_now == 5000 * 10000);
	refuse(WAIT, 1);
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOP_PENDING && last_error() == ERROR_OF(WAIT));
	let_it_run();
	end();
	CHECK(last_error() == 0);
}

static void a_stop_windows_refuses(void)
{
	begin();
	const struct { uint8_t suspended, draining; } before[] = {{0, 0}, {1, 0}, {0, 1}};
	for (size_t index = 0; index < COUNT(before); ++index) {
		ROW("%zu", index);
		g_nav_state.suspended = before[index].suspended;
		g_nav_state.draining = before[index].draining;
		refuse(SET_EVENT, 1);
		CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_OS_ERROR && last_error() == ERROR_OF(SET_EVENT));
		/* The keyboard is left as it was. */
		CHECK(g_nav_state.suspended == before[index].suspended && g_nav_state.draining == before[index].draining);
		CHECK(open_count(KEY_HOOK) == 1 && g_nav_state.running == 1 && g_now == 0);
	}
	g_nav_state.draining = 0;
	/* Without its event the thread cannot be told. */
	const HANDLE stop_event = g_nav_state.stop_event;
	g_nav_state.stop_event = NULL;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_OS_ERROR && last_error() == ERROR_INVALID_HANDLE);
	CHECK(g_nav_state.suspended == 0 && g_nav_state.draining == 0);
	g_nav_state.stop_event = stop_event;
	end();
}

/* Never started, or stopped already: Stop only forgets what was published. */
static void a_stop_without_a_thread(void)
{
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_OK && g_depth == 0);
	show_predictions();
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_OK && g_depth == 0);
	CHECK(g_nav_state.active_owner.token == 0 && !g_nav_state.active_plan_valid);
	CHECK(!g_nav_state.suspended && !g_nav_state.draining && g_object_count == 0);
	/* Its answer is the one of the state it forgets: a damaged one is kept, and told. */
	g_nav_state.terminal_routes.owner = 9;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_INVALID_STATE && g_depth == 0);
	CHECK(g_nav_state.terminal_routes.owner == 9);
	g_nav_state.terminal_routes.owner = 0;
	/* A replay going out, or a text half typed, keeps its keys. */
	g_nav_state.terminal_release_active = 1;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOP_PENDING && g_depth == 0);
	CHECK(g_nav_state.terminal_release_active == 1);
	g_nav_state.terminal_release_active = 0;
	g_nav_state.terminal_output.initialized = 1;
	g_nav_state.terminal_queued = 1;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOP_PENDING && g_depth == 0);
	CHECK(g_nav_state.terminal_queued == 1);
	/* Each alone is only a leftover. */
	g_nav_state.terminal_output.initialized = 0;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_OK && g_nav_state.terminal_queued == 0);
	g_nav_state.terminal_output.initialized = 1;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_OK && g_nav_state.terminal_output.initialized == 0);
}

/* An edit under way owns the thread's window: Stop comes back later. */
static void a_stop_during_an_edit(void)
{
	begin();
	CHECK(ErgoptiEditor_TryFenceAdmission());
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_BUSY && open_count(KEY_HOOK) == 1);
	ErgoptiEditor_UnfenceAdmission();
	end();
	/* Its own fence is lifted: an edit may begin again. */
	CHECK(ErgoptiEditor_TryFenceAdmission());
	ErgoptiEditor_UnfenceAdmission();
}

/* The state cannot be forgotten: the handles are closed all the same. */
static void a_stop_over_a_damaged_state(void)
{
	begin();
	g_nav_state.terminal_routes.owner = 9;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_INVALID_STATE);
	nothing_left();
}

/* ========================================= */
/* ======= 5/ When the Thread Breaks ======= */
/* ========================================= */

/* The end the thread had by itself is told by Stop, with its first error. */
static void a_thread_that_broke(void)
{
	const struct { const char *what; Door door; unsigned which; bool unhook; uint32_t error; } rows[] = {
		{"its wait", MESSAGE_WAIT, 1, false, 911},
		{"its wait, then its hook", MESSAGE_WAIT, 1, true, 911}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin();
		refuse(rows[index].door, rows[index].which);
		refuse(UNHOOK, rows[index].unhook);
		/* Whatever wakes it, its wait fails: Stop tells it. */
		let_it_run();
		let_it_run();
		CHECK(!g_worker.alive && open_count(TIMER) == 0 && open_count(WATCH_HOOK) == 0);
		CHECK(open_count(KEY_HOOK) == (rows[index].unhook ? 1 : 0));
		CHECK(last_error() == rows[index].error && g_nav_state.running == 0 && g_nav_state.thread_id == 0);
		CHECK(g_nav_state.hook == NULL && g_nav_state.reassert_timer == NULL);
		watch_is(0, 0);
		CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOPPED_WITH_ERROR && last_error() == rows[index].error);
		CHECK(open_count(THREAD) == 0 && open_count(EVENT) == 0);
		if (rows[index].unhook) front_hook()->open = false;
		nothing_left();
	}
}

static void a_hook_that_stays(void)
{
	begin();
	refuse(UNHOOK, 1);
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOPPED_WITH_ERROR);
	CHECK(last_error() == ERROR_OF(UNHOOK) && open_count(KEY_HOOK) == 1 && open_count(THREAD) == 0);
}

/* It cannot forget it was asked to stop: it stops rather than asking itself for ever. */
static void a_stop_it_cannot_put_off(void)
{
	begin();
	show_predictions();
	CHECK(key(DOWN, A_KEY) == NEXT_ANSWER && key(DOWN, TWO_KEY) == 1 && key(UP, TWO_KEY) == 1);
	/* The choice is not painted yet: the stop has to wait. */
	refuse(RESET_EVENT, 1);
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOP_PENDING);
	let_it_run();
	CHECK(!g_worker.alive && front_hook() == NULL && last_error() == ERROR_OF(RESET_EVENT));
	/* Nobody will see the release of the other key: it is let go. */
	CHECK(held(0x1E) == 0);
	paint();
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOPPED_WITH_ERROR && last_error() == ERROR_OF(RESET_EVENT));
	nothing_left();
}

/* Its hook gone, nobody will see the keys it kept come up: they no longer hold a stop back. */
static void a_thread_that_broke_with_a_key_down(void)
{
	begin();
	show_predictions();
	CHECK(key(DOWN, TWO_KEY) == 1);
	g_nav_state.menu_guard_passed_lr = 1;
	g_nav_state.menu_guard_suppressed_lr = 2;
	g_nav_state.terminal_transformed_down[COUNT(g_nav_state.terminal_transformed_down) - 1] = 7;
	g_nav_state.terminal_down_sequences[COUNT(g_nav_state.terminal_down_sequences) - 1] = 7;
	paint();
	refuse(MESSAGE_WAIT, 1);
	let_it_run();
	let_it_run();
	CHECK(!g_worker.alive && front_hook() == NULL);
	/* Nor does the output of a press captured before give it back a release to wait for. */
	CHECK(g_nav_state.terminal_down_sequences[COUNT(g_nav_state.terminal_down_sequences) - 1] == 0);
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOPPED_WITH_ERROR && last_error() == ERROR_OF(MESSAGE_WAIT));
	nothing_left();
	begin();
	end();
}

/* A start given up leaves nothing of its stop behind: the next one answers digits. */
static void a_start_after_one_given_up(void)
{
	g_lingers = WHILE_HOOKING;
	CHECK(start() == ERGOPTI_NAV_STATUS_TIMEOUT);
	nothing_left();
	begin();
	show_predictions();
	CHECK(key(DOWN, TWO_KEY) == 1 && key(UP, TWO_KEY) == 1);
	paint();
	CHECK(ErgoptiNav_BeginTerminalCapture(44) == ERGOPTI_NAV_STATUS_OK);
	CHECK(ErgoptiNav_AbortTerminalCapture(44) == ERGOPTI_NAV_STATUS_OK);
	end();
}

/* The last debt is paid while the thread puts its stop off: that word is not lost. */
static void a_debt_paid_at_the_last_moment(void)
{
	begin();
	show_predictions();
	CHECK(key(DOWN, TWO_KEY) == 1 && key(UP, TWO_KEY) == 1);
	g_when_reset = paint;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_STOP_PENDING);
	let_it_run();
	let_it_run();
	CHECK(!g_worker.alive && front_hook() == NULL);
	end();
}

/* Another caller stops and starts again while this one was not looking. */
static void replaced_meanwhile(void)
{
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_OK);
	begin();
	g_replaced = g_nav_state.thread_handle;
}
/* Stops exclude one another, but a start given up takes its handles back without asking. */
static void taken_back_meanwhile(void)
{
	CHECK(NavStopCore() == ERGOPTI_NAV_STATUS_OK);
	begin();
	g_replaced = g_nav_state.thread_handle;
}
/* A start given up takes the handles back while a stop still waits for the thread. */
static void given_up_meanwhile(void)
{
	HANDLE thread, ready, stop;
	EnterCriticalSection(&g_nav_state.lock);
	NavDetachThreadHandlesLocked(&g_nav_state, &thread, &ready, &stop);
	LeaveCriticalSection(&g_nav_state.lock);
	CHECK(CloseHandle(thread) && CloseHandle(stop) && ready == NULL);
}
/* What a stop leaves in the state as soon as it begins. */
static void a_stop_begins(void)
{
	g_nav_state.suspended = g_nav_state.draining = 1;
}
/* A stop that crosses a failed start: whoever is last leaves nothing of either. */
static void a_stop_across_a_failed_start(void)
{
	ROW("the start is done first");
	begin();
	show_predictions();
	g_waits_before = 0;
	g_when_waited = given_up_meanwhile;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_OK);
	CHECK(!g_nav_state.suspended && !g_nav_state.draining && !g_nav_state.active_plan_valid);
	nothing_left();
	ROW("the start is done first, over a damaged state");
	begin();
	g_nav_state.terminal_routes.route_count = 1;
	g_waits_before = 0;
	g_when_waited = given_up_meanwhile;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_INVALID_STATE);
	g_nav_state.terminal_routes.route_count = 0;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_OK);
	nothing_left();
	ROW("a pause asked before, and no stop");
	g_nav_state.suspended = 1;
	refuse(HOOK, 1);
	CHECK(start() == ERGOPTI_NAV_STATUS_OS_ERROR && g_nav_state.suspended == 1);
	g_nav_state.suspended = 0;
	nothing_left();
	ROW("the stop has only begun");
	refuse(HOOK, 1);
	g_waits_before = 0;
	g_when_waited = a_stop_begins;
	CHECK(start() == ERGOPTI_NAV_STATUS_OS_ERROR);
	CHECK(!g_nav_state.suspended && !g_nav_state.draining);
	nothing_left();
	begin();
	show_predictions();
	CHECK(key(DOWN, TWO_KEY) == 1 && key(UP, TWO_KEY) == 1);
	paint();
	end();
}
static void only_the_newest_lives(void)
{
	CHECK(g_replaced != NULL && g_nav_state.thread_handle == g_replaced && g_worker.alive);
	CHECK(g_nav_state.stop_event != NULL && g_nav_state.running && !g_nav_state.suspended && !g_nav_state.startup_cancelled);
	CHECK(open_count(KEY_HOOK) == 1 && open_count(THREAD) == 1);
	show_predictions();
	CHECK(key(DOWN, TWO_KEY) == 1 && key(UP, TWO_KEY) == 1);
	paint();
	end();
}
/* A caller only takes back the thread it started: the one of another caller goes on. */
static void a_thread_of_another_caller(void)
{
	g_reuses_numbers = true;
	ROW("a start whose hook was refused");
	refuse(HOOK, 1);
	g_waits_before = 1;
	g_when_waited = replaced_meanwhile;
	CHECK(start() == ERGOPTI_NAV_STATUS_OS_ERROR);
	only_the_newest_lives();
	ROW("a start given up, stopped before it could say so");
	g_replaced = NULL;
	g_asleep = 1;
	g_waits_before = 0;
	g_when_waited = replaced_meanwhile;
	CHECK(start() == ERGOPTI_NAV_STATUS_TIMEOUT);
	only_the_newest_lives();
	ROW("a start given up");
	g_replaced = NULL;
	g_lingers = WHILE_HOOKING;
	g_waits_before = 1;
	g_when_waited = replaced_meanwhile;
	CHECK(start() == ERGOPTI_NAV_STATUS_TIMEOUT);
	only_the_newest_lives();
	ROW("a stop");
	g_replaced = NULL;
	begin();
	g_waits_before = 0;
	g_when_waited = taken_back_meanwhile;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_OK);
	only_the_newest_lives();
	ROW("a start that saw nothing of it");
	g_replaced = NULL;
	g_waits_before = 0;
	g_when_waited = replaced_meanwhile;
	CHECK(start() == ERGOPTI_NAV_STATUS_INVALID_STATE);
	only_the_newest_lives();
}

/* The thread serves its own messages in order, and leaves at the one that says so. */
static void the_messages_of_the_thread(void)
{
	begin();
	tell_the_thread(0x401, 0x402, 0x403);
	CHECK(g_message_at == 3 && g_translated == 3 && g_dispatched == 3 && g_worker.alive);
	CHECK(key(DOWN, A_KEY) == NEXT_ANSWER);
	g_nav_state.last_os_error = 6;
	tell_the_thread(0x401, WM_QUIT, 0x403);
	CHECK(g_message_at == 2 && g_translated == 4 && g_dispatched == 4);
	/* It left without a failure of its own: an earlier one is still told. */
	CHECK(!g_worker.alive && front_hook() == NULL && last_error() == 6);
	end();
}

/* ======================================= */
/* ======= 6/ Back in Front of AHK ======= */
/* ======================================= */

/* AutoHotkey's Send puts its hook in front: ours goes back 8 ms later, and once more 64 ms after. */
static void back_in_front(void)
{
	begin();
	const Object *first = front_hook();
	CHECK(key(DOWN, 0x41, 0x1E, LLKHF_INJECTED, AHK_LAST) == NEXT_ANSWER);
	CHECK(stats().injected_armed == 1 && stats().keys_seen == 1);
	after_ms(7);
	CHECK(front_hook() == first && stats().reinstalls == 0);
	/* Another key of the burst: the delay begins again. */
	CHECK(key(UP, 0x41, 0x1E, LLKHF_INJECTED, AHK_FIRST) == NEXT_ANSWER);
	after_ms(7);
	CHECK(front_hook() == first);
	after_ms(1);
	const Object *second = front_hook();
	CHECK(second != first && !first->open && open_count(KEY_HOOK) == 1);
	CHECK(g_nav_state.hook == second && stats().reinstalls == 1 && stats().injected_armed == 2);
	after_ms(63);
	CHECK(front_hook() == second);
	after_ms(1);
	const Object *third = front_hook();
	CHECK(third != second && !second->open && open_count(KEY_HOOK) == 1 && stats().reinstalls == 2);
	/* It stays there. */
	CHECK(g_nav_state.reassert_stage == NAV_HOOK_REASSERT_IDLE);
	after_ms(1000);
	CHECK(front_hook() == third && stats().reinstalls == 2 && stats().reinstall_failures == 0);
	CHECK(stats().last_failure_error == 0);
	/* The new hook hears the keys, and hands them on as its own. */
	CHECK(key(DOWN, A_KEY) == NEXT_ANSWER && g_next.hook == third);
	/* A stop before the delay is over ends it too. */
	CHECK(key(DOWN, 0x41, 0x1E, LLKHF_INJECTED, AHK_LAST) == NEXT_ANSWER);
	CHECK(g_nav_state.reassert_stage == NAV_HOOK_REASSERT_FIRST);
	end();
	CHECK(g_nav_state.reassert_stage == NAV_HOOK_REASSERT_IDLE);
}

static void no_hook_is_moved(void)
{
	begin();
	const Object *first = front_hook();
	/* A real key, another program, and our own replay move nothing. */
	CHECK(key(DOWN, A_KEY) == NEXT_ANSWER);
	CHECK(key(DOWN, 0x41, 0x1E, LLKHF_INJECTED, 0) == NEXT_ANSWER);
	CHECK(key(DOWN, 0x41, 0x1E, LLKHF_INJECTED, REPLAYED) == NEXT_ANSWER);
	after_ms(1000);
	CHECK(front_hook() == first && stats().injected_armed == 0 && stats().keys_seen == 3);
	end();
}

/* Windows refuses the change: the hook that works stays, alone, and the figures tell it. */
static void a_place_windows_refuses(void)
{
	const struct { const char *what; Door door; unsigned which; uint32_t error; int moved; } rows[] = {
		{"the new hook", HOOK, 1, 908, 0},
		{"the end of the old one", UNHOOK, 1, 909, 0},
		{"the second delay", SET_TIMER, 2, 907, 1}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin();
		const Object *first = front_hook();
		refuse(rows[index].door, rows[index].which);
		CHECK(key(DOWN, 0x41, 0x1E, LLKHF_INJECTED, AHK_LAST) == NEXT_ANSWER);
		after_ms(8);
		CHECK((front_hook() == first) == (rows[index].moved == 0) && open_count(KEY_HOOK) == 1);
		CHECK(g_nav_state.hook == front_hook());
		CHECK(stats().reinstalls == (uint64_t)rows[index].moved && stats().reinstall_failures == 1);
		CHECK(stats().last_failure_error == rows[index].error);
		CHECK(g_nav_state.reassert_stage == NAV_HOOK_REASSERT_IDLE);
		/* Nothing more is tried before the next Send. */
		after_ms(1000);
		CHECK(stats().reinstalls == (uint64_t)rows[index].moved && stats().reinstall_failures == 1);
		CHECK(key(DOWN, 0x41, 0x1E, LLKHF_INJECTED, AHK_LAST) == NEXT_ANSWER);
		after_ms(8);
		CHECK(stats().reinstalls == (uint64_t)rows[index].moved + 1 && stats().reinstall_failures == 1);
		end();
	}
}

/* A hook that is leaving, or was never there, is not put back. */
static void no_place_to_take_back(void)
{
	CHECK(NavEnsureInitialized());
	Object *hook = made(KEY_HOOK);
	const struct { const char *what; HHOOK hook; uint8_t draining, canceled; } rows[] = {
		{"no hook", NULL, 0, 0}, {"a stop under way", hook, 1, 0}, {"a start given up", hook, 0, 1}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		g_nav_state.hook = rows[index].hook;
		g_nav_state.draining = rows[index].draining;
		g_nav_state.startup_cancelled = rows[index].canceled;
		g_nav_state.reassert_stage = NAV_HOOK_REASSERT_FIRST;
		NavReinstallHookFront(true);
		CHECK(g_depth == 0 && g_calls[HOOK] == 0 && hook->open && g_nav_state.hook == rows[index].hook);
		CHECK(g_nav_state.reassert_stage == NAV_HOOK_REASSERT_IDLE && g_nav_state.hook_reinstall_failures == 0);
	}
	/* Without its timer it goes in front once, and asks for no second time. */
	g_nav_state.hook = hook;
	g_nav_state.draining = g_nav_state.startup_cancelled = 0;
	g_nav_state.reassert_stage = NAV_HOOK_REASSERT_FIRST;
	NavReinstallHookFront(true);
	CHECK(g_nav_state.hook == front_hook() && !hook->open && g_nav_state.hook_reinstalls == 1);
	CHECK(g_nav_state.reassert_stage == NAV_HOOK_REASSERT_IDLE && g_calls[SET_TIMER] == 0);
}

/* ================================== */
/* ======= 7/ Each Key It Sees ======= */
/* ================================== */

static void what_is_no_key_passes(void)
{
	begin();
	const Object *hook = front_hook();
	g_key = (KBDLLHOOKSTRUCT){.vkCode = 0x41, .scanCode = 0x1E};
	soil();
	CHECK(hook->proc(-1, DOWN, (LPARAM)&g_key) == NEXT_ANSWER && g_depth == 0);
	CHECK(g_next.code == -1 && g_next.message == DOWN && g_next.data == (LPARAM)&g_key);
	soil();
	CHECK(hook->proc(-1, DOWN, 0) == NEXT_ANSWER && g_next.data == 0);
	soil();
	CHECK(hook->proc(HC_ACTION, DOWN, 0) == NEXT_ANSWER && g_next.code == HC_ACTION);
	CHECK(g_next_count == 3 && stats().keys_seen == 0 && held(0x1E) == 0);
	/* A key goes on whole. */
	CHECK(key(DOWN, A_KEY) == NEXT_ANSWER);
	CHECK(g_next.code == HC_ACTION && g_next.message == DOWN && g_next.data == (LPARAM)&g_key && g_next.hook == hook);
	end();
}

/* A key really held is told so, and a program's own keys change nothing to it. */
static void the_keys_really_held(void)
{
	begin();
	CHECK(key(DOWN, A_KEY) == NEXT_ANSWER && held(0x1E) == ERGOPTI_NAV_KEY_REAL_DOWN);
	CHECK(key(UP, 0x41, 0x1E, LLKHF_INJECTED, 0) == NEXT_ANSWER && held(0x1E) == ERGOPTI_NAV_KEY_REAL_DOWN);
	show_predictions();
	/* A digit swallowed by a choice is held too, and AutoHotkey never saw it. */
	CHECK(key(DOWN, TWO_KEY) == 1);
	CHECK(held(0x03) == (ERGOPTI_NAV_KEY_REAL_DOWN | ERGOPTI_NAV_KEY_HIDDEN));
	CHECK(key(UP, TWO_KEY) == 1 && held(0x03) == 0);
	paint();
	CHECK(key(UP, A_KEY) == NEXT_ANSWER && held(0x1E) == 0);
	/* A key kept for a text being typed is held until its own replay is released. */
	CHECK(ErgoptiNav_BeginTerminalCapture(44) == ERGOPTI_NAV_STATUS_OK);
	g_next_count = 0;
	CHECK(key(DOWN, A_KEY) == 1 && key(UP, A_KEY) == 1 && g_next_count == 0);
	CHECK(held(0x1E) == (ERGOPTI_NAV_KEY_REAL_DOWN | ERGOPTI_NAV_KEY_HIDDEN));
	CHECK(ErgoptiNav_CommitTerminalCapture(44) == ERGOPTI_NAV_STATUS_OK);
	CHECK(held(0x1E) == 0);
	end();
}

/* The lock screen takes the releases: every key is let go, and the numbers go on. */
static void another_desktop(void)
{
	begin();
	CHECK(key(DOWN, A_KEY) == NEXT_ANSWER && key(DOWN, SHIFT_KEY) == NEXT_ANSWER);
	CHECK(press_number(0x1E) == 1 && press_number(0x2A) == 2);
	const Object *watch = g_nav_state.desktop_watch;
	watch->watcher((HWINEVENTHOOK)watch, 0x20, NULL, 0, 0, 0, 0);
	CHECK(g_depth == 0 && held(0x1E) == 0 && held(0x2A) == 0);
	watch_is(1, 1);
	CHECK(key(DOWN, A_KEY) == NEXT_ANSWER && press_number(0x1E) == 3);
	watch->watcher((HWINEVENTHOOK)watch, 0x20, NULL, 0, 0, 0, 0);
	watch_is(1, 2);
	end();
	begin();
	watch_is(1, 0);
	end();
}

/* =============================== */
/* ======= 8/ The Hook Trace ======= */
/* =============================== */

#define SESSION (uintptr_t)WINDOW, 60, 7
static void begin_traced(void)
{
	begin();
	CHECK(ErgoptiNav_StartHookTrace(SESSION) == ERGOPTI_NAV_STATUS_OK && g_depth == 0);
}
static ErgoptiTrace_Receipt receipt_of(int32_t answer)
{
	ErgoptiTrace_Receipt receipt;
	memset(&receipt, 0xAA, sizeof(receipt));
	CHECK(ErgoptiNav_ReadHookTrace(SESSION, 0, NULL, 0, &receipt) == answer && g_depth == 0);
	return receipt;
}
static ErgoptiTrace_Event traced(uint32_t at)
{
	ErgoptiTrace_Entry entry;
	ErgoptiTrace_Receipt receipt;
	CHECK(ErgoptiNav_ReadHookTrace(SESSION, at, &entry, 1, &receipt) == ERGOPTI_NAV_STATUS_OK);
	CHECK(receipt.page_offset == at && receipt.page_count == 1 && entry.sequence == at + 1);
	return entry.event;
}
static void end_traced(void)
{
	CHECK(ErgoptiNav_StopHookTrace(SESSION) == ERGOPTI_NAV_STATUS_OK && g_depth == 0);
	end();
}

/* What became of each key, and where it came from. */
static void a_trace_of_each_key(void)
{
	begin_traced();
	show_predictions();
	const struct {
		const char *what; WPARAM message; DWORD vk, scan, flags; uint64_t extra; LRESULT answer; uint32_t decision;
	} rows[] = {
		{"a key", DOWN, 0x41, 0x1E, 0, 0, NEXT_ANSWER, ERGOPTI_TRACE_PASS},
		{"its release", UP, 0x41, 0x1E, 0, 0, NEXT_ANSWER, ERGOPTI_TRACE_PASS},
		{"a key marked as our replay without being one", DOWN, 0x42, 0x30, 0, REPLAYED, NEXT_ANSWER, ERGOPTI_TRACE_PASS},
		{"a chosen digit", DOWN, 0x32, 0x03, 0, 0, 1, ERGOPTI_TRACE_NAV_SUPPRESS},
		{"its release", UP, 0x32, 0x03, 0, 0, 1, ERGOPTI_TRACE_NAV_SUPPRESS},
		{"a program", DOWN, 0x43, 0x2E, LLKHF_INJECTED, 0, NEXT_ANSWER, ERGOPTI_TRACE_INJECTED_PASS},
		{"AutoHotkey", DOWN, 0x43, 0x2E, LLKHF_INJECTED, AHK_LAST, NEXT_ANSWER, ERGOPTI_TRACE_INJECTED_PASS},
		{"a lesser program", DOWN, 0x43, 0x2E, LLKHF_LOWER_IL_INJECTED, 0, NEXT_ANSWER, ERGOPTI_TRACE_INJECTED_PASS},
		{"our replay", DOWN, 0x43, 0x2E, LLKHF_INJECTED, REPLAYED, NEXT_ANSWER, ERGOPTI_TRACE_REPLAY_PASS},
		{"a lesser program with our mark", DOWN, 0x43, 0x2E, LLKHF_LOWER_IL_INJECTED, REPLAYED, NEXT_ANSWER,
			ERGOPTI_TRACE_INJECTED_PASS},
		{"a lesser injection with our mark", DOWN, 0x43, 0x2E, LLKHF_INJECTED | LLKHF_LOWER_IL_INJECTED, REPLAYED,
			NEXT_ANSWER, ERGOPTI_TRACE_INJECTED_PASS},
		{"an extended key", WM_SYSKEYDOWN, 0x25, 0x4B, LLKHF_EXTENDED, 12, NEXT_ANSWER, ERGOPTI_TRACE_PASS}
	};
	for (uint32_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		g_counter = 5000 + index;
		CHECK(key(rows[index].message, rows[index].vk, rows[index].scan, rows[index].flags, rows[index].extra)
			== rows[index].answer);
		const ErgoptiTrace_Event event = traced(index);
		CHECK(event.decision == rows[index].decision && event.qpc == 5000 + index);
		CHECK(event.vk == rows[index].vk && event.scan == rows[index].scan && event.flags == rows[index].flags);
		CHECK(event.extra_info == rows[index].extra && event.message == rows[index].message && event.time == 40);
		CHECK(event.capture_sequence == 0 && event.reserved == 0);
	}
	const ErgoptiTrace_Receipt receipt = receipt_of(ERGOPTI_NAV_STATUS_OK);
	CHECK(receipt.stored == 12 && receipt.dropped == 0 && receipt.attempted == 12 && receipt.enabled == 1);
	paint();
	end_traced();
}

/* A key kept for a text being typed has its number; one that found no room has none. */
static void a_trace_of_kept_keys(void)
{
	begin_traced();
	CHECK(ErgoptiNav_BeginTerminalCapture(44) == ERGOPTI_NAV_STATUS_OK);
	CHECK(key(DOWN, A_KEY) == 1 && key(UP, A_KEY) == 1);
	CHECK(traced(0).decision == ERGOPTI_TRACE_CAPTURE && traced(0).capture_sequence == 1);
	CHECK(traced(1).decision == ERGOPTI_TRACE_CAPTURE && traced(1).capture_sequence == 2);
	/* What passes while keys are kept is not one of them. */
	CHECK(key(DOWN, 0x43, 0x2E, LLKHF_INJECTED, 0) == NEXT_ANSWER);
	CHECK(traced(2).decision == ERGOPTI_TRACE_INJECTED_PASS && traced(2).capture_sequence == 0);
	const uint32_t queued = g_nav_state.terminal_queued;
	g_nav_state.terminal_queued = ERGOPTI_NAV_TERMINAL_CAPTURE_CAPACITY;
	CHECK(key(DOWN, A_KEY) == 1);
	CHECK(traced(3).decision == ERGOPTI_TRACE_CAPTURE && traced(3).capture_sequence == 0);
	g_nav_state.terminal_queued = queued;
	g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_CAPTURING;
	CHECK(ErgoptiNav_AbortTerminalCapture(44) == ERGOPTI_NAV_STATUS_OK);
	end_traced();
}

/* The trace belongs to one window: a key typed elsewhere is counted, never written. */
static void a_key_typed_elsewhere(void)
{
	const struct { const char *what; HWND front, focus; Door door; int64_t counter; bool kept; } rows[] = {
		{"in the window", WINDOW, CONTROL, DOORS, 1000, true},
		{"in another window", STRANGER, CONTROL, DOORS, 1000, false},
		{"in another control", WINDOW, WINDOW, DOORS, 1000, false},
		{"where nobody knows", WINDOW, CONTROL, READ_FOCUS, 1000, false},
		{"without a clock", WINDOW, CONTROL, COUNTER, 1000, false},
		{"at no time", WINDOW, CONTROL, DOORS, 0, false},
		{"before any time", WINDOW, CONTROL, DOORS, -5, false},
		{"at the first tick", WINDOW, CONTROL, DOORS, 1, true}
	};
	begin();
	for (uint32_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		CHECK(ErgoptiNav_StartHookTrace((uintptr_t)WINDOW, 60, index + 1) == ERGOPTI_NAV_STATUS_OK);
		g_front = rows[index].front;
		g_focus = rows[index].focus;
		g_counter = rows[index].counter;
		if (rows[index].door != DOORS) refuse(rows[index].door, 1);
		CHECK(key(DOWN, A_KEY) == NEXT_ANSWER);
		ErgoptiTrace_Receipt receipt;
		CHECK(ErgoptiNav_ReadHookTrace((uintptr_t)WINDOW, 60, index + 1, 0, NULL, 0, &receipt)
			== (rows[index].kept ? ERGOPTI_NAV_STATUS_OK : ERGOPTI_NAV_STATUS_TRACE_INCOMPLETE));
		CHECK(receipt.stored == (rows[index].kept ? 1 : 0) && receipt.dropped == (rows[index].kept ? 0 : 1));
		/* What was missed is told once more at the end. */
		CHECK(ErgoptiNav_StopHookTrace((uintptr_t)WINDOW, 60, index + 1)
			== (rows[index].kept ? ERGOPTI_NAV_STATUS_OK : ERGOPTI_NAV_STATUS_TRACE_INCOMPLETE));
		CHECK(g_depth == 0);
		g_front = WINDOW;
		g_focus = CONTROL;
		/* Once it is stopped, no key is written. */
		CHECK(key(UP, A_KEY) == NEXT_ANSWER);
		CHECK(ErgoptiNav_ReadHookTrace((uintptr_t)WINDOW, 60, index + 1, 0, NULL, 0, &receipt)
			== (rows[index].kept ? ERGOPTI_NAV_STATUS_OK : ERGOPTI_NAV_STATUS_TRACE_INCOMPLETE));
		CHECK(receipt.attempted == 1 && receipt.enabled == 0);
	}
	end();
}

/* A key on its way still belongs to the trace: nothing is stopped under it. */
static int g_asked;
static void ask_meanwhile(void)
{
	++g_asked;
	CHECK(ErgoptiNav_StopHookTrace(SESSION) == ERGOPTI_NAV_STATUS_BUSY && g_depth == 0);
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_BUSY && g_depth == 0);
	g_nav_hook_trace.enabled = 0;
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_BUSY && g_depth == 0);
	CHECK(ErgoptiNav_StartHookTrace((uintptr_t)WINDOW, 60, 8) == ERGOPTI_NAV_STATUS_BUSY && g_depth == 0);
	g_nav_hook_trace.enabled = 1;
}
static void ask_without_a_trace(void)
{
	++g_asked;
	CHECK(ErgoptiNav_StopHookTrace(SESSION) == ERGOPTI_NAV_STATUS_INVALID_STATE && g_depth == 0);
}
static void a_key_on_its_way(void)
{
	begin_traced();
	/* The trace alone already keeps the hook. */
	CHECK(ErgoptiNav_Stop() == ERGOPTI_NAV_STATUS_BUSY && open_count(KEY_HOOK) == 1);
	CHECK(g_nav_state.suspended == 0 && g_nav_state.draining == 0);
	g_while_passing = ask_meanwhile;
	CHECK(key(DOWN, A_KEY) == NEXT_ANSWER && g_asked == 1);
	g_while_passing = NULL;
	CHECK(traced(0).decision == ERGOPTI_TRACE_PASS);
	CHECK(ErgoptiNav_StopHookTrace(SESSION) == ERGOPTI_NAV_STATUS_OK);
	/* A key of a finished trace holds nothing any more. */
	g_while_passing = ask_without_a_trace;
	CHECK(key(UP, A_KEY) == NEXT_ANSWER && g_asked == 2);
	end();
}

/* Only the window of this very program, in front, with the keyboard in it, may be traced. */
static void a_trace_that_is_refused(void)
{
	begin();
	CHECK(ErgoptiNav_StartHookTrace(0, 60, 7) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiNav_StartHookTrace((uintptr_t)WINDOW, 0, 7) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiNav_StartHookTrace((uintptr_t)WINDOW, 60, 0) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	const struct { const char *what; HWND front, focus; DWORD thread, process; Door door; } rows[] = {
		{"another window is in front", STRANGER, CONTROL, WINDOW_THREAD, PROCESS, DOORS},
		{"it has no thread", WINDOW, CONTROL, 0, PROCESS, DOORS},
		{"it has no program", WINDOW, CONTROL, WINDOW_THREAD, 0, DOORS},
		{"it is another program's", WINDOW, CONTROL, WINDOW_THREAD, PROCESS + 1, DOORS},
		{"its keyboard is unknown", WINDOW, CONTROL, WINDOW_THREAD, PROCESS, READ_FOCUS},
		{"it has no keyboard", WINDOW, NULL, WINDOW_THREAD, PROCESS, DOORS},
		{"the keyboard is outside it", WINDOW, STRANGER, WINDOW_THREAD, PROCESS, DOORS}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		g_front = rows[index].front;
		g_focus = rows[index].focus;
		g_window_thread = rows[index].thread;
		g_window_process = rows[index].process;
		refuse(READ_FOCUS, rows[index].door == READ_FOCUS);
		soil();
		CHECK(ErgoptiNav_StartHookTrace(SESSION) == ERGOPTI_NAV_STATUS_OWNER_MISMATCH && g_depth == 0);
		CHECK(!g_nav_hook_trace.initialized && !g_nav_hook_trace.enabled);
	}
	g_front = WINDOW;
	g_window_thread = WINDOW_THREAD;
	/* No program has the number zero; the smallest is as good as another. */
	g_focus = CONTROL;
	g_window_process = g_own_process = 0;
	CHECK(ErgoptiNav_StartHookTrace(SESSION) == ERGOPTI_NAV_STATUS_OWNER_MISMATCH);
	g_window_process = g_own_process = 1;
	CHECK(ErgoptiNav_StartHookTrace((uintptr_t)WINDOW, 60, 6) == ERGOPTI_NAV_STATUS_OK);
	CHECK(ErgoptiNav_StopHookTrace((uintptr_t)WINDOW, 60, 6) == ERGOPTI_NAV_STATUS_OK);
	g_window_process = g_own_process = PROCESS;
	/* The keyboard may be in the window itself. */
	g_focus = WINDOW;
	CHECK(ErgoptiNav_StartHookTrace(SESSION) == ERGOPTI_NAV_STATUS_OK && g_depth == 0);
	CHECK(key(DOWN, A_KEY) == NEXT_ANSWER && traced(0).vk == 0x41);
	/* One trace at a time, of one owner, and each one newer than the last. */
	CHECK(ErgoptiNav_StartHookTrace((uintptr_t)WINDOW, 60, 8) == ERGOPTI_NAV_STATUS_BUSY && g_depth == 0);
	CHECK(ErgoptiNav_StopHookTrace((uintptr_t)STRANGER, 60, 7) == ERGOPTI_NAV_STATUS_OWNER_MISMATCH);
	CHECK(ErgoptiNav_StopHookTrace((uintptr_t)WINDOW, 61, 7) == ERGOPTI_NAV_STATUS_INVALID_STATE);
	CHECK(ErgoptiNav_StopHookTrace(0, 60, 7) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiNav_StopHookTrace((uintptr_t)WINDOW, 0, 7) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiNav_StopHookTrace((uintptr_t)WINDOW, 60, 0) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiNav_StopHookTrace(SESSION) == ERGOPTI_NAV_STATUS_OK && g_depth == 0);
	/* A refused one leaves the last one readable, and its window as it was. */
	g_focus = CONTROL;
	CHECK(ErgoptiNav_StartHookTrace(SESSION) == ERGOPTI_NAV_STATUS_INVALID_STATE && g_depth == 0);
	CHECK(traced(0).vk == 0x41 && g_nav_hook_trace_focus == WINDOW);
	g_nav_hook_trace_receiver_thread = 0;
	CHECK(ErgoptiNav_StartHookTrace((uintptr_t)WINDOW, 60, 8) == ERGOPTI_NAV_STATUS_OK);
	CHECK(g_nav_hook_trace_receiver_thread == WINDOW_THREAD && g_nav_hook_trace_focus == CONTROL);
	CHECK(ErgoptiNav_StopHookTrace((uintptr_t)WINDOW, 60, 8) == ERGOPTI_NAV_STATUS_OK);
	/* A damaged one is not begun over. */
	memset(&g_nav_hook_trace, 0, sizeof(g_nav_hook_trace));
	g_nav_hook_trace.next_sequence = 4;
	CHECK(ErgoptiNav_StartHookTrace((uintptr_t)WINDOW, 60, 9) == ERGOPTI_NAV_STATUS_INVALID_ARGUMENT && g_depth == 0);
	CHECK(!g_nav_hook_trace.initialized && !g_nav_hook_trace.enabled);
	memset(&g_nav_hook_trace, 0, sizeof(g_nav_hook_trace));
	/* Without a hook, or with one that is leaving, there is nothing to trace. */
	g_nav_state.draining = 1;
	CHECK(ErgoptiNav_StartHookTrace((uintptr_t)WINDOW, 60, 9) == ERGOPTI_NAV_STATUS_BUSY && g_depth == 0);
	g_nav_state.draining = 0;
	end();
	CHECK(ErgoptiNav_StartHookTrace((uintptr_t)WINDOW, 60, 9) == ERGOPTI_NAV_STATUS_BUSY && g_depth == 0);
	CHECK(!g_nav_hook_trace.initialized);
}

/* A page is asked with its place: each limit, and nothing written on a refusal. */
static void a_page_of_the_trace(void)
{
	begin_traced();
	for (int index = 0; index < 3; ++index) CHECK(key(DOWN, 0x41 + index, 0x1E, 0, 0) == NEXT_ANSWER);
	static ErgoptiTrace_Entry entries[257];
	ErgoptiTrace_Receipt receipt, untouched;
	memset(&untouched, 0xAA, sizeof(untouched));
	const struct { const char *what; uint64_t owner, token, generation; uint32_t offset, capacity; bool entries, receipt;
		int32_t answer; uint32_t stored; } rows[] = {
		{"all", (uintptr_t)WINDOW, 60, 7, 0, 256, true, true, ERGOPTI_NAV_STATUS_OK, 3},
		{"as many as there is room", (uintptr_t)WINDOW, 60, 7, 0, 2, true, true, ERGOPTI_NAV_STATUS_OK, 2},
		{"exactly the room", (uintptr_t)WINDOW, 60, 7, 0, 3, true, true, ERGOPTI_NAV_STATUS_OK, 3},
		{"the rest", (uintptr_t)WINDOW, 60, 7, 1, 256, true, true, ERGOPTI_NAV_STATUS_OK, 2},
		{"after the last", (uintptr_t)WINDOW, 60, 7, 3, 256, true, true, ERGOPTI_NAV_STATUS_OK, 0},
		{"beyond the last", (uintptr_t)WINDOW, 60, 7, 4, 256, true, true, ERGOPTI_NAV_STATUS_INVALID_ARGUMENT, 0},
		{"beyond the last, of another session", (uintptr_t)WINDOW, 60, 6, 4, 256, true, true, ERGOPTI_NAV_STATUS_INVALID_ARGUMENT, 0},
		{"the receipt alone", (uintptr_t)WINDOW, 60, 7, 0, 0, false, true, ERGOPTI_NAV_STATUS_OK, 0},
		{"nowhere to write", (uintptr_t)WINDOW, 60, 7, 0, 1, false, true, ERGOPTI_NAV_STATUS_INVALID_ARGUMENT, 0},
		{"no receipt", (uintptr_t)WINDOW, 60, 7, 0, 1, true, false, ERGOPTI_NAV_STATUS_INVALID_ARGUMENT, 0},
		{"too much room", (uintptr_t)WINDOW, 60, 7, 0, 257, true, true, ERGOPTI_NAV_STATUS_INVALID_ARGUMENT, 0},
		{"no owner", 0, 60, 7, 0, 1, true, true, ERGOPTI_NAV_STATUS_INVALID_ARGUMENT, 0},
		{"no token", (uintptr_t)WINDOW, 0, 7, 0, 1, true, true, ERGOPTI_NAV_STATUS_INVALID_ARGUMENT, 0},
		{"no generation", (uintptr_t)WINDOW, 60, 0, 0, 1, true, true, ERGOPTI_NAV_STATUS_INVALID_ARGUMENT, 0},
		{"another owner", (uintptr_t)STRANGER, 60, 7, 0, 1, true, true, ERGOPTI_NAV_STATUS_OWNER_MISMATCH, 0},
		{"another session", (uintptr_t)WINDOW, 60, 6, 0, 1, true, true, ERGOPTI_NAV_STATUS_INVALID_STATE, 0}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		memset(entries, 0xAA, sizeof(entries));
		receipt = untouched;
		CHECK(ErgoptiNav_ReadHookTrace(rows[index].owner, rows[index].token, rows[index].generation, rows[index].offset,
			rows[index].entries ? entries : NULL, rows[index].capacity, rows[index].receipt ? &receipt : NULL) == rows[index].answer);
		CHECK(g_depth == 0);
		for (uint32_t at = 0; at < rows[index].stored; ++at)
			CHECK(entries[at].event.vk == 0x41 + rows[index].offset + at);
		CHECK(entries[rows[index].stored].sequence == 0xAAAAAAAAAAAAAAAAull);
		if (rows[index].answer == ERGOPTI_NAV_STATUS_OK) CHECK(receipt.page_count == rows[index].stored && receipt.stored == 3);
		else CHECK(memcmp(&receipt, &untouched, sizeof(receipt)) == 0);
	}
	/* An answer laid over the state would change what the hook decides. */
	const ErgoptiTrace_State before = g_nav_hook_trace;
	unsigned char *state = (unsigned char *)&g_nav_state;
	CHECK(ErgoptiNav_ReadHookTrace(SESSION, 0, (ErgoptiTrace_Entry *)(void *)(state - 63), 1, &receipt)
		== ERGOPTI_NAV_STATUS_INVALID_ARGUMENT && g_depth == 0);
	CHECK(ErgoptiNav_ReadHookTrace(SESSION, 0, (ErgoptiTrace_Entry *)(void *)(state - 127), 2, &receipt)
		== ERGOPTI_NAV_STATUS_INVALID_ARGUMENT);
	CHECK(ErgoptiNav_ReadHookTrace(SESSION, 0, entries, 1, (ErgoptiTrace_Receipt *)(void *)(state - 79))
		== ERGOPTI_NAV_STATUS_INVALID_ARGUMENT && g_depth == 0);
	CHECK(memcmp(&before, &g_nav_hook_trace, sizeof(before)) == 0);
	end_traced();
	/* What was seen stays readable afterwards. */
	CHECK(receipt_of(ERGOPTI_NAV_STATUS_OK).stored == 3);
}

/* Each answer of the trace, in the words of the owner. */
static void the_words_of_the_trace(void)
{
	const struct { int32_t trace, owner; } rows[] = {
		{ERGOPTI_TRACE_OK, ERGOPTI_NAV_STATUS_OK},
		{ERGOPTI_TRACE_OVERFLOW, ERGOPTI_NAV_STATUS_TRACE_INCOMPLETE},
		{ERGOPTI_TRACE_DISABLED, ERGOPTI_NAV_STATUS_INVALID_STATE},
		{ERGOPTI_TRACE_INVALID, ERGOPTI_NAV_STATUS_INVALID_ARGUMENT},
		{ERGOPTI_TRACE_NOT_INITIALIZED, ERGOPTI_NAV_STATUS_INVALID_STATE},
		{ERGOPTI_TRACE_ALREADY_INITIALIZED, ERGOPTI_NAV_STATUS_INVALID_STATE},
		{ERGOPTI_TRACE_WRONG_OWNER, ERGOPTI_NAV_STATUS_OWNER_MISMATCH},
		{ERGOPTI_TRACE_WRONG_SESSION, ERGOPTI_NAV_STATUS_INVALID_STATE},
		{ERGOPTI_TRACE_STALE_GENERATION, ERGOPTI_NAV_STATUS_INVALID_STATE},
		{ERGOPTI_TRACE_BUSY, ERGOPTI_NAV_STATUS_BUSY},
		{ERGOPTI_TRACE_CAPACITY_ERROR, ERGOPTI_NAV_STATUS_INVALID_ARGUMENT}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%d", (int)rows[index].trace);
		CHECK(NavHookTraceStatus(rows[index].trace) == rows[index].owner);
	}
}

/* ================================== */
/* ======= 9/ The Shipped Gates ======= */
/* ================================== */

/* No text of ours may replace a kept key yet: the shipped library refuses to plan one. */
static void no_text_replaces_a_key(void)
{
	begin();
	const ErgoptiReplay_Route route = {.recipe_id = 1, .route_id = 1, .code = 0x1E,
		.axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_CHARACTER};
	CHECK(ErgoptiNav_RegisterTerminalRoutes(5, 1, 1, &route, 1) == ERGOPTI_REPLAY_OK);
	CHECK(ErgoptiNav_BeginTerminalCapture(44) == ERGOPTI_NAV_STATUS_OK && key(DOWN, A_KEY) == 1);
	const uint16_t text = 'a';
	ErgoptiOutput_Key planned = {1, 2, 3};
	CHECK(ErgoptiNav_PlanTerminalOutput(5, 44, 1, &text, 1, &planned) == ERGOPTI_NAV_STATUS_INVALID_STATE);
	CHECK(planned.token == 1 && planned.sequence == 2 && planned.plan_id == 3 && !g_nav_state.terminal_output.active);
	CHECK(ErgoptiNav_AbortTerminalCapture(44) == ERGOPTI_NAV_STATUS_OK);
	end();
}

/* A replay whose queue is empty is over: nobody may see it still going on, as a key
 * pressed then would be held back by a release that has nothing left to send. */
static int g_looks;
static void look_at_the_capture(void)
{
	void (*again)(void) = g_when_left;
	ErgoptiNav_TerminalCaptureSnapshot now;
	g_when_left = NULL;
	CHECK(ErgoptiNav_GetTerminalCapture(44, &now) == ERGOPTI_NAV_STATUS_OK);
	CHECK(now.phase != ERGOPTI_NAV_TERMINAL_REPLAYING || now.queued != 0 || now.replayed == 0);
	++g_looks;
	g_when_left = again;
}
static void a_replay_that_ends_at_once(void)
{
	uint64_t serial = 0;
	begin();
	CHECK(ErgoptiNav_BeginTerminalCaptureOwned(44, &serial) == ERGOPTI_NAV_STATUS_OK && key(DOWN, A_KEY) == 1);
	g_when_left = look_at_the_capture;
	CHECK(ErgoptiNav_ReleaseTerminalCaptureOwned(44, serial, 1, 1) == ERGOPTI_NAV_STATUS_OK);
	g_when_left = NULL;
	CHECK(g_looks > 1);
}

static const CCase tests[] = {
		{"a whole life", a_whole_life},
		{"a start without a window", a_start_without_a_window},
		{"a start Windows refuses", a_start_windows_refuses},
		{"a second start", a_second_start},
		{"an older Windows", an_older_windows},
		{"a start too slow", a_start_too_slow},
		{"a start given up while hooking", a_start_given_up_while_hooking},
		{"a start that cannot wait", a_start_that_cannot_wait},
		{"a thread that does not answer", a_thread_that_does_not_answer},
		{"a failure that lingers", a_failure_that_lingers},
		{"given up and slow to leave", given_up_and_slow_to_leave},
		{"an error told meanwhile", an_error_told_meanwhile},
		{"stopped before it began", stopped_before_it_began},
		{"nobody waits for it", nobody_waits_for_it},
		{"the handles of a finished thread", the_handles_of_a_finished_thread},
		{"a stop with a key still down", a_stop_with_a_key_still_down},
		{"a stop asked again", a_stop_asked_again},
		{"a stop Windows refuses", a_stop_windows_refuses},
		{"a stop without a thread", a_stop_without_a_thread},
		{"a stop during an edit", a_stop_during_an_edit},
		{"a stop over a damaged state", a_stop_over_a_damaged_state},
		{"a thread that broke", a_thread_that_broke},
		{"a hook that stays", a_hook_that_stays},
		{"a stop it cannot put off", a_stop_it_cannot_put_off},
		{"a thread that broke with a key down", a_thread_that_broke_with_a_key_down},
		{"a start after one given up", a_start_after_one_given_up},
		{"a debt paid at the last moment", a_debt_paid_at_the_last_moment},
		{"a stop across a failed start", a_stop_across_a_failed_start},
		{"a thread of another caller", a_thread_of_another_caller},
		{"the messages of the thread", the_messages_of_the_thread},
		{"back in front", back_in_front},
		{"no hook is moved", no_hook_is_moved},
		{"a place Windows refuses", a_place_windows_refuses},
		{"no place to take back", no_place_to_take_back},
		{"what is no key passes", what_is_no_key_passes},
		{"the keys really held", the_keys_really_held},
		{"another desktop", another_desktop},
		{"a trace of each key", a_trace_of_each_key},
		{"a trace of kept keys", a_trace_of_kept_keys},
		{"a key typed elsewhere", a_key_typed_elsewhere},
		{"a key on its way", a_key_on_its_way},
		{"a trace that is refused", a_trace_that_is_refused},
		{"a page of the trace", a_page_of_the_trace},
		{"the words of the trace", the_words_of_the_trace},
		{"no text replaces a key", no_text_replaces_a_key},
		{"a replay that ends at once", a_replay_that_ends_at_once}
	};
RUN_CASES(tests)
