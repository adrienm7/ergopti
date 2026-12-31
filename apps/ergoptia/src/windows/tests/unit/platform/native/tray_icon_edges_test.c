// apps/ergoptia/src/windows/tests/unit/platform/native/tray_icon_edges_test.c
/*
 * MODULE: Edges of the Notification Icon Worker
 * DESCRIPTION:
 * The worker owns the icons handed to it and is the only one to talk to
 * Explorer. Each message it sends, in order and in full, each icon freed once,
 * each failure told, and no handle left, whatever the system refuses.
 *
 * FEATURES & RATIONALE:
 * 1. The worker's own thread, lock and event are the real ones. Explorer, the
 *    icons and the creation of the thread answer from here.
 * 2. The test stands before each wait and each taking of the lock: it knows when
 *    the worker sleeps, and can act between two of its steps without a delay.
 */
#include <windows.h>
#include <shellapi.h>
#include <stdbool.h>
#include "c_cases.h"

static HANDLE WINAPI made_event(LPSECURITY_ATTRIBUTES security, BOOL manual, BOOL set, LPCWSTR name);
static HANDLE WINAPI made_thread(LPSECURITY_ATTRIBUTES security, SIZE_T stack, LPTHREAD_START_ROUTINE run, LPVOID with, DWORD flags, LPDWORD id);
static BOOL WINAPI closed(HANDLE handle);
static BOOL WINAPI told(DWORD message, PNOTIFYICONDATAW data);
static BOOL WINAPI freed(HICON icon);
static DWORD WINAPI waiting(HANDLE handle, DWORD ms);
static void WINAPI lock_made(LPCRITICAL_SECTION lock);
static void WINAPI entered(LPCRITICAL_SECTION lock);
static void WINAPI left(LPCRITICAL_SECTION lock);
#define CreateEventW made_event
#define CreateThread made_thread
#define CloseHandle closed
#define Shell_NotifyIconW told
#define DestroyIcon freed
#define WaitForSingleObject waiting
#define InitializeCriticalSection lock_made
#define EnterCriticalSection entered
#define LeaveCriticalSection left
#include "workers/tray_icon/tray_icon_worker.c"
#undef CreateEventW
#undef CreateThread
#undef CloseHandle
#undef WaitForSingleObject
#undef InitializeCriticalSection
#undef EnterCriticalSection
#undef LeaveCriticalSection

enum { ID = 0x4550, PATIENCE_MS = 5000 };
static const HWND WINDOW = (HWND)(LONG_PTR)0x77;
#define ICON(number) ((HICON)(LONG_PTR)(number))

static LONG g_handles;
static bool g_no_event, g_no_thread;
/* The event the worker sleeps on, and the test's own view of the worker. */
static HANDLE g_wake, g_worker;
/* Windows may give a new thread the number of a closed one: here it always does. */
#define THREAD_NUMBER ((HANDLE)(LONG_PTR)0x4444)
static HANDLE g_thread;
static HANDLE WINAPI made_event(LPSECURITY_ATTRIBUTES security, BOOL manual, BOOL set, LPCWSTR name)
{
	/* Set by hand, it would never let the worker sleep again; set at once, it wakes it for nothing. */
	CHECK(security == NULL && !manual && !set && name == NULL);
	if (g_no_event) return NULL;
	InterlockedIncrement(&g_handles);
	return g_wake = CreateEventW(security, manual, set, name);
}
static HANDLE WINAPI made_thread(LPSECURITY_ATTRIBUTES security, SIZE_T stack, LPTHREAD_START_ROUTINE run, LPVOID with, DWORD flags, LPDWORD id)
{
	CHECK(security == NULL && stack == 0 && with == NULL && flags == 0 && id == NULL);
	if (g_no_thread) {
		SetLastError(ERROR_NOT_ENOUGH_MEMORY);
		return NULL;
	}
	InterlockedIncrement(&g_handles);
	HANDLE thread = CreateThread(security, stack, run, with, flags, id);
	CHECK(DuplicateHandle(GetCurrentProcess(), thread, GetCurrentProcess(), &g_worker, 0, FALSE, DUPLICATE_SAME_ACCESS));
	g_thread = thread;
	return THREAD_NUMBER;
}
static BOOL WINAPI closed(HANDLE handle)
{
	CHECK(CloseHandle(handle == THREAD_NUMBER ? g_thread : handle));
	InterlockedDecrement(&g_handles);
	return TRUE;
}

/* The lock is made once, and only who holds it gives it back. */
static LONG g_locks_made;
static volatile DWORD g_owner;
static void WINAPI lock_made(LPCRITICAL_SECTION lock)
{
	CHECK(InterlockedIncrement(&g_locks_made) == 1);
	InitializeCriticalSection(lock);
}
static void WINAPI entered(LPCRITICAL_SECTION lock)
{
	EnterCriticalSection(lock);
	CHECK(g_owner == 0);
	g_owner = GetCurrentThreadId();
}
static void WINAPI left(LPCRITICAL_SECTION lock)
{
	CHECK(g_owner == GetCurrentThreadId());
	g_owner = 0;
	LeaveCriticalSection(lock);
}

/* One more each time the worker goes to sleep. */
static HANDLE g_asleep;
/* Holds the worker once, between its waking and its taking of the wish. */
static LONG g_hold;
static HANDLE g_woken, g_go;
/* Runs once, when a stop has seen the worker end and before it closes anything. */
static void (*g_meanwhile)(void);
static DWORD WINAPI waiting(HANDLE handle, DWORD ms)
{
	if (handle != g_wake) {
		CHECK(handle == THREAD_NUMBER);
		const DWORD answer = WaitForSingleObject(g_thread, ms);
		void (*meanwhile)(void) = g_meanwhile;
		g_meanwhile = NULL;
		if (meanwhile != NULL) meanwhile();
		return answer;
	}
	CHECK(ms == INFINITE && ReleaseSemaphore(g_asleep, 1, NULL));
	const DWORD answer = WaitForSingleObject(handle, ms);
	if (InterlockedExchange(&g_hold, 0)) CHECK(SignalObjectAndWait(g_woken, g_go, PATIENCE_MS, FALSE) == WAIT_OBJECT_0);
	return answer;
}
static void it_sleeps(void) { CHECK(WaitForSingleObject(g_asleep, PATIENCE_MS) == WAIT_OBJECT_0); }

/* What Explorer was told, one entry per call. */
static struct { DWORD message; NOTIFYICONDATAW data; } g_told[32];
static LONG g_told_count;
static HANDLE g_heard, g_gate;
/* The calls Explorer refuses, one bit each: the worker reads its answer when it likes. */
static unsigned g_refused;
static BOOL WINAPI told(DWORD message, PNOTIFYICONDATAW data)
{
	LONG at = InterlockedIncrement(&g_told_count) - 1;
	CHECK(at < 32);
	g_told[at].message = message;
	g_told[at].data = *data;
	CHECK(ReleaseSemaphore(g_heard, 1, NULL));
	CHECK(WaitForSingleObject(g_gate, PATIENCE_MS) == WAIT_OBJECT_0);
	if ((g_refused & 1u << at) == 0) return TRUE;
	SetLastError(ERROR_TIMEOUT);
	return FALSE;
}
static LONG g_freed[16];
static BOOL WINAPI freed(HICON icon)
{
	LONG_PTR number = (LONG_PTR)icon;
	CHECK(number > 0 && number < 16);
	InterlockedIncrement(&g_freed[number]);
	return TRUE;
}

/* Waits for the next message, and gives it. */
static int g_read;
static NOTIFYICONDATAW heard(DWORD message)
{
	CHECK(WaitForSingleObject(g_heard, PATIENCE_MS) == WAIT_OBJECT_0);
	CHECK(g_told[g_read].message == message);
	const NOTIFYICONDATAW data = g_told[g_read++].data;
	CHECK(data.cbSize == sizeof(NOTIFYICONDATAW) && data.hWnd == WINDOW && data.uID == ID);
	return data;
}
static void begin(void)
{
	g_heard = CreateSemaphoreW(NULL, 0, 32, NULL);
	g_gate = CreateEventW(NULL, TRUE, TRUE, NULL);
	g_asleep = CreateSemaphoreW(NULL, 0, 64, NULL);
	g_woken = CreateEventW(NULL, FALSE, FALSE, NULL);
	g_go = CreateEventW(NULL, FALSE, FALSE, NULL);
	CHECK(g_heard != NULL && g_gate != NULL && g_asleep != NULL && g_woken != NULL && g_go != NULL);
	CHECK(ErgoptiTrayIcon_Start(WINDOW, ID) == ERGOPTI_TRAY_OK);
}
static ErgoptiTray_Stats stats(void)
{
	ErgoptiTray_Stats now;
	memset(&now, 0xAA, sizeof(now));
	CHECK(ErgoptiTrayIcon_GetStats(&now) == ERGOPTI_TRAY_OK);
	return now;
}
static void stop(void)
{
	CHECK(ErgoptiTrayIcon_Stop(PATIENCE_MS) == ERGOPTI_TRAY_OK);
	CHECK(g_handles == 0);
	CHECK(WaitForSingleObject(g_heard, 0) == WAIT_TIMEOUT);
}

static void the_life_of_an_icon(void)
{
	begin();
	CHECK(ErgoptiTrayIcon_Show(ICON(1), L"First") == ERGOPTI_TRAY_OK);
	NOTIFYICONDATAW data = heard(NIM_ADD);
	CHECK(data.uFlags == (NIF_ICON | NIF_TIP | NIF_STATE | NIF_SHOWTIP) && data.hIcon == ICON(1));
	CHECK(wcscmp(data.szTip, L"First") == 0 && data.dwState == 0 && data.dwStateMask == NIS_HIDDEN);
	CHECK(ErgoptiTrayIcon_Show(ICON(2), L"Second") == ERGOPTI_TRAY_OK);
	data = heard(NIM_MODIFY);
	CHECK(data.hIcon == ICON(2) && wcscmp(data.szTip, L"Second") == 0);
	CHECK(ErgoptiTrayIcon_Hide() == ERGOPTI_TRAY_OK);
	data = heard(NIM_MODIFY);
	CHECK(data.uFlags == NIF_STATE && data.dwState == NIS_HIDDEN && data.dwStateMask == NIS_HIDDEN && data.hIcon == NULL);
	/* Explorer started again: it knows no icon any more. */
	CHECK(ErgoptiTrayIcon_Reset() == ERGOPTI_TRAY_OK);
	CHECK(ErgoptiTrayIcon_Show(ICON(3), L"Third") == ERGOPTI_TRAY_OK);
	(void)heard(NIM_ADD);
	CHECK(ErgoptiTrayIcon_Show(ICON(4), L"Fourth") == ERGOPTI_TRAY_OK);
	(void)heard(NIM_MODIFY);
	CHECK(ErgoptiTrayIcon_Stop(PATIENCE_MS) == ERGOPTI_TRAY_OK);
	data = heard(NIM_DELETE);
	CHECK(data.uFlags == 0);
	CHECK(g_handles == 0);
	/* Windows keeps how the thread ended: well. */
	DWORD code = 99;
	CHECK(GetExitCodeThread(g_worker, &code) && code == 0);
	for (int icon = 1; icon <= 4; ++icon) CHECK(g_freed[icon] == 1);
	const ErgoptiTray_Stats now = stats();
	CHECK(now.published == 5 && now.superseded == 0 && now.failures == 0 && now.last_os_error == 0);
}

/* Nothing is said of an icon Explorer never had. */
static void nothing_to_hide(void)
{
	begin();
	it_sleeps();
	CHECK(ErgoptiTrayIcon_Hide() == ERGOPTI_TRAY_OK);
	it_sleeps();
	stop();
	CHECK(g_told_count == 0 && stats().published == 0);
	/* It starts again as if for the first time. */
	CHECK(ErgoptiTrayIcon_Start(WINDOW, ID) == ERGOPTI_TRAY_OK);
	CHECK(ErgoptiTrayIcon_Show(ICON(1), L"") == ERGOPTI_TRAY_OK);
	(void)heard(NIM_ADD);
	CHECK(ErgoptiTrayIcon_Stop(PATIENCE_MS) == ERGOPTI_TRAY_OK);
	(void)heard(NIM_DELETE);
	CHECK(g_handles == 0 && g_freed[1] == 1);
}

/* While Explorer does not answer, only the newest wish waits. */
static void only_the_newest(void)
{
	begin();
	CHECK(ResetEvent(g_gate));
	CHECK(ErgoptiTrayIcon_Show(ICON(1), L"1") == ERGOPTI_TRAY_OK);
	(void)heard(NIM_ADD);
	CHECK(ErgoptiTrayIcon_Show(ICON(2), L"2") == ERGOPTI_TRAY_OK);
	CHECK(ErgoptiTrayIcon_Show(ICON(3), L"3") == ERGOPTI_TRAY_OK);
	CHECK(g_freed[2] == 1 && stats().superseded == 1);
	CHECK(ErgoptiTrayIcon_Hide() == ERGOPTI_TRAY_OK);
	CHECK(g_freed[3] == 1 && stats().superseded == 2);
	/* A hiding that waits holds no icon to free. */
	CHECK(ErgoptiTrayIcon_Show(ICON(4), L"4") == ERGOPTI_TRAY_OK);
	CHECK(stats().superseded == 2);
	/* It does not end while Explorer holds it, and takes nothing more. */
	CHECK(ErgoptiTrayIcon_Stop(0) == ERGOPTI_TRAY_STOP_TIMEOUT);
	CHECK(g_freed[4] == 1 && stats().superseded == 3);
	CHECK(ErgoptiTrayIcon_Show(ICON(5), L"5") == ERGOPTI_TRAY_NOT_STARTED);
	CHECK(ErgoptiTrayIcon_Hide() == ERGOPTI_TRAY_NOT_STARTED);
	CHECK(ErgoptiTrayIcon_Reset() == ERGOPTI_TRAY_NOT_STARTED);
	CHECK(ErgoptiTrayIcon_Start(WINDOW, ID) == ERGOPTI_TRAY_ALREADY_STARTED);
	CHECK(ErgoptiTrayIcon_Stop(0) == ERGOPTI_TRAY_STOP_TIMEOUT);
	CHECK(SetEvent(g_gate));
	CHECK(ErgoptiTrayIcon_Stop(PATIENCE_MS) == ERGOPTI_TRAY_OK);
	(void)heard(NIM_DELETE);
	CHECK(g_freed[1] == 1 && g_freed[5] == 0 && g_handles == 0);
	CHECK(ErgoptiTrayIcon_Stop(0) == ERGOPTI_TRAY_NOT_STARTED);
}

/* A wish changed between the waking and its reading wakes the worker once more, for nothing. */
static void woken_for_nothing(void)
{
	begin();
	it_sleeps();
	InterlockedExchange(&g_hold, 1);
	CHECK(ErgoptiTrayIcon_Show(ICON(1), L"1") == ERGOPTI_TRAY_OK);
	CHECK(WaitForSingleObject(g_woken, PATIENCE_MS) == WAIT_OBJECT_0);
	CHECK(ErgoptiTrayIcon_Show(ICON(2), L"2") == ERGOPTI_TRAY_OK);
	CHECK(SetEvent(g_go));
	CHECK(heard(NIM_ADD).hIcon == ICON(2));
	it_sleeps();
	it_sleeps();
	CHECK(g_told_count == 1 && g_freed[1] == 1 && g_freed[2] == 0);
	/* It is still there for the next wish. */
	CHECK(ErgoptiTrayIcon_Show(ICON(3), L"3") == ERGOPTI_TRAY_OK);
	CHECK(heard(NIM_MODIFY).hIcon == ICON(3));
	CHECK(ErgoptiTrayIcon_Stop(PATIENCE_MS) == ERGOPTI_TRAY_OK);
	(void)heard(NIM_DELETE);
	CHECK(g_freed[2] == 1 && g_freed[3] == 1 && stats().published == 2 && g_handles == 0);
}

/* Two threads stop it at once: both see it end, one alone closes what it held. */
static void stop_too(void) { CHECK(ErgoptiTrayIcon_Stop(PATIENCE_MS) == ERGOPTI_TRAY_OK); }
static void stopped_twice_at_once(void)
{
	begin();
	g_meanwhile = stop_too;
	stop();
	CHECK(g_meanwhile == NULL && ErgoptiTrayIcon_Stop(0) == ERGOPTI_TRAY_NOT_STARTED);
}

/* Between the end of a worker and the closing of its handles, another thread stops it too
 * and starts the next one: that one keeps its handles and its icon. */
static void stop_and_start_again(void)
{
	stop_too();
	CHECK(ErgoptiTrayIcon_Start(WINDOW, ID) == ERGOPTI_TRAY_OK);
}
static void started_again_meanwhile(void)
{
	begin();
	g_meanwhile = stop_and_start_again;
	CHECK(ErgoptiTrayIcon_Stop(PATIENCE_MS) == ERGOPTI_TRAY_OK);
	CHECK(g_meanwhile == NULL && g_handles == 2);
	CHECK(ErgoptiTrayIcon_Start(WINDOW, ID) == ERGOPTI_TRAY_ALREADY_STARTED);
	CHECK(ErgoptiTrayIcon_Show(ICON(1), L"1") == ERGOPTI_TRAY_OK);
	(void)heard(NIM_ADD);
	CHECK(ErgoptiTrayIcon_Stop(PATIENCE_MS) == ERGOPTI_TRAY_OK);
	(void)heard(NIM_DELETE);
	CHECK(g_handles == 0 && g_freed[1] == 1);
}

/* A refusal is counted with its reason, and the icon still freed. */
static void explorer_refuses(void)
{
	/* Two showings, then a hiding and the end. */
	g_refused = 1u << 0 | 1u << 1 | 1u << 6 | 1u << 7;
	begin();
	CHECK(ErgoptiTrayIcon_Show(ICON(1), L"1") == ERGOPTI_TRAY_OK);
	(void)heard(NIM_ADD);
	CHECK(ErgoptiTrayIcon_Show(ICON(2), L"2") == ERGOPTI_TRAY_OK);
	/* Never added: it is added again, not modified. */
	(void)heard(NIM_ADD);
	CHECK(ErgoptiTrayIcon_Show(ICON(3), L"3") == ERGOPTI_TRAY_OK);
	(void)heard(NIM_ADD);
	/* The next one is heard only once the last is settled. */
	CHECK(ErgoptiTrayIcon_Show(ICON(4), L"4") == ERGOPTI_TRAY_OK);
	(void)heard(NIM_MODIFY);
	CHECK(g_freed[1] == 1 && g_freed[2] == 1);
	CHECK(stats().failures == 2 && stats().last_os_error == ERROR_TIMEOUT);
	CHECK(ErgoptiTrayIcon_Hide() == ERGOPTI_TRAY_OK);
	(void)heard(NIM_MODIFY);
	CHECK(ErgoptiTrayIcon_Reset() == ERGOPTI_TRAY_OK);
	CHECK(ErgoptiTrayIcon_Show(ICON(5), L"5") == ERGOPTI_TRAY_OK);
	(void)heard(NIM_ADD);
	CHECK(ErgoptiTrayIcon_Hide() == ERGOPTI_TRAY_OK);
	(void)heard(NIM_MODIFY);
	CHECK(ErgoptiTrayIcon_Stop(PATIENCE_MS) == ERGOPTI_TRAY_OK);
	(void)heard(NIM_DELETE);
	const ErgoptiTray_Stats now = stats();
	CHECK(now.failures == 4 && now.published == 4);
	for (int icon = 1; icon <= 5; ++icon) CHECK(g_freed[icon] == 1);
	CHECK(g_handles == 0);
}

/* The system gives no event, or no thread: nothing is left, and it can start later. */
static void it_cannot_start(void)
{
	CHECK(ErgoptiTrayIcon_Start(NULL, ID) == ERGOPTI_TRAY_INVALID);
	g_no_event = true;
	CHECK(ErgoptiTrayIcon_Start(WINDOW, ID) == ERGOPTI_TRAY_THREAD_FAILED);
	CHECK(ErgoptiTrayIcon_Show(ICON(1), L"1") == ERGOPTI_TRAY_NOT_STARTED);
	g_no_event = false;
	g_no_thread = true;
	CHECK(ErgoptiTrayIcon_Start(WINDOW, ID) == ERGOPTI_TRAY_THREAD_FAILED);
	CHECK(stats().last_os_error == ERROR_NOT_ENOUGH_MEMORY && g_handles == 0);
	CHECK(ErgoptiTrayIcon_Stop(0) == ERGOPTI_TRAY_NOT_STARTED);
	g_no_thread = false;
	begin();
	CHECK(stats().last_os_error == 0);
	CHECK(ErgoptiTrayIcon_Show(NULL, L"1") == ERGOPTI_TRAY_INVALID);
	CHECK(ErgoptiTrayIcon_Show(ICON(1), NULL) == ERGOPTI_TRAY_INVALID);
	CHECK(ErgoptiTrayIcon_GetStats(NULL) == ERGOPTI_TRAY_INVALID);
	stop();
	CHECK(g_freed[1] == 0);
}

/* A long tip is cut, never spilled. */
static void a_long_tip(void)
{
	wchar_t tip[200];
	wmemset(tip, L'é', 199);
	tip[199] = 0;
	begin();
	CHECK(ErgoptiTrayIcon_Show(ICON(1), tip) == ERGOPTI_TRAY_OK);
	NOTIFYICONDATAW data = heard(NIM_ADD);
	CHECK(wcslen(data.szTip) == 127 && data.szTip[126] == L'é');
	tip[127] = 0;
	CHECK(ErgoptiTrayIcon_Show(ICON(2), tip) == ERGOPTI_TRAY_OK);
	data = heard(NIM_MODIFY);
	CHECK(wcslen(data.szTip) == 127);
	CHECK(ErgoptiTrayIcon_Stop(PATIENCE_MS) == ERGOPTI_TRAY_OK);
}

/* A counter at its end stays there. */
static void counters_at_their_end(void)
{
	/* The end alone is refused. */
	g_refused = 1u << 2;
	begin();
	g_tray_stats.published = g_tray_stats.superseded = g_tray_stats.failures = UINT32_MAX;
	CHECK(ResetEvent(g_gate));
	CHECK(ErgoptiTrayIcon_Show(ICON(1), L"1") == ERGOPTI_TRAY_OK);
	(void)heard(NIM_ADD);
	CHECK(ErgoptiTrayIcon_Show(ICON(2), L"2") == ERGOPTI_TRAY_OK);
	CHECK(ErgoptiTrayIcon_Show(ICON(3), L"3") == ERGOPTI_TRAY_OK);
	CHECK(SetEvent(g_gate));
	(void)heard(NIM_MODIFY);
	CHECK(ErgoptiTrayIcon_Stop(PATIENCE_MS) == ERGOPTI_TRAY_OK);
	const ErgoptiTray_Stats now = stats();
	CHECK(now.published == UINT32_MAX && now.superseded == UINT32_MAX && now.failures == UINT32_MAX);
}

static const CCase tests[] = {
		{"the life of an icon", the_life_of_an_icon},
		{"nothing to hide", nothing_to_hide},
		{"only the newest", only_the_newest},
		{"woken for nothing", woken_for_nothing},
		{"stopped twice at once", stopped_twice_at_once},
		{"started again meanwhile", started_again_meanwhile},
		{"explorer refuses", explorer_refuses},
		{"it cannot start", it_cannot_start},
		{"a long tip", a_long_tip},
		{"counters at their end", counters_at_their_end}
	};
RUN_CASES(tests)
