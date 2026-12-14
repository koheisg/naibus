# README

This README would normally document whatever steps are necessary to get the
application up and running.

Things you may want to cover:

* Ruby version

* System dependencies

* Configuration

* Database creation

* Database initialization

* How to run the test suite

* Services (job queues, cache servers, search engines, etc.)

* Deployment instructions

* ...

## Slack

Set `SLACK_SIGNING_SECRET` on the web service to the app's Signing Secret
(Slack app settings > Basic Information > App Credentials). Requests to
`/slack/endpoint` without a valid Slack signature get a 401. If the variable is
missing, every request to that endpoint fails with a 500.

Set `SLACK_REDIRECT_URI` on the web service to
`https://<host>/slack/auth/callback`. The same URL must be registered in the
Slack app settings under OAuth & Permissions > Redirect URLs.

## Background jobs

Jobs run on Solid Queue, which keeps them in the application's PostgreSQL
database. The worker service runs `bin/jobs`; locally, `bin/dev` starts it with
the web server. Failed jobs are retried 5 times over about 6 minutes (see
`ApplicationJob`). Signed-in admins can see the queues and failed jobs at
`/admin/jobs`.

## Health checks

- `/healthz` returns 503 when a required environment variable is missing. Set it
  as the web service's Health Check Path on Render, so that a misconfigured
  deploy is cancelled and the previous version keeps running.
- `/healthz/details` also checks the database and the Solid Queue workers. Do
  not use it as the Health Check Path: Render restarts instances that keep
  failing.

Both are public and return only names and counts. The required variables are
listed in `HealthCheck::REQUIRED_ENV`.

## Smoke test

When the web service boots, the worker calls OpenAI and Slack with the
credentials of each workspace that has an OpenAI key. In one channel of one
workspace (`SmokeTestJob::REPLY_TEST_CHANNEL`), it also posts a question and
checks that the production jobs answer it in the thread; Slack does not send
the app its own mentions, so this covers everything but that delivery. It posts
nothing in other workspaces.
Look for `Smoke test passed` or `Smoke test failed` in Sentry logs or in the
worker's Render logs.

To run it now, without a deploy, start a one-off job on the web service:

```sh
render jobs create srv-cf58f9ha6gdq37mkhfag --start-command "bin/rails smoke_test:run"
```

It prints how many workspaces passed and exits with status 1 if any failed.

## Tests

`bundle exec rspec` runs every spec. The system specs in `spec/system` drive
headless Chrome, so Chrome and chromedriver must be installed; set `CHROME_BIN`
if Chrome is not on the default path. They sign in with Chrome's virtual
authenticator, and fail on any browser console error, so they catch a broken
import map or Stimulus controller.

## Sentry

Sentry captures unhandled Rails errors, and jobs that still fail after their
retries, in production.

1. Create a Ruby on Rails project in Sentry.
2. Set `SENTRY_DSN` to the project's DSN. On Render, add it to every web and
   worker service that runs this application.
3. Deploy the application.

Render services can be configured through the Render API:

```sh
export RENDER_API_KEY='rnd_...'
bin/setup-render-sentry \
  --service-id srv-abc123 \
  --service-id srv-def456
```

Create the API key in Render's account settings. Find each service ID in its
Render dashboard URL. The command prompts for the Sentry DSN without echoing
it. Run `bin/setup-render-sentry --help` for non-interactive and dry-run usage.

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
