FROM python:3.13-slim
WORKDIR /srv
COPY taxi-staging/requirements.txt .
RUN pip install --disable-pip-version-check --no-cache-dir -r requirements.txt
RUN python -c "import urllib.request,hashlib,pathlib; b=urllib.request.urlopen('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.49.8/dist/umd/supabase.js',timeout=40).read(); assert hashlib.sha256(b).hexdigest()=='522e844a8554c84631063fa630d0b824b8042f346a0222da04460f81d942dcf8'; pathlib.Path('sdk.js').write_bytes(b)"
COPY nikcar-pilot/ fleet/
COPY taxi-staging/app.py taxi.py
COPY local-staging/*.py ./
RUN mkdir -p /run/nikcar && chown 65534 /run/nikcar
USER 65534
CMD ["gunicorn","--bind","0.0.0.0:8000","--workers","1","--threads","6","gateway:app"]
