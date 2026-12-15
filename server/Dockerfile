# Ludo Heist online server. Build from the repository root:
#   docker build -f server/Dockerfile -t ludo-heist-server .
#   docker run -p 8910:8910 -v ludo-data:/data ludo-heist-server
FROM debian:12-slim AS build
ARG GODOT=4.7.2-stable
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates wget unzip python3 libfontconfig1 \
    && wget -q "https://github.com/godotengine/godot/releases/download/${GODOT}/Godot_v${GODOT}_linux.x86_64.zip" -O /tmp/g.zip \
    && unzip -q /tmp/g.zip -d /tmp && mv /tmp/Godot_v${GODOT}_linux.x86_64 /usr/local/bin/godot
WORKDIR /src
COPY server server
COPY client/server client/server
COPY client/scripts client/scripts
COPY client/data client/data
RUN python3 server/build.py && godot --headless --path build/server --import

FROM debian:12-slim
RUN apt-get update && apt-get install -y --no-install-recommends libfontconfig1 && rm -rf /var/lib/apt/lists/* \
    && useradd --create-home heist && mkdir /data && chown heist /data
COPY --from=build /usr/local/bin/godot /usr/local/bin/godot
COPY --from=build --chown=heist /src/build/server /app
USER heist
ENV PORT=8910 DATA_DIR=/data
EXPOSE 8910
VOLUME /data
CMD ["godot", "--headless", "--path", "/app", "-s", "res://server/server_main.gd"]
