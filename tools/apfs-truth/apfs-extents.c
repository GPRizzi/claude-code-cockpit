/* apfs-extents [-s NAME]... DIR...
 * Read-only walk of each DIR. Prints, for apfs-truth to add up:
 *   F root dev inode nlink allocated private cloneid refcnt compressed
 *   E deviceoffset length        (physical extents of the F line above)
 *   X denied_count               (directories or files that could not be read)
 * compressed is 1 for compressed and cloud-only files, which have no extents.
 */
#include <errno.h>
#include <fcntl.h>
#include <fts.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/stat.h>
#include <unistd.h>

static char *skip[256];
static int nskip;

static int skipped(const char *name) {
    for (int i = 0; i < nskip; i++)
        if (!strcmp(name, skip[i])) return 1;
    return 0;
}

/* private size, clone id and clone reference count, when the system reports them */
/* 0 when the system call failed */
static int clone_info(const char *path, uint64_t *priv, uint64_t *id, uint32_t *ref) {
    struct attrlist l = {0};
    struct __attribute__((aligned(4), packed)) {
        uint32_t len;
        attribute_set_t ret;
        char data[20];
    } b;
    l.bitmapcount = ATTR_BIT_MAP_COUNT;
    l.commonattr = ATTR_CMN_RETURNED_ATTRS;
    l.forkattr = ATTR_CMNEXT_PRIVATESIZE | ATTR_CMNEXT_CLONEID | ATTR_CMNEXT_CLONE_REFCNT;
    if (getattrlist(path, &l, &b, sizeof b, FSOPT_ATTR_CMN_EXTENDED | FSOPT_NOFOLLOW)) return 0;
    const char *p = b.data;
    if (b.ret.forkattr & ATTR_CMNEXT_PRIVATESIZE) { memcpy(priv, p, 8); p += 8; }
    if (b.ret.forkattr & ATTR_CMNEXT_CLONEID) { memcpy(id, p, 8); p += 8; }
    if (b.ret.forkattr & ATTR_CMNEXT_CLONE_REFCNT) memcpy(ref, p, 4);
    return 1;
}

/* 0 when the file could not be opened or mapped to the end */
static int extents(const char *path, off_t size) {
    int fd = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW);
    if (fd < 0) return 0;
    off_t end = (size + 4095) / 4096 * 4096, off = 0;
    int ok = 1;
    while (off < size) {
        off_t data = lseek(fd, off, SEEK_DATA);      /* jump over holes */
        if (data < 0) { ok = errno == ENXIO; break; }   /* ENXIO: only a hole is left */
        off = data;
        struct log2phys l = {0};
        l.l2p_contigbytes = end - off;
        l.l2p_devoffset = off;
        if (fcntl(fd, F_LOG2PHYS_EXT, &l) < 0 || l.l2p_contigbytes <= 0) { ok = 0; break; }
        if (l.l2p_devoffset > 0) printf("E\t%lld\t%lld\n", l.l2p_devoffset, l.l2p_contigbytes);
        off += l.l2p_contigbytes;
    }
    close(fd);
    return ok;
}

int main(int argc, char **argv) {
    int i = 1;
    long denied = 0;
    while (i + 1 < argc && !strcmp(argv[i], "-s")) {
        if (nskip < 256) skip[nskip++] = argv[i + 1];
        i += 2;
    }
    for (int root = 0; i < argc; i++, root++) {
        char *paths[] = {argv[i], 0};
        FTS *f = fts_open(paths, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, 0);
        if (!f) { perror(argv[i]); return 1; }
        FTSENT *e;
        while ((e = fts_read(f))) {
            if (e->fts_level > 0 && skipped(e->fts_name)) {
                if (e->fts_info == FTS_D) fts_set(f, e, FTS_SKIP);
                continue;
            }
            if (e->fts_info == FTS_DNR || e->fts_info == FTS_ERR || e->fts_info == FTS_NS) { denied++; continue; }
            if (e->fts_info != FTS_F) continue;
            struct stat *s = e->fts_statp;
            uint64_t alloc = (uint64_t)s->st_blocks * 512, priv = alloc, id = 0;
            uint32_t ref = 0;
            if (!alloc) continue;
            int known = clone_info(e->fts_accpath, &priv, &id, &ref);
            int packed = (s->st_flags & (UF_COMPRESSED | SF_DATALESS)) != 0;
            printf("F\t%d\t%d\t%llu\t%u\t%llu\t%llu\t%llu\t%u\t%d\n", root, (int)s->st_dev,
                   (unsigned long long)s->st_ino, (unsigned)s->st_nlink,
                   (unsigned long long)alloc, (unsigned long long)priv, (unsigned long long)id, ref, packed);
            int mapped = packed || extents(e->fts_accpath, s->st_size);
            if (!known || !mapped) denied++;      /* once per file */
        }
        fts_close(f);
    }
    printf("X\t%ld\n", denied);
    return ferror(stdout) || fflush(stdout) ? 1 : 0;
}
