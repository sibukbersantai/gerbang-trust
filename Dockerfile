# Gerbang server: build with the official Swift image, run on a slim one.
#   docker build -t gerbang-server .
#   docker run -p 8080:8080 -e GERBANG_ORGANISATION=gerbang.example.com \
#     -e GERBANG_ADMIN_TOKEN=$(openssl rand -hex 24) -v gerbang-data:/data gerbang-server
FROM swift:6.0-jammy AS build
WORKDIR /src
COPY Package.swift ./
COPY Sources ./Sources
COPY Tests ./Tests
RUN swift build -c release --product gerbang-server --static-swift-stdlib \
 && cp "$(swift build -c release --show-bin-path)/gerbang-server" /gerbang-server

FROM ubuntu:jammy
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates tzdata \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10001 --home /data gerbang \
 && mkdir -p /data && chown gerbang /data
COPY --from=build /gerbang-server /usr/local/bin/gerbang-server
USER gerbang
ENV GERBANG_DATA_FILE=/data/state.json GERBANG_HOST=0.0.0.0 GERBANG_PORT=8080
EXPOSE 8080
VOLUME /data
HEALTHCHECK --interval=30s --timeout=3s CMD ["/bin/bash", "-c", "exec 3<>/dev/tcp/127.0.0.1/8080"]
ENTRYPOINT ["/usr/local/bin/gerbang-server"]
