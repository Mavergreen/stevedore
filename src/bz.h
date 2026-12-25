#ifndef FP_BZ_H
#define FP_BZ_H

#include <stddef.h>
#include <stdio.h>

#include "buf.h"

int fp_bzip2_check(void);
const char *fp_bzip2_pinned(void);
const char *fp_bzip2_linked(void);
int fp_bunzip2(const unsigned char *in, size_t n, size_t cap, struct fp_buf *out);
int fp_decompress_stream(FILE *in, FILE *out);

#endif
