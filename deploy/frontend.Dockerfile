FROM node:22-alpine AS build
ARG APP
ARG VITE_CHAT_URL
ARG VITE_ADMIN_URL
ARG VITE_NOTIFICATIONS
WORKDIR /app
COPY apps/${APP}/package.json apps/${APP}/package-lock.json ./
RUN npm ci
COPY apps/${APP}/ ./
RUN npm run build

FROM nginx:alpine AS runtime
ENV NGINX_ENTRYPOINT_LOCAL_RESOLVERS=1
ENV NGINX_ENVSUBST_FILTER=^(NGINX_LOCAL_RESOLVERS|TRPG_UPSTREAM_SCHEME|TRPG_BACKEND_HOST|TRPG_REALTIME_HOST|TRPG_NOTIFICATIONS_HOST|TRPG_PROXY_KEY)$
ENV TRPG_UPSTREAM_SCHEME=http
ENV TRPG_BACKEND_HOST=backend
ENV TRPG_REALTIME_HOST=backend
ENV TRPG_NOTIFICATIONS_HOST=backend
ENV TRPG_PROXY_KEY=""
COPY deploy/login-nginx.conf /etc/nginx/templates/login.conf.template
COPY --from=build /app/dist /usr/share/nginx/html
COPY --from=build /app/LICENSE* /usr/share/nginx/html/licenses/
COPY LICENSE* /usr/share/nginx/html/licenses/deployment/

FROM node:22-alpine AS portal
ARG DESKTOP_DOWNLOAD_URL
ARG DESKTOP_RELEASE_BASE_URL
WORKDIR /portal
COPY deploy/portal/ ./
RUN node render.mjs

FROM runtime AS chat
COPY deploy/nginx.conf /etc/nginx/templates/default.conf.template
COPY --from=portal /portal/dist/ /usr/share/nginx/html/download/

FROM runtime AS admin
COPY deploy/admin-nginx.conf /etc/nginx/templates/default.conf.template
