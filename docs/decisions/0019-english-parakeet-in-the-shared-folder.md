# 0019. English Parakeet v2, in the folder that apps with FluidAudio share

- **Date:** 2026-12-22
- **Status:** accepted
- **Supersedes:** the model in `0001-stack.md`, Parakeet TDT v3, and its download, load and memory
  figures in `0002-live-chunk-length.md`. That includes its line that an unload gives the memory back to
  "58 MB within 0.1 s of `cleanup()`, and no growth over three rounds". The chunk length of 0002 stays,
  and so does the rest of both records.

## Context

The maintainer decided that English is enough for now. Parakeet TDT v2 knows only English, and v3 knows
25 European languages. Other apps with FluidAudio keep v2 in
`~/Library/Application Support/FluidAudio/Models`, so Keetra can skip its own download when one of them
already has it.

Both models were measured on 2026-12-22 with FluidAudio 0.18.7, on the Mac, the clips and the windows of
0002. The new v3 figures are close to that record's, so the two can be compared.

Eight people reading, 6,140 words, with the audio read faster than real time. That doesn't change the
words. A lost passage is a gap of four words or more:

| Chunk (before + after) | v2: word error rate | Lost passages, longest | v3: word error rate | Lost passages, longest |
|---|---|---|---|---|
| 1 s (12 + 2) | 3.29% | 0 | 5.65% | 1, 8 words |
| 2 s (11 + 2) | 2.79% | 0 | 4.67% | 1, 16 words |
| 3 s (10 + 2) | 2.67% | 0 | 4.23% | 3, 8 words |
| 5 s (8 + 2) | 2.48% | 0 | 4.80% | 9, 40 words |
| 8 s (5 + 2) | 2.52% | 0 | 4.04% | 5, 25 words |
| 11 s (2 + 2) | 2.96% | 1, 21 words | 7.77% | 16, 58 words |
| Whole recording | 2.43% | 0 | 2.88% | 0 |

Chapter 5338/284437 at real speed, one run at a time. The load is the Mac's one-minute load average when
the run started and ended:

| Chunk | Model | Delay, median | Delay, 95th percentile | Word error rate | Peak memory | Load |
|---|---|---|---|---|---|---|
| 2 s | v2 | 1.21 s | 2.25 s | 3.68% | 547 MB | 2.1, 2.8 |
| 2 s | v3 | 1.31 s | 2.98 s | 4.68% | 534 MB | 2.8, 4.5 |
| 3 s | v2 | 1.67 s | 3.17 s | 3.68% | 547 MB | 3.3, 3.3 |
| 3 s | v3 | 1.75 s | 4.87 s | 4.52% | 534 MB | 3.3, 2.1 |
| Whole recording | v2 | none: 0.53 s in all | | 2.34% | 579 MB | 3.2, 3.2 |
| Whole recording | v3 | none: 0.58 s in all | | 3.51% | 576 MB | 3.2, 3.3 |

On the 89 s of made speech, 3 s chunks had a median delay of 1.73 s with v2 and 1.72 s with v3.

The model:

- The download is 464 MB.
- macOS needs 16 to 21 s to prepare the model for the Neural Engine. It does that for each app, also when
  another app has used the same files. After that, a load takes about 0.4 s. A model that is moved is
  prepared again: 17 s at the first path, 19 s at the second.
- Unloading gives the memory back, but not to one fixed figure. Over twelve rounds with v2, the process
  held 560 to 585 MB with the model and 64 to 90 MB within 0.1 s of `cleanup()`, against 16 MB before the
  first load. The figure goes up and down and doesn't grow. v3 gave 34 to 102 MB in the same run.

## Decision

**Parakeet TDT v2 serves the live text and the final pass.** Live text keeps its 3 s chunks, with 10 s of
audio before and 2 s after.

**A download goes to `FluidAudio/Models/parakeet-tdt-0.6b-v2`,** where FluidAudio itself looks. When it
can't be moved there, because the folder is read-only or on another disk, Keetra uses it from
`Keetra/Models`.

**A model with FluidAudio's older folder name is copied to `Keetra/Models` and used there.** FluidAudio
before 0.14 named the folder `parakeet-tdt-0.6b-v2-coreml`, and apps with such a version still do. On APFS
the copy takes no space. The copy holds the files behind any links, so a later download can't write through
one into the other app's folder. It isn't shared under the new name, because only a load shows whether it
is damaged.

**A model in `Keetra/Models` that doesn't load is deleted.** FluidAudio's download skips a file that has the
published size, so it would keep a damaged one.

**Keetra never changes a model there that it can't replace with a whole one.** FluidAudio's own `load`
deletes a model that doesn't load and downloads it again. When that download fails too, such as on a full
disk, the other apps have lost their model. So Keetra reads the shared folder with `loadLocal`, which
deletes nothing. It downloads into `Keetra/Models`, where a download that was cut off goes on later, and
moves the finished folder into place in one step, before the first load.

**The user default `parakeetV2Prepared` is set after the first load that succeeds.** Until then, Keetra
loads a model on disk at launch and shows that it is being prepared. Before, a model on disk was always
one that Keetra had prepared, except on a first launch.

Rejected:

- **2 s chunks:** 0.5 s sooner at the median, with slightly more errors and half again as many decodes.
  Still the choice to take if 3 s feels slow.
- **5 s chunks:** 0.2 points fewer errors, for text that comes about a second later.
- **Reading the folder with the older name where it is:** FluidAudio can check that a model is complete
  only under the new name, and Core ML can crash on an incomplete one.
- **A link from the new name to the older one:** a later repair would go through it into the other app's
  folder.
- **Sharing the older copy under the new name once it has loaded:** the move would make macOS prepare it a
  second time.

## Consequences

- Keetra transcribes English only. Other languages need v3 or another model, and a language picker.
- A new person whose Mac already has v2 waits about 20 s for macOS instead of for a download.
- An update from 0.1.1 or earlier downloads v2 once, unless it is there. The v3 copy in `Keetra/Models`
  isn't used any more, and stays until the person deletes it.
- Another app can delete or replace the shared model. Keetra downloads it again at the next load.
- A quit while the older copy is being copied, on a disk that can't clone files, can leave part of it. Keetra
  then downloads the rest, although the older copy is whole.
- Not measured: what 0002 lists as not measured, and the delays of 5 s and 11 s chunks with v2.
- Before taking a new FluidAudio version, run `make bench` as 0002 describes, on chapter 5338/284437, and
  compare it with the tables here. Check too that it still names the folder the same.
