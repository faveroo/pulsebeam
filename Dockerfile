FROM ghcr.io/gleam-lang/gleam:v1.19.2-erlang-alpine@sha256:64b1df35a9611332d51f77c97f16f50ec97863162ba8824400ed4c8dff6378ac AS gleam

FROM erlang:28-alpine@sha256:6b6b59eb7b4b4242dd0edbab9f5ba5cffbc602c4de7e94edd7736ec243cbbf30 AS development

RUN apk add --no-cache build-base ca-certificates curl git \
    && curl --fail --silent --show-error --location \
        https://github.com/erlang/rebar3/releases/download/3.28.1/rebar3 \
        --output /usr/local/bin/rebar3 \
    && echo 'e4946e0906c5116dc2fabf80ea4831adab69137b43c8aa1aed719d2e91093122  /usr/local/bin/rebar3' | sha256sum -c - \
    && chmod 0755 /usr/local/bin/rebar3 \
    && rebar3 --version
COPY --from=gleam /bin/gleam /usr/local/bin/gleam

WORKDIR /workspace
COPY gleam.toml manifest.toml ./
RUN gleam deps download
COPY . .

CMD ["sleep", "infinity"]

FROM development AS builder
RUN gleam export erlang-shipment

FROM erlang:28-alpine@sha256:6b6b59eb7b4b4242dd0edbab9f5ba5cffbc602c4de7e94edd7736ec243cbbf30 AS release
RUN apk add --no-cache ca-certificates \
    && addgroup -S pulsebeam \
    && adduser -S -G pulsebeam pulsebeam
WORKDIR /app
COPY --from=builder /workspace/build/erlang-shipment/ ./
COPY docker/run.sh ./run.sh
USER pulsebeam
ENTRYPOINT ["/bin/sh", "/app/run.sh"]
