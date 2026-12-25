#include "bz.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <bzlib.h>

#include "bzip2_pin.h"

void bz_internal_error(int);

void
bz_internal_error(int code)
{
	fprintf(stderr, "stevedore: bzip2 internal error %d\n", code);
	abort();
}

const char *
fp_bzip2_pinned(void)
{
	return FP_BZIP2_PINNED;
}

const char *
fp_bzip2_linked(void)
{
	return BZ2_bzlibVersion();
}

int
fp_bzip2_check(void)
{
	const char *v = BZ2_bzlibVersion();
	size_t n = strlen(FP_BZIP2_PINNED);

	return strncmp(v, FP_BZIP2_PINNED, n) == 0 && (v[n] == '\0' || v[n] == ',') ? 0 : -1;
}
