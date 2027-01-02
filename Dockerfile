# Container image for the bgtutor MCP server.
# Build from the repository root (the context must include go.mod):
#   docker build -t bgtutor:0.34.0 .
#
# Only `bgtutor serve` runs in the container. Episodes are prepared offline by
# a coding agent following PREPARE.md and copied into the mounted data
# directory.
FROM docker.io/library/golang:1.27.4-alpine@sha256:70bd7ddea8b6cbe5d6943cde279d6b67feb10cc924fb9100d1d8757c1575b280 AS build
WORKDIR /src
COPY bgtutor-mcp/go.mod bgtutor-mcp/go.sum ./
RUN go mod download
COPY bgtutor-mcp/ .
# The server has no cgo dependencies, so a static binary works on a minimal
# base image.
RUN GOMAXPROCS=2 CGO_ENABLED=0 go build -p 2 -trimpath -ldflags="-s -w" -o /out/bgtutor ./cmd/bgtutor

# Build the test target explicitly before publishing a runtime image.
FROM build AS test
RUN apk add --no-cache gcc musl-dev
RUN GOMAXPROCS=2 CGO_ENABLED=1 go test -p 2 -race ./...

FROM gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5 AS runtime
COPY --from=build /out/bgtutor /usr/local/bin/bgtutor
# /data holds episodes/, citizenship-test/ and personal vocabulary/progress
# (see FORMAT.md and CITIZENSHIP.md). Mount a volume so learning data persists.
# Set BGTUTOR_MODE=citizenship to select citizenship preparation.
ENV BGTUTOR_DATA_DIR=/data BGTUTOR_ADDR=:8080
EXPOSE 8080
# BGTUTOR_TOKEN must be set: serve refuses a non-localhost address without it.
ENTRYPOINT ["/usr/local/bin/bgtutor", "serve"]
