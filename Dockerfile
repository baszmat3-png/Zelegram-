FROM golang:1.23.0 AS builder
WORKDIR /app
COPY . .
RUN ./build.sh

FROM ubuntu:latest
RUN apt update -y && apt install -y ffmpeg psmisc default-mysql-client curl ca-certificates perl && apt-get clean
WORKDIR /app
COPY --from=builder /app/teamgramd/ /app/
COPY --from=builder /app/teamgramd/deploy/sql /app/sql
RUN chmod +x /app/docker/entrypoint.sh
ENTRYPOINT /app/docker/entrypoint.sh
