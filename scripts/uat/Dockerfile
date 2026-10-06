FROM alpine:3.23@sha256:85fe1e81d6758c208f3e1eed4338a1997e19d4be002d4dd32d3100c9a8c010a0 AS runtime

USER root
RUN apk upgrade --no-cache \
    && apk add --no-cache 'python3>=3.12.15-r0' py3-pip postgresql18-client libffi ca-certificates 'libexpat>=2.8.5-r0' \
    && addgroup -g 10002 operator && adduser -D -u 10002 -G operator operator \
    && python3 -m venv /opt/uat-venv \
    && wget -q \
       https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem \
       -O /etc/ssl/certs/rds-global-bundle.pem
COPY scripts/uat/requirements.lock /opt/uat/requirements.lock
RUN /opt/uat-venv/bin/pip install --no-cache-dir -r /opt/uat/requirements.lock
COPY scripts/uat/*.py /opt/uat/
# ECS copies this directory's ownership into its matching ephemeral bind mount.
RUN chown operator:operator /tmp && chmod 0700 /tmp
VOLUME ["/tmp"]
ENV PATH="/opt/uat-venv/bin:${PATH}" \
    PGSSLROOTCERT=/etc/ssl/certs/rds-global-bundle.pem \
    PGSSLMODE=verify-full \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1
USER operator
WORKDIR /opt/uat
ENTRYPOINT ["python", "/opt/uat/database.py"]
