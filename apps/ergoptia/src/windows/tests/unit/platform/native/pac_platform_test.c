// apps/ergoptia/src/windows/tests/unit/platform/native/pac_platform_test.c

/*
 * MODULE: Windows Ports of the Proxy Script Tests
 * DESCRIPTION:
 * ergopti_network_pac_platform.c answers a company's proxy script: the
 * addresses of a name, those of this machine, and their order. Windows is held
 * by the test: every call it makes answers wrongly, fails, comes late or lies
 * once, and the port must refuse, name the error of the right system, and give
 * back every block, handle, list and socket exactly once.
 *
 * FEATURES & RATIONALE:
 * 1. The calls are replaced by name before the source is read; the conversions
 *    of text and addresses stay the real ones, behind a fault.
 * 2. A lookup Windows still owns must keep its memory: the process ends instead,
 *    which the test sees as a jump out with nothing given back.
 * 3. A real Windows alone shows what its resolver and its adapters answer:
 *    ergopti_network_pac_test_platform.c runs there.
 */
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <iphlpapi.h>
#include <mstcpip.h>
#include <limits.h>
#include <setjmp.h>
#include <stddef.h>
#include <stdint.h>
#include "c_cases.h"
#include "ergopti_network_pac_platform.h"

#define NOW 5000000000ull
#define QUERIES 4
#define ROOM 200
#define GUARD 64
#define EVENT ((HANDLE)(uintptr_t)0x1234)
#define CANCELLATION ((HANDLE)(uintptr_t)0x5678)
#define SOCKET_GIVEN ((SOCKET)77)
/* What the caller's error may hold before a port is asked: it is not the port's. */
#define STALE_CODE 77

/* ================================= */
/* ======= 1/ A held Windows ======= */
/* ================================= */

typedef struct Block { unsigned char *bytes; size_t size; } Block;

static struct {
	/* The clock: each reading in turn, the last one repeated. */
	uint64_t clock[4];
	int clock_steps, readings;
	/* The memory. */
	Block blocks[8];
	int asked, refused_block;
	size_t largest;
	/* Errors of the two systems. */
	DWORD last_error;
	int socket_error;
	/* Text conversions. */
	int wide_calls, wide_fails_at, wide_lies;
	int text_calls, text_fails_at;
	int parsed;
	char parsed_text[80];
	/* The event of a lookup. */
	int no_event, close_fails, events, closed;
	/* A lookup. */
	WCHAR name[80];
	int lookup_status, lookups, family, socktype;
	TIMEVAL timeout;
	OVERLAPPED *overlapped;
	ADDRINFOEXW *found, **found_into;
	int freed_lists;
	DWORD waits[2], waited[2];
	int wait_calls, cancel_answer, cancels, result, results;
	/* The adapters. */
	ULONG adapter_status[2], adapter_bytes, adapter_family, adapter_flags;
	int adapter_calls;
	IP_ADAPTER_ADDRESSES *adapters;
	/* The order of addresses. */
	int no_socket, sockets, closed_sockets, socket_close_fails, sort_fails, sorts, sorted;
	SOCKADDR_IN6 given[8];
	void (*lie)(SOCKET_ADDRESS_LIST *ordered, SOCKADDR_IN6 *items, DWORD *returned);
} world;
static ergopti_pac_limits limits;
static ergopti_windows_pac_owner owner = {&limits};
static ergopti_pac_platform platform;
static ergopti_pac_native_error error;
static char output[ROOM + 50];
static jmp_buf ended;

static ULONGLONG fake_tick(void)
{
	int step = world.readings++;
	return world.clock[step < world.clock_steps ? step : world.clock_steps];
}

/* What stands after a block is a valid address: reading it instead of refusing shows. */
static void guard(unsigned char *bytes)
{
	int index;
	for (index = 0; index < GUARD; index++) bytes[index] = index % 2 == 0 ? AF_INET6 : 0;
}

static void *fake_malloc(size_t bytes)
{
	Block *block = &world.blocks[world.asked];
	CHECK(world.asked < 8);
	if (bytes > world.largest) world.largest = bytes;
	/* A gigabyte is asked only by the longest list, and never needed. */
	if (++world.asked == world.refused_block || bytes > 0x40000000u) return NULL;
	block->size = bytes;
	block->bytes = malloc(bytes + GUARD);
	CHECK(block->bytes != NULL);
	memset(block->bytes, 0x5a, bytes);
	guard(block->bytes + bytes);
	return block->bytes;
}

static void *fake_calloc(size_t count, size_t size)
{
	void *bytes = fake_malloc(count * size);
	if (bytes != NULL) memset(bytes, 0, count * size);
	return bytes;
}

static void fake_free(void *bytes)
{
	unsigned char expected[GUARD];
	int which = 0;
	if (bytes == NULL) return;
	while (which < world.asked && world.blocks[which].bytes != bytes) which++;
	CHECK(which < world.asked);
	guard(expected);
	CHECK(memcmp(world.blocks[which].bytes + world.blocks[which].size, expected, GUARD) == 0);
	world.blocks[which].bytes = NULL;
	free(bytes);
}

static int held(void)
{
	int index, count = 0;
	for (index = 0; index < world.asked; index++) count += world.blocks[index].bytes != NULL;
	return count;
}

static DWORD WINAPI fake_last_error(void)
{
	return world.last_error;
}

static void WINAPI fake_set_last_error(DWORD code)
{
	world.last_error = code;
}

static int WINAPI fake_socket_error(void)
{
	return world.socket_error;
}

static int WINAPI fake_wide(UINT page, DWORD flags, const char *text, int length, WCHAR *wide, int room)
{
	int count;
	/* A bad text must be refused, not repaired, and -1 is how a whole one is announced. */
	CHECK(page == CP_UTF8 && flags == MB_ERR_INVALID_CHARS && length == -1);
	CHECK((wide == NULL) == (room == 0));
	if (++world.wide_calls == world.wide_fails_at) return 0;
	count = MultiByteToWideChar(page, flags, text, length, wide, room);
	if (count == 0) world.last_error = ERROR_NO_UNICODE_TRANSLATION;
	return world.wide_calls == 2 && world.wide_lies ? count - 1 : count;
}

static PCSTR WSAAPI fake_text(INT family, const void *address, char *text, size_t room)
{
	return ++world.text_calls == world.text_fails_at ? NULL : InetNtopA(family, (void *)address, text, room);
}

/* A refused IPv6 text may leave half an address behind. */
static INT WSAAPI fake_parse(INT family, const char *text, void *address)
{
	int answer = InetPtonA(family, text, address);
	world.parsed++;
	snprintf(world.parsed_text, sizeof(world.parsed_text), "%s", text);
	if (answer != 1) memset(address, 0xee, family == AF_INET6 ? 16 : 4);
	return answer;
}

static HANDLE WINAPI fake_event(SECURITY_ATTRIBUTES *security, BOOL manual, BOOL signaled, const WCHAR *name)
{
	/* The event of an overlapped lookup: reset by hand, and not set before its end. */
	CHECK(security == NULL && manual && !signaled && name == NULL);
	if (world.no_event) return NULL;
	world.events++;
	return EVENT;
}

static BOOL WINAPI fake_close(HANDLE handle)
{
	CHECK(handle == EVENT);
	world.closed++;
	return !world.close_fails;
}

static INT WSAAPI fake_lookup(const WCHAR *name, const WCHAR *service, DWORD space, GUID *provider, const ADDRINFOEXW *hints,
	ADDRINFOEXW **found, TIMEVAL *timeout, OVERLAPPED *overlapped, LPLOOKUPSERVICE_COMPLETION_ROUTINE routine, HANDLE *cancellation)
{
	CHECK(service == NULL && space == NS_DNS && provider == NULL && routine == NULL);
	CHECK(overlapped->hEvent == EVENT && *found == NULL && *cancellation == NULL);
	CHECK(hints->ai_flags == 0 && hints->ai_protocol == 0 && hints->ai_next == NULL);
	world.lookups++;
	lstrcpynW(world.name, name, 80);
	world.family = hints->ai_family;
	world.socktype = hints->ai_socktype;
	world.timeout = *timeout;
	world.overlapped = overlapped;
	world.found_into = found;
	*cancellation = CANCELLATION;
	if (world.lookup_status == 0) *found = world.found;
	return world.lookup_status;
}

static DWORD WINAPI fake_wait(HANDLE handle, DWORD milliseconds)
{
	DWORD answer;
	CHECK(handle == EVENT && world.wait_calls < 2);
	world.waited[world.wait_calls] = milliseconds;
	answer = world.waits[world.wait_calls++];
	if (answer == WAIT_OBJECT_0) *world.found_into = world.found;
	return answer;
}

static int WSAAPI fake_cancel(HANDLE *cancellation)
{
	CHECK(*cancellation == CANCELLATION);
	world.cancels++;
	return world.cancel_answer;
}

static int WSAAPI fake_result(OVERLAPPED *overlapped)
{
	CHECK(overlapped == world.overlapped);
	world.results++;
	return world.result;
}

static void WSAAPI fake_free_list(ADDRINFOEXW *list)
{
	CHECK(list != NULL && list == world.found);
	world.freed_lists++;
}

static ULONG WINAPI fake_adapters(ULONG family, ULONG flags, void *reserved, IP_ADAPTER_ADDRESSES *into, ULONG *bytes)
{
	int call = world.adapter_calls++;
	CHECK(call < 2 && reserved == NULL);
	if (call == 0) {
		CHECK(into == NULL && *bytes == 0);
		world.adapter_family = family;
		world.adapter_flags = flags;
		*bytes = world.adapter_bytes;
	} else {
		CHECK((unsigned char *)into == world.blocks[0].bytes && *bytes == world.adapter_bytes);
		CHECK(family == world.adapter_family && flags == world.adapter_flags);
		if (world.adapter_status[1] == NO_ERROR) *into = *world.adapters;
	}
	return world.adapter_status[call];
}

static SOCKET WSAAPI fake_socket(int family, int type, int protocol)
{
	CHECK(family == AF_INET6 && type == SOCK_DGRAM && protocol == IPPROTO_UDP);
	if (world.no_socket) return INVALID_SOCKET;
	world.sockets++;
	return SOCKET_GIVEN;
}

static int WSAAPI fake_close_socket(SOCKET given)
{
	CHECK(given == SOCKET_GIVEN);
	world.closed_sockets++;
	return world.socket_close_fails ? SOCKET_ERROR : 0;
}

/* Windows orders the list by moving pointers to the caller's own addresses: here, backwards. */
static int WSAAPI fake_sort(SOCKET given, DWORD code, void *in, DWORD in_bytes, void *out, DWORD out_bytes, DWORD *returned,
	OVERLAPPED *overlapped, LPWSAOVERLAPPED_COMPLETION_ROUTINE routine)
{
	SOCKET_ADDRESS_LIST *list = in, *ordered = out;
	SOCKADDR_IN6 *items;
	int index, count = list->iAddressCount;
	CHECK(given == SOCKET_GIVEN && code == SIO_ADDRESS_LIST_SORT && overlapped == NULL && routine == NULL);
	CHECK(count > 0 && count <= 8 && in_bytes == 8 + (DWORD)count * 44 && out_bytes == in_bytes);
	CHECK(world.blocks[0].size == in_bytes && world.blocks[1].size == in_bytes);
	items = (SOCKADDR_IN6 *)((unsigned char *)in + 8 + count * 16);
	world.sorts++;
	world.sorted = count;
	for (index = 0; index < count; index++) {
		CHECK(list->Address[index].lpSockaddr == (SOCKADDR *)&items[index] && list->Address[index].iSockaddrLength == 28);
		CHECK(items[index].sin6_family == AF_INET6 && items[index].sin6_port == 0 && items[index].sin6_scope_id == 0);
		world.given[index] = items[index];
		ordered->Address[count - 1 - index] = list->Address[index];
	}
	if (world.sort_fails) return SOCKET_ERROR;
	ordered->iAddressCount = count;
	*returned = in_bytes;
	if (world.lie != NULL) world.lie(ordered, items, returned);
	return 0;
}

/* The end of the process: nothing after it runs, and Windows keeps what it was given. */
static void fake_exit(int status)
{
	CHECK(status == 1);
	longjmp(ended, 1);
}

#undef GetTickCount64
#undef InetNtopA
#undef InetPtonA
#undef GetLastError
#undef SetLastError
#define GetTickCount64 fake_tick
#define malloc fake_malloc
#define calloc fake_calloc
#define free fake_free
#define GetLastError fake_last_error
#define SetLastError fake_set_last_error
#define WSAGetLastError fake_socket_error
#define MultiByteToWideChar fake_wide
#define InetNtopA fake_text
#define InetPtonA fake_parse
#define CreateEventW fake_event
#define CloseHandle fake_close
#define GetAddrInfoExW fake_lookup
#define WaitForSingleObject fake_wait
#define GetAddrInfoExCancel fake_cancel
#define GetAddrInfoExOverlappedResult fake_result
#define FreeAddrInfoExW fake_free_list
#define GetAdaptersAddresses fake_adapters
#define socket fake_socket
#define closesocket fake_close_socket
#define WSAIoctl fake_sort
#define _Exit fake_exit
#include "ergopti_network_pac_platform.c"
#undef malloc
#undef calloc
#undef free

/* ============================= */
/* ======= 2/ A question ======= */
/* ============================= */

static void begin(void)
{
	memset(&world, 0, sizeof(world));
	world.clock[0] = NOW;
	limits = (ergopti_pac_limits){NOW + 2345, 67108864, 1048576, 4000, 65536, QUERIES};
	platform = ergopti_windows_pac_platform(&owner);
	error = (ergopti_pac_native_error){0, ERGOPTI_PAC_ERROR_NONE};
	memset(output, 0, sizeof(output));
	memset(output + ROOM, '#', sizeof(output) - ROOM);
}

/* Everything taken from Windows was given back, once. */
static void given_back(void)
{
	CHECK(held() == 0);
	CHECK(world.closed == world.events);
	CHECK(world.closed_sockets == world.sockets);
	CHECK(output[ROOM] == '#');
}

static void said(int32_t code, ergopti_pac_error_domain domain)
{
	CHECK(error.code == code && error.domain == domain);
}

static ADDRINFOEXW found[6];
static union { SOCKADDR_IN four; SOCKADDR_IN6 six; } addresses[6];

/* Makes the lookup find these addresses, in this order. */
static void find(int count, const char *const *texts)
{
	int index;
	memset(found, 0, sizeof(found));
	memset(addresses, 0, sizeof(addresses));
	for (index = 0; index < count; index++) {
		int six = strchr(texts[index], ':') != NULL;
		addresses[index].four.sin_family = six ? AF_INET6 : AF_INET;
		CHECK((InetPtonA)(six ? AF_INET6 : AF_INET, texts[index],
			six ? (void *)&addresses[index].six.sin6_addr : (void *)&addresses[index].four.sin_addr) == 1);
		found[index].ai_family = six ? AF_INET6 : AF_INET;
		found[index].ai_addrlen = six ? 28 : 16;
		found[index].ai_addr = (SOCKADDR *)&addresses[index];
		found[index].ai_next = index + 1 < count ? &found[index + 1] : NULL;
	}
	world.parsed = 0;
	world.found = count > 0 ? found : NULL;
}

static const char *const ONE[] = {"192.0.2.1"};
static const char *const MIXED[] = {"2001:db8::1", "192.0.2.1", "2001:db8::2", "192.0.2.2", "::3", "::4"};

/* Asks for a name; true when the process ended instead of answering. */
static int answer_given;
static int lookup(const char *host, int extended)
{
	if (setjmp(ended)) return 1;
	answer_given = platform.dns(platform.owner, host, extended, output, ROOM, &error);
	given_back();
	CHECK(world.freed_lists == (world.found_into != NULL && world.found != NULL && world.results + (world.lookup_status == 0) > 0));
	return 0;
}

static void looked_up(int extended, int answer, const char *text)
{
	CHECK(lookup("b.invalid", extended) == 0);
	CHECK(answer_given == answer);
	CHECK(strcmp(output, text) == 0);
}

/* ===================================== */
/* ======= 3/ The text of a list ======= */
/* ===================================== */

static void a_list_of_addresses(void)
{
	static const unsigned char address[] = {192, 0, 2, 1};
	static const struct { const char *before; size_t room; const char *after; } rows[] = {
		{"", 10, "192.0.2.1"}, {"", 9, NULL}, {"", 1, NULL},
		{"a", 12, "a;192.0.2.1"}, {"a", 11, NULL}, {"a", 10, NULL}, {"a", 2, NULL},
		{"abcd", 15, "abcd;192.0.2.1"}, {"abcd", 14, NULL}, {"abcd", 13, NULL}, {"abcd", 4, NULL}, {"abcd", 3, NULL}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		char list[40];
		size_t end;
		ROW("list %d", (int)row);
		begin();
		memset(list, '#', sizeof(list));
		strcpy(list, rows[row].before);
		CHECK(append_ip_address(AF_INET, address, list, rows[row].room) == (rows[row].after != NULL ? 1 : -1));
		CHECK(strcmp(list, rows[row].after != NULL ? rows[row].after : rows[row].before) == 0);
		for (end = strlen(list) + 1; end < sizeof(list); end++) CHECK(list[end] == '#');
	}
	ROW("an address without a text");
	begin();
	world.text_fails_at = 1;
	CHECK(append_ip_address(AF_INET, address, output, ROOM) == -1 && output[0] == 0);
}

static void the_ports_given(void)
{
	begin();
	world.clock[0] = 0x0102030405060708ull;
	CHECK(platform.owner == &owner && platform.tick(platform.owner) == 0x0102030405060708ull);
	CHECK(platform.dns != NULL && platform.local_addresses != NULL && platform.sort_addresses != NULL);
}

/* ========================= */
/* ======= 4/ A name ======= */
/* ========================= */

static void addresses_of_a_name(void)
{
	static const struct { int extended, count; const char *const *texts; int answer; const char *said; } rows[] = {
		{0, 1, ONE, 1, "192.0.2.1"}, {1, 1, ONE, 1, "192.0.2.1"},
		/* A script of the first generation knows one IPv4 address. */
		{0, 4, MIXED, 1, "192.0.2.1"}, {1, 4, MIXED, 1, "2001:db8::1;192.0.2.1;2001:db8::2;192.0.2.2"},
		{0, 1, MIXED, 0, ""}, {0, 0, NULL, 0, ""}, {1, 0, NULL, 0, ""}
	};
	size_t row;
	int pending;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++)
		for (pending = 0; pending < 2; pending++) {
			ROW("name %d, pending %d", (int)row, pending);
			begin();
			find(rows[row].count, rows[row].texts);
			world.lookup_status = pending ? WSA_IO_PENDING : 0;
			looked_up(rows[row].extended, rows[row].answer, rows[row].said);
			said(0, ERGOPTI_PAC_ERROR_NONE);
			CHECK(world.lookups == 1 && wcscmp(world.name, L"b.invalid") == 0);
			CHECK(world.family == (rows[row].extended ? AF_UNSPEC : AF_INET) && world.socktype == SOCK_STREAM);
			CHECK(world.timeout.tv_sec == 2 && world.timeout.tv_usec == 345000);
			CHECK(world.wait_calls == pending && world.results == pending && world.cancels == 0);
			if (pending) CHECK(world.waited[0] == 2345);
			CHECK(world.blocks[0].size == sizeof(dns_operation) && world.blocks[1].size == 20);
		}
	ROW("the empty name is this machine");
	begin();
	find(1, ONE);
	CHECK(lookup("", 0) == 0 && answer_given == 1 && world.lookups == 1 && world.name[0] == 0);
	ROW("a name in UTF-8");
	begin();
	find(1, ONE);
	CHECK(lookup("\xc3\xa9.invalid", 0) == 0 && answer_given == 1 && wcscmp(world.name, L"\x00e9.invalid") == 0);
}

/* The time left goes to Windows whole; one it cannot hold is refused. */
static void the_time_of_a_lookup(void)
{
	static const struct { int64_t left; int answer; long seconds, microseconds; DWORD wait; } rows[] = {
		{-1, -1, 0, 0, 0}, {0, -1, 0, 0, 0}, {1, 1, 0, 1000, 1}, {999, 1, 0, 999000, 999}, {1000, 1, 1, 0, 1000},
		{10000, 1, 10, 0, 10000}, {2147483647, 1, 2147483, 647000, 2147483647u}, {2147483648, 1, 2147483, 648000, 2147483647u},
		{2147483647999, 1, 2147483647, 999000, 2147483647u}, {2147483648000, -1, 0, 0, 0}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("time %d", (int)row);
		begin();
		find(1, ONE);
		world.lookup_status = WSA_IO_PENDING;
		limits.deadline_tick = NOW + (uint64_t)rows[row].left;
		if (rows[row].answer < 0) error = (ergopti_pac_native_error){STALE_CODE, ERGOPTI_PAC_ERROR_POSIX};
		looked_up(0, rows[row].answer, rows[row].answer < 0 ? "" : "192.0.2.1");
		said(0, ERGOPTI_PAC_ERROR_NONE);
		CHECK(world.lookups == (rows[row].answer > 0) && world.asked == (rows[row].answer > 0 ? 2 : 0));
		if (rows[row].answer < 0) continue;
		CHECK(world.timeout.tv_sec == rows[row].seconds && world.timeout.tv_usec == rows[row].microseconds);
		CHECK(world.waited[0] == rows[row].wait);
	}
	ROW("a deadline passed before the wait");
	begin();
	find(1, ONE);
	world.lookup_status = WSA_IO_PENDING;
	world.clock[1] = NOW + 5000;
	world.clock_steps = 1;
	looked_up(0, 1, "192.0.2.1");
	CHECK(world.waited[0] == 0);
}

/* What fails before the lookup starts. */
static void a_lookup_that_cannot_start(void)
{
	static const DWORD codes[] = {8, 1, 0};
	size_t row;
	int block;
	for (block = 1; block <= 2; block++) {
		ROW("block %d", block);
		begin();
		error = (ergopti_pac_native_error){STALE_CODE, ERGOPTI_PAC_ERROR_POSIX};
		/* An older error of the system is not the reason. */
		world.last_error = 99;
		world.refused_block = block;
		looked_up(0, -1, "");
		said(0, ERGOPTI_PAC_ERROR_NONE);
		CHECK(world.lookups == 0);
	}
	ROW("a name that is no UTF-8");
	begin();
	CHECK(lookup("b\xff.invalid", 0) == 0 && answer_given == -1);
	said(ERROR_NO_UNICODE_TRANSLATION, ERGOPTI_PAC_ERROR_WIN32);
	CHECK(world.lookups == 0 && world.asked == 1);
	for (row = 0; row < 3; row++) {
		int step;
		for (step = 0; step < 4; step++) {
			ROW("error %d at step %d", (int)codes[row], step);
			begin();
			error = (ergopti_pac_native_error){STALE_CODE, ERGOPTI_PAC_ERROR_POSIX};
			world.last_error = codes[row];
			if (step == 3) world.no_event = 1;
			else if (step == 2) world.wide_lies = 1;
			else world.wide_fails_at = step + 1;
			looked_up(0, -1, "");
			said((int32_t)codes[row], codes[row] == 0 ? ERGOPTI_PAC_ERROR_NONE : ERGOPTI_PAC_ERROR_WIN32);
			CHECK(world.lookups == 0);
		}
	}
}

static void every_answer_of_a_lookup(void)
{
	static const struct { int status, answer; int32_t code; } rows[] = {
		{WSAHOST_NOT_FOUND, 0, 0}, {WSANO_DATA, 0, 0}, {WSATRY_AGAIN, 0, 0},
		{WSANO_RECOVERY, -1, 11003}, {WSAETIMEDOUT, -1, 10060}, {1, -1, 1}
	};
	size_t row;
	int pending;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++)
		for (pending = 0; pending < 2; pending++) {
			ROW("answer %d, pending %d", (int)row, pending);
			begin();
			/* What stands in a refused answer is not an answer. */
			find(1, ONE);
			world.lookup_status = pending ? WSA_IO_PENDING : rows[row].status;
			world.result = rows[row].status;
			looked_up(0, rows[row].answer, "");
			said(rows[row].code, rows[row].code == 0 ? ERGOPTI_PAC_ERROR_NONE : ERGOPTI_PAC_ERROR_WINSOCK);
		}
}

/* A lookup that is late is canceled; even one that ended well meanwhile is no answer. */
static void a_lookup_that_is_late(void)
{
	static const struct { DWORD wait, last_error; int cancel, result; int32_t code; ergopti_pac_error_domain domain; } rows[] = {
		{WAIT_TIMEOUT, 99, 0, 0, 0, ERGOPTI_PAC_ERROR_NONE},
		{WAIT_TIMEOUT, 99, 0, WSAHOST_NOT_FOUND, 0, ERGOPTI_PAC_ERROR_NONE},
		{WAIT_TIMEOUT, 99, WSA_INVALID_HANDLE, 0, 0, ERGOPTI_PAC_ERROR_NONE},
		{WAIT_TIMEOUT, 99, 1, 0, 1, ERGOPTI_PAC_ERROR_WINSOCK},
		{WAIT_TIMEOUT, 99, WSAEINVAL, 0, 10022, ERGOPTI_PAC_ERROR_WINSOCK},
		{WAIT_ABANDONED, 99, 0, 0, 0, ERGOPTI_PAC_ERROR_NONE},
		{WAIT_FAILED, 6, 0, 0, 6, ERGOPTI_PAC_ERROR_WIN32},
		{WAIT_FAILED, 1, 0, 0, 1, ERGOPTI_PAC_ERROR_WIN32},
		{WAIT_FAILED, 0, 0, 0, 0, ERGOPTI_PAC_ERROR_NONE},
		{WAIT_FAILED, 6, WSAEINVAL, 0, 6, ERGOPTI_PAC_ERROR_WIN32},
		{WAIT_FAILED, 1, WSAEINVAL, 0, 1, ERGOPTI_PAC_ERROR_WIN32},
		{WAIT_FAILED, 0, WSAEINVAL, 0, 10022, ERGOPTI_PAC_ERROR_WINSOCK}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("late %d", (int)row);
		begin();
		find(1, ONE);
		world.lookup_status = WSA_IO_PENDING;
		world.waits[0] = rows[row].wait;
		world.last_error = rows[row].last_error;
		world.cancel_answer = rows[row].cancel;
		world.result = rows[row].result;
		world.clock[1] = NOW + 45;
		world.clock[2] = NOW + 1045;
		world.clock_steps = 2;
		looked_up(0, -1, "");
		said(rows[row].code, rows[row].domain);
		CHECK(world.cancels == 1 && world.wait_calls == 2 && world.results == 1);
		CHECK(world.waited[0] == 2300 && world.waited[1] == 1300);
	}
}

/* Windows still owns the lookup: the process ends, and keeps every byte Windows may write to. */
static void a_lookup_that_never_ends(void)
{
	static const struct { DWORD first, second; int result; } rows[] = {
		{WAIT_TIMEOUT, WAIT_TIMEOUT, 0}, {WAIT_FAILED, WAIT_FAILED, 0}, {WAIT_TIMEOUT, WAIT_ABANDONED, 0},
		{WAIT_OBJECT_0, 0, WSAEINPROGRESS}, {WAIT_OBJECT_0, 0, WSA_IO_PENDING}, {WAIT_OBJECT_0, 0, WSA_IO_INCOMPLETE},
		{WAIT_TIMEOUT, WAIT_OBJECT_0, WSA_IO_INCOMPLETE}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("endless %d", (int)row);
		begin();
		find(1, ONE);
		world.lookup_status = WSA_IO_PENDING;
		world.waits[0] = rows[row].first;
		world.waits[1] = rows[row].second;
		world.result = rows[row].result;
		CHECK(lookup("b.invalid", 0) == 1);
		CHECK(held() == 2 && world.closed == 0 && world.freed_lists == 0 && output[0] == 0);
	}
}

/* A list Windows gave is not believed: its length, its sizes and its pointers. */
static void a_false_list_of_a_name(void)
{
	int row;
	for (row = 0; row < 9; row++) {
		int answer = -1;
		const char *text = "";
		ROW("false list %d", row);
		begin();
		error.domain = ERGOPTI_PAC_ERROR_POSIX;
		find(4, MIXED);
		switch (row) {
		case 0: find(5, MIXED); text = "2001:db8::1;192.0.2.1;2001:db8::2;192.0.2.2"; break;
		case 1: found[0].ai_addr = NULL; break;
		case 2: found[0].ai_addrlen = 27; break;
		case 3: found[1].ai_addrlen = 15; text = "2001:db8::1"; break;
		case 4: found[1].ai_addrlen = 0; text = "2001:db8::1"; break;
		case 5: world.text_fails_at = 1; break;
		case 6: world.text_fails_at = 2; text = "2001:db8::1"; break;
		/* A family nobody knows is passed over, whatever its size. */
		case 7: found[0].ai_family = 99; found[0].ai_addrlen = 2; addresses[0].four.sin_family = 99;
			answer = 1; text = "192.0.2.1;2001:db8::2;192.0.2.2"; break;
		/* A length above the smallest is no lie. */
		case 8: found[0].ai_addrlen = 128; found[1].ai_addrlen = 128;
			answer = 1; text = "2001:db8::1;192.0.2.1;2001:db8::2;192.0.2.2"; break;
		}
		looked_up(1, answer, text);
		if (answer < 0) said(0, ERGOPTI_PAC_ERROR_NONE);
	}
	ROW("a list that does not fit");
	begin();
	error.domain = ERGOPTI_PAC_ERROR_POSIX;
	find(2, MIXED);
	CHECK(platform.dns(platform.owner, "b", 1, output, 21, &error) == -1);
	said(0, ERGOPTI_PAC_ERROR_NONE);
	given_back();
}

static void an_event_that_does_not_close(void)
{
	static const DWORD codes[] = {6, 1, 0};
	size_t row;
	for (row = 0; row < 3; row++) {
		ROW("close %d", (int)row);
		begin();
		find(1, ONE);
		error.domain = ERGOPTI_PAC_ERROR_POSIX;
		world.close_fails = 1;
		world.last_error = codes[row];
		CHECK(lookup("b.invalid", 0) == 0 && answer_given == -1);
		said((int32_t)codes[row], codes[row] == 0 ? ERGOPTI_PAC_ERROR_NONE : ERGOPTI_PAC_ERROR_WIN32);
	}
}

/* =============================== */
/* ======= 5/ This machine ======= */
/* =============================== */

static IP_ADAPTER_ADDRESSES adapters[3];
static IP_ADAPTER_UNICAST_ADDRESS unicasts[6];

/* Three adapters: two addresses, then one, then the others of the four asked. */
static void plug(int count, const char *const *texts)
{
	int index;
	find(count, texts);
	memset(adapters, 0, sizeof(adapters));
	memset(unicasts, 0, sizeof(unicasts));
	for (index = 0; index < 3; index++) {
		adapters[index].OperStatus = IfOperStatusUp;
		adapters[index].IfType = IF_TYPE_ETHERNET_CSMACD;
		adapters[index].Next = index < 2 ? &adapters[index + 1] : NULL;
	}
	for (index = 0; index < count; index++) {
		unicasts[index].DadState = IpDadStatePreferred;
		unicasts[index].Address.lpSockaddr = (SOCKADDR *)&addresses[index];
		unicasts[index].Address.iSockaddrLength = (INT)found[index].ai_addrlen;
		unicasts[index].Next = index != 1 && index != 2 && index + 1 < count ? &unicasts[index + 1] : NULL;
	}
	if (count > 0) adapters[0].FirstUnicastAddress = &unicasts[0];
	if (count > 2) adapters[1].FirstUnicastAddress = &unicasts[2];
	if (count > 3) adapters[2].FirstUnicastAddress = &unicasts[3];
	world.adapters = adapters;
	world.adapter_status[0] = ERROR_BUFFER_OVERFLOW;
	world.adapter_bytes = sizeof(IP_ADAPTER_ADDRESSES);
	/* What the caller's error held is replaced by any refusal. */
	error = (ergopti_pac_native_error){STALE_CODE, ERGOPTI_PAC_ERROR_POSIX};
}

static void machine(int extended, int answer, const char *text)
{
	CHECK(platform.local_addresses(platform.owner, extended, output, ROOM, &error) == answer);
	CHECK(strcmp(output, text) == 0);
	given_back();
}

static void addresses_of_this_machine(void)
{
	static const char ALL[] = "2001:db8::1;192.0.2.1;2001:db8::2;192.0.2.2";
	int row;
	begin();
	plug(4, MIXED);
	machine(1, 1, ALL);
	CHECK(world.adapter_calls == 2 && world.adapter_family == AF_UNSPEC && world.adapter_flags == 14);
	CHECK(world.blocks[0].size == sizeof(IP_ADAPTER_ADDRESSES));
	begin();
	plug(4, MIXED);
	machine(0, 1, "192.0.2.1");
	CHECK(world.adapter_family == AF_INET && world.adapter_flags == 14);
	for (row = 0; row < 9; row++) {
		int extended = 1, answer = 1;
		const char *text = "192.0.2.1;2001:db8::2;192.0.2.2";
		ROW("machine %d", row);
		begin();
		plug(4, MIXED);
		switch (row) {
		case 0: adapters[0].OperStatus = IfOperStatusDown; text = "2001:db8::2;192.0.2.2"; break;
		case 1: adapters[1].IfType = IF_TYPE_SOFTWARE_LOOPBACK; text = "2001:db8::1;192.0.2.1;192.0.2.2"; break;
		case 2: unicasts[0].DadState = IpDadStateTentative; break;
		case 3: unicasts[0].DadState = IpDadStateDuplicate; break;
		case 4: unicasts[0].Address.lpSockaddr = NULL; break;
		case 5: addresses[0].four.sin_family = 99; unicasts[0].Address.iSockaddrLength = 2; break;
		case 6: plug(1, MIXED); extended = 0; answer = 0; text = ""; break;
		case 7: plug(0, NULL); answer = 0; text = ""; break;
		case 8: unicasts[0].Address.iSockaddrLength = 128; unicasts[1].Address.iSockaddrLength = 128; text = ALL; break;
		}
		machine(extended, answer, text);
	}
}

static void every_failure_of_the_adapters(void)
{
	static const struct { ULONG first, bytes, second; int answer; int32_t code; int calls; } rows[] = {
		{ERROR_NO_DATA, 0, 0, 0, STALE_CODE, 1}, {ERROR_ACCESS_DENIED, 100, 0, -1, 5, 1}, {1, 100, 0, -1, 1, 1},
		{ERROR_SUCCESS, 100, 0, -1, 0, 1}, {ERROR_BUFFER_OVERFLOW, 0, 0, -1, 0, 1}, {ERROR_BUFFER_OVERFLOW, 4001, 0, -1, 0, 1},
		{ERROR_BUFFER_OVERFLOW, 1, 5, -1, 5, 2}, {ERROR_BUFFER_OVERFLOW, 4000, 5, -1, 5, 2},
		{ERROR_BUFFER_OVERFLOW, 4000, ERROR_BUFFER_OVERFLOW, -1, 111, 2}, {ERROR_BUFFER_OVERFLOW, 400, ERROR_NO_DATA, -1, 232, 2}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("adapters %d", (int)row);
		begin();
		plug(4, MIXED);
		world.adapter_status[0] = rows[row].first;
		world.adapter_status[1] = rows[row].second;
		world.adapter_bytes = rows[row].bytes;
		machine(1, rows[row].answer, "");
		CHECK(world.adapter_calls == rows[row].calls && world.asked == rows[row].calls - 1);
		if (rows[row].answer == 0) said(STALE_CODE, ERGOPTI_PAC_ERROR_POSIX);
		else said(rows[row].code, rows[row].code == 0 ? ERGOPTI_PAC_ERROR_NONE : ERGOPTI_PAC_ERROR_WIN32);
	}
	ROW("no memory");
	begin();
	plug(4, MIXED);
	world.refused_block = 1;
	machine(1, -1, "");
	said(0, ERGOPTI_PAC_ERROR_NONE);
	CHECK(world.adapter_calls == 1);
}

static void a_false_list_of_this_machine(void)
{
	int row;
	for (row = 0; row < 7; row++) {
		const char *text = "";
		ROW("false machine %d", row);
		begin();
		plug(4, MIXED);
		switch (row) {
		case 0: plug(5, MIXED); text = "2001:db8::1;192.0.2.1;2001:db8::2;192.0.2.2"; break;
		case 1: unicasts[0].Address.iSockaddrLength = 27; break;
		case 2: unicasts[1].Address.iSockaddrLength = 15; text = "2001:db8::1"; break;
		case 3: unicasts[1].Address.iSockaddrLength = -1; text = "2001:db8::1"; break;
		case 4: world.text_fails_at = 1; break;
		case 5: world.text_fails_at = 2; text = "2001:db8::1"; break;
		/* An address passed over still counts: the list must end. */
		case 6: plug(5, MIXED); unicasts[0].DadState = IpDadStateTentative;
			text = "192.0.2.1;2001:db8::2;192.0.2.2"; break;
		}
		machine(1, -1, text);
		said(0, ERGOPTI_PAC_ERROR_NONE);
	}
}

/* ============================ */
/* ======= 6/ The order ======= */
/* ============================ */

static void ordered(const char *list, int answer, const char *text)
{
	error = (ergopti_pac_native_error){STALE_CODE, ERGOPTI_PAC_ERROR_POSIX};
	CHECK(platform.sort_addresses(platform.owner, list, output, ROOM, &error) == answer);
	CHECK(strcmp(output, text) == 0);
	given_back();
}

static void addresses_in_order(void)
{
	static const struct { const char *list, *text; int count; } rows[] = {
		{"::1", "::1", 1}, {"192.0.2.1", "192.0.2.1", 1}, {"192.0.2.1;::1", "::1;192.0.2.1", 2},
		{"2001:db8::1;192.0.2.1;::ffff:192.0.2.2", "192.0.2.2;192.0.2.1;2001:db8::1", 3},
		{"::1;::2;::3;255.254.253.252", "255.254.253.252;::3;::2;::1", QUERIES}
	};
	static const unsigned char mapped[16] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 192, 0, 2, 1};
	static const unsigned char loopback[16] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("order %d", (int)row);
		begin();
		ordered(rows[row].list, 1, rows[row].text);
		CHECK(world.sorts == 1 && world.sorted == rows[row].count && world.sockets == 1);
	}
	ROW("what Windows is given");
	begin();
	ordered("192.0.2.1;::1", 1, "::1;192.0.2.1");
	CHECK(memcmp(&world.given[0].sin6_addr, mapped, 16) == 0 && memcmp(&world.given[1].sin6_addr, loopback, 16) == 0);
}

/* The script's own list: what is no address is not ordered, and says it without an error. */
static void a_list_that_is_none(void)
{
	/* What stands after the end of a list is not read. */
	static const char ending[] = "::1\0;;\1";
	static const struct { const char *list; int parsed; } rows[] = {
		{"", 0}, {";", 0}, {"::1;", 1}, {";::1", 0}, {"::1;;::2", 1}, {"1", 2}, {"invalid", 2}, {"::1;b.invalid", 3},
		{"::1,::2", 2}, {"::1;192.0.2.256", 3},
		{"00000000000000000000000000000000000000000000000000000000000000001", 0},
		{"0000000000000000000000000000000000000000000000000000000000000001", 2}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("no list %d", (int)row);
		begin();
		ordered(rows[row].list, 0, "");
		CHECK(world.parsed == rows[row].parsed && world.sockets == 0);
		said(STALE_CODE, ERGOPTI_PAC_ERROR_POSIX);
	}
	CHECK(strcmp(world.parsed_text, "0000000000000000000000000000000000000000000000000000000000000001") == 0);
	ROW("the end of a list");
	begin();
	ordered(ending, 1, "::1");
}

static void a_list_too_long(void)
{
	/* The first number of addresses whose table passes what Windows can be told in 32 bits. */
	const size_t many = 97612893;
	char *list;
	begin();
	ordered("::1;::2;::3;::4;::5", -1, "");
	said(0, ERGOPTI_PAC_ERROR_NONE);
	CHECK(world.asked == 0);
	begin();
	list = malloc(many);
	CHECK(list != NULL);
	memset(list, ';', many - 1);
	list[many - 1] = 0;
	limits.max_native_queries = SIZE_MAX;
	ordered(list, -1, "");
	said(0, ERGOPTI_PAC_ERROR_NONE);
	CHECK(world.asked == 0);
	ROW("one address less");
	begin();
	limits.max_native_queries = SIZE_MAX;
	list[many - 2] = 0;
	ordered(list, -1, "");
	CHECK(world.largest == 4294967256u);
	free(list);
}

static void every_failure_of_the_order(void)
{
	int block;
	for (block = 1; block <= 2; block++) {
		ROW("block %d", block);
		begin();
		world.refused_block = block;
		ordered("::1;::2", -1, "");
		said(0, ERGOPTI_PAC_ERROR_NONE);
		CHECK(world.sockets == 0);
	}
	ROW("no socket");
	begin();
	world.no_socket = 1;
	world.socket_error = WSAEAFNOSUPPORT;
	ordered("::1", -1, "");
	said(10047, ERGOPTI_PAC_ERROR_WINSOCK);
	CHECK(world.sorts == 0);
	ROW("no order");
	begin();
	world.sort_fails = 1;
	world.socket_error = WSAEINVAL;
	ordered("::1", -1, "");
	said(10022, ERGOPTI_PAC_ERROR_WINSOCK);
	ROW("a socket that does not close");
	begin();
	world.socket_close_fails = 1;
	world.socket_error = WSAENETDOWN;
	ordered("::1", -1, "::1");
	said(10050, ERGOPTI_PAC_ERROR_WINSOCK);
	for (block = 1; block <= 2; block++) {
		ROW("address %d without a text", block);
		begin();
		world.text_fails_at = block;
		ordered("192.0.2.1;::1", -1, block == 1 ? "" : "::1");
		said(0, ERGOPTI_PAC_ERROR_NONE);
	}
}

/* What Windows may wrongly say of the order it made. */
static int lie_told;
static void tell_a_lie(SOCKET_ADDRESS_LIST *list, SOCKADDR_IN6 *items, DWORD *returned)
{
	SOCKET_ADDRESS *first = &list->Address[0];
	switch (lie_told) {
	case 0: *returned = 8 + 3 * 16 - 1; break;
	case 1: *returned = 8 + 3 * 44 + 1; break;
	case 2: *returned = 0; break;
	case 3: list->iAddressCount = 2; break;
	case 4: list->iAddressCount = 4; break;
	case 5: first->iSockaddrLength = 27; break;
	case 6: first->iSockaddrLength = 29; break;
	case 7: first->lpSockaddr = NULL; break;
	case 8: first->lpSockaddr = (SOCKADDR *)(items - 1); break;
	case 9: first->lpSockaddr = (SOCKADDR *)(items + 3); break;
	case 10: first->lpSockaddr = (SOCKADDR *)((char *)items + 1); break;
	case 11: first->lpSockaddr = (SOCKADDR *)((char *)items + 27); break;
	case 12: items[2].sin6_family = 99; break;
	/* The table alone, as Windows may count it: this one is true. */
	case 13: *returned = 8 + 3 * 16; break;
	case 14: break;
	}
}

static void every_lie_of_the_order(void)
{
	for (lie_told = 0; lie_told < 15; lie_told++) {
		ROW("lie %d", lie_told);
		begin();
		world.lie = tell_a_lie;
		if (lie_told < 13) {
			ordered("::1;::2;::3", -1, "");
			said(0, ERGOPTI_PAC_ERROR_NONE);
		} else ordered("::1;::2;::3", 1, "::3;::2;::1");
	}
}

static const CCase tests[] = {
		{"a list of addresses", a_list_of_addresses},
		{"the ports given", the_ports_given},
		{"addresses of a name", addresses_of_a_name},
		{"the time of a lookup", the_time_of_a_lookup},
		{"a lookup that cannot start", a_lookup_that_cannot_start},
		{"every answer of a lookup", every_answer_of_a_lookup},
		{"a lookup that is late", a_lookup_that_is_late},
		{"a lookup that never ends", a_lookup_that_never_ends},
		{"a false list of a name", a_false_list_of_a_name},
		{"an event that does not close", an_event_that_does_not_close},
		{"addresses of this machine", addresses_of_this_machine},
		{"every failure of the adapters", every_failure_of_the_adapters},
		{"a false list of this machine", a_false_list_of_this_machine},
		{"addresses in order", addresses_in_order},
		{"a list that is none", a_list_that_is_none},
		{"a list too long", a_list_too_long},
		{"every failure of the order", every_failure_of_the_order},
		{"every lie of the order", every_lie_of_the_order}
	};
RUN_CASES(tests)
