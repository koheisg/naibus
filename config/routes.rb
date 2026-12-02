# frozen_string_literal: true

require 'sidekiq/web'

Rails.application.routes.draw do
  namespace :admin do
    # Sidekiq Web is gated by the admin passkey session (see
    # AdminAuthenticationConstraint); without a session the route does
    # not match and returns 404.
    constraints(AdminAuthenticationConstraint.new) do
      mount Sidekiq::Web => '/sidekiq'
    end

    get 'login', to: 'sessions#new', as: :login
    post 'session/options', to: 'sessions#options', as: :session_options
    post 'session', to: 'sessions#create', as: :session
    delete 'session', to: 'sessions#destroy'

    resources :passkeys, only: %i[index new create destroy] do
      post :options, on: :collection
    end

    resources :workspaces, only: %i[index edit update]
    resources :chat_threads do
      resources :mention_jobs, module: :chat_threads, only: [:create]
      resources :response_jobs, module: :chat_threads, only: [:create]
    end
  end
  root 'top#show'
  get 'healthz', to: 'health#show'
  get 'healthz/details', to: 'health#details'
  get 'slack/auth/callback', to: 'slack#auth_callback'
  post 'slack/endpoint', to: 'slack#endpoint'
  resource :workspace, only: %i[show edit update]
end
