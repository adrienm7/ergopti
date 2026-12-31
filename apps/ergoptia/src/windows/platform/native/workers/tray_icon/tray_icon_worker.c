// platform/native/workers/tray_icon/tray_icon_worker.c
/**
 * @file tray_icon_worker.c
 * @brief Publishes one notification-area icon from a dedicated thread.
 *
 * The caller's thread only swaps one pending request under a lock and signals
 * an event; Shell_NotifyIconW, which waits for Explorer, runs on the worker.
 * One pending slot gives latest-value coalescing: a request that arrives while
 * the worker is still inside Explorer replaces the one that has not started.
 */
#include "tray_icon_worker.h"
#include <string.h>
#include <wchar.h>

enum TrayRequest {
	TRAY_REQUEST_NONE = 0,
	TRAY_REQUEST_SHOW = 1,
	TRAY_REQUEST_HIDE = 2,
	TRAY_REQUEST_STOP = 3
};

/* szTip holds 128 UTF-16 units, terminator included. */
#define TRAY_TIP_CHARS 127

static INIT_ONCE g_tray_once = INIT_ONCE_STATIC_INIT;
static CRITICAL_SECTION g_tray_lock;

/* Guarded by g_tray_lock. */
static HANDLE g_tray_thread;
static HANDLE g_tray_wake;
/* Which worker the handles belong to: Windows gives the number of a closed handle
 * to a later one, so the number alone does not tell two workers apart. */
static uint32_t g_tray_serial;
static int g_tray_started;
static int g_tray_stopping;
static HWND g_tray_hwnd;
static UINT g_tray_id;
static int g_tray_request;
static HICON g_tray_pending_icon;
static wchar_t g_tray_pending_tip[TRAY_TIP_CHARS + 1];
static int g_tray_reset;
static ErgoptiTray_Stats g_tray_stats;

static BOOL WINAPI TrayDefaultNotify(DWORD message, PNOTIFYICONDATAW data)
{
	return Shell_NotifyIconW(message, data);
}

static BOOL WINAPI TrayDefaultDestroy(HICON icon)
{
	return DestroyIcon(icon);
}

/* Read by the worker after the lock hands it a request. */
static ErgoptiTray_NotifyFn g_tray_notify = TrayDefaultNotify;
static ErgoptiTray_DestroyFn g_tray_destroy = TrayDefaultDestroy;

static BOOL CALLBACK TrayInitializeOnce(PINIT_ONCE once, PVOID parameter, PVOID *context)
{
	(void)once;
	(void)parameter;
	(void)context;
	InitializeCriticalSection(&g_tray_lock);
	return TRUE;
}

static void TrayLock(void)
{
	InitOnceExecuteOnce(&g_tray_once, TrayInitializeOnce, NULL, NULL);
	EnterCriticalSection(&g_tray_lock);
}

static void TrayUnlock(void)
{
	LeaveCriticalSection(&g_tray_lock);
}

/** Drops a request the worker never started. Caller holds the lock. */
static void TrayDiscardPendingLocked(void)
{
	if (g_tray_pending_icon != NULL) {
		g_tray_destroy(g_tray_pending_icon);
		g_tray_pending_icon = NULL;
		if (g_tray_stats.superseded != UINT32_MAX) ++g_tray_stats.superseded;
	}
	g_tray_request = TRAY_REQUEST_NONE;
}

static void TrayCountFailure(DWORD os_error)
{
	TrayLock();
	if (g_tray_stats.failures != UINT32_MAX) ++g_tray_stats.failures;
	g_tray_stats.last_os_error = os_error;
	TrayUnlock();
}

static void TrayCountPublished(void)
{
	TrayLock();
	if (g_tray_stats.published != UINT32_MAX) ++g_tray_stats.published;
	TrayUnlock();
}

static void TrayFillData(NOTIFYICONDATAW *data, HWND hwnd, UINT id, UINT flags)
{
	memset(data, 0, sizeof(*data));
	data->cbSize = sizeof(*data);
	data->hWnd = hwnd;
	data->uID = id;
	data->uFlags = flags;
}

/**
 * The worker: waits for a request, takes the newest one and talks to
 * Explorer outside the lock.
 */
static DWORD WINAPI TrayWorkerMain(LPVOID parameter)
{
	HICON shown_icon = NULL;
	int added = 0;
	(void)parameter;
	for (;;) {
		int request;
		int reset;
		HICON icon;
		HWND hwnd;
		UINT id;
		wchar_t tip[TRAY_TIP_CHARS + 1];
		NOTIFYICONDATAW data;

		WaitForSingleObject(g_tray_wake, INFINITE);
		TrayLock();
		request = g_tray_request;
		reset = g_tray_reset;
		icon = g_tray_pending_icon;
		hwnd = g_tray_hwnd;
		id = g_tray_id;
		memcpy(tip, g_tray_pending_tip, sizeof(tip));
		g_tray_request = TRAY_REQUEST_NONE;
		g_tray_pending_icon = NULL;
		g_tray_reset = 0;
		TrayUnlock();

		/* Explorer restarted: it forgot the icon, the next show adds it. */
		if (reset) added = 0;
		if (request == TRAY_REQUEST_SHOW) {
			TrayFillData(&data, hwnd, id, NIF_ICON | NIF_TIP | NIF_STATE | NIF_SHOWTIP);
			data.hIcon = icon;
			wcsncpy_s(data.szTip, ARRAYSIZE(data.szTip), tip, _TRUNCATE);
			data.dwState = 0;
			data.dwStateMask = NIS_HIDDEN;
			if (g_tray_notify(added ? NIM_MODIFY : NIM_ADD, &data)) {
				added = 1;
				/* The shell copied the new image: the previous one is free. */
				if (shown_icon != NULL) g_tray_destroy(shown_icon);
				shown_icon = icon;
				TrayCountPublished();
			} else {
				TrayCountFailure(GetLastError());
				g_tray_destroy(icon);
			}
		} else if (request == TRAY_REQUEST_HIDE) {
			if (added) {
				TrayFillData(&data, hwnd, id, NIF_STATE);
				data.dwState = NIS_HIDDEN;
				data.dwStateMask = NIS_HIDDEN;
				if (g_tray_notify(NIM_MODIFY, &data)) TrayCountPublished();
				else TrayCountFailure(GetLastError());
			}
		} else if (request == TRAY_REQUEST_STOP) {
			if (added) {
				TrayFillData(&data, hwnd, id, 0);
				if (!g_tray_notify(NIM_DELETE, &data)) TrayCountFailure(GetLastError());
			}
			if (shown_icon != NULL) g_tray_destroy(shown_icon);
			return 0;
		}
	}
}

ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_Start(HWND hwnd, uint32_t id)
{
	int32_t status = ERGOPTI_TRAY_OK;
	if (hwnd == NULL) return ERGOPTI_TRAY_INVALID;
	TrayLock();
	if (g_tray_started) {
		status = ERGOPTI_TRAY_ALREADY_STARTED;
	} else {
		g_tray_wake = CreateEventW(NULL, FALSE, FALSE, NULL);
		if (g_tray_wake == NULL) {
			status = ERGOPTI_TRAY_THREAD_FAILED;
		} else {
			g_tray_hwnd = hwnd;
			g_tray_id = id;
			g_tray_request = TRAY_REQUEST_NONE;
			g_tray_pending_icon = NULL;
			g_tray_reset = 0;
			g_tray_stopping = 0;
			memset(&g_tray_stats, 0, sizeof(g_tray_stats));
			g_tray_thread = CreateThread(NULL, 0, TrayWorkerMain, NULL, 0, NULL);
			if (g_tray_thread == NULL) {
				g_tray_stats.last_os_error = GetLastError();
				CloseHandle(g_tray_wake);
				g_tray_wake = NULL;
				status = ERGOPTI_TRAY_THREAD_FAILED;
			} else {
				g_tray_started = 1;
				++g_tray_serial;
			}
		}
	}
	TrayUnlock();
	return status;
}

ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_Show(HICON icon, const wchar_t *tip)
{
	if (icon == NULL || tip == NULL) return ERGOPTI_TRAY_INVALID;
	TrayLock();
	if (!g_tray_started || g_tray_stopping) {
		TrayUnlock();
		return ERGOPTI_TRAY_NOT_STARTED;
	}
	TrayDiscardPendingLocked();
	g_tray_request = TRAY_REQUEST_SHOW;
	g_tray_pending_icon = icon;
	wcsncpy_s(g_tray_pending_tip, ARRAYSIZE(g_tray_pending_tip), tip, _TRUNCATE);
	SetEvent(g_tray_wake);
	TrayUnlock();
	return ERGOPTI_TRAY_OK;
}

ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_Hide(void)
{
	TrayLock();
	if (!g_tray_started || g_tray_stopping) {
		TrayUnlock();
		return ERGOPTI_TRAY_NOT_STARTED;
	}
	TrayDiscardPendingLocked();
	g_tray_request = TRAY_REQUEST_HIDE;
	SetEvent(g_tray_wake);
	TrayUnlock();
	return ERGOPTI_TRAY_OK;
}

ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_Reset(void)
{
	TrayLock();
	if (!g_tray_started || g_tray_stopping) {
		TrayUnlock();
		return ERGOPTI_TRAY_NOT_STARTED;
	}
	g_tray_reset = 1;
	TrayUnlock();
	return ERGOPTI_TRAY_OK;
}

ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_Stop(uint32_t timeout_ms)
{
	HANDLE thread;
	uint32_t serial;
	DWORD waited;
	TrayLock();
	if (!g_tray_started) {
		TrayUnlock();
		return ERGOPTI_TRAY_NOT_STARTED;
	}
	if (!g_tray_stopping) {
		g_tray_stopping = 1;
		TrayDiscardPendingLocked();
		g_tray_request = TRAY_REQUEST_STOP;
		SetEvent(g_tray_wake);
	}
	thread = g_tray_thread;
	serial = g_tray_serial;
	TrayUnlock();

	/* A timed-out stop stays pending: a later Stop waits for the same exit. */
	waited = WaitForSingleObject(thread, timeout_ms);
	if (waited != WAIT_OBJECT_0) return ERGOPTI_TRAY_STOP_TIMEOUT;
	TrayLock();
	if (g_tray_started && g_tray_serial == serial) {
		CloseHandle(g_tray_thread);
		CloseHandle(g_tray_wake);
		g_tray_thread = NULL;
		g_tray_wake = NULL;
		g_tray_started = 0;
		g_tray_stopping = 0;
	}
	TrayUnlock();
	return ERGOPTI_TRAY_OK;
}

ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_GetStats(ErgoptiTray_Stats *out)
{
	if (out == NULL) return ERGOPTI_TRAY_INVALID;
	TrayLock();
	*out = g_tray_stats;
	TrayUnlock();
	return ERGOPTI_TRAY_OK;
}

#if defined(ERGOPTI_NAV_TESTING)
void ErgoptiTrayIcon_SetPortsForTest(ErgoptiTray_NotifyFn notify, ErgoptiTray_DestroyFn destroy)
{
	TrayLock();
	g_tray_notify = notify != NULL ? notify : TrayDefaultNotify;
	g_tray_destroy = destroy != NULL ? destroy : TrayDefaultDestroy;
	TrayUnlock();
}
#endif
