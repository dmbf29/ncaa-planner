"""Voice a batch of lines with Chatterbox, cloning a reference voice, and check each take with Whisper.

    tools/chatterbox/venv/bin/python tools/chatterbox/voice.py reference.wav jobs.json

jobs.json: [{"path": "voice/clip00.wav", "text": "...", "style": "call"}, ...]. Lines whose path already exists are
skipped. Each take is transcribed (mlx-whisper) and every name and number in the text must be heard in it (names fuzzy, so
"Merkelinger" passes for Merklinger, but "Mevis" doesn't; numbers as numbers, "26" for twenty-six); a take that misses one is voiced again, up to TRIES times,
keeping the take that missed the fewest. Prints one JSON line per job: {"path", "seconds", "tries", "missing"}.
"""
import difflib
import json
import os
import re
import sys
import time

import torch
import torchaudio

TRIES = 3
STYLES = {  # Chatterbox's knobs: exaggeration (emotion), cfg_weight (lower = faster, looser pacing)
    "call": dict(exaggeration=0.8, cfg_weight=0.3),
    "setup": dict(exaggeration=0.5, cfg_weight=0.5),
    "card": dict(exaggeration=0.6, cfg_weight=0.45),
}
WHISPER = "mlx-community/whisper-large-v3-turbo"
COMMON = set("""the a an and but or so it it's its they their he his she we what that this there here then now just
first second third fourth final tied under over up down early late opening to start into from on at in of for with
no yes all every both still down back right left big huge oh wow meanwhile time half quarter game drive ball touchdown
field goal""".split())


UNITS = {w: i for i, w in enumerate("""zero one two three four five six seven eight nine ten eleven twelve thirteen
fourteen fifteen sixteen seventeen eighteen nineteen""".split())}
TENS = {"twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90}


def tokens(text):
    return re.findall(r"[a-z0-9']+", text.lower().replace("-", " "))


def numbers(text):
    """Every number said, as ints: "twenty-six" and "26" are both 26, "14-7" is 14 and 7, "8th" is 8."""
    out, toks, i = [], tokens(text), 0
    while i < len(toks):
        t = re.sub(r"(st|nd|rd|th)$", "", toks[i]) if re.match(r"^\d+(st|nd|rd|th)$", toks[i]) else toks[i]
        if t.isdigit() and len(t) == 4 and not t.startswith(("19", "20")):
            out += [int(t[:2]), int(t[2:])]  # Whisper runs a score together: "up 1720" for seventeen-twenty
        elif t.isdigit() and len(t) == 4:
            out += [int(t), int(t[:2]), int(t[2:])]  # "2017" may be a year or "twenty, seventeen"
        elif t.isdigit():
            out.append(int(t))
        elif t in TENS:
            value = TENS[t]
            if i + 1 < len(toks) and toks[i + 1] in UNITS and 0 < UNITS[toks[i + 1]] < 10:
                value += UNITS[toks[i + 1]]
                i += 1
            out.append(value)
        elif t in UNITS:
            out.append(UNITS[t])
        i += 1
    return out


def names(text):
    """The names a take can't get wrong, as whole names: runs of capitalised words, except common sentence starters."""
    out = []
    for sentence in re.split(r"[.!?—–,;:]+", text):
        run = []
        for i, token in enumerate(re.findall(r"[A-Za-z'][A-Za-z'\-]*", sentence)):
            low = token.lower().strip("'")
            first = low.split("-")[0]
            number_word = first in UNITS or first in TENS  # "Twenty-six", "Seventeen-yard"
            suffix = low in ("third", "jr", "sr", "ii", "iii", "iv")  # "Alex Moore the Third" is heard as "III"
            proper = token[:1].isupper() and len(token) > 1 and not number_word and not suffix and (i > 0 or low not in COMMON)
            if proper:
                run.append(low.replace("-", ""))
            elif run:
                out.append(run)
                run = []
        if run:
            out.append(run)
    return out


def heard_as(name, heard):
    """True when the name (a list of words) was heard: each word, or the whole name run together ("deesearcy" for
    "DeSearcy"), close enough to a word or two adjacent words of the transcript."""
    said = tokens(heard)
    candidates = said + [a + b for a, b in zip(said, said[1:])]
    close = lambda w: any(w == c or difflib.SequenceMatcher(None, w, c).ratio() >= 0.7 for c in candidates)
    return close("".join(name)) or all(close(w) for w in name if len(w) > 2)


def missing(text, heard):
    out = [" ".join(name) for name in names(text) if not heard_as(name, heard)]
    said = numbers(heard)
    out += [str(n) for n in numbers(text) if n not in said]
    return out


def free_memory():
    """A long batch otherwise runs the Mac's GPU memory out (seen at ~40 lines): Chatterbox and Whisper share it."""
    import gc

    gc.collect()
    if torch.backends.mps.is_available():
        torch.mps.empty_cache()
    try:
        import mlx.core as mx

        mx.clear_cache()
    except Exception:
        pass


def main(ref, jobs_path):
    import mlx.core as mx
    import mlx_whisper
    from chatterbox.tts import ChatterboxTTS

    mx.set_cache_limit(512 * 1024 * 1024)

    device = "mps" if torch.backends.mps.is_available() else "cpu"
    load = torch.load
    torch.load = lambda *a, **k: load(*a, **{**k, "map_location": torch.device(device)})  # weights were saved on CUDA
    model = ChatterboxTTS.from_pretrained(device=device)
    model.prepare_conditionals(ref)

    for job in json.load(open(jobs_path)):
        if os.path.exists(job["path"]) or not job["text"].strip():
            continue
        started = time.time()
        best = None
        for attempt in range(1, TRIES + 1):
            with torch.inference_mode():
                wav = model.generate(job["text"], **STYLES.get(job.get("style"), STYLES["setup"]))
            tmp = job["path"] + f".take{attempt}.wav"
            torchaudio.save(tmp, wav, model.sr)
            # from memory, not the file: given a path, Whisper forks ffmpeg to read it, and forking this process
            # (Torch + MLX loaded) trips a macOS malloc bug that crashes the child ("Python quit unexpectedly")
            audio = torchaudio.functional.resample(wav, model.sr, 16000)[0].cpu().numpy()
            # Chatterbox's working memory goes back before Whisper runs: the two together took 26 GB and swapped, and a
            # check that takes a second took three minutes
            free_memory()
            heard = mlx_whisper.transcribe(audio, path_or_hf_repo=WHISPER, language="en")["text"]
            miss = missing(job["text"], heard)
            if len(tokens(heard)) > 2 * len(tokens(job["text"])) + 2:  # it sometimes rambles on after a very short line
                miss.append("(extra words)")
            if best is None or len(miss) < len(best[1]):
                if best:
                    os.remove(best[0])
                best = (tmp, miss, heard)
            else:
                os.remove(tmp)
            del wav
            free_memory()
            if not miss:
                break
        os.replace(best[0], job["path"])
        print(json.dumps({"path": job["path"], "seconds": round(time.time() - started, 1), "tries": attempt,
                          "missing": best[1], "heard": best[2].strip() if best[1] else None}), flush=True)


if __name__ == "__main__":
    main(*sys.argv[1:3])
