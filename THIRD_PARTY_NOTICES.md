# Third-party notices

## Tendedero (the clothesline)

Ultra Mac's clothesline ports code from Tendedero, a free and open source Mac app.
Source: https://github.com/alejandrobujan/tendedero

Ported file: Sources/UltraMacCore/Clothesline/ClotheslineWatcher.swift (from Tendedero's ScreenshotWatcher.swift).

```
MIT License

Copyright (c) 2026 Alejandro Buján

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

---

Name and icon

The MIT License above covers the source code. It does not grant any rights
to the Tendedero name or the Tendedero icon, including the icon artwork drawn
by scripts/make-icon.swift and the images in the docs folder.

You may build and use the app as published, and you may refer to Tendedero
to say where your work comes from. Modified or redistributed versions must
use a different name and a different icon, and must not suggest that they
are Tendedero or are endorsed by its author.
```

---

## Dictation

- **FluidAudio** (https://github.com/FluidInference/FluidAudio), Apache License 2.0.
  Runs the local speech models and number normalisation.
- **Parakeet TDT 0.6B** v2 and v3, by NVIDIA, Core ML conversion by FluidInference,
  CC-BY-4.0. Downloaded when you choose it; not shipped with the app.
- **voxflow / Typeflow** (https://github.com/NachikethReddyY/voxflow), by the same
  author. Parts of the audio, cloud and insertion code are adapted from it.
- **Hex** (https://github.com/anomalyco/hex, MIT) also shaped the stop phrase, long
  cancel confirmation, media pausing and words-on-screen options; the code is our own.
- **Hex** (https://github.com/anomalyco/hex, MIT) and **FluidVoice**
  (https://github.com/altic-dev/FluidVoice, GPL-3.0) were studied for behaviour
  only. No source code or prompt text from either is included.
- **"S1-mini" by "Superwhisper"** (https://huggingface.co/superwhisper/s1-mini-GGUF),
  Apache License 2.0 with a naming term, derived from Qwen3-0.6B (Alibaba Cloud).
  Downloaded on request with its LICENSE and NOTICE; not shipped with the app.
- **llama.cpp** (https://github.com/ggml-org/llama.cpp), MIT. Build b10809, bundled
  as llama.framework.
- **LocalVQE** (https://github.com/localai-org/LocalVQE), Apache License 2.0, Core ML
  conversion by FluidInference. Downloaded when noise removal is used.
- **Silero VAD** (https://github.com/snakers4/silero-vad), MIT, Core ML conversion by
  FluidInference. Downloaded when silence filtering is used.
