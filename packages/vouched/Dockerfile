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
      org.opencontainers.image.description="Catches bad sensor readings in a CSV file, and gives the reason for each one" \
      org.opencontainers.image.licenses="BSD-3-Clause"
COPY --from=runtime /runtime/ /
COPY --from=build /vouched /vouched
# The program holds a part of the Dart libraries.
COPY LICENSE LICENSE-dart /
WORKDIR /data
USER 65534:65534
ENTRYPOINT ["/vouched"]
