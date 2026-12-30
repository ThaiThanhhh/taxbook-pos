FROM node:24-bookworm-slim AS build
WORKDIR /app/backend
COPY backend/package*.json ./
RUN npm ci --no-fund
COPY backend/ ./
RUN npm run build

FROM build AS production-build
RUN npm prune --omit=dev

FROM node:24-bookworm-slim
WORKDIR /app/backend
ENV NODE_ENV=production
COPY --from=production-build /app/backend/dist ./dist
COPY --from=production-build /app/backend/node_modules ./node_modules
COPY --from=production-build /app/backend/package.json ./package.json
COPY --from=production-build /app/backend/scripts ./scripts
COPY --from=production-build /app/backend/migrations ./migrations
COPY --from=production-build /app/backend/src/modules/ledger/schema.sql ./src/modules/ledger/schema.sql
COPY --from=production-build /app/backend/src/modules/tax/schema.sql ./src/modules/tax/schema.sql
COPY config/tax/ /app/config/tax/
COPY tax/ /app/tax/
COPY backend/assets/ ./assets/
USER node
CMD ["node", "dist/main.js"]
