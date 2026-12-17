"""Voice a few lines with Chatterbox, cloning the reference voice: sample.py reference.wav lines.json out_dir"""
import json, sys, time
import torch, torchaudio
from chatterbox.tts import ChatterboxTTS

ref, lines_path, out = sys.argv[1:4]
device = "mps" if torch.backends.mps.is_available() else "cpu"
_load = torch.load
torch.load = lambda *a, **k: _load(*a, **{**k, "map_location": torch.device(device)})  # weights were saved on CUDA
model = ChatterboxTTS.from_pretrained(device=device)
settings = {"default": dict(exaggeration=0.5, cfg_weight=0.5), "animated": dict(exaggeration=0.8, cfg_weight=0.3)}
for name, text in json.load(open(lines_path)).items():
    for label, kw in settings.items():
        t = time.time()
        wav = model.generate(text, audio_prompt_path=ref, **kw)
        torchaudio.save(f"{out}/{name}_{label}.wav", wav, model.sr)
        print(f"{name}_{label}: {wav.shape[-1] / model.sr:.1f}s audio in {time.time() - t:.1f}s", flush=True)
