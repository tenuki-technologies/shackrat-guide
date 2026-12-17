# ShackRat Guide's crawler, as a container: for now it runs on the owner's
# laptop (11 Oct 2026), under podman or docker. Build with the repository as the
# context, so the packages it depends on are in it:
#
#   podman build -t shackrat-guide-crawler -f Containerfile .
#
# and run it with the block list, the clubs and the output folder mounted
# from outside, so editing them needs no rebuild and what's written
# survives the container. The exact command, for PowerShell and for a
# POSIX shell, is in README.md.
#
# Built for whatever the machine is (Arm included), not for a server.
#
# It has no browser, so `scan --render` (pages that need their scripts) does
# not work in it yet: that needs a Chromium in the image.
ARG DART_VERSION=3.13.5
FROM docker.io/library/dart:${DART_VERSION} AS build
WORKDIR /guide/packages
COPY packages/guide_data/pubspec.yaml guide_data/
COPY packages/guide_crawler/pubspec.yaml guide_crawler/
# The dependencies first, so a change to the code doesn't fetch them again.
RUN cd guide_crawler && dart pub get
COPY packages/guide_data guide_data
COPY packages/guide_crawler guide_crawler
RUN cd guide_crawler && dart pub get --offline \
    && dart compile exe bin/guide_crawler.dart -o /guide_crawler

# Only what the program needs to run: the Dart image's own minimal runtime
# (libc, and the certificates, which fetching pages over HTTPS will want).
FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /guide_crawler /guide/guide_crawler
WORKDIR /guide
ENTRYPOINT ["/guide/guide_crawler", \
  "--blocked", "/guide/sources/blocked.yaml", \
  "--clubs", "/guide/sources/clubs", \
  "--data", "/guide/data"]
