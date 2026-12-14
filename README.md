# naibus

A Slack bot that answers mentions with OpenAI. It runs on AWS Lambda; the
functions, tables and queue are defined in forward-cc/infra
(`aws/forward-cc.dev/naibus-*.tf`).

- `naibus-web` answers Slack and the web pages behind API Gateway v2
  (`lib/lambda_handler.rb`).
- `naibus-jobs` runs the jobs that SQS delivers (`lib/lambda_job_handler.rb`).
- The data is in DynamoDB, through Dynamoid (`config/initializers/dynamoid.rb`).

Both functions run the image built from `Dockerfile`. A push to `main` builds
it, updates both functions and enqueues the smoke test (the `deploy` job in
`.github/workflows/ci.yml`). The job needs the repository secret
`AWS_OIDC_ROLE_ARN`, set to the ARN of `github-actions-naibus-deploy-role`.

## Development

`bin/dev` starts the web server, Tailwind and DynamoDB Local (on port 8001,
with Docker). Tables are created on first save. Jobs run in the web process.

## Slack

Set `SLACK_SIGNING_SECRET` to the app's Signing Secret
(Slack app settings > Basic Information > App Credentials). Requests to
`/slack/endpoint` without a valid Slack signature get a 401. If the variable is
missing, every request to that endpoint fails with a 500.

Set `SLACK_REDIRECT_URI` to
`https://<host>/slack/auth/callback`. The same URL must be registered in the
Slack app settings under OAuth & Permissions > Redirect URLs.

## Background jobs

Jobs go to the SQS queue `naibus-jobs`, and `naibus-jobs` runs them one at a
time. Failed jobs are retried 5 times over about 6 minutes (see
`ApplicationJob`). A job that crashes the function three times moves to
`naibus-jobs-dlq`, which raises a CloudWatch alarm.

## Health checks

- `/healthz` returns 503 when a required environment variable is missing. The
  warmer calls it every 5 minutes to keep `naibus-web` loaded.
- `/healthz/details` also checks DynamoDB and the queue, and reports how many
  jobs are waiting.

Both are public and return only names and counts. The required variables are
listed in `HealthCheck::REQUIRED_ENV`.

## Smoke test

After each deploy, `naibus-jobs` calls OpenAI and Slack with the credentials of
each workspace that has an OpenAI key. In one channel of one workspace
(`SmokeTestJob::REPLY_TEST_CHANNEL`), it also posts a question and checks that
the production jobs answer it in the thread; Slack does not send the app its
own mentions, so this covers everything but that delivery. It posts nothing in
other workspaces.
Look for `Smoke test passed` or `Smoke test failed` in Sentry logs or in the
`/aws/lambda/naibus-jobs` CloudWatch logs.

To run it now, without a deploy, invoke the function:

```sh
aws lambda invoke --function-name naibus-jobs --cli-binary-format raw-in-base64-out \
  --payload '{"smoke_test":"<commit>"}' /dev/null
```

`<commit>` must be the first 7 characters of the deployed commit.

## Tests

`bundle exec rspec` runs every spec against DynamoDB Local on port 8001
(`DYNAMODB_ENDPOINT` changes it). The system specs in `spec/system` drive
headless Chrome, so Chrome and chromedriver must be installed; set `CHROME_BIN`
if Chrome is not on the default path. They sign in with Chrome's virtual
authenticator, and fail on any browser console error, so they catch a broken
import map or Stimulus controller.

## Sentry

Sentry captures unhandled Rails errors, and jobs that still fail after their
retries, in production.

1. Create a Ruby on Rails project in Sentry.
2. Store the project's DSN in SSM as `/naibus/sentry_dsn`; forward-cc/infra
   passes it to both functions as `SENTRY_DSN`.
3. Deploy the application.

Optional environment variables:

- `SENTRY_ENVIRONMENT`: defaults to `RAILS_ENV`.
- `SENTRY_ENABLED_ENVIRONMENTS`: comma-separated environments that may send
  events; defaults to `production`.
- `SENTRY_TRACES_SAMPLE_RATE`: transaction sample rate from `0.0` to `1.0`;
  defaults to `0.1`.

To verify a deployment from a Rails console:

```ruby
Sentry.capture_message('Sentry test event')
Sentry.flush
```
