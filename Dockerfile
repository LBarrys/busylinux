FROM public.ecr.aws/docker/library/alpine:edge@sha256:2dea97a48e36f00d50cb2bb9dda99384da355affd1e2041e85dcf20321d9cc83
RUN apk add --no-cache openssl
COPY tools/build.sh tools/lib.sh /usr/local/share/busylinux/
COPY pkgs /usr/local/share/busylinux/pkgs
WORKDIR /build
CMD ["sh", "/usr/local/share/busylinux/build.sh"]
