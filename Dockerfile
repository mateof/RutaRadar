ARG ELIXIR_VERSION=1.20.5
ARG OTP_VERSION=28.5.0.9
ARG ALPINE_BUILDER=3.24.4
ARG ALPINE_RUNNER=3.24.4

FROM docker.io/hexpm/elixir:${ELIXIR_VERSION}-erlang-${OTP_VERSION}-alpine-${ALPINE_BUILDER} AS builder

RUN apk add --no-cache build-base git

WORKDIR /app

RUN mix local.hex --force && mix local.rebar --force

ENV MIX_ENV=prod

COPY mix.exs mix.lock ./
RUN for attempt in 1 2 3 4; do mix deps.get --only $MIX_ENV && exit 0; sleep $((attempt * 15)); done; exit 1

RUN mkdir config
COPY config/config.exs config/prod.exs config/
RUN mix deps.compile

RUN for attempt in 1 2 3 4; do mix assets.setup && exit 0; sleep $((attempt * 15)); done; exit 1

COPY priv priv
COPY lib lib
COPY assets assets

ARG APP_VERSION=""
ENV APP_VERSION=${APP_VERSION}

RUN mix compile && mix assets.deploy

COPY config/runtime.exs config/
COPY rel rel
RUN mix release && chmod 755 _build/prod/rel/ruta_radar/bin/* && chmod -R a+rX _build/prod/rel/ruta_radar

FROM docker.io/alpine:${ALPINE_RUNNER}

RUN apk add --no-cache libstdc++ libgcc ncurses-libs openssl ca-certificates tini tzdata iputils-tracepath \
  && mkdir -p /app /data \
  && chown nobody /app /data

ARG APP_VERSION=""

ENV LANG=C.UTF-8 \
    MIX_ENV=prod \
    RELEASE_MODE=interactive \
    PHX_SERVER=true \
    TZ=Europe/Madrid \
    DATABASE_PATH=/data/ruta_radar.db \
    APP_VERSION=${APP_VERSION}

WORKDIR /app

COPY --from=builder --chown=nobody:root /app/_build/prod/rel/ruta_radar ./

USER nobody

VOLUME ["/data"]
EXPOSE 4000

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1:4000/health || exit 1

ENTRYPOINT ["/sbin/tini", "--"]
CMD ["/app/bin/server"]
