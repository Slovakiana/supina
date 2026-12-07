# Služba mozgu Šupiny – beží na CPU, bez GPU.
FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 \
    HF_HOME=/models BRAIN_CACHE=/data/prints
RUN apt-get update && apt-get install -y --no-install-recommends libgl1 libglib2.0-0 \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY requirements.txt requirements-service.txt ./
RUN pip install --no-cache-dir --index-url https://download.pytorch.org/whl/cpu torch torchvision \
    && pip install --no-cache-dir -r requirements-service.txt
# Modely sa stiahnu pri zostavení, aby štart služby bol rýchly.
RUN python -c "from huggingface_hub import snapshot_download as s; \
[s(m, allow_patterns=['*.json','*.safetensors','*.txt']) for m in \
['google/owlv2-base-patch16-ensemble','facebook/sam2.1-hiera-small']]"
COPY supina_brain ./supina_brain
COPY service ./service
RUN mkdir -p /data/prints && useradd --uid 10001 --create-home brain && chown -R brain:brain /data /models /app
USER brain
EXPOSE 8080
# /data treba pripojiť ako trvalý disk (cache odtlačkov galérie).
CMD ["uvicorn", "service.app:app", "--host", "0.0.0.0", "--port", "8080", "--workers", "1"]
