# Built on the machine that runs the build, for every platform asked for.
FROM --platform=$BUILDPLATFORM dart:3.10 AS build
ARG TARGETOS TARGETARCH
WORKDIR /src
COPY pubspec.yaml ./
COPY bin ./bin
COPY lib ./lib
RUN dart pub get --no-example \
 && dart compile exe bin/vouched.dart -o /vouched \
      --target-os="$TARGETOS" \
      --target-arch="$([ "$TARGETARCH" = amd64 ] && echo x64 || echo "$TARGETARCH")"

# The libraries that a compiled program needs, for the platform of the image.
FROM dart:3.10 AS runtime

FROM scratch
LABEL org.opencontainers.image.source="https://github.com/gotflo/vouched" \
      org.opencontainers.image.description="Says which sensor values in a CSV file you can trust, and why" \
      org.opencontainers.image.licenses="BSD-3-Clause"
COPY --from=runtime /runtime/ /
COPY --from=build /vouched /vouched
COPY LICENSE /LICENSE
WORKDIR /data
USER 65534:65534
ENTRYPOINT ["/vouched"]
