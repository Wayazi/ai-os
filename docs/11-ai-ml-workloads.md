# AI-OS AI/ML Workloads

Running AI and machine learning workloads in QEMU/KVM virtual machines.

## Current Hardware Capabilities

| Component | Details | AI Capability |
|-----------|---------|---------------|
| CPU | Intel i7-8550U (4C/8T) | CPU-only inference |
| RAM | 12 GB (7-8 GB for VMs) | Small models only |
| GPU (iGPU) | Intel UHD 620 | Not suitable for ML |
| GPU (dGPU) | AMD R7 M260 Mobile | Not suitable for ML passthrough |
| Storage | 233 GB NVMe | Adequate for models |

> **Bottom line**: This system supports **CPU-only inference** for small language
> models (7B parameters and below, quantized). GPU-accelerated training or
> inference is not feasible on this hardware.

## Guest OS: Ubuntu Server 24.04 LTS

Ubuntu Server 24.04 is recommended for AI/ML VMs:

- Widest support for CUDA, ROCm, Docker, Ollama, vLLM
- Pre-built packages for most ML frameworks
- Cloud-init support for automated setup
- 5-year LTS support

### Create AI VM

```bash
virt-install \
  --name ai-vm \
  --memory 3072 \
  --vcpus 3 \
  --disk path=/var/lib/libvirt/images/ai-vm.qcow2,size=50,format=qcow2 \
  --os-variant ubuntu24.04 \
  --network user \
  --graphics spice \
  --boot uefi \
  --cdrom ~/ISOs/ubuntu-24.04-live-server-amd64.iso
```

### After Installation

```bash
sudo apt update && sudo apt upgrade -y
sudo apt install -y qemu-guest-agent curl git vim htop tmux
sudo systemctl enable --now qemu-guest-agent

curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up --ssh --advertise-tags=tag:vm
```

## Model Size vs RAM Requirements

### CPU Inference (Quantized Models)

Quantization reduces model size and RAM requirements at the cost of slight
accuracy loss. Q4 = 4-bit quantization, Q8 = 8-bit quantization.

| Model | Parameters | Q4 Size | Q8 Size | Min RAM (Q4) | Feasible on 12GB Host? |
|-------|-----------|---------|---------|--------------|----------------------|
| Phi-3 Mini | 3.8B | ~2.3 GB | ~4.2 GB | 3 GB | Yes |
| Llama 3.2 | 3B | ~2.0 GB | ~3.5 GB | 3 GB | Yes |
| Mistral 7B | 7B | ~4.4 GB | ~7.7 GB | 5 GB | Yes (tight) |
| Llama 3.1 | 8B | ~4.9 GB | ~8.5 GB | 6 GB | Marginal |
| Llama 3.1 | 70B | ~40 GB | ~74 GB | 48 GB | No |
| Mixtral 8x7B | 47B | ~26 GB | ~49 GB | 30 GB | No |

> **With 3 GB RAM allocated to the AI VM**, you can comfortably run 3B models
> and smaller. With 4 GB, you can run 7B Q4 models. Anything larger requires
> more RAM than this system can provide.

### RAM Allocation Strategy

```
Host total:           12 GB
Host OS + services:    4 GB
Available for VMs:     8 GB
VM overhead:          ~0.5 GB
Usable for AI VM:     3-4 GB
```

> **Tip**: If running only one VM, allocate 4 GB. If running dev + AI VMs
> simultaneously, use 2-3 GB for AI and 2 GB for dev.

## Ollama (Easiest Option)

Ollama provides the simplest way to run LLMs. It auto-detects CPU/GPU and
handles model downloading and quantization.

### Install in VM

```bash
curl -fsSL https://ollama.com/install.sh | sh
sudo systemctl enable --now ollama
```

### Run Models

```bash
# Small model (3B) - runs well on 3 GB RAM
ollama run phi3:mini

# Medium model (7B) Q4 - needs 5+ GB RAM
ollama run mistral:7b

# Llama 3.2 3B - good for 3 GB RAM
ollama run llama3.2:3b

# List downloaded models
ollama list
```

### CPU-Only Optimization

Ollama auto-detects no GPU and uses CPU. To limit CPU threads:

```bash
OLLAMA_NUM_PARALLEL=1 OLLAMA_MAX_LOADED_MODELS=1 ollama serve
```

### API Access

Ollama exposes an API on port 11434:

```bash
curl http://localhost:11434/api/generate -d '{
  "model": "phi3:mini",
  "prompt": "Explain quantum computing in one paragraph"
}'
```

### Expose to Tailnet

```bash
sudo tailscale serve --bg 11434
```

Now accessible from any tailnet device at `https://ai-vm.tail254b19.ts.net`

## llama.cpp (Maximum Performance)

llama.cpp provides the best CPU inference performance with optimized kernels
for AVX2/AVX-512.

### Build from Source in VM

```bash
sudo apt install -y build-essential cmake git libopenblas-dev
git clone https://github.com/ggerganov/llama.cpp
cd llama.cpp
cmake -B build -DGGML_BLAS=ON -DGGML_BLAS_VENDOR=OpenBLAS
cmake --build build --config Release -j$(nproc)
```

The i7-8550U supports **AVX2**. OpenBLAS provides optimized BLAS routines.

### Download a Model

```bash
mkdir -p models
# Download from HuggingFace (example: Phi-3 Mini Q4)
wget -O models/phi3-mini-q4.gguf \
  "https://huggingface.co/microsoft/Phi-3-mini-4k-instruct-gguf/resolve/main/Phi-3-mini-4k-instruct-q4.gguf"
```

### Run Inference

```bash
./build/bin/llama-cli \
  -m models/phi3-mini-q4.gguf \
  -p "Explain quantum computing:" \
  -n 256 \
  -t 3 \
  --ctx-size 2048
```

Key flags:
- `-t 3`: Use 3 threads (match vCPUs)
- `--ctx-size 2048`: Context window size (reduces RAM usage)
- `-n 256`: Max tokens to generate

### Start as Server

```bash
./build/bin/llama-server \
  -m models/phi3-mini-q4.gguf \
  --host 0.0.0.0 \
  --port 8080 \
  -t 3 \
  --ctx-size 2048
```

### Performance Tips

- Use Q4_K_M quantization for best speed/quality tradeoff
- Reduce `--ctx-size` to save RAM (2048 vs 4096)
- Match thread count to vCPU count
- Use `-ngl 0` to force CPU-only (no GPU offload)

## Docker in VMs

Running Docker inside VMs provides containerized AI workloads.

### Install Docker (Ubuntu)

```bash
sudo apt install -y docker.io docker-compose-v2
sudo systemctl enable --now docker
sudo usermod -aG docker $USER
```

Log out and back in for group change.

### Run Ollama in Docker

```bash
docker run -d \
  --name ollama \
  --restart unless-stopped \
  -v ollama-data:/root/.ollama \
  -p 11434:11434 \
  ollama/ollama

docker exec ollama ollama run phi3:mini
```

### Run text-generation-webui

```bash
docker run -d \
  --name text-gen \
  --restart unless-stopped \
  -p 7860:7860 \
  -v text-gen-models:/app/models \
  --shm-size=2g \
  oobabooga/text-generation-webui:latest
```

> **Important**: Always use `--shm-size=N` for PyTorch-based containers.
> The default 64 MB shared memory is too small.

## AI Workload Cloud-Init

Complete cloud-init for an AI/ML VM:

```yaml
#cloud-config
hostname: ai-vm

users:
  - name: dev
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    groups: [docker, sudo]
    ssh_authorized_keys:
      - ssh-ed25519 AAAAC3Nza...

package_update: true
package_upgrade: true

packages:
  - qemu-guest-agent
  - curl
  - git
  - vim
  - htop
  - tmux
  - build-essential
  - cmake
  - docker.io
  - docker-compose-plugin

runcmd:
  - systemctl enable qemu-guest-agent
  - systemctl start qemu-guest-agent
  - systemctl enable docker
  - systemctl start docker
  - usermod -aG docker dev
  - curl -fsSL https://tailscale.com/install.sh | sh
  - sudo tailscale up --authkey tskey-auth-REPLACE --ssh --advertise-tags=tag:vm
  - curl -fsSL https://ollama.com/install.sh | sh
  - systemctl enable --now ollama
  - sh -c 'echo "OLLAMA_NUM_PARALLEL=1\nOLLAMA_MAX_LOADED_MODELS=1" >> /etc/environment'
  - systemctl edit ollama.service --force --stdin <<< $'[Service]\nEnvironment=OLLAMA_NUM_PARALLEL=1\nEnvironment=OLLAMA_MAX_LOADED_MODELS=1'

final_message: "AI-VM ready! Ollama running on port 11434."
```

## Exposing AI Services via Tailscale

### Ollama API

```bash
sudo tailscale serve --bg 11434
```

Accessible at `https://ai-vm.tail254b19.ts.net` from any tailnet device.

### text-generation-webui

```bash
sudo tailscale serve --bg 7860
```

### Multiple Services with Tailscale Funnel

To expose to the public internet (use with caution):

```bash
sudo tailscale funnel --bg 11434
```

## Performance Optimization

### CPU Governor

Set to `performance` in the VM:

```bash
echo performance | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor
```

### Swappiness

Reduce swappiness for better AI performance:

```bash
echo 10 | sudo tee /proc/sys/vm/swappiness
echo "vm.swappiness=10" | sudo tee -a /etc/sysctl.conf
```

### Disk I/O for Model Loading

Use `cache='none' io='native'` for the VM disk to speed up model loading from
disk to RAM.

For frequently used models, consider a raw disk format:

```bash
qemu-img convert -O raw ai-vm.qcow2 ai-vm.raw
```

Raw format has slightly better I/O performance than qcow2.

## Future: GPU-Accelerated ML

When upgrading to a system with a suitable GPU (NVIDIA RTX 3060+ or AMD RX 6800+):

### CUDA (NVIDIA)

After configuring GPU passthrough (see [06-gpu-passthrough.md](06-gpu-passthrough.md)):

```bash
sudo apt install nvidia-driver-535
nvidia-smi

sudo apt install nvidia-container-toolkit
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker
```

### ROCm (AMD)

```bash
sudo apt install amdgpu-install
sudo amdgpu-install --usecase=rocm
sudo usermod -a -G render,video $USER
rocminfo
```

### GPU-Accelerated Ollama

Ollama auto-detects GPUs. No configuration needed after driver installation.

### vLLM for Production Serving

```bash
pip install vllm
vllm serve meta-llama/Llama-3.1-8B-Instruct
```

## Model Recommendations for This Hardware

| Use Case | Model | Quantization | RAM Needed | Speed |
|----------|-------|-------------|------------|-------|
| Chat/General | Phi-3 Mini 3.8B | Q4_K_M | ~3 GB | ~5-8 tok/s |
| Code | Phi-3 Mini 3.8B | Q4_K_M | ~3 GB | ~5-8 tok/s |
| Summarization | Llama 3.2 3B | Q4_K_M | ~3 GB | ~5-8 tok/s |
| Instruction | Mistral 7B | Q4_K_M | ~5 GB | ~2-4 tok/s |
| Embeddings | nomic-embed-text | Q8 | ~0.5 GB | Fast |

> **Note**: Speeds are estimates for CPU inference on i7-8550U with 3 vCPUs.
> Actual performance will vary based on context length and system load.

## Next Steps

- [06-gpu-passthrough.md](06-gpu-passthrough.md) - Future GPU setup
- [04-vm-creation.md](04-vm-creation.md) - Create your AI VM
