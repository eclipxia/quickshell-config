#!/bin/sh
# prints: gpu% vram_used_MiB vram_total_MiB tempC   (NVIDIA; prints nothing if unavailable)
nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu \
  --format=csv,noheader,nounits 2>/dev/null | head -n1 | tr -d ',' 
