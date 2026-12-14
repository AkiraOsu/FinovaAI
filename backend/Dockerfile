# Imagen de producción del backend de FINOVA AI.
FROM node:24-slim AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY tsconfig.json ./
COPY src ./src
RUN npm run build && npm prune --omit=dev

FROM node:24-slim
ENV NODE_ENV=production
WORKDIR /app
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
COPY package.json ./
# Versión web de la app, generada con scripts/build-web.sh.
COPY public ./public
USER node
EXPOSE 8080
# El servidor aplica las migraciones pendientes al arrancar.
CMD ["node", "dist/server.js"]
