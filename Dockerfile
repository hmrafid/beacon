FROM node:22.22.1-bookworm-slim@sha256:4f77a690f2f8946ab16fe1e791a3ac0667ae1c3575c3e4d0d4589e9ed5bfaf3d AS build

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci --omit=dev

COPY src ./src

FROM gcr.io/distroless/nodejs22-debian13:nonroot@sha256:985b7a195968208e02e7af9713e0941b395b71a0cc861f218991076a73a28533

ARG VERSION=0.1.0
ARG REVISION=unknown

LABEL org.opencontainers.image.title="beacon" \
      org.opencontainers.image.description="Small web service for a DevOps take-home assessment" \
      org.opencontainers.image.source="https://github.com/hmrafid/beacon" \
      org.opencontainers.image.url="https://github.com/hmrafid/beacon" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.licenses="UNLICENSED"

WORKDIR /app

COPY --from=build --chown=nonroot:nonroot /app /app

ENV NODE_ENV=production \
    PORT=8080 \
    LOG_LEVEL=info \
    ENVIRONMENT=production

EXPOSE 8080

USER nonroot

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD ["/nodejs/bin/node", "-e", "fetch('http://127.0.0.1:'+(process.env.PORT||8080)+'/health').then((response)=>process.exit(response.ok?0:1)).catch(()=>process.exit(1))"]

CMD ["src/index.js"]
