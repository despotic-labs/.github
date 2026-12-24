# Standard image for a static Vite frontend in a pnpm workspace, served by
# unprivileged nginx on 8080. Used by .github/workflows/web-api-deploy.yml.
#
# Build context: the app repo's root. The named context `static-web` is this
# folder, which supplies nginx.conf:
#   docker buildx build -f static-web/Dockerfile \
#     --build-context static-web=static-web \
#     --build-arg WEB_PACKAGE=@my-app/web <app repo>
ARG BASE_REGISTRY=docker.io

FROM ${BASE_REGISTRY}/library/node:24-alpine AS build
ENV HUSKY=0 COREPACK_ENABLE_DOWNLOAD_PROMPT=0
RUN corepack enable
WORKDIR /repo
# Fetching needs only the lockfile, so this layer survives source changes.
# corepack takes the pnpm version from package.json's packageManager.
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm fetch
COPY . .
RUN pnpm install --offline --frozen-lockfile

ARG WEB_PACKAGE
# Changes on every commit, so it comes after the install.
ARG VITE_APP_VERSION=dev
ENV VITE_APP_VERSION=${VITE_APP_VERSION}
# The trailing "..." builds the workspace packages it depends on first.
RUN pnpm --filter "${WEB_PACKAGE:?WEB_PACKAGE is required}..." build

FROM ${BASE_REGISTRY}/nginxinc/nginx-unprivileged:alpine
ARG WEB_DIR=apps/web
COPY --from=static-web nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /repo/${WEB_DIR}/dist /usr/share/nginx/html
EXPOSE 8080
