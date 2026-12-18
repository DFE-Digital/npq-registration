# Build compilation image
FROM ruby:3.4.12-alpine3.23 AS builder

# The application runs from /app
WORKDIR /app

# Add the timezone as it's not configured by default in Alpine
RUN apk add --update --no-cache tzdata && \
    cp /usr/share/zoneinfo/Europe/London /etc/localtime && \
    echo "Europe/London" > /etc/timezone

# build-base: complication tools for bundle
# yarn: node package manager
# postgresql-dev: postgres driver and libraries
# zlib: install newer version of zlib to avoid security vulnerabilities in base version
RUN apk add --no-cache build-base git postgresql-dev yaml-dev yarn zlib=1.3.2-r1

# Install bundler to run bundle exec
# This should be the same version as the Gemfile.lock
RUN gem install bundler:2.5.15 --no-document

# Install gems defined in Gemfile
COPY .ruby-version Gemfile Gemfile.lock ./

ARG BUNDLE_WITHOUT="development test"
# Install gems and remove gem cache
RUN bundler -v && \
    bundle config set no-cache 'true' && \
    bundle config set no-binstubs 'true' && \
    bundle config without ${BUNDLE_WITHOUT} && \
    bundle install --retry=5 && \
    rm -rf /usr/local/bundle/cache

# Install node packages defined in package.json, including esbuild
COPY package.json yarn.lock ./
RUN yarn install --immutable --ignore-scripts

# Copy all files to / inside image (except what is defined in .dockerignore)
COPY . .

# Precompile assets
RUN RAILS_ENV=production SECRET_KEY_BASE=required-to-run-but-not-used \
    bundle exec rails assets:precompile

# Cleanup to save space in the production image
RUN rm -rf node_modules log/* tmp/* /tmp && \
    rm -rf /usr/local/bundle/cache && \
    rm -rf .env && \
    find /usr/local/bundle/gems -name "*.c" -delete && \
    find /usr/local/bundle/gems -name "*.h" -delete && \
    find /usr/local/bundle/gems -name "*.o" -delete && \
    find /usr/local/bundle/gems -name "*.html" -delete

# Build runtime image
FROM ruby:3.4.12-alpine3.23 AS production

# The application runs from /app
WORKDIR /app

# Add the timezone as it's not configured by default in Alpine
# zlib, libcrypto3, libssl3, busybox, busybox-binsh, ssl_client: install newer versions to avoid security vulnerabilities in base version
ARG EXTRA_PACKAGES=""
RUN apk add --update --no-cache libpq tzdata yaml zlib=1.3.2-r1 \
      libcrypto3=3.5.10-r0 libssl3=3.5.10-r0 \
      busybox=1.37.0-r34 busybox-binsh=1.37.0-r34 ssl_client=1.37.0-r34 \
      ${EXTRA_PACKAGES} && \
    cp /usr/share/zoneinfo/Europe/London /etc/localtime && \
    echo "Europe/London" > /etc/timezone

# Create non-root user and group with specific UIDs/GIDs
RUN addgroup -S appgroup -g 20001 && adduser -S appuser -G appgroup -u 10001

# Copy files generated in the builder image
COPY --from=builder /app /app
COPY --from=builder /usr/local/bundle/ /usr/local/bundle/

# Change ownership only for directories that need write access
RUN chown -R appuser:appgroup /app/tmp /app/public/api/docs/**/swagger.yaml

ARG COMMIT_SHA
ENV AUTHORISED_HOSTS=127.0.0.1 \
    COMMIT_SHA=${COMMIT_SHA}

ENV PORT=8080

EXPOSE ${PORT}

# Switch to non-root user
USER 10001

SHELL ["/bin/sh", "-c"]
CMD bundle exec rake db:migrate && exec bundle exec rails s -p ${PORT} --binding=0.0.0.0
