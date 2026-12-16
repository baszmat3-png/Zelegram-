#!/bin/bash
# Railway-ready entrypoint: renders configs from env vars, initialises MySQL and MinIO once, then starts teamgram.
set -u

export ETCD_URL=${ETCD_URL:-"etcd:2379"}
export REDIS_HOST=${REDIS_HOST:-"redis:6379"}
export REDIS_PASS=${REDIS_PASS:-""}
export KAFKA_HOST=${KAFKA_HOST:-"kafka:9092"}
export MYSQL_HOST=${MYSQL_HOST:-"mysql"}
export MYSQL_PORT=${MYSQL_PORT:-"3306"}
export MYSQL_USER=${MYSQL_USER:-"root"}
export MYSQL_PASS=${MYSQL_PASS:-""}
export MYSQL_DB=${MYSQL_DB:-"teamgram"}
export MINIO_URI=${MINIO_URI:-"minio:9000"}
export MINIO_KEY=${MINIO_KEY:-"minio"}
export MINIO_SECRET=${MINIO_SECRET:-"miniostorage"}
export MINIO_SSL=${MINIO_SSL:-"false"}

export MYSQL_PREFIX="${MYSQL_USER}:${MYSQL_PASS}@tcp(${MYSQL_HOST}:${MYSQL_PORT})/${MYSQL_DB}"

createConfigs() {
  mkdir -p /app/etc2
  for file in /app/etc/*; do
    perl -pe '
      s#127\.0\.0\.1:2379#$ENV{ETCD_URL}#g;
      s#127\.0\.0\.1:9092#$ENV{KAFKA_HOST}#g;
      s#root:\@tcp\(127\.0\.0\.1:3306\)/teamgram#$ENV{MYSQL_PREFIX}#g;
      s#localhost:9000#$ENV{MINIO_URI}#g;
      s#AccessKeyID: minio#AccessKeyID: $ENV{MINIO_KEY}#g;
      s#SecretAccessKey: miniostorage#SecretAccessKey: $ENV{MINIO_SECRET}#g;
      s#UseSSL: false#UseSSL: $ENV{MINIO_SSL}#g;
      s#^(\s*)(- )?Host: (?:127\.0\.0\.1|localhost):6379[ \t]*$#my $i=$1.($2?"  ":""); "$1$2Host: $ENV{REDIS_HOST}".($ENV{REDIS_PASS} ne "" ? "\n${i}Pass: \"$ENV{REDIS_PASS}\"" : "")#e;
    ' "$file" > "/app/etc2/$(basename "$file")"
  done
}

initMysql() {
  local M="mysql -h$MYSQL_HOST -P$MYSQL_PORT -u$MYSQL_USER --password=$MYSQL_PASS"
  for i in $(seq 1 30); do $M -e "select 1" >/dev/null 2>&1 && break; sleep 3; done
  $M -e "CREATE DATABASE IF NOT EXISTS $MYSQL_DB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"
  if [ -z "$($M -N -e "SHOW TABLES FROM $MYSQL_DB LIKE 'users'")" ]; then
    echo "init mysql schema ..."
    for f in $(ls /app/sql | LC_ALL=C sort | grep '\.sql$'); do
      echo "  $f"; $M "$MYSQL_DB" < "/app/sql/$f" || echo "  !! $f failed"
    done
  fi
}

initMinio() {
  local proto=http; [ "$MINIO_SSL" = "true" ] && proto=https
  for b in documents encryptedfiles photos videos; do
    for i in $(seq 1 20); do
      code=$(curl -s -o /dev/null -w '%{http_code}' -X PUT --aws-sigv4 "aws:amz:us-east-1:s3" --user "$MINIO_KEY:$MINIO_SECRET" "$proto://$MINIO_URI/$b")
      # 200 = created, 409 = already exists
      [ "$code" = "200" ] || [ "$code" = "409" ] && break
      sleep 3
    done
    echo "bucket $b -> $code"
  done
}

createConfigs
initMysql
initMinio

cd /app/bin
./runall-docker.sh

tail -f /dev/null
