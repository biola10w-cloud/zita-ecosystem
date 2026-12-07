FROM node:20-alpine

RUN apk add --no-cache openssl
WORKDIR /app/backend/tap-to-pay

COPY backend/tap-to-pay/package.json ./
COPY backend/tap-to-pay/tsconfig.json ./
COPY backend/tap-to-pay/prisma ./prisma
COPY backend/tap-to-pay/src ./src
COPY tap-to-pay-prototype /app/tap-to-pay-prototype

RUN npm install && npm run db:generate && npm run build

ENV NODE_ENV=production
ENV HOST=0.0.0.0
EXPOSE 4100
CMD ["npm", "start"]
