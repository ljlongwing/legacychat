FROM golang:1.26-bookworm AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY *.go ./
RUN CGO_ENABLED=0 go build -trimpath -o /legacychat-addon .

# debian-slim (not distroless): /_lj/transcribe needs ffmpeg.
FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=build /legacychat-addon /legacychat-addon
ENTRYPOINT ["/legacychat-addon"]
