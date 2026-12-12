FROM golang:1.26-bookworm AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o /out/api ./cmd/api && \
    CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o /out/worker ./cmd/worker && \
    CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o /out/password-hash ./cmd/password-hash && \
    CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o /out/seed-catalog ./cmd/seed-catalog

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates tzdata && \
    rm -rf /var/lib/apt/lists/* && groupadd --gid 10001 inhealth && \
    useradd --uid 10001 --gid 10001 --no-create-home --shell /usr/sbin/nologin inhealth && \
    mkdir -p /app/data/media && chown -R 10001:10001 /app
WORKDIR /app
COPY --from=build /out/ /app/
COPY configs/ /app/configs/
USER 10001:10001
EXPOSE 8081
ENTRYPOINT ["/app/api"]
