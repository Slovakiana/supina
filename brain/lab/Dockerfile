FROM python:3.11-slim
WORKDIR /app
COPY lab/requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt
COPY supina_brain /app/supina_brain
COPY lab /app/lab
ENV LAB_DATA=/data HF_HOME=/data/huggingface PYTHONPATH=/app
RUN useradd -m lab && mkdir /data && chown lab:lab /data
USER lab
EXPOSE 8501
CMD ["streamlit", "run", "lab/app.py", "--server.address=0.0.0.0", "--server.port=8501", "--server.maxUploadSize=15"]
