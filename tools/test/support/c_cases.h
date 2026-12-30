// tools/test/support/c_cases.h
/*
 * MODULE: Cases of a C Test Program
 * DESCRIPTION:
 * What a C test program needs around its cases: a check that ends the program and
 * says where, and a main() running the one case named last on the command line.
 * A test source declares its table as « static const CCase tests[] = { {"name",
 * function}, … }; » (c_programs.cjs reads it) and ends with RUN_CASES(tests).
 */
#ifndef ERGOPTI_C_CASES_H
#define ERGOPTI_C_CASES_H

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct CCase {
	const char *name;
	void (*run)(void);
} CCase;

/* What a failure prints beside its line: a test may say which row it is at. */
static char case_row[200] = "";
#define ROW(...) snprintf(case_row, sizeof(case_row), __VA_ARGS__)

#define CHECK(condition) do { if (!(condition)) { \
	fprintf(stderr, "FAIL %s:%d %s (%s, errno %d)\n", __FILE__, __LINE__, #condition, case_row, errno); \
	exit(1); } } while (0)

#define RUN_CASES(table) int main(int argc, char **argv) \
{ \
	for (size_t index = 0; index < sizeof(table) / sizeof(table[0]); ++index) \
		if (argc > 1 && strcmp(table[index].name, argv[argc - 1]) == 0) { \
			table[index].run(); \
			printf("PASS %s\n", table[index].name); \
			return 0; \
		} \
	fprintf(stderr, "unknown case: %s\n", argc > 1 ? argv[argc - 1] : "none"); \
	return 2; \
}

#endif
