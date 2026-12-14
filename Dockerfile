# syntax=docker/dockerfile:1
# check=error=true

# AWS Lambda container image. One image runs both functions, and the command
# set in forward-cc/infra (naibus-lambda.tf) picks the entry point:
#   naibus-web:  lib/lambda_handler.LambdaHandler.invoke (behind API Gateway v2)
#   naibus-jobs: lib/lambda_job_handler.LambdaJobHandler.invoke (SQS)
# docker build --platform linux/amd64 --provenance=false --build-arg GIT_COMMIT=$(git rev-parse HEAD) -t naibus .

FROM public.ecr.aws/lambda/ruby:3.4

WORKDIR ${LAMBDA_TASK_ROOT}

RUN dnf install -y gcc gcc-c++ make libyaml-devel openssl-devel && \
    dnf clean all

ENV RAILS_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="${LAMBDA_TASK_ROOT}/vendor/bundle" \
    BUNDLE_WITHOUT="development:test" \
    RAILS_LOG_TO_STDOUT="1" \
    RAILS_SERVE_STATIC_FILES="1" \
    BOOTSNAP_READONLY="1"

COPY Gemfile Gemfile.lock .ruby-version ./
RUN bundle install && \
    rm -rf "${BUNDLE_PATH}"/ruby/*/cache && \
    bundle exec bootsnap precompile -j 1 --gemfile

COPY . .

RUN bundle exec bootsnap precompile -j 1 app/ lib/

# Assets do not need the credentials.
RUN SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile

# Health checks and the smoke test report it.
ARG GIT_COMMIT
ENV GIT_COMMIT=${GIT_COMMIT}

# RAILS_MASTER_KEY, the Slack keys, DYNAMODB_TABLE_PREFIX and SQS_QUEUE_URL
# come from the Lambda environment.
CMD ["lib/lambda_handler.LambdaHandler.invoke"]
