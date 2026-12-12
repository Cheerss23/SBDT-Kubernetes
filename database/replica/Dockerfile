FROM postgres:16

COPY replica-entrypoint.sh /replica/replica-entrypoint.sh

RUN sed -i 's/\r$//' /replica/replica-entrypoint.sh \
    && chmod 0755 /replica/replica-entrypoint.sh
