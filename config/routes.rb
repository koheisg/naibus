# frozen_string_literal: true

Rails.application.routes.draw do
  namespace :admin do
    # The chat threads are the admin's top page; without a session they send
    # the browser on to the login page.
    root to: redirect('/admin/chat_threads')

    get 'login', to: 'sessions#new', as: :login
    post 'session/options', to: 'sessions#options', as: :session_options
    post 'session', to: 'sessions#create', as: :session
    delete 'session', to: 'sessions#destroy'

    resources :passkeys, only: %i[index new create destroy] do
      post :options, on: :collection
    end

    resources :workspaces, only: %i[index edit update]
    # The id is "<role>:<message_code>", and Slack-made codes contain dots.
    resources :chat_threads, constraints: { id: %r{[^/]+} } do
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
