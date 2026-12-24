// platform/native/workers/wlan_probe/wlan_probe.c
/**
 * @file wlan_probe.c
 * @brief Reads the connected Wi-Fi network on a one-shot thread.
 *
 * wlanapi.dll is loaded by the thread and never linked: Windows Server ships without
 * it, and this DLL must load there. A read that never ends keeps the only slot, so a
 * WLAN service that hangs costs one thread, not one more at every poll.
 */
#include "wlan_probe.h"
#include <string.h>
#include <wlanapi.h>

typedef void (*ReadFn)(ErgoptiWlan_Sample *out);
typedef DWORD(WINAPI *OpenHandleFn)(DWORD, PVOID, PDWORD, PHANDLE);
typedef DWORD(WINAPI *CloseHandleFn)(HANDLE, PVOID);
typedef DWORD(WINAPI *EnumInterfacesFn)(HANDLE, PVOID, PWLAN_INTERFACE_INFO_LIST *);
typedef DWORD(WINAPI *QueryInterfaceFn)(HANDLE, const GUID *, WLAN_INTF_OPCODE, PVOID, PDWORD, PVOID *, PWLAN_OPCODE_VALUE_TYPE);
typedef VOID(WINAPI *FreeMemoryFn)(PVOID);

enum ProbeState { PROBE_IDLE = 0, PROBE_READING = 1, PROBE_READY = 2 };

/* The version WlanOpenHandle negotiates since Windows Vista. */
#define WLAN_CLIENT_VERSION 2
#define FULL_SIGNAL 100

static SRWLOCK g_wlan_lock = SRWLOCK_INIT;

/* Guarded by g_wlan_lock. */
static int g_wlan_state = PROBE_IDLE;
static ErgoptiWlan_Sample g_wlan_sample;
static ULONGLONG g_wlan_ended;

static void ReadService(ErgoptiWlan_Sample *out);
/* Read by the thread of a read that already owns the slot. */
static ReadFn g_wlan_read = ReadService;

void ErgoptiWlan_ReadAttributes(const void *data, uint32_t size, ErgoptiWlan_Sample *out)
{
	const WLAN_CONNECTION_ATTRIBUTES *attributes = data;
	const WLAN_ASSOCIATION_ATTRIBUTES *association;
	memset(out, 0, sizeof(*out));
	if (data == NULL || size < sizeof(*attributes)) return;
	association = &attributes->wlanAssociationAttributes;
	if (association->dot11Ssid.uSSIDLength == 0 || association->dot11Ssid.uSSIDLength > ERGOPTI_WLAN_SSID_BYTES) return;
	out->ssid_length = association->dot11Ssid.uSSIDLength;
	memcpy(out->ssid, association->dot11Ssid.ucSSID, out->ssid_length);
	out->signal_percent = association->wlanSignalQuality;
	if (out->signal_percent > FULL_SIGNAL) out->signal_percent = FULL_SIGNAL;
	out->status = ERGOPTI_WLAN_CONNECTED;
}

/** The first connected interface; a listed one that cannot be read proves nothing. */
static void ReadInterfaces(HANDLE client, HMODULE api, ErgoptiWlan_Sample *out)
{
	EnumInterfacesFn enumerate = (EnumInterfacesFn)GetProcAddress(api, "WlanEnumInterfaces");
	QueryInterfaceFn query = (QueryInterfaceFn)GetProcAddress(api, "WlanQueryInterface");
	FreeMemoryFn release = (FreeMemoryFn)GetProcAddress(api, "WlanFreeMemory");
	PWLAN_INTERFACE_INFO_LIST list = NULL;
	DWORD index;
	if (enumerate == NULL || query == NULL || release == NULL) return;
	if (enumerate(client, NULL, &list) != ERROR_SUCCESS || list == NULL) return;
	out->status = ERGOPTI_WLAN_DISCONNECTED;
	for (index = 0; index < list->dwNumberOfItems && out->status != ERGOPTI_WLAN_CONNECTED; ++index) {
		const WLAN_INTERFACE_INFO *item = &list->InterfaceInfo[index];
		WLAN_OPCODE_VALUE_TYPE type;
		DWORD size = 0;
		PVOID data = NULL;
		if (item->isState != wlan_interface_state_connected) continue;
		out->status = ERGOPTI_WLAN_UNKNOWN;
		if (query(client, &item->InterfaceGuid, wlan_intf_opcode_current_connection, NULL, &size, &data, &type) != ERROR_SUCCESS)
			continue;
		ErgoptiWlan_ReadAttributes(data, size, out);
		if (data != NULL) release(data);
	}
	release(list);
}

static void ReadService(ErgoptiWlan_Sample *out)
{
	/* Kept for the life of the process: loading it again at each poll reads the disk. */
	static HMODULE api;
	OpenHandleFn open;
	CloseHandleFn close;
	HANDLE client = NULL;
	DWORD version = 0;
	if (api == NULL) api = LoadLibraryExW(L"wlanapi.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
	if (api == NULL) return;
	open = (OpenHandleFn)GetProcAddress(api, "WlanOpenHandle");
	close = (CloseHandleFn)GetProcAddress(api, "WlanCloseHandle");
	if (open == NULL || close == NULL) return;
	if (open(WLAN_CLIENT_VERSION, NULL, &version, &client) != ERROR_SUCCESS || client == NULL) return;
	ReadInterfaces(client, api, out);
	close(client, NULL);
}

static DWORD WINAPI ProbeMain(LPVOID parameter)
{
	ErgoptiWlan_Sample sample;
	ULONGLONG started = GetTickCount64();
	(void)parameter;
	memset(&sample, 0, sizeof(sample));
	g_wlan_read(&sample);
	AcquireSRWLockExclusive(&g_wlan_lock);
	g_wlan_ended = GetTickCount64();
	sample.read_ms = (uint32_t)min(g_wlan_ended - started, (ULONGLONG)UINT32_MAX);
	g_wlan_sample = sample;
	g_wlan_state = PROBE_READY;
	ReleaseSRWLockExclusive(&g_wlan_lock);
	return 0;
}

/** The thread runs this module's code: another owner may release the module meanwhile. */
static BOOL PinModule(void)
{
	HMODULE module;
	return GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN, (LPCWSTR)&g_wlan_lock, &module);
}

ERGOPTI_WLAN_API int32_t ERGOPTI_WLAN_CALL ErgoptiWlan_Begin(void)
{
	int32_t result = ERGOPTI_WLAN_PENDING;
	AcquireSRWLockExclusive(&g_wlan_lock);
	if (g_wlan_state != PROBE_READING) {
		HANDLE thread = PinModule() ? CreateThread(NULL, 0, ProbeMain, NULL, 0, NULL) : NULL;
		g_wlan_state = thread != NULL ? PROBE_READING : PROBE_IDLE;
		result = thread != NULL ? ERGOPTI_WLAN_OK : ERGOPTI_WLAN_THREAD_FAILED;
		if (thread != NULL) CloseHandle(thread);
	}
	ReleaseSRWLockExclusive(&g_wlan_lock);
	return result;
}

ERGOPTI_WLAN_API int32_t ERGOPTI_WLAN_CALL ErgoptiWlan_Collect(ErgoptiWlan_Sample *out)
{
	int32_t result = ERGOPTI_WLAN_NOTHING;
	if (out == NULL) return ERGOPTI_WLAN_INVALID;
	AcquireSRWLockExclusive(&g_wlan_lock);
	if (g_wlan_state == PROBE_READING) {
		result = ERGOPTI_WLAN_PENDING;
	} else if (g_wlan_state == PROBE_READY) {
		*out = g_wlan_sample;
		out->age_ms = (uint32_t)min(GetTickCount64() - g_wlan_ended, (ULONGLONG)UINT32_MAX);
		g_wlan_state = PROBE_IDLE;
		result = ERGOPTI_WLAN_OK;
	}
	ReleaseSRWLockExclusive(&g_wlan_lock);
	return result;
}

#if defined(ERGOPTI_NAV_TESTING)
void ErgoptiWlan_SetReadForTest(ErgoptiWlan_ReadFn read)
{
	g_wlan_read = read != NULL ? read : ReadService;
}
#endif
