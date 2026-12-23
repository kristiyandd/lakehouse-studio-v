# typed: false
# frozen_string_literal: true

Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check
  get "metrics" => "metrics#show"

  namespace :api do
    namespace :v1 do
      resource :status, only: :show, controller: :status
      resource :session, only: %i[show create destroy]
      resources :sources, only: %i[index create] do
        resources :imports, only: :create
      end
      resources :imports, only: %i[index show] do
        member do
          get :issues, to: "import_actions#issues"
          get :rows, to: "import_actions#rows"
          post :resolutions, to: "import_actions#resolve"
          post :apply, to: "import_actions#apply"
        end
      end
      resources :orders, only: :index
    end
  end
end
