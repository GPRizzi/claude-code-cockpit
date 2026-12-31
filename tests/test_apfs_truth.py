import hashlib, json, os, shutil, subprocess, sys, tempfile, unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parent.parent / "tools" / "apfs-truth" / "apfs-truth"
MB = 1024 * 1024


@unittest.skipUnless(sys.platform == "darwin", "APFS only")
class ApfsTruth(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        for d in ("orig", "clone", "copy"):
            (self.tmp / d).mkdir()
        (self.tmp / "orig" / "big").write_bytes(os.urandom(8 * MB))

    def cp(self, *args):
        os.sync()                      # blocks must be allocated before they can be mapped
        subprocess.run(["cp", *args], check=True, cwd=self.tmp)
        os.sync()

    def run_tool(self, *args):
        r = subprocess.run([sys.executable, str(TOOL), "--json", *args], capture_output=True, text=True, cwd=self.tmp)
        self.assertEqual(r.returncode, 0, r.stderr)
        out = json.loads(r.stdout)
        return {f["path"]: (f["physical"], f["freed"], f["shared"]) for f in out["folders"]}, out["total"]

    def near(self, got, *want_mb):
        for g, w in zip(got, want_mb):
            self.assertAlmostEqual(g / MB, w, delta=0.1, msg=str([x / MB for x in got]))

    def test_original_clone_and_real_copy(self):
        self.cp("-c", "orig/big", "clone/big")
        (self.tmp / "copy" / "big").write_bytes((self.tmp / "orig" / "big").read_bytes())   # a real copy
        os.sync()
        rows, total = self.run_tool("orig", "clone", "copy")
        self.near(rows["orig"], 8, 0, 8)
        self.near(rows["clone"], 8, 0, 8)
        self.near(rows["copy"], 8, 8, 0)
        self.near([total["apparent"], total["physical"]], 24, 16)

    def test_clone_outside_the_scan_is_not_counted_as_freed(self):
        self.cp("-c", "orig/big", "clone/big")
        rows, _ = self.run_tool("orig")
        self.near(rows["orig"], 8, 0, 8)

    def test_clone_inside_the_same_folder_is_freed_once(self):
        self.cp("-c", "orig/big", "orig/twin")
        rows, total = self.run_tool("orig")
        self.near(rows["orig"], 8, 8, 0)
        self.near([total["apparent"]], 16)

    def test_partly_rewritten_clone(self):
        self.cp("-c", "orig/big", "clone/big")
        with open(self.tmp / "clone" / "big", "r+b") as f:
            f.write(os.urandom(2 * MB))
        os.sync()
        rows, _ = self.run_tool("clone")
        self.near(rows["clone"], 8, 2, 6)

    def test_hard_link_in_the_same_folder_counts_once(self):
        os.link(self.tmp / "orig" / "big", self.tmp / "orig" / "link")
        os.sync()
        r = subprocess.run([sys.executable, str(TOOL), "--json", "orig"], capture_output=True, text=True, cwd=self.tmp)
        f = json.loads(r.stdout)["folders"][0]
        self.near([f["apparent"], f["physical"], f["freed"]], 8, 8, 8)

    def test_hard_link_outside_and_skip(self):
        os.link(self.tmp / "orig" / "big", self.tmp / "copy" / "link")
        os.sync()
        rows, _ = self.run_tool("orig")
        self.near(rows["orig"], 8, 0, 8)
        rows, _ = self.run_tool("--skip", "big", "orig")
        self.near(rows["orig"], 0, 0, 0)

    def tool(self, *args):
        return subprocess.run([sys.executable, str(TOOL), *args], capture_output=True, text=True, cwd=self.tmp)

    def test_refcount_sees_a_third_clone_outside(self):
        self.cp("-c", "orig/big", "orig/twin")
        self.cp("-c", "orig/big", "clone/big")
        rows, _ = self.run_tool("orig")
        self.near(rows["orig"], 8, 0, 8)

    @unittest.skipIf(os.geteuid() == 0, "root reads everything")
    def test_unreadable_file_and_folder_give_exit_2(self):
        for target in (self.tmp / "orig" / "big", self.tmp / "orig"):
            mode = target.stat().st_mode
            os.chmod(target, 0)
            try:
                r = self.tool("orig")
            finally:
                os.chmod(target, mode)
            self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
            self.assertIn("could not be read", r.stderr)

    def test_compressed_files_are_kept_apart(self):
        (self.tmp / "text").write_text("the same line again and again\n" * 200000)
        subprocess.run(["ditto", "--noclone", "--hfsCompression", "text", "clone/z"], check=True, cwd=self.tmp)
        if not (self.tmp / "clone" / "z").stat().st_flags & 0x20:
            self.skipTest("the file system did not compress")
        self.cp("-c", "clone/z", "clone/z2")
        one = (self.tmp / "clone" / "z").stat().st_blocks * 512
        r = self.tool("--json", "clone")
        out = json.loads(r.stdout)
        row = out["folders"][0]
        self.assertEqual((row["compressed"], row["physical"], row["freed"], row["shared"]), (2 * one, 0, 0, 0))
        self.assertEqual(out["total"]["compressed"], 2 * one)
        self.assertIn("compressed", self.tool("clone").stdout)

    def test_same_folder_in_another_case_is_an_overlap(self):
        if not (self.tmp / "ORIG").is_dir():
            self.skipTest("case sensitive volume")
        (self.tmp / "orig" / "sub").mkdir()
        for pair in (("orig", "ORIG"), ("ORIG", "orig/sub")):
            r = self.tool(*pair)
            self.assertEqual(r.returncode, 2, str(pair) + r.stdout)
            self.assertIn("overlap", r.stderr)

    def test_reader_cache_follows_the_content_and_is_private(self):
        tool = self.tmp / "tool"
        shutil.copytree(TOOL.parent, tool)
        cache = self.tmp / "cache" / "apfs-truth"
        cache.mkdir(parents=True, mode=0o755)
        src = tool / "apfs-extents.c"
        stamp = src.stat()

        def scan():
            r = subprocess.run([sys.executable, str(tool / "apfs-truth"), str(self.tmp / "orig")], capture_output=True, text=True,
                               env=dict(os.environ, XDG_CACHE_HOME=str(self.tmp / "cache")))
            self.assertEqual(r.returncode, 0, r.stderr)
        scan()
        with src.open("a") as f:
            f.write("/* changed */\n")
        os.utime(src, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))       # same date, other content
        scan()
        self.assertEqual(len(list(cache.iterdir())), 2)
        self.assertIn(hashlib.sha256(src.read_bytes()).hexdigest(), " ".join(p.name for p in cache.iterdir()))
        self.assertEqual(cache.stat().st_mode & 0o777, 0o700)

    def test_overlapping_folders_are_refused(self):
        r = subprocess.run([sys.executable, str(TOOL), str(self.tmp), str(self.tmp / "orig")], capture_output=True, text=True)
        self.assertEqual(r.returncode, 2)
        self.assertIn("overlap", r.stderr)


# Makes one system call of the reader fail, to check that the failure is counted.
FAULTS = r"""
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <sys/attr.h>
#include <unistd.h>
static int on(const char *n) { const char *f = getenv("FAULT"); return f && !strcmp(f, n); }
static int my_fcntl(int fd, int cmd, ...) {
    va_list a; va_start(a, cmd); void *p = va_arg(a, void *); va_end(a);
    if (cmd == F_LOG2PHYS_EXT && on("fcntl")) { errno = EIO; return -1; }
    return fcntl(fd, cmd, p);
}
static off_t my_lseek(int fd, off_t o, int w) {
    if (w == SEEK_DATA && on("lseek")) { errno = EIO; return -1; }
    if (w == SEEK_DATA && on("end")) { errno = ENXIO; return -1; }
    return lseek(fd, o, w);
}
static int my_getattrlist(const char *p, void *l, void *b, size_t n, unsigned int o) {
    if (on("getattrlist")) { errno = EIO; return -1; }
    return getattrlist(p, l, b, n, o);
}
#define SWAP(n) __attribute__((used, section("__DATA,__interpose"))) static struct { const void *a, *b; } \
    swap_##n = {(const void *)my_##n, (const void *)n};
SWAP(fcntl) SWAP(lseek) SWAP(getattrlist)
"""


@unittest.skipUnless(sys.platform == "darwin", "APFS only")
class ReaderErrors(unittest.TestCase):
    def test_failed_system_calls_are_counted(self):
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            (d / "faults.c").write_text(FAULTS)
            (d / "data").mkdir()
            (d / "data" / "f").write_bytes(os.urandom(MB))
            os.sync()
            subprocess.run(["cc", "-dynamiclib", "-o", d / "faults.dylib", d / "faults.c"], check=True)
            subprocess.run(["cc", "-o", d / "reader", TOOL.parent / "apfs-extents.c"], check=True)
            for fault, want in (("", 0), ("end", 0), ("getattrlist", 1), ("lseek", 1), ("fcntl", 1)):
                env = dict(os.environ, DYLD_INSERT_LIBRARIES=str(d / "faults.dylib"), FAULT=fault)
                r = subprocess.run([d / "reader", d / "data"], env=env, capture_output=True, text=True, timeout=30)
                self.assertEqual(r.stdout.splitlines()[-1], f"X\t{want}", fault)


if __name__ == "__main__":
    unittest.main()
