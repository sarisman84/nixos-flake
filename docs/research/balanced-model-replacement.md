# Research: balanced-path replacement candidates for the A3B default

Question: which models newer than `Qwen3-30B-A3B-Instruct-2507` (2025-07) improve on the
default's speed/correctness/resource trifecta for local agentic coding? Hardware: RTX 5090
32 GB, stock llama.cpp (nixos-unstable, v0.5.x), GGUF, `gpuLayers: -1`, `--flash-attn on`,
output 16384, target ctx 131072, KV q4_0. Date: 2026-10-04. All claims verified against
primary sources (HF model cards, config.json, GGUF file lists, llama.cpp PRs).

## 1. Budget (from `docs/llm-agent/tuning.md` T2)

```
VRAM = weights + KV + compute (~1.5 GB) + CUDA ctx (~0.7 GB)
KV   = 2 x layers x kv_heads x head_dim x ctx x bytes_per_element   (q4_0 ~ 0.5 B/element)
```

Current default for reference: `unsloth/Qwen3-30B-A3B-Instruct-2507-GGUF:UD-Q4_K_XL`
(~18.0 GB weights, 48 layers / 4 KV heads -> 3.2 GB KV @131k) = ~23.4 GB total, ~8.6 GB
headroom.

## 2. Ranked candidates

| # | hfRef | Weights | Arch / KV @131k q4_0 | Total @131k | Native ctx | SWE-bench Ver. | TermBench 2.0 |
|---|---|---|---|---|---|---|---|
| 1 (recommended) | `unsloth/Qwen3.6-35B-A3B-GGUF:UD-Q4_K_XL` | 22.36 GB | hybrid MoE, 3B active; 10 full-attn layers (2 KV x 256) + 30 DeltaNet (fixed state) -> ~1.0 GB | ~25.6 GB, ~6.4 GB headroom | 262,144 | **73.4** | **51.5** |
| 2 | `unsloth/GLM-4.7-Flash-GGUF:UD-Q4_K_XL` | 17.52 GB | deepseek2-MLA MoE, ~3B active; 47 layers x (512+64) latent -> ~1.8 GB | ~21.5 GB, ~10.5 GB headroom | 202,752 | 59.2 | — |
| 3 | `unsloth/Devstral-Small-2-24B-Instruct-2512-GGUF:UD-Q4_K_XL` | 14.51 GB | ministral3 dense 24B; 40 layers / 8 KV x 128 -> ~5.4 GB | ~22.1 GB, ~9.9 GB headroom | 393,216 (card: 256k) | **68.0** | 22.5 |

All three: documented tool/function calling, Apache-2.0 or MIT, stock-llama.cpp GGUFs,
released after 2025-07.

### #1 Qwen3.6-35B-A3B (Qwen, April 2026, Apache-2.0) — recommended

- 35B total / 3B active; 40 layers, 256 experts (8 routed + 1 shared); MTP heads
  (separate `unsloth/Qwen3.6-35B-A3B-MTP-GGUF`); multimodal (mmproj optional).
  Source: https://huggingface.co/Qwen/Qwen3.6-35B-A3B
- Vendor card: "Qwen3.6 prioritizes stability and real-world utility" — a direct answer
  to the current default's instability complaint. SWE-bench Verified 73.4 (vs
  Qwen3.5-35B-A3B 70.0), Terminal-Bench 2.0 51.5 (vs 40.5), LCB v6 80.4, AIME26 92.7,
  MCPMark 37.0 — best-in-class for a 3B-active model. Same card: Gemma4-26B-A4B scores
  17.4 on SWE-bench Verified.
- Tool calling: first-party `--tool-call-parser qwen3_coder`; unsloth's GGUF template
  carries "developer role + tool-calling" fixes for OpenCode/Codex.
- Stock llama.cpp: unsloth README's own quickstart is stock `llama-server -hf
  unsloth/Qwen3.6-35B-A3B-GGUF:…` (ggerganov releases); GGUF arch `qwen35moe`, ctx
  262144. Source: https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF
- Caveat: `qwen35moe` is a new hybrid-attention arch — verify the current nixos-unstable
  llama.cpp builds it (issue #19864 "qwen35/qwen35moe graph split" was reported, then
  closed). Also a known llama.cpp issue exists for the sibling `qwen35` graph.
- Quants that fit @131k q4_0: `UD-Q3_K_XL` 16.85 GB (~20.0 GB total, 12 GB headroom),
  `UD-Q4_K_XL` 22.36 GB (~25.6 GB total, 6.4 GB), `UD-Q5_K_XL` 26.59 GB (~29.8 GB total,
  ~2 GB — fragile). `UD-Q6_K` 29.3 GB does not fit.
- Sampling (vendor presets): thinking-precise-coding `temp 0.6, top_p 0.95, top_k 20,
  presence 0.0`; non-thinking `temp 0.7, top_p 0.80, top_k 20, presence 1.5`.
  `enable_thinking` / `preserve_thinking` template switches are supported.

### #2 GLM-4.7-Flash (Z.ai, 2026-01-19, MIT)

- 30B-A3B MoE, deepseek2/MLA: 47 layers, 64 routed + 1 shared experts (4 active),
  kv_lora_rank 512 + 64 rope, MTP layer, max pos 202,752.
  Source: https://huggingface.co/zai-org/GLM-4.7-Flash (+ config.json)
- Vendor benchmarks: AIME25 91.6, SWE-bench Verified 59.2, tau2-bench 79.5,
  LiveCodeBench v6 64.0. Documented tool calling (glm47 parser).
- Stock llama.cpp: `ggml-org/GLM-4.7-Flash-GGUF` (official ggml org) and unsloth quants
  both exist (GGUF arch `deepseek2`, well supported). Sources:
  https://huggingface.co/ggml-org/GLM-4.7-Flash-GGUF,
  https://huggingface.co/unsloth/GLM-4.7-Flash-GGUF
- Fits with the most headroom of the three at Q4 (10.5 GB) and even allows 200k ctx
  (~24.6 GB total). Quants: `UD-Q3_K_XL` 13.78 GB, `UD-Q4_K_XL` 17.52 GB, `UD-Q5_K_XL`
  21.69 GB (~25.7 GB total, 6.3 GB headroom).
- Why not #1: weaker published agentic-coding numbers (59.2 vs 73.4 SWE-bench Verified);
  Z.ai's card notes vLLM/SGLang main/dev caveats — lower ecosystem maturity than Qwen.

### #3 Devstral Small 2 24B (Mistral, 2025-12, Apache-2.0)

- 24B **dense** (ministral3 text config: 40 layers, 32 Q / 8 KV heads, head_dim 128,
  vocab 131072, YaRN from 8192 x48 -> 393216), Pixtral vision tower (mmproj 879 MB,
  skippable for text-only). Sources:
  https://huggingface.co/mistralai/Devstral-Small-2-24B-Instruct-2512 (+ config.json)
- Vendor benchmarks: SWE-bench Verified **68.0%**, SWE-bench Multilingual 55.7%,
  Terminal-Bench 2 **22.5%** — the best published agentic-coding score of any 24B-class
  model (their table shows GLM 4.6 at 68.0 with 355B params). Card: "light enough to run
  on a single RTX 4090 or a Mac with 32 GB RAM".
- Tool calling: fully documented (mistral parser; five test traces with expected output).
- Stock llama.cpp: card points at unsloth/Bartowski GGUFs and llama.cpp **PR #17945**
  (mistral3 attn-factor fix) — **merged to master 2025-12-12** (commit `7bed317`), so any
  current llama.cpp is fine. GGUF arch `mistral3`, ctx 393216. Sources:
  https://github.com/ggml-org/llama.cpp/pull/17945,
  https://huggingface.co/unsloth/Devstral-Small-2-24B-Instruct-2512-GGUF
- Cheapest weights of the three (14.5 GB Q4) -> largest headroom (9.9 GB); also a direct
  drop-in successor to the existing `mistral-small-3.2-24b` registry entry.
- Why not #1/#2: dense 24B is far slower per token than the ~3B-active MoEs, and its KV
  (5.4 GB @131k) is ~5x the hybrid models' — it wins on fit, not on speed. Terminal-Bench
  22.5 is also well below Qwen3.6's 51.5.

## 3. Considered and rejected

| Model | Why rejected |
|---|---|
| `Qwen/Qwen3.8-Flash-Next` (Aug 2026) | 125B backbone + 51B n-gram embeddings + 4B MTP = 180B total (HF: "180B params"); ~90+ GB at Q4 — 3x over budget. Impressive numbers (DeepSWE 58.7, SWE-bench Pro 62.5) but size-disqualified. Source: https://huggingface.co/Qwen/Qwen3.8-Flash-Next |
| `deepseek-ai/DeepSeek-V4.1-Flash` (Sep 2026) | 552B backbone + 196B Engram = 763B total; 1M ctx, 890 B/token FP4 KV — designed for datacenter. Source: https://huggingface.co/deepseek-ai/DeepSeek-V4.1-Flash |
| `deepseek-ai/DeepSeek-V4-Flash` (Jul 2026) | 284B backbone / 13B active — still ~140+ GB at Q4. |
| `google/gemma-4-26B-A4B-it` (2026, Apache-2.0) | Fits (26B / ~4B active, 256k ctx), but agentic coding is poor by the metric that matters: SWE-bench Verified **17.4**, Terminal-Bench 2.0 **34.2** per Qwen's comparison table (Gemma4-31B dense: 52.0). Source: https://huggingface.co/Qwen/Qwen3.6-35B-A3B |
| `mistralai/Mistral-Small-4` (Mar 2026) | 119B MoE (6B active) — too big. Source: https://mistral.ai/news/mistral-small-4/ |
| `zai-org/GLM-5.x` / `Mistral-Large-3` | Frontier sizes (355B / 675B class). |
| OpenAI gpt-oss successors | No newer gpt-oss mainline on HF than the existing safeguard variants (Sep 2025); the current `gpt-oss-20b` entry stays. |
| `Qwen/Qwen3.5-35B-A3B` (Feb 2026) | Superseded by #1 (same family, one step newer; SWE 70.0 vs 73.4, TB2.0 40.5 vs 51.5). Keep as fallback if `qwen35moe` support in the current llama.cpp is shaky — it is the same arch, so it would share that risk; the real fallback is the current default. |

## 4. Recommendation

- **Pick: `unsloth/Qwen3.6-35B-A3B-GGUF:UD-Q4_K_XL` at 131k ctx, KV q4_0, flash attn on**
  — same registry shape as `qwen3-30b-a3b.json`. ~25.6 GB total, ~6.4 GB headroom (vs
  23.4 / 8.6 today). Expected gains: materially better agentic-coding correctness
  (SWE-bench Verified 73.4 vs the 2025-07 default's class, Terminal-Bench 51.5), the
  vendor's stated stability focus, and the same ~3B-active speed profile.
- Before enabling: (1) confirm the flake's llama.cpp loads `qwen35moe` (check server log
  per `tuning.md` "Verifying a change"); (2) try `UD-Q5_K_XL` only if Q4 quality is
  lacking — 2 GB headroom is fragile for long sessions; (3) start non-thinking or
  thinking-precise-coding preset (temp 0.6) and keep `outputLimit` 16384.
- Secondary entry candidate: **GLM-4.7-Flash `UD-Q4_K_XL`** (~21.5 GB, 10.5 GB headroom,
  also supports 200k ctx) — the headroom play if the 27B dense model ever needs to be
  evicted in the same session.
- Devstral Small 2 is the fallback "known-good, dense, biggest-headroom" option and a
  clean upgrade path for the existing `mistral-small-3.2-24b` entry, not for the default.

## Sources

- https://huggingface.co/Qwen/Qwen3.6-35B-A3B (specs, benchmarks vs Qwen3.5-35B-A3B /
  Gemma4, sampling presets, tool calling, 262k native ctx, Apache-2.0, April 2026)
- https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF (file sizes UD-Q3/Q4/Q5/Q6_K_XL,
  `qwen35moe` arch, 262144 ctx, stock llama.cpp quickstart, tool-calling template fixes)
- https://huggingface.co/zai-org/GLM-4.7-Flash + config.json (47-layer MLA MoE,
  kv_lora_rank 512/rope 64, 202752 pos, MIT, 2026-01-19, benchmarks, tool parser)
- https://huggingface.co/unsloth/GLM-4.7-Flash-GGUF (UD quant file list),
  https://huggingface.co/ggml-org/GLM-4.7-Flash-GGUF (official ggml publication)
- https://huggingface.co/mistralai/Devstral-Small-2-24B-Instruct-2512 + config.json
  (ministral3 40 layers / 8 KV, YaRN 393216, SWE-bench 68.0 / TB2.0 22.5, 24B dense,
  Apache-2.0, single-GPU statement, llama.cpp PR pointer, tool-call tests)
- https://github.com/ggml-org/llama.cpp/pull/17945 (mistral3 attn-factor fix, merged to
  master 2025-12-12)
- https://huggingface.co/unsloth/Devstral-Small-2-24B-Instruct-2512-GGUF (UD quant
  file list, `mistral3` arch, 393216 ctx)
- https://huggingface.co/Qwen/Qwen3.8-Flash-Next (125B+51B+4B = 180B, August 2026)
- https://huggingface.co/deepseek-ai/DeepSeek-V4.1-Flash (552B+196B = 763B, Sep 2026)
- https://mistral.ai/news/mistral-small-4/ (119B MoE, Mar 2026)
- `docs/llm-agent/tuning.md` (VRAM formula, q4_0 reference sizes, current registry
  totals), `users/spyro/modules/productivity/llm-agent/models/qwen3-30b-a3b.json`
