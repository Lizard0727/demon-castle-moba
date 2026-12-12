# Demon Castle relay (dependency-free Node.js). Build from this folder: docker build -t dcm-relay tools/relay
FROM node:22-alpine
WORKDIR /app
COPY server.js .
ENV PORT=8080 HOST=0.0.0.0 TRUST_PROXY=1
EXPOSE 8080
USER node
CMD ["node", "server.js"]
