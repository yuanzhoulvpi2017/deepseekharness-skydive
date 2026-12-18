#!/bin/bash
set -euo pipefail
cd "$HOME/skydive-mini"
export VLLM_API_KEY="$(cat token)"
test "${#VLLM_API_KEY}" -ge 32
export PATH="$PWD/venv/bin:/usr/local/cuda/bin:$PATH" CUDA_HOME=/usr/local/cuda VLLM_USE_FLASHINFER_SAMPLER=0
export CUDA_DEVICE_ORDER=PCI_BUS_ID VLLM_NO_USAGE_STATS=1 DO_NOT_TRACK=1
exec venv/bin/python -m vllm.entrypoints.openai.api_server \
  --model "$PWD/model" --served-model-name minicpm-o-4.5 \
  --trust-remote-code --dtype bfloat16 --max-model-len 8192 \
  --gpu-memory-utilization 0.90 --max-num-seqs 1 --max-num-batched-tokens 2048 \
  --limit-mm-per-prompt '{"image":1,"audio":1,"video":0}' \
  --enforce-eager --generation-config vllm --host 127.0.0.1 --port 19455 \
  --disable-uvicorn-access-log
