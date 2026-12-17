# AI Model Runtime Evaluation & Benchmarks — Study Mastery

**Date:** 2026-12-17  
**Target Devices:** Android smartphones (`2 GB`, `3 GB`, `4+ GB` RAM, `arm64-v8a`)

---

## 1. Runtime Architecture Comparison (`LiteRT-LM` vs `llama.cpp`)

| Criterion | `llama.cpp` (GGUF) | `LiteRT-LM` (.task / MediaPipe GenAI) |
|---|---|---|
| Format Coverage | Broadest GGUF coverage (`Qwen 2.5`, `LFM2`, micro models) | Strong for Google open models (`Gemma 3 1B`, `FunctionGemma`) |
| Quantization Flexibility | Fine-grained `Q4_0`, `Q4_K_M`, `Q5_K_M`, `Q8_0` | Pre-packaged `INT4` / `FP16` tasks |
| NDK Integration | Pure C/C++ + JNI/FFI | Android AAR / Google AI Edge SDK |
| Memory Control | Explicit `n_ctx` & mmap control (critical for 3 GB phones) | Delegate-managed buffers (GPU/CPU) |
| Recommendation | **Primary candidate for 3–4 GB broad GGUF support** | **Secondary/paired adapter for Gemma 3 & FunctionGemma tasks** |

`LocalRuntimeAdapter` in [local_runtime_manager.dart](file:///home/prakash/main/studyapp/apps/client/lib/core/models/local_runtime_manager.dart) unifies both runtimes behind a single interface and enforces single-large-model residency plus OS memory-pressure unloading.

---

## 2. Candidate Model Matrix & 2–4 GB RAM Gating

| Model ID | Format / Quantization | Weight Size | Est. Peak RAM | Min Device RAM | License | Suitability |
|---|---|---|---|---|---|---|
| `bge-micro-v2-embed-q8` | Embeddings (`INT8`) | 24 MB | 90 MB | 1,536 MB | MIT | Safe for `2 GB+` phones |
| `offline-ocr-latin-pack` | OCR (`FP16/INT8`) | 18 MB | 120 MB | 1,536 MB | Apache-2.0 | Safe for `2 GB+` phones |
| `lfm2-350m-study-q4` | `llama.cpp` (`Q4_0`) | 245 MB | 680 MB | 3,072 MB | LFM Open License v1.0 | `3 GB` guarded (`<= 768` ctx) |
| `qwen2.5-0.5b-instruct-q4` | `llama.cpp` (`Q4_K_M`) | 398 MB | 900 MB | 3,072 MB | Apache-2.0 | `3 GB` guarded / `4 GB` optimal |
| `functiongemma-270m-tool` | `LiteRT-LM` (`INT4`) | 210 MB | 520 MB | 3,072 MB | Gemma Terms | Experimental tool routing |
| `gemma-3-1b-it-q4` | `LiteRT-LM` (`INT4`) | 680 MB | 1,450 MB | 4,096 MB | Gemma Terms | Blocked `< 4 GB`; recommended `4 GB+` |

---

## 3. Honest Device Measurement Status

- **Verified in Automated Suite:** Device RAM gating (`2 GB` blocking LLM activation), single-model memory manager eviction, memory-pressure unload (`didHaveMemoryPressure`), SHA-256 verification & corrupt download removal, HTTP `Range` pause/resume, atomic installation under `LearningOS_Data/Models/`, and zero impact on study data during uninstall.
- **Pending Real Physical Device Testing:** Real-world Android tokens/sec, cold-start mmap load latency, thermal throttling, and battery draw on physical `2 GB` / `3 GB` / `4 GB` Android hardware are **not fabricated** and remain to be measured on physical target handsets when native `.so`/`.aar` model binaries are downloaded.
