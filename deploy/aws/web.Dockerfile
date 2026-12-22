# Nginx image with the Flutter web build inside.
# Built by GitHub Actions from the repo root, after the web-build branch is
# checked out into ./web-dist.
FROM nginx:1.27-alpine
COPY deploy/aws/nginx.conf /etc/nginx/conf.d/default.conf
COPY web-dist/ /usr/share/nginx/html/app/
