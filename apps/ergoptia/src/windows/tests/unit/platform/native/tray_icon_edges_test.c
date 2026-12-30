/* apps/ergoptia/src/windows/tests/unit/platform/native/tray_icon_edges_test.c
 *
 * MODULE: Edges of the Notification Icon Worker
 * DESCRIPTION:
 * The worker owns the icons handed to it and is the only one to talk to
 * Explorer. Each message it sends, in order and in full, each icon freed once,
 * each failure told, and no handle left, whatever the system refuses.
 *
 * FEATURES & RATIONALE:
 * 1. The worker's own thread, lock and event are the real ones. Explorer, the
 *    icons and the creation of the thread answer from here.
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
#define CreateEventW made_event
#define CreateThread made_thread
#define CloseHandle closed
#define Shell_NotifyIconW told
#define DestroyIcon freed
#include "workers/tray_icon/tray_icon_worker.c"
#undef CreateEventW
#undef CreateThread
#undef CloseHandle

enum { ID = 0x4550, PATIENCE_MS = 5000 };
static const HWND WINDOW = (HWND)(LONG_PTR)0x77;
#define ICON(number) ((HICON)(LONG_PTR)(number))

static LONG g_handles;
static bool g_no_event, g_no_thread;
static HANDLE WINAPI made_event(LPSECURITY_ATTRIBUTES security, BOOL manual, BOOL set, LPCWSTR name)
{
	if (g_no_event) return NULL;
	InterlockedIncrement(&g_handles);
	return CreateEventW(security, manual, set, name);
}
static HANDLE WINAPI made_thread(LPSECURITY_ATTRIBUTES security, SIZE_T stack, LPTHREAD_START_ROUTINE run, LPVOID with, DWORD flags, LPDWORD id)
{
	if (g_no_thread) {
		SetLastError(ERROR_NOT_ENOUGH_MEMORY);
		return NULL;
	}
	InterlockedIncrement(&g_handles);
	return CreateThread(security, stack, run, with, flags, id);
}
static BOOL WINAPI closed(HANDLE handle)
{
	CHECK(CloseHandle(handle));
	InterlockedDecrement(&g_handles);
	return TRUE;
}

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
	CHECK(g_heard != NULL && g_gate != NULL);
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
	for (int icon = 1; icon <= 4; ++icon) CHECK(g_freed[icon] == 1);
	const ErgoptiTray_Stats now = stats();
	CHECK(now.published == 5 && now.superseded == 0 && now.failures == 0 && now.last_os_error == 0);
}

/* Nothing is said of an icon Explorer never had. */
static void nothing_to_hide(void)
{
	begin();
	CHECK(ErgoptiTrayIcon_Hide() == ERGOPTI_TRAY_OK);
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
		{"explorer refuses", explorer_refuses},
		{"it cannot start", it_cannot_start},
		{"a long tip", a_long_tip},
		{"counters at their end", counters_at_their_end}
	};
RUN_CASES(tests)
