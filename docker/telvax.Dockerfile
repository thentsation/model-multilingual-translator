# syntax=docker/dockerfile:1
# The Telvax version of docker/Dockerfile: the six models are exported to ONNX while the image is built, then the
# service is one binary of the telvax-onnx build, with the models next to it.
#   docker build -f docker/telvax.Dockerfile -t translator-telvax .
#   docker build -f docker/telvax.Dockerfile --target test .                   (the tests, for CI)
# Until the packages are in the registry (telvax/telvax#390), a registry made from their repositories can be put in
# telvax/.registry and named with --build-arg TVPM_REGISTRY=/app/.registry.

FROM python:3.12-slim AS models
RUN pip install --no-cache-dir "optimum[onnxruntime]" transformers sentencepiece torch --extra-index-url https://download.pytorch.org/whl/cpu
RUN for p in en-es es-en en-fr fr-en en-de de-en; do \
      optimum-cli export onnx --model Helsinki-NLP/opus-mt-$p --task text2text-generation-with-past /models/opus-mt-$p; done

ARG TELVAX_IMAGE=ghcr.io/telvax/telvax:latest-onnx
FROM ${TELVAX_IMAGE} AS builder
ARG TVPM_REGISTRY=https://telvax.github.io/registry
ENV TVPM_REGISTRY=${TVPM_REGISTRY}
WORKDIR /app
COPY telvax/ .
RUN tvpm install
RUN telvax build --serve src/main.tvx -o /out/service

FROM builder AS test
RUN for f in src/*_test.tvx; do telvax test "$f" || exit 1; done

FROM gcr.io/distroless/base-nossl-debian12:nonroot
COPY --from=builder /lib/*-linux-gnu/libgcc_s.so.1 /usr/lib/
ARG APP_VERSION=0.0.0-dev
ENV APP_VERSION=${APP_VERSION}
COPY --from=builder /out/service /service
COPY --from=models /models /models
ENV PORT=8501 MODELS_DIR=/models
EXPOSE 8501
HEALTHCHECK --interval=10s --timeout=4s --start-period=10s CMD ["/service", "--healthcheck", "/readyz"]
USER 65532:65532
ENTRYPOINT ["/service"]
