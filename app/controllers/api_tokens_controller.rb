class ApiTokensController < ApplicationController
  before_action :set_api_tokens

  def index
    @api_token = ApiToken.new
  end

  def create
    @api_token = Current.user.api_tokens.new(params.expect(api_token: [ :name ]))

    if @api_token.save
      render :index, status: :created
    else
      render :index, status: :unprocessable_content
    end
  end

  private
    def set_api_tokens
      @api_tokens = Current.user.api_tokens.order(created_at: :desc, id: :desc)
    end
end
