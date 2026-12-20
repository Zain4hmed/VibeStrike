FROM debian:bookworm-slim AS engine
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip
RUN curl -fsSL --retry 3 https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_linux.x86_64.zip -o /godot.zip && echo 'df6cc1aa1dab73ae61bfe9607a4cbcd8e9d8312f1c2792bc7234c2c3bb3b8893  /godot.zip' | sha256sum -c - && unzip /godot.zip -d /engine && chmod +x /engine/Godot*
FROM debian:bookworm-slim AS compressed
WORKDIR /web
COPY web ./
RUN gzip -k -6 index.js index.wasm index.pck
FROM caddy:2 AS proxy
FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends libstdc++6 libfontconfig1 ca-certificates && rm -rf /var/lib/apt/lists/* && useradd -m arena
COPY --from=engine /engine/Godot_v4.8-stable_linux.x86_64 /usr/local/bin/godot
COPY --from=proxy /usr/bin/caddy /usr/local/bin/caddy
WORKDIR /app
COPY Caddyfile run.sh ./
COPY --from=compressed /web ./web
USER arena
ENV PORT=8080
EXPOSE 8080
CMD ["bash", "run.sh"]
