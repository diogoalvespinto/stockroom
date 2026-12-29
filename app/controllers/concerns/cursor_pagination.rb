module CursorPagination
  extend ActiveSupport::Concern

  PER_PAGE = 100

  class InvalidCursor < StandardError; end

  included do
    rescue_from InvalidCursor do
      render_error :bad_request, "invalid_parameter", "after must be a next_cursor returned by this endpoint"
    end
  end

  private
    def cursor_ids(count)
      return if params[:after].blank?

      ids = Base64.urlsafe_decode64(params[:after]).split(":", -1)
      raise InvalidCursor unless ids.size == count && ids.all?(/\A\d{1,18}\z/)

      ids.map(&:to_i)
    rescue ArgumentError
      raise InvalidCursor
    end

    def cursor_record(scope)
      id, = cursor_ids(1)
      scope.find_by(id: id) || raise(InvalidCursor) if id
    end

    def render_records(name, scope, serializer)
      found = scope.limit(PER_PAGE + 1).to_a
      records = found.first(PER_PAGE)

      render json: {
        name => records.map { |record| serializer.new(record) },
        next_cursor: next_cursor((records.last.id if found.size > PER_PAGE))
      }
    end

    def next_cursor(ids)
      Base64.urlsafe_encode64(Array(ids).join(":"), padding: false) if ids
    end
end
