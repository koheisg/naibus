# frozen_string_literal: true

source 'https://rubygems.org'
git_source(:github) { |repo| "https://github.com/#{repo}.git" }

ruby file: '.ruby-version'

gem 'bootsnap', require: false
gem 'geared_pagination'
gem 'importmap-rails'
gem 'jbuilder'
gem 'pg'
gem 'puma'
gem 'rails', '~> 8.1.4'
gem 'redis'
gem 'ruby-openai'
gem 'sentry-rails', '~> 7.3.0'
gem 'sentry-sidekiq', '~> 7.3.0'
gem 'slack-ruby-client'
gem 'sprockets-rails'
gem 'stimulus-rails'
gem 'tailwindcss-rails', '~> 4.7'
gem 'turbo-rails'
gem 'tzinfo-data', platforms: %i[mingw mswin x64_mingw jruby]

group :development, :test do
  gem 'debug', platforms: %i[mri mingw x64_mingw]
  gem 'factory_bot_rails'
  gem 'rspec-rails'
  gem 'simplecov', require: false
end

group :test do
  gem 'capybara'
  gem 'selenium-webdriver'
end

group :development do
  gem 'guard'
  gem 'guard-rspec'
  gem 'web-console'
end

gem 'connection_pool', '~> 3.0'
gem 'sidekiq', '~> 8.1'
gem 'webauthn'
