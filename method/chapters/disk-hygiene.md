# Disk hygiene

Agents create working copies, build outputs, temporary folders and logs, and rarely remove them. A full disk stops every session at once.

1. **Ask before copying.** To read another branch use `git show` or `git diff`. A second working copy is for writing, one at a time per project.
2. **Do not duplicate heavy assets.** Read them from the original. If you need a writable copy on APFS, `cp -c` makes a clone that takes no space until it changes.
3. **Keep the last good build.** For the others a commit hash and checksum in the report are enough.
4. **Keep results, not raw output:** the table, the verdict, two or three images.
5. **Give every log a size limit.** A loop with an error and no pause fills a disk.
6. **Closing a working copy:** commit what matters, list the ignored files you still need, then remove it.
7. **Whoever produces it removes it,** only inside their own project. When in doubt, archive or ask.

Before deleting to make space, measure with `tools/apfs-truth`: with clones, the folder that looks biggest may free nothing.
