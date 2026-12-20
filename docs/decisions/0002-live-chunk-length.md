# 0002. Live text uses 3-second chunks from Parakeet v3

- **Date:** 2026-12-20
- **Status:** accepted

## Context

`0001-stack.md` chose one model, Parakeet TDT v3 through FluidAudio, for both the live chunks and
the final pass, and left the delay and accuracy of the chunks unverified. `make bench` measures
them. FluidAudio's `SlidingWindowAsrManager` decodes a window of at most 15 s: the new chunk, some
audio before it, and some after it.

Measured with FluidAudio 0.18.7 and its default v3 encoder on an Apple M3 with 16 GB, macOS 27.2.1.

`make bench`, 89 s of speech made with `say`, played at real speed:

| Chunk (before + after) | Delay, median | Delay, 95th percentile | Word error rate | Peak memory |
|---|---|---|---|---|
| 2 s (11 + 2) | 1.18 s | 2.18 s | 0.65% | 527 MB |
| 3 s (10 + 2) | 1.59 s | 3.09 s | 0.00% | 527 MB |
| 5 s (8 + 2) | 2.58 s | 5.07 s | 0.00% | 527 MB |
| 11 s (2 + 2), FluidAudio's default | 5.61 s | 10.89 s | 0.32% | 527 MB |
| Whole recording | none: 0.37 s in all | | 0.00% | 569 MB |

Made speech is too easy to tell the lengths apart. So the same windows also ran over eight people
reading, one chapter each from Mini LibriSpeech (`dev-clean-2`, CC BY 4.0), 6,140 words in all. A
lost passage is a gap of four words or more.

| Chunk (before + after) | Word error rate | Lost passages | Longest |
|---|---|---|---|
| 1 s (12 + 2) | 5.54% | 1 | 8 words |
| 2 s (11 + 2) | 4.64% | 1 | 16 words |
| 3 s (10 + 2) | 4.30% | 3 | 8 words |
| 5 s (8 + 2) | 4.82% | 9 | 40 words |
| 8 s (5 + 2) | 4.07% | 5 | 25 words |
| 11 s (2 + 2) | 7.75% | 16 | 58 words |
| Whole recording | 2.88% | 0 | none |

The chapters, as reader/chapter: 84/121550, 777/126732, 2428/83699, 3000/15664, 3536/23268,
3576/138058, 3752/4944 and 5338/284437. Long ones stop after the sentence that passes 800 words.

A temporary version of the benchmark made the second table. It fed the audio faster than real time,
which changes the delay but not the windows. `make bench` on chapter 5338/284437, at real speed,
gave the same error rates as that version:

| Chapter 5338/284437 | Delay, median | Delay, 95th percentile | Word error rate |
|---|---|---|---|
| 2 s | 1.20 s | 2.88 s | 4.68% |
| 3 s | 1.60 s | 4.71 s | 4.85% |
| 5 s | 2.63 s | 7.43 s | 5.69% |
| 11 s | 5.13 s | 10.84 s | 11.04% |
| Whole recording | | | 3.51% |

The model:

- The download is 483 MB.
- It loads from disk in 0.1 to 0.3 s, also the first time after a download. macOS needs 17 to 19 s
  to prepare the model for the Neural Engine, but FluidAudio's `AsrModels.download` does that as its
  last step. A copy of the files at a new path needs it again.
- Unloading gives the memory back: 561 MB loaded, 58 MB within 0.1 s of `cleanup()`, and no growth
  over three rounds. macOS keeps the model's 439 MB as a cache that it can reclaim and doesn't
  charge to the app.

## Decision

One model serves both. Live text uses 3 s chunks with 10 s of audio before and 2 s after:
`SlidingWindowAsrConfig(chunkSeconds: 3, leftContextSeconds: 10, rightContextSeconds: 2)`. The
final pass transcribes the whole recording with `AsrManager` and replaces the chunks.

Rejected:

- **2 s chunks:** 0.4 s sooner at the median, with slightly more errors and half again as many
  decodes. The choice to take if 3 s feels slow in the HUD.
- **5 s and longer:** later text and more or longer lost passages. 8 s has the lowest error rate of
  the chunks, but its text would come far later.
- **FluidAudio's default of 11 s:** the slowest and the least accurate.

## Consequences

- The first text appears 5 s into a recording, because a window needs its chunk and the 2 s after
  it. A shorter recording gets its text only when it stops.
- Live text makes about half again as many errors as the final pass, and can lose a few words. The
  final pass isn't optional.
- A window can correct words that the one before it showed. The HUD must show the manager's
  `confirmedTranscript` and `volatileTranscript`, not join the text of each update.
- The download step ends 17 to 19 s after the last byte arrives, because it includes the
  preparation. macOS keeps the result in the app's folder in `~/Library/Caches`, one per macOS
  build. Clearing that folder or moving the model's files brings the wait back at the next load.
  Until the load ends, a recording is a pending transcript.
- FluidAudio contacts two hosts, both only to download a model: `huggingface.co`, for the file list
  and small files, and `us.aws.cdn.hf.co`, where Hugging Face redirects the large ones. Hugging Face
  picks the second and can change it. The environment variables `REGISTRY_URL` and
  `MODEL_REGISTRY_URL` replace the first. `make bench` measures with the network denied.
- Not measured: spontaneous or noisy speech, a real microphone, other Macs, battery use, and
  FluidAudio's larger `int8V2` encoder, which it offers for text errors at some window sizes.
- Before taking a new FluidAudio version, run `make bench` on chapter 5338/284437 and compare it with
  the table above. The made speech is too easy to show lost passages. Get `dev-clean-2.tar.gz` from
  <https://www.openslr.org/31/>, then, in the chapter's folder:

  ```sh
  printf "file '%s'\n" *.flac > list.txt
  ffmpeg -f concat -i list.txt -ar 16000 -ac 1 5338.wav
  cut -d ' ' -f 2- *.trans.txt > 5338.txt
  ```

  and, in this repository, `make bench AUDIO=<path>/5338.wav SCRIPT=<path>/5338.txt`.
