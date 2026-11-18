FROM node:22-alpine AS build
ARG APP
ARG VITE_CHAT_URL
ARG VITE_ADMIN_URL
WORKDIR /app
COPY apps/${APP}/package.json apps/${APP}/package-lock.json ./
RUN npm ci
COPY apps/${APP}/ ./
RUN npm run build

FROM nginx:alpine
COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist /usr/share/nginx/html
