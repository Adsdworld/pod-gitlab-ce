FROM python:3-alpine
RUN apk add --no-cache git openssl
COPY sync.py /app/sync.py
CMD ["python", "-u", "/app/sync.py"]
