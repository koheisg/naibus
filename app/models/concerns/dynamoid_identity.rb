# frozen_string_literal: true

# Gives a Dynamoid document an id built from its key, so that URLs, sessions
# and ActiveJob arguments (GlobalID) can refer to it. Documents keyed by a
# hash key alone use that key as the id; ChatThread overrides the pair.
module DynamoidIdentity
  extend ActiveSupport::Concern

  included do
    include GlobalID::Identification
  end

  class_methods do
    # GlobalID and the controllers look documents up by id.
    def find_by_id(id)
      find(id) if id.present?
    rescue Dynamoid::Errors::RecordNotFound
      nil
    end
  end

  def id
    hash_key
  end

  def to_key
    persisted? ? [id] : nil
  end

  def to_param
    id&.to_s
  end
end
