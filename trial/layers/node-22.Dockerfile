FROM docker.io/library/node:22-trixie-slim AS build
RUN mkdir -p /layer/bin /layer/lib \
 && cp -a /usr/local/bin/node /layer/bin/ \
 && cp -a /usr/local/lib/node_modules /layer/lib/ \
 && ln -s ../lib/node_modules/npm/bin/npm-cli.js /layer/bin/npm \
 && ln -s ../lib/node_modules/npm/bin/npx-cli.js /layer/bin/npx
FROM scratch
COPY --from=build /layer/ /
