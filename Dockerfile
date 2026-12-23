FROM python:3.12-slim

WORKDIR /app
COPY --chown=1000:1000 server.py index.html app.css app.js grandell.png ./

USER 1000:1000
EXPOSE 8765

CMD ["python3", "server.py"]
