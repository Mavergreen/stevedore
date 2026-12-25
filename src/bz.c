#include "bz.h"

#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <bzlib.h>
#include <zlib.h>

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

#define FP_BZ_CHUNK 65536

int
fp_bunzip2(const unsigned char *in, size_t n, size_t cap, struct fp_buf *out)
{
	bz_stream s;
	size_t start = out->len, chunk;
	int br = BZ_OK, over = 0;

	memset(&s, 0, sizeof s);
	if (BZ2_bzDecompressInit(&s, 0, 0) != BZ_OK)
		return -1;
	s.next_in = (char *)in;
	while (br == BZ_OK) {
		if (s.avail_in == 0 && n > 0) {
			chunk = n > UINT_MAX ? UINT_MAX : n;
			s.avail_in = (unsigned int)chunk;
			n -= chunk;
		}
		if (fp_buf_reserve(out, FP_BZ_CHUNK) != 0) {
			br = BZ_MEM_ERROR;
			break;
		}
		s.next_out = (char *)out->p + out->len;
		s.avail_out = FP_BZ_CHUNK;
		br = BZ2_bzDecompress(&s);
		out->len += FP_BZ_CHUNK - s.avail_out;
		if (out->len - start > cap) {
			over = 1;
			break;
		}
		if (br == BZ_OK && s.avail_in == 0 && n == 0 && s.avail_out > 0)
			break;
	}
	BZ2_bzDecompressEnd(&s);
	if (!over && br == BZ_STREAM_END && s.avail_in == 0 && n == 0)
		return 0;
	out->len = start;
	return br == BZ_MEM_ERROR ? -1 : over ? -3 : -2;
}

enum { FP_FMT_NONE, FP_FMT_GZIP, FP_FMT_BZIP2, FP_FMT_PBZX };

static int
format_of(const unsigned char *p, size_t n)
{
	if (n >= 2 && p[0] == 0x1f && p[1] == 0x8b)
		return FP_FMT_GZIP;
	if (n >= 3 && memcmp(p, "BZh", 3) == 0)
		return FP_FMT_BZIP2;
	if (n >= 4 && memcmp(p, "pbzx", 4) == 0)
		return FP_FMT_PBZX;
	return FP_FMT_NONE;
}

static int
refused(const char *why)
{
	fprintf(stderr, "stevedore: %s\n", why);
	return 2;
}

static int
read_some(FILE *in, unsigned char *p, size_t want, size_t *got)
{
	*got = fread(p, 1, want, in);
	if (*got < want && ferror(in)) {
		perror("stevedore: reading standard input");
		return 1;
	}
	return 0;
}

static int
put_out(FILE *out, const unsigned char *p, size_t n)
{
	if (n == 0 || fwrite(p, 1, n, out) == n)
		return 0;
	perror("stevedore: writing standard output");
	return 1;
}

static int
after_end(FILE *in, size_t left)
{
	unsigned char b;
	size_t got;

	if (left > 0)
		return refused("data after the end of the stream");
	if (read_some(in, &b, 1, &got) != 0)
		return 1;
	return got == 0 ? 0 : refused("data after the end of the stream");
}

static int
gunzip_stream(FILE *in, FILE *out, unsigned char *ibuf, size_t have)
{
	unsigned char obuf[FP_BZ_CHUNK];
	z_stream s;
	int zr = Z_OK, rc = 0;

	memset(&s, 0, sizeof s);
	if (inflateInit2(&s, MAX_WBITS + 16) != Z_OK) {
		fputs("stevedore: out of memory\n", stderr);
		return 1;
	}
	s.next_in = ibuf;
	s.avail_in = (uInt)have;
	while (rc == 0) {
		if (s.avail_in == 0) {
			if ((rc = read_some(in, ibuf, FP_BZ_CHUNK, &have)) != 0)
				break;
			if (have == 0) {
				rc = refused("corrupt or truncated stream");
				break;
			}
			s.next_in = ibuf;
			s.avail_in = (uInt)have;
		}
		s.next_out = obuf;
		s.avail_out = sizeof obuf;
		zr = inflate(&s, Z_NO_FLUSH);
		if (zr == Z_MEM_ERROR) {
			fputs("stevedore: out of memory\n", stderr);
			rc = 1;
		} else if (zr != Z_OK && zr != Z_STREAM_END && zr != Z_BUF_ERROR)
			rc = refused("corrupt or truncated stream");
		else if ((rc = put_out(out, obuf, sizeof obuf - s.avail_out)) == 0 && zr == Z_STREAM_END) {
			rc = after_end(in, s.avail_in);
			break;
		}
	}
	inflateEnd(&s);
	return rc;
}

static int
bunzip2_stream(FILE *in, FILE *out, unsigned char *ibuf, size_t have)
{
	unsigned char obuf[FP_BZ_CHUNK];
	bz_stream s;
	int br = BZ_OK, rc = 0;

	memset(&s, 0, sizeof s);
	if (BZ2_bzDecompressInit(&s, 0, 0) != BZ_OK) {
		fputs("stevedore: out of memory\n", stderr);
		return 1;
	}
	s.next_in = (char *)ibuf;
	s.avail_in = (unsigned int)have;
	while (rc == 0) {
		if (s.avail_in == 0) {
			if ((rc = read_some(in, ibuf, FP_BZ_CHUNK, &have)) != 0)
				break;
			if (have == 0) {
				rc = refused("corrupt or truncated stream");
				break;
			}
			s.next_in = (char *)ibuf;
			s.avail_in = (unsigned int)have;
		}
		s.next_out = (char *)obuf;
		s.avail_out = sizeof obuf;
		br = BZ2_bzDecompress(&s);
		if (br == BZ_MEM_ERROR) {
			fputs("stevedore: out of memory\n", stderr);
			rc = 1;
		} else if (br != BZ_OK && br != BZ_STREAM_END)
			rc = refused("corrupt or truncated stream");
		else if ((rc = put_out(out, obuf, sizeof obuf - s.avail_out)) == 0 && br == BZ_STREAM_END) {
			rc = after_end(in, s.avail_in);
			break;
		}
	}
	BZ2_bzDecompressEnd(&s);
	return rc;
}

int
fp_decompress_stream(FILE *in, FILE *out)
{
	static unsigned char ibuf[FP_BZ_CHUNK];
	size_t have = 0, got;
	int rc;

	do {
		if ((rc = read_some(in, ibuf + have, 4 - have, &got)) != 0)
			return rc;
		have += got;
	} while (got > 0 && have < 4);
	switch (format_of(ibuf, have)) {
	case FP_FMT_GZIP:
		rc = gunzip_stream(in, out, ibuf, have);
		break;
	case FP_FMT_BZIP2:
		rc = bunzip2_stream(in, out, ibuf, have);
		break;
	case FP_FMT_PBZX:
		return refused("pbzx, not supported");
	default:
		return refused("not gzip or bzip2");
	}
	if (rc == 0 && fflush(out) != 0) {
		perror("stevedore: writing standard output");
		rc = 1;
	}
	return rc;
}
