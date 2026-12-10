FROM python:3.13-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY zena_server ./zena_server
RUN useradd --system --no-create-home zena
USER zena
EXPOSE 8080
CMD ["uvicorn", "zena_server.main:app", "--factory", "--host", "0.0.0.0", "--port", "8080", "--proxy-headers"]
