return unless ENV["OPENAPI"]

require "rspec/openapi"

RSpec::OpenAPI.path = "doc/openapi.yaml"
RSpec::OpenAPI.title = "Stockroom API"
RSpec::OpenAPI.application_version = "v1"
RSpec::OpenAPI.info = {
  description: "Lot-based inventory. Stock is derived from an append-only ledger of movements. " \
    "Every POST requires an Idempotency-Key header."
}
RSpec::OpenAPI.servers = [ { url: "http://localhost:3000" } ]
RSpec::OpenAPI.security_schemes = {
  "ApiToken" => { description: "A token created on the API tokens page", type: "http", scheme: "bearer" }
}
RSpec::OpenAPI.request_headers = %w[Idempotency-Key]
RSpec::OpenAPI.response_headers = %w[Idempotent-Replayed WWW-Authenticate]
RSpec::OpenAPI.ignored_paths = [ %r{\A(?!/api/v1/)} ]
RSpec::OpenAPI.enable_example = false
RSpec::OpenAPI.partial_update = false
RSpec::OpenAPI.post_process_hook = lambda do |_path, _records, spec|
  spec[:security] = [ { ApiToken: [] } ]
  cursor = spec.dig(:paths, :"/api/v1/stock", :get, :responses, :"200", :content, :"application/json", :schema, :properties)
  cursor[:next_cursor] = { type: %w[string null] } if cursor
end
RSpec::OpenAPI.comment = <<~COMMENT
  Generated from the request specs. Do not edit by hand: run
  OPENAPI=1 bin/rspec spec/requests/api --order defined
COMMENT
