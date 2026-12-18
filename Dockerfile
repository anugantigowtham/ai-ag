# syntax=docker/dockerfile:1
# Base images are build args so CI can use the public.ecr.aws mirror
# (avoids Docker Hub rate limits in CodeBuild).
ARG BUILD_IMAGE=gradle:8.14-jdk21
ARG RUNTIME_IMAGE=eclipse-temurin:21-jre-alpine

# ---------- Build stage ----------
FROM ${BUILD_IMAGE} AS build
WORKDIR /workspace

# Cache dependency resolution in its own layer
COPY settings.gradle build.gradle ./
RUN gradle dependencies --no-daemon --quiet > /dev/null 2>&1 || true

COPY src src
# 'build' runs the tests too, so a failing test fails the image build
RUN gradle build --no-daemon

# ---------- Runtime stage ----------
FROM ${RUNTIME_IMAGE}
RUN addgroup -S ag-ai && adduser -S ag-ai -G ag-ai
WORKDIR /ag-ai
COPY --from=build /workspace/build/libs/ag-ai.jar ag-ai.jar

USER ag-ai
EXPOSE 8080
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError"
ENTRYPOINT ["java", "-jar", "/ag-ai/ag-ai.jar"]
