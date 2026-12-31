// apps/ergoptia/src/windows/tests/unit/platform/native/wlan_probe_edges_test.c
/*
 * MODULE: Edges of the Wi-Fi Probe
 * DESCRIPTION:
 * The name of the network chooses settings: an unreadable card must never pass
 * for a disconnected one, nor a name of another length for the right one. The
 * whole WLAN service answers from here, so each of its refusals can be tried
 * without a card, and each handle and buffer it gave must come back.
 */
#include <windows.h>
#include <wlanapi.h>
#include <stdbool.h>
#include "c_cases.h"

static HMODULE WINAPI loaded(LPCWSTR name, HANDLE file, DWORD flags);
static FARPROC WINAPI found(HMODULE module, LPCSTR name);
static HANDLE WINAPI made_thread(LPSECURITY_ATTRIBUTES security, SIZE_T stack, LPTHREAD_START_ROUTINE run, LPVOID with, DWORD flags, LPDWORD id);
static BOOL WINAPI closed(HANDLE handle);
static BOOL WINAPI pinned(DWORD flags, LPCWSTR address, HMODULE *module);
static ULONGLONG WINAPI now(void);
static void WINAPI locked(PSRWLOCK lock);
static void WINAPI unlocked(PSRWLOCK lock);
#define LoadLibraryExW loaded
#define GetProcAddress found
#define CreateThread made_thread
#define CloseHandle closed
#define GetModuleHandleExW pinned
#define GetTickCount64 now
#define AcquireSRWLockExclusive locked
#define ReleaseSRWLockExclusive unlocked
#include "workers/wlan_probe/wlan_probe.c"
#undef CreateThread
#undef CloseHandle

static ULONGLONG g_now = 1000;
static ULONGLONG g_reading_takes;
static ULONGLONG WINAPI now(void) { return g_now; }

/* The lock: Windows raises an error when it is given back without being held. */
static int g_held;
static void WINAPI locked(PSRWLOCK lock)
{
	CHECK(lock == &g_wlan_lock && g_held == 0);
	g_held = 1;
}
static void WINAPI unlocked(PSRWLOCK lock)
{
	CHECK(lock == &g_wlan_lock && g_held == 1);
	g_held = 0;
}

/* The thread runs when the test lets it: what stands in between is the read under way. */
static LPTHREAD_START_ROUTINE g_pending;
static bool g_no_thread, g_not_pinned;
static int g_threads, g_closed;
static HANDLE WINAPI made_thread(LPSECURITY_ATTRIBUTES security, SIZE_T stack, LPTHREAD_START_ROUTINE run, LPVOID with, DWORD flags, LPDWORD id)
{
	CHECK(security == NULL && stack == 0 && with == NULL && flags == 0 && id == NULL);
	if (g_no_thread) return NULL;
	g_pending = run;
	++g_threads;
	return (HANDLE)(LONG_PTR)0x55;
}
static BOOL WINAPI closed(HANDLE handle)
{
	CHECK(handle == (HANDLE)(LONG_PTR)0x55);
	++g_closed;
	return TRUE;
}
static BOOL WINAPI pinned(DWORD flags, LPCWSTR address, HMODULE *module)
{
	/* The module holding this very code, kept until the process ends. */
	CHECK(flags == (GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN));
	CHECK(address != NULL && module != NULL);
	return !g_not_pinned;
}
static void finish_reading(void)
{
	CHECK(g_pending != NULL);
	CHECK(g_pending(NULL) == 0);
	g_pending = NULL;
}

/* ================================= */
/* ======= 1/ The WLAN service ======= */
/* ================================= */

typedef struct Card { bool connected; DWORD refusal; bool empty; WLAN_CONNECTION_ATTRIBUTES is; DWORD size; } Card;
static Card g_cards[4];
static DWORD g_card_count;
static const char *g_absent = "";
static bool g_no_library, g_null_client, g_null_list;
static DWORD g_open_refusal, g_list_refusal;
static int g_opened, g_loads, g_buffers, g_asked;

static DWORD WINAPI fake_open(DWORD version, PVOID reserved, PDWORD negotiated, PHANDLE client)
{
	g_now += g_reading_takes;
	CHECK(version == 2 && reserved == NULL && negotiated != NULL);
	if (g_open_refusal) return g_open_refusal;
	*client = g_null_client ? NULL : (HANDLE)(LONG_PTR)0x66;
	if (!g_null_client) ++g_opened;
	return ERROR_SUCCESS;
}
static DWORD WINAPI fake_close(HANDLE client, PVOID reserved)
{
	CHECK(client == (HANDLE)(LONG_PTR)0x66 && reserved == NULL);
	--g_opened;
	return ERROR_SUCCESS;
}
static DWORD WINAPI fake_list(HANDLE client, PVOID reserved, PWLAN_INTERFACE_INFO_LIST *list)
{
	CHECK(client == (HANDLE)(LONG_PTR)0x66 && reserved == NULL);
	if (g_list_refusal) return g_list_refusal;
	if (g_null_list) return ERROR_SUCCESS;
	*list = calloc(1, sizeof(**list) + 4 * sizeof(WLAN_INTERFACE_INFO));
	CHECK(*list != NULL);
	++g_buffers;
	(*list)->dwNumberOfItems = g_card_count;
	for (DWORD index = 0; index < g_card_count; ++index) {
		(*list)->InterfaceInfo[index].InterfaceGuid.Data1 = index;
		(*list)->InterfaceInfo[index].isState = g_cards[index].connected
			? wlan_interface_state_connected : wlan_interface_state_disconnected;
	}
	/* What follows the last card is no card, however much it looks like one. */
	(*list)->InterfaceInfo[g_card_count].InterfaceGuid.Data1 = g_card_count;
	(*list)->InterfaceInfo[g_card_count].isState = wlan_interface_state_connected;
	return ERROR_SUCCESS;
}
static DWORD WINAPI fake_query(HANDLE client, const GUID *card, WLAN_INTF_OPCODE code, PVOID reserved, PDWORD size, PVOID *data, PWLAN_OPCODE_VALUE_TYPE type)
{
	CHECK(client == (HANDLE)(LONG_PTR)0x66 && code == wlan_intf_opcode_current_connection && reserved == NULL && type != NULL);
	const Card *asked = &g_cards[card->Data1];
	++g_asked;
	if (asked->refusal) {
		/* What a refusal leaves behind is neither an answer nor the caller's to free. */
		*data = (PVOID)&asked->is;
		*size = asked->size;
		return asked->refusal;
	}
	if (asked->empty) return ERROR_SUCCESS;
	*data = malloc(sizeof(asked->is));
	CHECK(*data != NULL);
	++g_buffers;
	memcpy(*data, &asked->is, sizeof(asked->is));
	*size = asked->size;
	return ERROR_SUCCESS;
}
static VOID WINAPI fake_free(PVOID memory)
{
	CHECK(memory != NULL);
	free(memory);
	--g_buffers;
}
static HMODULE WINAPI loaded(LPCWSTR name, HANDLE file, DWORD flags)
{
	/* From the system folder only: a library of that name beside a program is not Windows'. */
	CHECK(wcscmp(name, L"wlanapi.dll") == 0 && file == NULL && flags == LOAD_LIBRARY_SEARCH_SYSTEM32);
	++g_loads;
	return g_no_library ? NULL : (HMODULE)(LONG_PTR)0x44;
}
static FARPROC WINAPI found(HMODULE module, LPCSTR name)
{
	static const struct { const char *name; FARPROC call; } calls[] = {
		{"WlanOpenHandle", (FARPROC)fake_open}, {"WlanCloseHandle", (FARPROC)fake_close},
		{"WlanEnumInterfaces", (FARPROC)fake_list}, {"WlanQueryInterface", (FARPROC)fake_query},
		{"WlanFreeMemory", (FARPROC)fake_free}
	};
	CHECK(module == (HMODULE)(LONG_PTR)0x44);
	if (strcmp(name, g_absent) == 0) return NULL;
	for (size_t index = 0; index < ARRAYSIZE(calls); ++index)
		if (strcmp(calls[index].name, name) == 0) return calls[index].call;
	CHECK(!"a call Windows does not have");
	return NULL;
}

static Card card(const char *name, ULONG signal)
{
	Card made = {.connected = true, .size = sizeof(WLAN_CONNECTION_ATTRIBUTES)};
	DOT11_SSID *ssid = &made.is.wlanAssociationAttributes.dot11Ssid;
	ssid->uSSIDLength = (ULONG)strlen(name);
	memcpy(ssid->ucSSID, name, strlen(name) > 32 ? 32 : strlen(name));
	made.is.wlanAssociationAttributes.wlanSignalQuality = signal;
	return made;
}

/* One whole read, from its start to its collection. */
static ErgoptiWlan_Sample read_once(void)
{
	ErgoptiWlan_Sample sample;
	memset(&sample, 0xAA, sizeof(sample));
	CHECK(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK);
	finish_reading();
	CHECK(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_OK);
	CHECK(g_opened == 0 && g_buffers == 0);
	return sample;
}

static void the_network_of_the_card(void)
{
	g_cards[0] = card("", 0);
	g_cards[0].connected = false;
	g_cards[1] = card("Home", 73);
	g_cards[2] = card("Other", 50);
	g_card_count = 3;
	ErgoptiWlan_Sample sample = read_once();
	CHECK(sample.status == ERGOPTI_WLAN_CONNECTED && sample.ssid_length == 4 && memcmp(sample.ssid, "Home\0\0\0\0", 8) == 0);
	/* The first connected card is enough: the others are not asked. */
	CHECK(sample.signal_percent == 73 && g_asked == 1);
	/* The library is loaded once for the whole life of the program. */
	sample = read_once();
	CHECK(sample.status == ERGOPTI_WLAN_CONNECTED && g_loads == 1 && g_asked == 2);
}

static void cards_that_say_nothing(void)
{
	ErgoptiWlan_Sample sample = read_once();
	CHECK(sample.status == ERGOPTI_WLAN_DISCONNECTED && sample.ssid_length == 0);
	g_cards[0] = card("Home", 10);
	g_cards[0].connected = false;
	g_card_count = 1;
	CHECK(read_once().status == ERGOPTI_WLAN_DISCONNECTED && g_asked == 0);
	/* Connected, but to what? That is not « disconnected ». */
	g_cards[0].connected = true;
	g_cards[0].refusal = ERROR_ACCESS_DENIED;
	CHECK(read_once().status == ERGOPTI_WLAN_UNKNOWN);
	g_cards[0].refusal = 0;
	g_cards[0].empty = true;
	CHECK(read_once().status == ERGOPTI_WLAN_UNKNOWN);
	/* A later card may still answer; one that is off does not undo the doubt. */
	g_cards[1] = card("Work", 100);
	g_card_count = 2;
	sample = read_once();
	CHECK(sample.status == ERGOPTI_WLAN_CONNECTED && memcmp(sample.ssid, "Work", 4) == 0);
	g_cards[1].connected = false;
	CHECK(read_once().status == ERGOPTI_WLAN_UNKNOWN);
}

static void a_service_that_refuses(void)
{
	g_cards[0] = card("Home", 73);
	g_card_count = 1;
	g_no_library = true;
	CHECK(read_once().status == ERGOPTI_WLAN_UNKNOWN && g_loads == 1);
	/* A library that was missing is looked for again. */
	g_no_library = false;
	CHECK(read_once().status == ERGOPTI_WLAN_CONNECTED && g_loads == 2);
	static const char *const calls[] = {"WlanOpenHandle", "WlanCloseHandle", "WlanEnumInterfaces", "WlanQueryInterface", "WlanFreeMemory"};
	for (size_t index = 0; index < ARRAYSIZE(calls); ++index) {
		ROW("without %s", calls[index]);
		g_absent = calls[index];
		CHECK(read_once().status == ERGOPTI_WLAN_UNKNOWN);
	}
	g_absent = "";
	ROW("no client");
	g_open_refusal = ERROR_SERVICE_NOT_ACTIVE;
	CHECK(read_once().status == ERGOPTI_WLAN_UNKNOWN);
	g_open_refusal = 0;
	g_null_client = true;
	CHECK(read_once().status == ERGOPTI_WLAN_UNKNOWN);
	g_null_client = false;
	ROW("no list");
	g_list_refusal = ERROR_ACCESS_DENIED;
	CHECK(read_once().status == ERGOPTI_WLAN_UNKNOWN);
	g_list_refusal = 0;
	g_null_list = true;
	CHECK(read_once().status == ERGOPTI_WLAN_UNKNOWN);
	g_null_list = false;
	CHECK(read_once().status == ERGOPTI_WLAN_CONNECTED);
}

static void a_name_at_each_limit(void)
{
	const char *const longest = "0123456789abcdef0123456789abcdef";
	static const struct { ULONG length, signal; DWORD missing; bool read; ULONG told; } rows[] = {
		{0, 50, 0, false, 0}, {1, 50, 0, true, 50}, {32, 50, 0, true, 50}, {33, 50, 0, false, 0},
		{4, 0, 0, true, 0}, {4, 100, 0, true, 100}, {4, 101, 0, true, 100}, {4, 50, 1, false, 0}
	};
	for (size_t index = 0; index < ARRAYSIZE(rows); ++index) {
		ROW("row %zu", index);
		Card made = card(longest, rows[index].signal);
		made.is.wlanAssociationAttributes.dot11Ssid.uSSIDLength = rows[index].length;
		ErgoptiWlan_Sample sample;
		memset(&sample, 0xAA, sizeof(sample));
		ErgoptiWlan_ReadAttributes(&made.is, sizeof(made.is) - rows[index].missing, &sample);
		CHECK(sample.status == (rows[index].read ? ERGOPTI_WLAN_CONNECTED : ERGOPTI_WLAN_UNKNOWN));
		CHECK(sample.ssid_length == (rows[index].read ? rows[index].length : 0));
		CHECK(sample.signal_percent == rows[index].told);
		CHECK(memcmp(sample.ssid, longest, sample.ssid_length) == 0);
		for (ULONG at = sample.ssid_length; at < 32; ++at) CHECK(sample.ssid[at] == 0);
	}
	ErgoptiWlan_Sample sample;
	memset(&sample, 0xAA, sizeof(sample));
	ErgoptiWlan_ReadAttributes(NULL, sizeof(WLAN_CONNECTION_ATTRIBUTES), &sample);
	CHECK(sample.status == ERGOPTI_WLAN_UNKNOWN && sample.ssid_length == 0);
}

/* One read at a time, told once. */
static void one_read_at_a_time(void)
{
	ErgoptiWlan_Sample sample;
	CHECK(ErgoptiWlan_Collect(NULL) == ERGOPTI_WLAN_INVALID);
	CHECK(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_NOTHING);
	CHECK(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK);
	CHECK(ErgoptiWlan_Begin() == ERGOPTI_WLAN_PENDING);
	CHECK(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_PENDING);
	CHECK(g_threads == 1 && g_closed == 1);
	g_reading_takes = 40;
	finish_reading();
	g_now += 7;
	CHECK(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_OK);
	CHECK(sample.read_ms == 40 && sample.age_ms == 7);
	CHECK(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_NOTHING);
	/* An answer nobody took gives way to a new read. */
	CHECK(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK);
	finish_reading();
	CHECK(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK && g_threads == 3);
	/* Times too long for their field stay at its end. */
	g_reading_takes = 0x100000000ull;
	finish_reading();
	g_now += 0x100000005ull;
	CHECK(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_OK);
	CHECK(sample.read_ms == UINT32_MAX && sample.age_ms == UINT32_MAX);
}

static void no_thread_to_read(void)
{
	ErgoptiWlan_Sample sample;
	g_no_thread = true;
	CHECK(ErgoptiWlan_Begin() == ERGOPTI_WLAN_THREAD_FAILED);
	CHECK(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_NOTHING && g_closed == 0);
	g_no_thread = false;
	/* A module that could leave the memory gets no thread. */
	g_not_pinned = true;
	CHECK(ErgoptiWlan_Begin() == ERGOPTI_WLAN_THREAD_FAILED && g_threads == 0);
	g_not_pinned = false;
	CHECK(read_once().status == ERGOPTI_WLAN_DISCONNECTED);
	/* An answer that waited is gone when the next read cannot start. */
	CHECK(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK);
	finish_reading();
	g_no_thread = true;
	CHECK(ErgoptiWlan_Begin() == ERGOPTI_WLAN_THREAD_FAILED);
	CHECK(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_NOTHING);
}

static const CCase tests[] = {
		{"the network of the card", the_network_of_the_card},
		{"cards that say nothing", cards_that_say_nothing},
		{"a service that refuses", a_service_that_refuses},
		{"a name at each limit", a_name_at_each_limit},
		{"one read at a time", one_read_at_a_time},
		{"no thread to read", no_thread_to_read}
	};
RUN_CASES(tests)
