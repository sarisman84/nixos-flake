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

## 2. Ranked candidates (unchanged by the §5 rebuttal check)

| # | hfRef | Weights | Arch / KV @131k q4_0 | Total @131k | Native ctx | SWE-bench Ver. | TermBench 2.0 |
|---|---|---|---|---|---|---|---|
| 1 (recommended) | `unsloth/Qwen3.6-35B-A3B-GGUF:UD-Q4_K_XL` | 22.36 GB | hybrid MoE, 3B active; 10 full-attn layers (2 KV x 256) + 30 DeltaNet (fixed state) -> ~1.0 GB | ~25.6 GB, ~6.4 GB headroom | 262,144 | **73.4** | **51.5** |
| 2 | `unsloth/GLM-4.7-Flash-GGUF:UD-Q4_K_XL` | 17.52 GB | deepseek2-MLA MoE, ~3B active; 47 layers x (512+64) latent -> ~1.8 GB | ~21.5 GB, ~10.5 GB headroom | 202,752 | 59.2 | — |
| 3 | `unsloth/Devstral-Small-2-24B-Instruct-2512-GGUF:UD-Q4_K_XL` | 14.51 GB | ministral3 dense 24B; 40 layers / 8 KV x 128 -> ~5.4 GB | ~22.1 GB, ~9.9 GB headroom | 393,216 (card: 256k) | **68.0** | 22.5 |

All three: documented tool/function calling, Apache-2.0 or MIT, stock-llama.cpp GGUFs,
released after 2025-07.

### #1 Qwen3.6-35B-A3B (Qwen, April 2026, Apache-2.0) — recommended

- 35B total / 3B active; 40 layers, 256 experts (8 routed + 1 shared); MTP heads
  (separate MTP GGUF); multimodal (mmproj optional).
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
| `Qwen/Qwen3.8-Flash-Next` (Aug 2026) | 180B verified (125B backbone / 6B active + 51B PLE n-gram table + 4B MTP); Q4_K_XL 111 GB — over the 96 GB combined budget. Runs hybrid (PLE in RAM) **by design**, but on this box: 64 GB RAM is the floor, IQ3_XXS class, ~15-20 t/s at 90-131k. Rejection stands — see §5. Source: https://huggingface.co/Qwen/Qwen3.8-Flash-Next |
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
- Qwen3.8-Flash-Next: not a candidate on this hardware — see §5 (rebuttal check of the
  "people run it on consumer hardware" claim).

## 5. Rebuttal check: "people run Qwen3.8-Flash on consumer hardware" (2026-10-04)

User pushback: forum showcases (e.g. Reddit) of Qwen3.8-Flash running fine on home hardware.
Tested adversarially.

**1. `Qwen/Qwen3.8-Flash` does not exist.** The Qwen org lists only
`Qwen3.8-Flash-Next` and `-Flash-Next-FP8`; a site-wide search of `Qwen3.8-Flash` returns
only `-Next` quants (44 hits, no exact match). "Qwen3.8-Flash" is the **Qwen Cloud API
product name** for Flash-Next (1M ctx, built-in tools) — so some "I run Qwen3.8-Flash on my
hardware" posts may describe the cloud API, not local inference. No new smaller candidate.
Source: https://huggingface.co/api/models?author=Qwen&search=Flash ;
https://huggingface.co/Qwen/Qwen3.8-Flash-Next (card: "Qwen3.8-Flash is the official
version based on Qwen3.8-Flash-Next").

**2. The 180B figure is verified.** Card: "125B with 6B activated, plus 51B n-gram
embedding and 4B MTP"; HF sidebar "180B params"; GGUF header 176.94B. `config.json`
reproduces it: 48 layers, 512 experts (10 routed + 1 shared, intermediate 640), hidden
2560, n-gram vocab 20,000,000 → ~124.7B backbone + 51.2B table + MTP ≈ 177-180B.
Sources: https://huggingface.co/Qwen/Qwen3.8-Flash-Next (+ `config.json`);
https://huggingface.co/unsloth/Qwen3.8-Flash-Next-GGUF (file list).

**3. The showcases are real — but they are not this machine.** Reddit itself was
inaccessible here (403 on `.json`/old.reddit; pullpush.io 502); the cited r/LocalLLaMA
thread is the benchmark author's:
https://www.reddit.com/r/LocalLLaMA/comments/1w3pl64/qwen38flashnext_in_llamacpp_from_cpuonly_to_96gb/
(content corroborated via the repo that links it). The accessible showcase pool is the
unsloth GGUF discussion board (80 threads), plus a 4090 gist:
- **Workstation/unified-memory tier:** RTX PRO 6000 96 GB VRAM: 109 t/s decode @2K, 1,955
  prefill; pinned unsloth thread: 170 t/s with MTP. DGX Spark (128 GB unified): 4
  concurrent @256k bf16 with SSD offload. Strix Halo (128 GB unified): ~40 t/s at 120K+
  ctx. Sources: https://github.com/lukaLLM/Qwen3.8-Flash-Next-VRAM-Benchmark ,
  https://huggingface.co/unsloth/Qwen3.8-Flash-Next-GGUF/discussions/56 , /discussions/31 ,
  /discussions/45
- **Consumer hybrid tier (closest to this box):** RTX 5080 16 GB + 64 GB DDR5: IQ3_XXS,
  `--fit`, n-gram speculation → 27.5-29 t/s at 32k ctx, PLE table served from NVMe page
  cache (disc #69). RTX 4090 24 GB + 96 GB DDR5: IQ3_XXS, 19.5-30 t/s at 6K-110K
  (https://gist.github.com/ryan4yin/48617bbddacc7067f10799770b7cc33f). 3080 Ti 16 GB +
  64 GB: 13-19 t/s IQ4_XS (disc #65). 3060 laptop + 48 GB: 10+ t/s (disc #48); a 6 GB
  GTX 1660 Ti also runs it (disc #66).
- **The exact 5090 32 GB tier, measured:** 42.2 t/s decode @2K, 15.4 t/s @245K, 36 of 48
  expert layers in RAM — but on a 91 GiB-RAM box; with RAM hard-capped at 64 GB (24 GB
  card) the same repo measured 34.4 t/s. Source:
  https://github.com/lukaLLM/Qwen3.8-Flash-Next-VRAM-Benchmark

**4. Physics on 32 GB VRAM + 64 GB RAM.** Combined 96 GB: Q4_K_XL 111 GB — impossible.
IQ4_XS 93.7 GB + KV@131k (~5.5 GB) + overhead ≈ 101 GB — only with SSD streaming.
IQ3_XXS 82 GB fits with ~6 GB headroom (~24 GB of weights on GPU → ~55-58 GB in RAM,
incl. the ~20 GB PLE table — fits 64 GB, but barely);
IQ1_S 72.5 GB fits easily but is "toy-grade quality" (disc #69). Decode ceiling: 6B
active → ~2.4B expert params/token RAM-streamed at 80-90 GB/s ≈ 40-60 t/s max if fully
RAM-resident; measured reality (36/48 layers on CPU, KV@131k): **~30-40 t/s short ctx,
~15-20 t/s at 90-131k** (estimate, anchored to the measured 32 GiB tier and 64 GB-cap
runs). Prefill 150-900 t/s. Vs the recommended 35B-A3B fully on VRAM: hybrid Flash-Next
is at best equal on short outputs, clearly slower in long agent sessions, and costs an
82-94 GB download, near-zero RAM headroom, and mmap/SSD fragility. The measured MTP
lever (1.6x) requires all experts on GPU (96 GB VRAM tier) — at any offload it is a loss
(3.4x slower on a 24 GB card), and the shipped MTP GGUFs are not yet loadable in mainline
llama.cpp (PR #29761 merged; unsloth MTP files incompatible, ~5-10% with ggml-org's).
Source: https://github.com/ggml-org/llama.cpp/pull/29761 ,
https://huggingface.co/unsloth/Qwen3.8-Flash-Next-GGUF/discussions/79

**5. The 51B table is designed for RAM, and that is exactly the problem.** Card: n-gram
embeddings "require less computation and are more amenable to offloading than MoE …
efficient for memory-constrained accelerators"; the table is sharded (`split_ngram_parts:
128`, tensor `per_layer_token_embd`), placed with `-ot per_layer_token_embd=CPU` /
SGLang `--ple-offload-embedding`, and putting it on the GPU is a measured **55.6x
decode penalty** (1.95 vs 108.5 t/s). So hybrid serving is first-party intent — but the
designed floor is 64 GB RAM ("runs from 64 GB of RAM up", n-gram table on SSD) and the
comfortable tiers are 96 GB RAM or 128 GB unified memory. This box sits at the floor:
it runs, but "without issues" is the 96 GB/128 GB cohort's experience.
Sources: https://huggingface.co/Qwen/Qwen3.8-Flash-Next (highlights + `config.json`),
https://atomic.chat/blog/guides/how-to-run-qwen-3-8-flash-next-locally ,
https://github.com/lukaLLM/Qwen3.8-Flash-Next-VRAM-Benchmark

**Verdict: rejection stands.** No smaller `Qwen3.8-Flash` exists; the 180B model is
designed for RAM-hybrid serving and does run on consumer hardware — but the showcases are
96 GB-VRAM / 128 GB-unified machines or 16-24 GB + 64-128 GB RAM boxes at 15-30 t/s and
short context. On this box: IQ3_XXS, ~15-20 t/s at 90-131k, zero headroom — not a
replacement for the fully-on-VRAM 35B-A3B default. Revisit only if RAM goes to 96-128 GB.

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
- https://huggingface.co/Qwen/Qwen3.8-Flash-Next (125B/6B-active + 51B PLE + 4B MTP =
  180B, `config.json` qwen4_exp: 48 layers, 512 experts, 20M n-gram vocab, 262k ctx,
  offload-friendly n-gram design note, "Qwen3.8-Flash" API-product statement, Aug 2026)
- https://huggingface.co/unsloth/Qwen3.8-Flash-Next-GGUF (quant sizes IQ1_S 72.5 GB →
  Q4_K_XL 111 GB, MTP files, `qwen4exp` arch, 176.94B; discussion board = showcase pool:
  #56 170 t/s MTP, #69 16 GB+64 GB 27.5-29 t/s, #65 16+32 GB 15+ t/s, #45 Strix Halo
  ~40 t/s @120K+, #31 DGX Spark, #48 3060+48 GB, #66 6 GB GPU, #79 MTP-in-main status)
- https://github.com/lukaLLM/Qwen3.8-Flash-Next-VRAM-Benchmark (5090 32 GiB tier:
  42.2 t/s @2K, 15.4 @245K, 36/48 expert layers in RAM; 64 GB-RAM cap: 34.4 t/s; PLE
  GPU-placement 55.6x penalty; MTP loss under offload; r/LocalLLaMA thread link)
- https://gist.github.com/ryan4yin/48617bbddacc7067f10799770b7cc33f (RTX 4090 24 GB +
  96 GB DDR5, IQ3_XXS, 19.5-30 t/s at 6K-110K ctx, `--fit` tuning)
- https://github.com/ggml-org/llama.cpp/pull/29761 (MTP/draft support merged to main)
- https://huggingface.co/api/models?author=Qwen&search=Flash (org listing: no plain
  `Qwen3.8-Flash` model)
- https://atomic.chat/blog/guides/how-to-run-qwen-3-8-flash-next-locally (64 GB RAM
  floor, n-gram table on SSD)
- https://www.reddit.com/r/LocalLLaMA/comments/1w3pl64/qwen38flashnext_in_llamacpp_from_cpuonly_to_96gb/
  (the cited thread; inaccessible from this environment — 403 on .json/old.reddit,
  pullpush 502; content corroborated via the lukaLLM repo)
- https://huggingface.co/deepseek-ai/DeepSeek-V4.1-Flash (552B+196B = 763B, Sep 2026)
- https://mistral.ai/news/mistral-small-4/ (119B MoE, Mar 2026)
- `docs/llm-agent/tuning.md` (VRAM formula, q4_0 reference sizes, current registry
  totals), `users/spyro/modules/productivity/llm-agent/models/qwen3-30b-a3b.json`
